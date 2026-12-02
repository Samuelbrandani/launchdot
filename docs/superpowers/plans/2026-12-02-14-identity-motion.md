# Plan 14 — Identity and Motion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every pixel Launchdot draws match the official identity boards in `Design/identity/` (`Main.html` brand sheet, `Mark.html` mark, app icon and small sizes, `Product.html` the dot in use), and give the dot, pill, panel and moon phases polished motion that costs nothing at rest.

**Architecture:** Decisions live in pure, tested types and the views only render them.
- **Tokens.** `Palette`, `MoonPalette`, `SurfacePalette`, `ShadowToken`, `Radius`, `ChromeMetrics` and `TextStyle` (Theme) hold every hex value, radius, size and type style from the boards. Views stop writing literals.
- **Moon state.** `MoonStyle` maps a phase to illumination, tone, disk, rim and craters. `MoonGeometry` turns that into paths whose structure never changes, so Core Animation can morph new moon → crescent → full. `BuildProgress` (Core) estimates a fraction from `app.progress` events so the crescent fills during a build.
- **Motion.** `MotionDuration`, `MotionCurve` and `MotionSpring` are the motion tokens. `MotionPolicy` maps an intent to a treatment and enforces reduce motion: only crossfade or instant. `MoonAnimationPlanner` decides, for an old and a new moon render, what animates and whether anything repeats. `MoonLayer` executes that plan with finite `CABasicAnimation`s. The only repeating animation is the halo breath while a build runs on a visible display.
- **Layout.** `DotLayout` gains the board sizes, the panel's 24 px gap from the edge, and transparent shadow room around the pill and panel. Hover tracking is limited to the content rect.

SwiftUI views take treatments from `MotionPolicy` and never use `.repeatForever`, `TimelineView` or timers.

**Tech Stack:** Swift 5.10 tools (`Package.swift`), Swift 5 language mode in the app target (`project.yml`), macOS 14+, AppKit (`NSPanel`, `NSStatusItem`, `NSWorkspace` accessibility options), Core Animation (`CAShapeLayer`, `CAGradientLayer` radial, `CABasicAnimation`, `CAKeyframeAnimation`, `CATransition`), SwiftUI (`Spring`, `ButtonStyle`, transitions), `rsvg-convert` for asset rendering, XCTest.

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §3.1 (the dot), §3.2 (the panel), §3.4 (menu bar icon), §3.7 (visual identity), §11.1 (hover budget ≤ 150 ms), §11.3 (no continuous animation at rest, Core Animation only, window size follows state).

**Depends on:** Plan 04 (`MoonPhase`, `MoonLayer`, `MoonView`, `DotLayout`, `DotPanelController`, `PillView`, `RestDotView`, `Palette`, `Typography`, bundled fonts), Plan 05 (`SessionsSectionView`, `LogSectionView`, `LogTextView`), Plan 10 (`MoonGlyph`, `MoonStatusImage`, `StatusItemController`), Plan 11 (`Tools/perf-budgets.json`, `Tools/idle-soak.sh`, `IdleSoakReportTests`, `Tools/profile.sh`), Plan 12 (`Design/AppIcon.svg`, `Design/dmg-background.svg`, `scripts/render-assets.sh`, `scripts/tests/icon_test.sh`).

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- No magic numbers or strings in views. Colors, sizes, radii, durations and curves come from the typed tokens of Tasks 1 and 4.
- Typed models only: no `[String: Any]`, no `switch` over bare strings.
- Commit messages: Conventional Commits, English, no co-author or AI attribution lines.
- Pure logic gets a failing test first. AppKit and SwiftUI rendering is checked in Task 12 (spec §12: no UI automation).
- Whole-suite check before every commit: `swift test` must end with `0 failures`.

---

## Audit: current code against the identity

Board decisions, applied wherever the boards disagree with each other or with the spec:

| Conflict | Decision |
|---|---|
| Muted text `#8A9099` (Product) vs `#8B8E98` (Main, spec) | `#8B8E98`. No second token. |
| UI text `#EDEFF2` (Product) vs Moonlight `#ECEAE4` | Moonlight. No second token. |
| Building label `#F5B544` (Product row) vs Wax `#F2B544` | Wax. |
| Rest dot 30 px (Product) vs 22 px (spec §3.1) | 30 px. Task 11 updates the spec. |
| Panel 24 px away from the edge (Product) vs flush (Plan 04) | 24 px gap. Task 11 updates the spec. |
| Run button accent Moonlight (Product default) vs Wax (code) | Moonlight primary button with Night text. |
| Spec §3.7 links an external artifact | Points to `Design/identity/` (Task 11). |

Mismatches found (file → what the identity says):

| Area | Current | Identity | Task |
|---|---|---|---|
| `Theme/Palette.swift` | Five colors only | Adds new moon fill `#141722`, rim `#3A3F4D`, crater `#CFC9BC`, blood rim `#E5484D`, blood crater `#8E2523`, halo `#E9E4D8`, lit gradient stops, faint star `#5A5E6A`, line `#2A2E3A`, surfaces `#161A1F` (pill .96 / panel .97), border `#2E343C`, control `#262C34`, field border `#333A43`, row `#1F242B` | 1 |
| `Theme/Typography.swift`, `Resources/Fonts` | Ad hoc sizes per view; Space Grotesk 600 not bundled | Panel title Space Grotesk 600 17, pill title Inter 600 15, metrics JetBrains Mono 13/12, labels Inter 12, button Inter 600 15 | 1 |
| Shadows, radii | None on pill or panel; panel radius 14, pill radius = height/2 | Pill `0 12 32 rgba(0,0,0,.45)` radius 26; panel `0 24 60 rgba(0,0,0,.5)` radius 18; controls radius 10; fields 9; Run 11; rows 10 | 1, 6, 7, 8 |
| `RunSession` / `MoonPhase` | `RunEvent.progress(String)` has no number; waxing is always `progress: nil` | "Waxing · fills with progress" | 2 |
| `Moon/MoonStyle.swift` | Disk Night + muted 1 pt rim on every phase; indeterminate crescent 0.3; no craters | Idle `#141722` + `#3A3F4D` rim; Building dark disk, no rim, crescent `A18 34` = 0.235; Running flat Moonlight + two `#CFC9BC` craters at .6; Failed `#B8322F` + `#E5484D` rim + one `#8E2523` crater at .7 | 3 |
| `Moon/MoonGeometry.swift` | Full moon drawn with `addEllipse`, empty path at 0: path morphs between phases are undefined | Same two-arc structure for every illumination | 3 |
| `Moon/MoonLayer.swift` | Wax halo that scales 1→1.35 every 1.2 s; magic durations; no reduce motion; phase change 0.35 s ease | Moonlight halo, radial `rgba(233,228,216,.18)` plateau to 0, opacity .55↔.85 over 4 s ease-in-out, only while building on a visible display; one blood-moon pulse on failure; reduce motion = crossfade or instant | 4, 5 |
| `Dot/DotLayout.swift` | Dot 22, rest 18×34, pill 264×44, panel 380×520 flush, no shadow room, `shrinkDelay` 0.16 unrelated to the animation | Dot 30, pill 52 tall, panel 360 wide 24 px from the edge, shadow room, shrink waits for the collapse to settle | 6 |
| `Views/PillView.swift` | Night fill, muted .25 border on all sides, 28 px round hover-only buttons, 12 pt icons, Wax run tint | `#161A1F` .96, `#2E343C` border with no border on the screen side, 36 px `#262C34` radius-10 buttons, 16–18 pt icons, padding 16/18, gap 12, press feedback | 7 |
| `Views/RestDotView.swift` | 12 px round badge, mono 8 bold | Capsule 18 high, padding 7, Moonlight fill, Night Inter 600 12 | 7 |
| `Views/DotContentView.swift` | `.easeOut(0.15)` and fixed scales | Springs from tokens, reduce-motion fades | 7 |
| `PanelView.swift`, `Views/RunSectionView.swift` | Night fill, radius 14, padding 16, spacing 20, no header, horizontal 30 px pickers, Wax 34 px Run | `#161A1F` .97, radius 18, padding 18, gap 14, header (Space Grotesk 600 17 + "N sessions"), stacked label + 36 px field, Target/Device in two columns, Moonlight 44 px Run | 8 |
| `Sessions/*` | `SessionPalette` duplicates hex values; `SessionStatusGlyph` has its own crescent math; `.system` fonts and `.secondary`; no insert/remove motion | Palette tokens; glyph from `MoonStyle`/`MoonGeometry`; rows `#1F242B` radius 10 padding 10/12, uptime mono 12, "building" in Wax; spring insert/remove | 8 |
| `Log/*`, `Processes/*` | Hard-coded eclipse in `LogTextView`; `.system` fonts; `.secondary` | Palette and type tokens | 8 |
| `Chrome/MoonStatusImage.swift` | Idle glyph is an outlined circle with the left half filled; eclipse hard-coded; image rebuilt on every phase change | The half moon alone (flat semicircle, no outline) as a template image; Palette tokens; images cached per glyph | 9 |
| `Design/AppIcon.svg` | Linear sky, moon radius 0.274, craters `#D6D3CA` .85, two glowing Moonlight stars and one glowing Wax star, extra moon glow | Radial sky at 100%/45% `#1A1F2E`→`#0A0C12`, moon radius 0.308 rising from the right edge with gradient `#FBF9F4`→`#CFC9BC`, craters `#C9C3B5` .6/.55, three tiny grey stars, top inner highlight | 10 |
| Small icon sizes | 16/32/64 px downscaled from the 1024 art | Simplified `#0F121A` tile with `#22262F` border and the half moon only | 10 |
| `Design/dmg-background.svg` | Linear sky, Wax star, Helvetica caption | Radial night `#141824`→`#08090D`, half moon mark with halo at the right edge, grey stars, Inter-first caption | 10 |
| `README.md` | No hero, no brand section | Hero from the identity, brand section with phases, palette, type and motion rules | 11 |

---

## Motion system

| Intent | Full motion | Reduce motion | Where |
|---|---|---|---|
| Rest → pill (hover) | Spring `expand` (0.09 s, no bounce, settles ≤ 150 ms) | Crossfade 0.14 s | `DotContentView` |
| Pill → rest | Spring `collapse` (0.10 s) | Crossfade | `DotContentView` |
| Panel open / close | Spring `panelOpen` (0.26 s, bounce 0.14) / `panelClose` (0.16 s), scale 0.96 from the pill side + fade | Crossfade | `DotContentView` |
| Button press | Scale 0.92 + brightness, curve `press` 0.08 s | Brightness only, instant | `ChromeButtonStyle` |
| Session row insert / remove | Spring `row` (0.24 s, bounce 0.1), scale 0.98 + fade | Crossfade | `SessionsSectionView` |
| Reload time or session count change | Numeric text transition 0.32 s | Crossfade | Pill, panel header |
| Phase change (new ↔ crescent ↔ full ↔ blood) | Lit path and color morph 0.48 s emphasized | Crossfade | `MoonLayer` |
| Build progress step | Lit path 0.32 s standard | Crossfade | `MoonLayer` |
| Craters in / out | Opacity 0.28 s | Crossfade | `MoonLayer` |
| Failure | One scale pulse 1 → 1.12 → 1 and an eclipse halo flash, 0.64 s | None | `MoonLayer` |
| Halo while building, display visible | Breath .55 ↔ .85, 4 s cycle, ease-in-out, repeats until the build ends | Still glow at .55 | `MoonLayer` |
| Halo on hover (pill moon) | Fade in to a still .55 glow | Crossfade | `MoonLayer` |

Rules, each locked by a test:
- Idle (new moon, any hover, any edge, any reduce-motion setting) never schedules a repeating animation (`MoonAnimationPlannerTests`, `MoonLayerMotionTests`).
- The breath runs only while a session is building or reloading and the dot's display is visible (`MoonAnimationPlannerTests`).
- Under reduce motion every treatment is `.crossfade` or `.instant` (`MotionPolicyTests`).
- Hover expansion settles inside the §11.1 budget (`MotionTokensTests`).
- The window shrinks only after the collapse has settled (`DotLayoutTests`).
- The menu bar image is redrawn only when the glyph changes, and it comes from a cache (`MoonStatusImageTests`; `StatusItemController` already dedupes by glyph).

**Public API added or changed:**

```swift
public enum MoonPalette { public static let newMoonFill, newMoonRim, crater, halo, litHighlight, litMid, litShade, bloodRim, bloodCrater: HexColor }
public enum SurfacePalette { public static let chrome, chromeBorder, control, controlBorder, row: HexColor }
public struct ShadowToken { public static let pill, panel: ShadowToken }
public enum TextStyle: CaseIterable { case panelTitle, sectionTitle, pillTitle, body, label, button, badge, metric, rowMetric, log }
public enum BuildProgress { public static func fraction(steps: Int) -> Double }
extension RunSession { public var progressSteps: Int { get }; public var buildProgress: Double? { get } }
public struct MoonPhaseSample { public init(status: RunStatus, progress: Double?) }
extension MoonPhase { public static func aggregate(samples: [MoonPhaseSample]) -> MoonPhase }
public struct MoonStyle { illumination, tone, disk: MoonDisk, craters: MoonCraters, glowsWhileActive }
public enum MotionDuration, MotionCurve, MotionSpring, MotionIntent; public enum MotionTreatment; public enum MotionPolicy
public struct MoonMotionContext, MoonRender; public enum MoonAnimationPlanner
public enum DotLayout { contentFrame(...), frame(...) (window, with shadow room), contentRect(...), insets(for:) }
@MainActor public protocol ReduceMotionSource; @MainActor public final class WorkspaceReduceMotionSource
extension AppModel { public var reduceMotion: Bool; public private(set) var presentationMotion: MotionIntent; public func moonMotion(highlighted:) -> MoonMotionContext }
```

---

### Task 1: Identity palette, elevation and text style tokens

Every color, radius, shadow and type style from the three boards becomes a typed token. Nothing renders differently yet. Space Grotesk 600 (the panel title on the Product board) is not bundled, so this task extracts it from the pinned archive.

**Files:**
- Modify: `Sources/LaunchdotUI/Theme/Palette.swift`
- Create: `Sources/LaunchdotUI/Theme/Elevation.swift`
- Modify: `Sources/LaunchdotUI/Theme/Typography.swift`
- Create: `Sources/App/Resources/Fonts/SpaceGrotesk-SemiBold.ttf`
- Modify: `Tools/fonts.sha256`
- Modify: `Tests/LaunchdotUITests/PaletteTests.swift`
- Test: `Tests/LaunchdotUITests/TextStyleTests.swift`

- [ ] **Step 1: Write the failing tests**

Append to `Tests/LaunchdotUITests/PaletteTests.swift`, inside `PaletteTests`:

```swift
    func testStarAndLineColorsMatchTheBrandSheet() {
        XCTAssertEqual(Palette.faint.hex, 0x5A5E6A)
        XCTAssertEqual(Palette.line.hex, 0x2A2E3A)
        XCTAssertEqual(Palette.shadow.hex, 0x000000)
    }

    func testMoonPaletteMatchesTheBrandSheet() {
        XCTAssertEqual(MoonPalette.newMoonFill.hex, 0x141722)
        XCTAssertEqual(MoonPalette.newMoonRim.hex, 0x3A3F4D)
        XCTAssertEqual(MoonPalette.crater.hex, 0xCFC9BC)
        XCTAssertEqual(MoonPalette.halo.hex, 0xE9E4D8)
        XCTAssertEqual(MoonPalette.litHighlight.hex, 0xFBF9F4)
        XCTAssertEqual(MoonPalette.litMid.hex, 0xE4DFD3)
        XCTAssertEqual(MoonPalette.litShade.hex, 0xBDB7AA)
        XCTAssertEqual(MoonPalette.bloodRim.hex, 0xE5484D)
        XCTAssertEqual(MoonPalette.bloodCrater.hex, 0x8E2523)
    }

    func testSurfacePaletteMatchesTheProductBoard() {
        XCTAssertEqual(SurfacePalette.chrome.hex, 0x161A1F)
        XCTAssertEqual(SurfacePalette.chromeBorder.hex, 0x2E343C)
        XCTAssertEqual(SurfacePalette.control.hex, 0x262C34)
        XCTAssertEqual(SurfacePalette.controlBorder.hex, 0x333A43)
        XCTAssertEqual(SurfacePalette.row.hex, 0x1F242B)
        XCTAssertEqual(SurfaceOpacity.pill, 0.96)
        XCTAssertEqual(SurfaceOpacity.panel, 0.97)
    }

    func testShadowTokensMatchTheProductBoard() {
        XCTAssertEqual(ShadowToken.pill, ShadowToken(offsetY: 12, blur: 32, opacity: 0.45))
        XCTAssertEqual(ShadowToken.panel, ShadowToken(offsetY: 24, blur: 60, opacity: 0.5))
        XCTAssertEqual(ShadowToken.pill.verticalReach, 44)
        XCTAssertEqual(ShadowToken.panel.verticalReach, 84)
    }

    func testRadiiMatchTheProductBoard() {
        XCTAssertEqual(Radius.pill, 26)
        XCTAssertEqual(Radius.panel, 18)
        XCTAssertEqual(Radius.control, 10)
        XCTAssertEqual(Radius.field, 9)
        XCTAssertEqual(Radius.primaryButton, 11)
        XCTAssertEqual(Radius.row, 10)
    }

    func testAlphaVariantsKeepTheHue() {
        let faded = Palette.eclipse.nsColor(alpha: 0.28)
        XCTAssertEqual(faded.alphaComponent, 0.28, accuracy: 0.0001)
        XCTAssertEqual(faded.redComponent, Palette.eclipse.red, accuracy: 0.0001)
    }
```

`Tests/LaunchdotUITests/TextStyleTests.swift`:

```swift
import XCTest
@testable import LaunchdotUI

final class TextStyleTests: XCTestCase {
    func testPanelTitleIsSpaceGroteskSemibold17() {
        XCTAssertEqual(TextStyle.panelTitle.family, .display)
        XCTAssertEqual(TextStyle.panelTitle.size, 17)
        XCTAssertEqual(TextStyle.panelTitle.weight, .semibold)
    }

    func testPillTitleIsInterSemibold15() {
        XCTAssertEqual(TextStyle.pillTitle.family, .interface)
        XCTAssertEqual(TextStyle.pillTitle.size, 15)
        XCTAssertEqual(TextStyle.pillTitle.weight, .semibold)
    }

    func testFieldLabelsAreInter12() {
        XCTAssertEqual(TextStyle.label.family, .interface)
        XCTAssertEqual(TextStyle.label.size, 12)
    }

    func testMetricsAndLogsAreMonospaced() {
        XCTAssertEqual(TextStyle.metric.size, 13)
        XCTAssertEqual(TextStyle.rowMetric.size, 12)
        for style in [TextStyle.metric, .rowMetric, .log] {
            XCTAssertEqual(style.family, .mono)
        }
    }

    func testSpaceGroteskSemiBoldIsBundled() {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let font = root.appendingPathComponent("Sources/App/Resources/Fonts/SpaceGrotesk-SemiBold.ttf")
        XCTAssertTrue(FileManager.default.fileExists(atPath: font.path))
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter PaletteTests` and `swift test --filter TextStyleTests`
Expected: build failure, `cannot find 'MoonPalette' in scope` and `cannot find 'TextStyle' in scope`.

- [ ] **Step 3: Bundle Space Grotesk SemiBold from the pinned archive**

```bash
mkdir -p build/fonts
test -f build/fonts/SpaceGrotesk-2.0.0.zip || curl -fsSL -o build/fonts/SpaceGrotesk-2.0.0.zip https://github.com/floriankarsten/space-grotesk/releases/download/2.0.0/SpaceGrotesk-2.0.0.zip
grep ' build/fonts/SpaceGrotesk-2.0.0.zip' Tools/fonts.sha256 | shasum -a 256 -c -
unzip -l build/fonts/SpaceGrotesk-2.0.0.zip | grep 'SpaceGrotesk-2.0.0/ttf/static/SpaceGrotesk-SemiBold.ttf'
unzip -jo build/fonts/SpaceGrotesk-2.0.0.zip 'SpaceGrotesk-2.0.0/ttf/static/SpaceGrotesk-SemiBold.ttf' -d Sources/App/Resources/Fonts
shasum -a 256 Sources/App/Resources/Fonts/SpaceGrotesk-SemiBold.ttf >> Tools/fonts.sha256
grep ' Sources/App/Resources/Fonts/' Tools/fonts.sha256 | shasum -a 256 -c -
ls Sources/App/Resources/Fonts | wc -l
```

Expected: the archive line ends in `: OK`, the `unzip -l` line lists the SemiBold file, then fourteen lines end in `: OK`, then `14`. If the archive checksum fails or the file is not in the archive, stop: do not bundle a font from another source. `FontRegistry.registerBundled()` already registers every `.ttf` in the bundle, so no code change is needed to load it.

- [ ] **Step 4: Implement the tokens**

`Sources/LaunchdotUI/Theme/Palette.swift`:

```swift
import AppKit
import SwiftUI

public struct HexColor: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    public var hex: UInt32 {
        let r = UInt32((red * 255).rounded())
        let g = UInt32((green * 255).rounded())
        let b = UInt32((blue * 255).rounded())
        return (r << 16) | (g << 8) | b
    }

    public var nsColor: NSColor {
        nsColor(alpha: 1)
    }

    public var cgColor: CGColor {
        nsColor.cgColor
    }

    public var color: Color {
        color(opacity: 1)
    }

    public func nsColor(alpha: CGFloat) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    public func cgColor(alpha: CGFloat) -> CGColor {
        nsColor(alpha: alpha).cgColor
    }

    public func color(opacity: Double) -> Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

public enum Palette {
    public static let night = HexColor(hex: 0x08090D)
    public static let moonlight = HexColor(hex: 0xECEAE4)
    public static let wax = HexColor(hex: 0xF2B544)
    public static let eclipse = HexColor(hex: 0xB8322F)
    public static let muted = HexColor(hex: 0x8B8E98)
    public static let faint = HexColor(hex: 0x5A5E6A)
    public static let line = HexColor(hex: 0x2A2E3A)
    public static let shadow = HexColor(hex: 0x000000)
}

public enum MoonPalette {
    public static let newMoonFill = HexColor(hex: 0x141722)
    public static let newMoonRim = HexColor(hex: 0x3A3F4D)
    public static let crater = HexColor(hex: 0xCFC9BC)
    public static let halo = HexColor(hex: 0xE9E4D8)
    public static let litHighlight = HexColor(hex: 0xFBF9F4)
    public static let litMid = HexColor(hex: 0xE4DFD3)
    public static let litShade = HexColor(hex: 0xBDB7AA)
    public static let bloodRim = HexColor(hex: 0xE5484D)
    public static let bloodCrater = HexColor(hex: 0x8E2523)
}

public enum SurfacePalette {
    public static let chrome = HexColor(hex: 0x161A1F)
    public static let chromeBorder = HexColor(hex: 0x2E343C)
    public static let control = HexColor(hex: 0x262C34)
    public static let controlBorder = HexColor(hex: 0x333A43)
    public static let row = HexColor(hex: 0x1F242B)
}

public enum SurfaceOpacity {
    public static let pill = 0.96
    public static let panel = 0.97
    public static let activeRowStroke = 0.16
    public static let logErrorBackground: CGFloat = 0.28
}
```

`Sources/LaunchdotUI/Theme/Elevation.swift`:

```swift
import CoreGraphics

public struct ShadowToken: Equatable, Sendable {
    public static let pill = ShadowToken(offsetY: 12, blur: 32, opacity: 0.45)
    public static let panel = ShadowToken(offsetY: 24, blur: 60, opacity: 0.5)

    public let offsetY: CGFloat
    public let blur: CGFloat
    public let opacity: Double

    public var verticalReach: CGFloat {
        blur + offsetY
    }

    public var swiftUIRadius: CGFloat {
        blur / 2
    }
}

public enum Radius {
    public static let pill: CGFloat = 26
    public static let panel: CGFloat = 18
    public static let control: CGFloat = 10
    public static let compactControl: CGFloat = 7
    public static let field: CGFloat = 9
    public static let primaryButton: CGFloat = 11
    public static let row: CGFloat = 10
}

public enum ChromeMetrics {
    public static let controlSide: CGFloat = 36
    public static let compactControlSide: CGFloat = 24
    public static let fieldHeight: CGFloat = 36
    public static let primaryButtonHeight: CGFloat = 44
    public static let panelPadding: CGFloat = 18
    public static let panelSpacing: CGFloat = 14
    public static let pillSpacing: CGFloat = 12
    public static let pillInnerPadding: CGFloat = 16
    public static let pillEdgePadding: CGFloat = 18
    public static let pillMoonSide: CGFloat = 14
    public static let rowMoonSide: CGFloat = 10
    public static let rowGap: CGFloat = 10
    public static let rowSpacing: CGFloat = 6
    public static let rowVerticalPadding: CGFloat = 10
    public static let rowHorizontalPadding: CGFloat = 12
    public static let fieldLabelSpacing: CGFloat = 4
    public static let fieldHorizontalPadding: CGFloat = 10
    public static let inlineSpacing: CGFloat = 8
    public static let badgeHeight: CGFloat = 18
    public static let badgeHorizontalPadding: CGFloat = 7
    public static let footerHeight: CGFloat = 36
    public static let borderWidth: CGFloat = 1
    public static let disabledOpacity = 0.35
}
```

In `Sources/LaunchdotUI/Theme/Typography.swift`, add after `FontFamily`:

```swift
public enum TextStyle: CaseIterable, Sendable {
    case panelTitle
    case sectionTitle
    case pillTitle
    case body
    case label
    case button
    case badge
    case metric
    case rowMetric
    case log

    public var family: FontFamily {
        switch self {
        case .panelTitle, .sectionTitle: return .display
        case .pillTitle, .body, .label, .button, .badge: return .interface
        case .metric, .rowMetric, .log: return .mono
        }
    }

    public var size: CGFloat {
        switch self {
        case .panelTitle: return 17
        case .pillTitle, .button: return 15
        case .sectionTitle, .body: return 14
        case .metric: return 13
        case .label, .badge, .rowMetric: return 12
        case .log: return 11
        }
    }

    public var weight: Font.Weight {
        switch self {
        case .panelTitle, .pillTitle, .button, .badge: return .semibold
        case .sectionTitle: return .medium
        case .body, .label, .metric, .rowMetric, .log: return .regular
        }
    }
}
```

and inside `Typography`, after `font(_:size:weight:)`:

```swift
    public static func font(_ style: TextStyle) -> Font {
        font(style.family, size: style.size, weight: style.weight)
    }
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `swift test --filter PaletteTests` then `swift test --filter TextStyleTests` then `swift test`
Expected: `PaletteTests` executes 9 tests and `TextStyleTests` 5 tests, each with 0 failures; the whole suite ends with `0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotUI/Theme/Palette.swift Sources/LaunchdotUI/Theme/Elevation.swift Sources/LaunchdotUI/Theme/Typography.swift Sources/App/Resources/Fonts/SpaceGrotesk-SemiBold.ttf Tools/fonts.sha256 Tests/LaunchdotUITests/PaletteTests.swift Tests/LaunchdotUITests/TextStyleTests.swift
git commit -m "feat(ui): add identity palette, elevation and text style tokens"
```

---

### Task 2: Build progress estimate carried into the moon phase

Flutter's `app.progress` carries a message, not a percentage, and `RunEvent.progress(String)` has no number. A step-based estimate gives the crescent something real to fill with. Each progress event during a build moves the fraction toward a ceiling below 1. The fraction is quantized so a burst of events does not redraw for nothing. Reloads stay indeterminate.

**Files:**
- Create: `Sources/LaunchdotCore/Sessions/BuildProgress.swift`
- Modify: `Sources/LaunchdotCore/Sessions/RunSession.swift`
- Modify: `Sources/LaunchdotUI/Moon/MoonPhase.swift`
- Modify: `Sources/LaunchdotUI/AppModel.swift`
- Test: `Tests/LaunchdotCoreTests/BuildProgressTests.swift`
- Modify: `Tests/LaunchdotUITests/MoonPhaseTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/BuildProgressTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class BuildProgressTests: XCTestCase {
    func testNoStepsStartsAtTheFloor() {
        XCTAssertEqual(BuildProgress.fraction(steps: 0), BuildProgress.startFraction, accuracy: 0.0001)
    }

    func testFractionNeverDecreases() {
        var previous = 0.0
        for steps in 0...40 {
            let fraction = BuildProgress.fraction(steps: steps)
            XCTAssertGreaterThanOrEqual(fraction, previous)
            previous = fraction
        }
    }

    func testFractionStaysBelowTheCeiling() {
        XCTAssertLessThan(BuildProgress.fraction(steps: 1_000), BuildProgress.ceiling)
    }

    func testFractionMovesInQuanta() {
        for steps in 0...20 {
            let quanta = BuildProgress.fraction(steps: steps) / BuildProgress.quantum
            XCTAssertEqual(quanta, quanta.rounded(), accuracy: 0.0001)
        }
    }

    func testNegativeStepsClampToZero() {
        XCTAssertEqual(BuildProgress.fraction(steps: -3), BuildProgress.fraction(steps: 0))
    }
}

@MainActor
final class RunSessionProgressTests: XCTestCase {
    private func makeSession() -> RunSession {
        RunSession(
            project: Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo")),
            target: Target(name: "dev"),
            device: Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator),
            handle: FakeRunHandle()
        )
    }

    func testStartingHasNoKnownProgress() {
        XCTAssertNil(makeSession().buildProgress)
    }

    func testEachProgressEventWhileBuildingAdvances() throws {
        let session = makeSession()
        session.apply(.progress("Launching lib/main.dart"))
        let first = try XCTUnwrap(session.buildProgress)
        session.apply(.progress("Running Gradle task 'assembleDebug'"))
        session.apply(.progress("Installing build/app/outputs/flutter-apk/app-debug.apk"))
        let later = try XCTUnwrap(session.buildProgress)
        XCTAssertEqual(first, BuildProgress.fraction(steps: 1))
        XCTAssertGreaterThan(later, first)
    }

    func testStartedClearsProgress() {
        let session = makeSession()
        session.apply(.progress("Launching lib/main.dart"))
        session.apply(.started(url: nil))
        XCTAssertNil(session.buildProgress)
        XCTAssertEqual(session.progressSteps, 0)
    }

    func testProgressWhileRunningIsNotCounted() {
        let session = makeSession()
        session.apply(.started(url: nil))
        session.apply(.progress("Performing hot reload"))
        XCTAssertEqual(session.progressSteps, 0)
        XCTAssertNil(session.buildProgress)
    }
}
```

Append to `Tests/LaunchdotUITests/MoonPhaseTests.swift`, inside `MoonPhaseTests`:

```swift
    func testBuildingCarriesItsProgress() {
        let phase = MoonPhase.aggregate(samples: [MoonPhaseSample(status: .building, progress: 0.4)])
        XCTAssertEqual(phase, .waxing(progress: 0.4))
    }

    func testSlowestKnownBuildWins() {
        let phase = MoonPhase.aggregate(samples: [
            MoonPhaseSample(status: .building, progress: 0.7),
            MoonPhaseSample(status: .building, progress: 0.4)
        ])
        XCTAssertEqual(phase, .waxing(progress: 0.4))
    }

    func testAnIndeterminateBuildMakesTheAggregateIndeterminate() {
        let phase = MoonPhase.aggregate(samples: [
            MoonPhaseSample(status: .building, progress: 0.4),
            MoonPhaseSample(status: .reloading, progress: nil)
        ])
        XCTAssertEqual(phase, .waxing(progress: nil))
    }

    func testProgressIsIgnoredOutsideBuilding() {
        XCTAssertEqual(MoonPhase.aggregate(samples: [MoonPhaseSample(status: .running, progress: 0.5)]), .full)
        XCTAssertEqual(MoonPhase.aggregate(samples: [MoonPhaseSample(status: .starting, progress: 0.3)]), .waxing(progress: nil))
    }

    func testFailureStillBeatsAProgressingBuild() {
        let phase = MoonPhase.aggregate(samples: [
            MoonPhaseSample(status: .building, progress: 0.6),
            MoonPhaseSample(status: .failed, progress: nil)
        ])
        XCTAssertEqual(phase, .blood)
    }
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter BuildProgressTests` and `swift test --filter MoonPhaseTests`
Expected: build failure, `cannot find 'BuildProgress' in scope` and `cannot find 'MoonPhaseSample' in scope`.

- [ ] **Step 3: Implement the estimate and the aggregate**

`Sources/LaunchdotCore/Sessions/BuildProgress.swift`:

```swift
import Foundation

public enum BuildProgress {
    public static let startFraction = 0.1
    public static let ceiling = 0.9
    public static let stepRetention = 0.6
    public static let quantum = 0.05
    static let roundingTolerance = 1e-9

    public static func fraction(steps: Int) -> Double {
        let remaining = (ceiling - startFraction) * pow(stepRetention, Double(max(steps, 0)))
        let raw = ceiling - remaining
        return ((raw / quantum) + roundingTolerance).rounded(.down) * quantum
    }
}
```

In `Sources/LaunchdotCore/Sessions/RunSession.swift`, add after `public private(set) var stopRequested = false`:

```swift
    public private(set) var progressSteps = 0

    public var buildProgress: Double? {
        status == .building ? BuildProgress.fraction(steps: progressSteps) : nil
    }
```

and replace the `.progress` and `.started` cases of `applyStatus(of:)` with:

```swift
        case .progress:
            if status == .starting {
                status = .building
            }
            if status == .building {
                progressSteps += 1
            }
        case .started(let url):
            webURL = url
            failureSummary = nil
            progressSteps = 0
            status = .running
```

`Sources/LaunchdotUI/Moon/MoonPhase.swift`:

```swift
import LaunchdotCore

public struct MoonPhaseSample: Equatable, Sendable {
    public let status: RunStatus
    public let progress: Double?

    public init(status: RunStatus, progress: Double?) {
        self.status = status
        self.progress = progress
    }
}

public enum MoonPhase: Equatable, Sendable {
    case new
    case waxing(progress: Double?)
    case full
    case blood

    public static func aggregate(_ statuses: [RunStatus]) -> MoonPhase {
        aggregate(samples: statuses.map { MoonPhaseSample(status: $0, progress: nil) })
    }

    public static func aggregate(samples: [MoonPhaseSample]) -> MoonPhase {
        var result = MoonPhase.new
        for sample in samples {
            let candidate = MoonPhase(sample)
            if candidate.urgency > result.urgency {
                result = candidate
            } else if case .waxing(let current) = result, case .waxing(let incoming) = candidate {
                result = .waxing(progress: merged(current, incoming))
            }
        }
        return result
    }

    init(_ sample: MoonPhaseSample) {
        switch sample.status {
        case .building:
            self = .waxing(progress: sample.progress)
        case .starting, .reloading:
            self = .waxing(progress: nil)
        case .running:
            self = .full
        case .stopped:
            self = .new
        case .failed:
            self = .blood
        }
    }

    private static func merged(_ current: Double?, _ incoming: Double?) -> Double? {
        guard let current, let incoming else { return nil }
        return min(current, incoming)
    }

    private var urgency: Int {
        switch self {
        case .new: return 0
        case .full: return 1
        case .waxing: return 2
        case .blood: return 3
        }
    }
}
```

In `Sources/LaunchdotUI/AppModel.swift`, replace the body of `moonPhase`:

```swift
    public var moonPhase: MoonPhase {
        MoonPhase.aggregate(samples: sessions.sessions.map { MoonPhaseSample(status: $0.status, progress: $0.buildProgress) })
    }
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter BuildProgressTests` then `swift test --filter RunSessionProgressTests` then `swift test --filter MoonPhaseTests` then `swift test`
Expected: 5, 4 and the existing `MoonPhaseTests` plus 5 new tests pass; the whole suite ends with `0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Sessions/BuildProgress.swift Sources/LaunchdotCore/Sessions/RunSession.swift Sources/LaunchdotUI/Moon/MoonPhase.swift Sources/LaunchdotUI/AppModel.swift Tests/LaunchdotCoreTests/BuildProgressTests.swift Tests/LaunchdotUITests/MoonPhaseTests.swift
git commit -m "feat(core): estimate build progress and carry it into the moon phase"
```

---

### Task 3: Moon styles and geometry from the brand sheet

`MoonStyle` describes each phase exactly as the brand sheet draws it. `MoonGeometry` always builds the lit shape from the same two arcs, so a path animation can morph between any two phases. That includes new moon (zero area) and full moon. The lit side faces away from the screen edge: on the right edge the visible half is the left one, which is why `MoonLayer` already mirrors. That mirror moves into the geometry, where a test covers it.

**Files:**
- Modify: `Sources/LaunchdotUI/Moon/MoonStyle.swift`
- Modify: `Sources/LaunchdotUI/Moon/MoonGeometry.swift`
- Modify: `Sources/LaunchdotUI/Moon/MoonView.swift`
- Modify: `Tests/LaunchdotUITests/MoonStyleTests.swift`
- Modify: `Tests/LaunchdotUITests/MoonGeometryTests.swift`

- [ ] **Step 1: Write the failing tests**

Replace `Tests/LaunchdotUITests/MoonStyleTests.swift`:

```swift
import XCTest
@testable import LaunchdotUI

final class MoonStyleTests: XCTestCase {
    func testNewMoonIsTheBrandSheetIdle() {
        let style = MoonStyle.resolve(.new)
        XCTAssertEqual(style.illumination, 0)
        XCTAssertEqual(style.disk, MoonDisk(fill: MoonPalette.newMoonFill, rim: MoonPalette.newMoonRim))
        XCTAssertEqual(style.craters, MoonCraters.none)
        XCTAssertFalse(style.glowsWhileActive)
    }

    func testIndeterminateWaxingIsTheBrandSheetCrescent() {
        let style = MoonStyle.resolve(.waxing(progress: nil))
        XCTAssertEqual(style.illumination, (1 - 18.0 / 34.0) / 2, accuracy: 0.0001)
        XCTAssertEqual(style.tone, .wax)
        XCTAssertEqual(style.disk, MoonDisk(fill: MoonPalette.newMoonFill, rim: nil))
        XCTAssertTrue(style.glowsWhileActive)
    }

    func testWaxingProgressIsClampedToVisibleRange() {
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 0)).illumination, MoonStyle.minimumWaxing)
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 1)).illumination, MoonStyle.maximumWaxing)
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 0.5)).illumination, 0.5)
    }

    func testFullMoonIsFlatMoonlightWithTwoCraters() {
        let style = MoonStyle.resolve(.full)
        XCTAssertEqual(style.illumination, 1)
        XCTAssertEqual(style.tone, .moonlight)
        XCTAssertEqual(style.craters, .moonlight)
        XCTAssertNil(style.disk.rim)
        XCTAssertFalse(style.glowsWhileActive)
    }

    func testBloodMoonHasARimAndADarkCrater() {
        let style = MoonStyle.resolve(.blood)
        XCTAssertEqual(style.illumination, 1)
        XCTAssertEqual(style.tone, .eclipse)
        XCTAssertEqual(style.disk.rim, MoonPalette.bloodRim)
        XCTAssertEqual(style.craters, .eclipse)
    }

    func testToneColorsComeFromThePalette() {
        XCTAssertEqual(MoonTone.wax.color, Palette.wax)
        XCTAssertEqual(MoonTone.moonlight.color, Palette.moonlight)
        XCTAssertEqual(MoonTone.eclipse.color, Palette.eclipse)
    }

    func testCraterSetsCarryTheirInk() {
        XCTAssertEqual(MoonCraters.moonlight.color, MoonPalette.crater)
        XCTAssertEqual(MoonCraters.moonlight.opacity, 0.6)
        XCTAssertEqual(MoonCraters.moonlight.spots.count, 2)
        XCTAssertEqual(MoonCraters.eclipse.color, MoonPalette.bloodCrater)
        XCTAssertEqual(MoonCraters.eclipse.opacity, 0.7)
        XCTAssertEqual(MoonCraters.eclipse.spots.count, 1)
        XCTAssertTrue(MoonCraters.none.spots.isEmpty)
    }
}
```

Replace `Tests/LaunchdotUITests/MoonGeometryTests.swift`:

```swift
import XCTest
import CoreGraphics
@testable import LaunchdotUI

final class MoonGeometryTests: XCTestCase {
    private let center = CGPoint(x: 50, y: 40)
    private let radius: CGFloat = 10
    private let sheetCenter = CGPoint(x: 36, y: 36)
    private let sheetRadius: CGFloat = 34

    private func elementCount(_ path: CGPath) -> Int {
        var count = 0
        path.applyWithBlock { _ in count += 1 }
        return count
    }

    func testZeroIlluminationEnclosesNothing() {
        let path = MoonGeometry.litPath(illumination: 0, radius: radius, center: center)
        XCTAssertFalse(path.contains(CGPoint(x: center.x + radius / 2, y: center.y)))
        XCTAssertFalse(path.contains(CGPoint(x: center.x - radius / 2, y: center.y)))
    }

    func testCrescentLiesOnTheLitSideOfTheTerminator() {
        let path = MoonGeometry.litPath(illumination: 0.25, radius: radius, center: center)
        XCTAssertTrue(path.contains(CGPoint(x: center.x + radius * 0.9, y: center.y)))
        XCTAssertFalse(path.contains(CGPoint(x: center.x + radius * 0.2, y: center.y)))
        XCTAssertFalse(path.contains(CGPoint(x: center.x - radius * 0.5, y: center.y)))
    }

    func testGibbousExtendsPastTheCenterLine() {
        let box = MoonGeometry.litPath(illumination: 0.75, radius: radius, center: center).boundingBoxOfPath
        XCTAssertEqual(box.minX, center.x - radius * 0.5, accuracy: 0.05)
        XCTAssertEqual(box.maxX, center.x + radius, accuracy: 0.05)
    }

    func testFullCoversTheWholeDisc() {
        let path = MoonGeometry.litPath(illumination: 1, radius: radius, center: center)
        XCTAssertTrue(path.contains(center))
        XCTAssertTrue(path.contains(CGPoint(x: center.x - radius * 0.9, y: center.y)))
        XCTAssertEqual(path.boundingBoxOfPath.width, radius * 2, accuracy: 0.05)
    }

    func testEveryIlluminationHasTheSameStructureSoPhasesMorph() {
        let counts = Set(stride(from: 0.0, through: 1.0, by: 0.05).map {
            elementCount(MoonGeometry.litPath(illumination: $0, radius: radius, center: center))
        })
        XCTAssertEqual(counts.count, 1)
    }

    func testLeftEdgeLightsTheRightHalfWhichIsTheVisibleOne() {
        let box = MoonGeometry.litPath(illumination: 0.25, radius: radius, center: center, on: .left).boundingBoxOfPath
        XCTAssertEqual(box.minX, center.x, accuracy: 0.05)
        XCTAssertEqual(box.maxX, center.x + radius, accuracy: 0.05)
    }

    func testRightEdgeMirrorsTheLitSideTowardTheScreen() {
        let box = MoonGeometry.litPath(illumination: 0.25, radius: radius, center: center, on: .right).boundingBoxOfPath
        XCTAssertEqual(box.minX, center.x - radius, accuracy: 0.05)
        XCTAssertEqual(box.maxX, center.x, accuracy: 0.05)
    }

    func testMoonlightCratersFollowTheBrandSheet() {
        let box = MoonGeometry.craterPath(.moonlight, radius: sheetRadius, center: sheetCenter).boundingBoxOfPath
        XCTAssertEqual(box.minX, 20, accuracy: 0.01)
        XCTAssertEqual(box.maxX, 48, accuracy: 0.01)
        XCTAssertEqual(box.minY, 20, accuracy: 0.01)
        XCTAssertEqual(box.maxY, 52, accuracy: 0.01)
    }

    func testEclipseHasOneCraterUpperLeft() {
        let box = MoonGeometry.craterPath(.eclipse, radius: sheetRadius, center: sheetCenter).boundingBoxOfPath
        XCTAssertEqual(box.minX, 20, accuracy: 0.01)
        XCTAssertEqual(box.minY, 40, accuracy: 0.01)
        XCTAssertEqual(box.width, 12, accuracy: 0.01)
    }

    func testCratersFlipWithAYDownCanvas() {
        let box = MoonGeometry.craterPath(.eclipse, radius: sheetRadius, center: sheetCenter, yAxis: .down).boundingBoxOfPath
        XCTAssertEqual(box.minY, 20, accuracy: 0.01)
    }

    func testCratersMirrorWithTheEdge() {
        let box = MoonGeometry.craterPath(.eclipse, radius: sheetRadius, center: sheetCenter, on: .right).boundingBoxOfPath
        XCTAssertEqual(box.minX, 40, accuracy: 0.01)
        XCTAssertEqual(box.maxX, 52, accuracy: 0.01)
    }

    func testNoCratersIsEmpty() {
        XCTAssertTrue(MoonGeometry.craterPath(.none, radius: sheetRadius, center: sheetCenter).isEmpty)
    }

    func testRimWidthScalesFromTheBrandSheet() {
        XCTAssertEqual(MoonGeometry.rimWidth(radius: 34), 2, accuracy: 0.0001)
        XCTAssertEqual(MoonGeometry.rimWidth(radius: 10), 1, accuracy: 0.0001)
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter MoonStyleTests` and `swift test --filter MoonGeometryTests`
Expected: build failure, `cannot find 'MoonDisk' in scope` and `extra argument 'on' in call`.

- [ ] **Step 3: Implement the style and the geometry**

`Sources/LaunchdotUI/Moon/MoonStyle.swift`:

```swift
public enum MoonTone: Equatable, Sendable {
    case wax
    case moonlight
    case eclipse

    public var color: HexColor {
        switch self {
        case .wax: return Palette.wax
        case .moonlight: return Palette.moonlight
        case .eclipse: return Palette.eclipse
        }
    }
}

public struct CraterSpot: Equatable, Sendable {
    public let dx: Double
    public let dy: Double
    public let radius: Double
}

public enum MoonCraters: Equatable, Sendable {
    case none
    case moonlight
    case eclipse

    private static let sheetRadius = 34.0

    public var spots: [CraterSpot] {
        switch self {
        case .none:
            return []
        case .moonlight:
            return [
                CraterSpot(dx: -10 / Self.sheetRadius, dy: -10 / Self.sheetRadius, radius: 6 / Self.sheetRadius),
                CraterSpot(dx: 8 / Self.sheetRadius, dy: 12 / Self.sheetRadius, radius: 4 / Self.sheetRadius)
            ]
        case .eclipse:
            return [CraterSpot(dx: -10 / Self.sheetRadius, dy: -10 / Self.sheetRadius, radius: 6 / Self.sheetRadius)]
        }
    }

    public var color: HexColor {
        switch self {
        case .none, .moonlight: return MoonPalette.crater
        case .eclipse: return MoonPalette.bloodCrater
        }
    }

    public var opacity: Float {
        switch self {
        case .none: return 0
        case .moonlight: return 0.6
        case .eclipse: return 0.7
        }
    }
}

public struct MoonDisk: Equatable, Sendable {
    public let fill: HexColor
    public let rim: HexColor?
}

public struct MoonStyle: Equatable, Sendable {
    public static let sheetCrescentInnerRatio = 18.0 / 34.0
    public static let indeterminateIllumination = (1 - sheetCrescentInnerRatio) / 2
    public static let minimumWaxing = 0.08
    public static let maximumWaxing = 0.92

    public let illumination: Double
    public let tone: MoonTone
    public let disk: MoonDisk
    public let craters: MoonCraters
    public let glowsWhileActive: Bool

    public static func resolve(_ phase: MoonPhase) -> MoonStyle {
        switch phase {
        case .new:
            return MoonStyle(
                illumination: 0,
                tone: .moonlight,
                disk: MoonDisk(fill: MoonPalette.newMoonFill, rim: MoonPalette.newMoonRim),
                craters: .none,
                glowsWhileActive: false
            )
        case .waxing(let progress):
            let illumination = progress.map { min(max($0, minimumWaxing), maximumWaxing) } ?? indeterminateIllumination
            return MoonStyle(
                illumination: illumination,
                tone: .wax,
                disk: MoonDisk(fill: MoonPalette.newMoonFill, rim: nil),
                craters: .none,
                glowsWhileActive: true
            )
        case .full:
            return MoonStyle(
                illumination: 1,
                tone: .moonlight,
                disk: MoonDisk(fill: MoonPalette.newMoonFill, rim: nil),
                craters: .moonlight,
                glowsWhileActive: false
            )
        case .blood:
            return MoonStyle(
                illumination: 1,
                tone: .eclipse,
                disk: MoonDisk(fill: MoonPalette.newMoonFill, rim: MoonPalette.bloodRim),
                craters: .eclipse,
                glowsWhileActive: false
            )
        }
    }
}
```

`Sources/LaunchdotUI/Moon/MoonGeometry.swift`:

```swift
import CoreGraphics

public enum MoonYAxis: Sendable {
    case up
    case down
}

public enum MoonGeometry {
    public static let haloReach: CGFloat = 1.42
    private static let minimumSemiAxisRatio: CGFloat = 0.0001
    private static let sheetRadius: CGFloat = 34
    private static let sheetRimWidth: CGFloat = 2

    public static func rimWidth(radius: CGFloat) -> CGFloat {
        max(1, radius * sheetRimWidth / sheetRadius)
    }

    public static func litPath(illumination: Double, radius: CGFloat, center: CGPoint, on edge: ScreenEdge = .left) -> CGPath {
        let fraction = min(max(illumination, 0), 1)
        let mirror = transform(on: edge, center: center)
        let path = CGMutablePath()
        path.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true, transform: mirror)
        let ratio = max(CGFloat(abs(1 - 2 * fraction)), minimumSemiAxisRatio)
        let terminator = CGAffineTransform(translationX: center.x, y: center.y)
            .scaledBy(x: ratio, y: 1)
            .concatenating(mirror)
        path.addArc(center: .zero, radius: radius, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: fraction > 0.5, transform: terminator)
        path.closeSubpath()
        return path
    }

    public static func craterPath(
        _ craters: MoonCraters,
        radius: CGFloat,
        center: CGPoint,
        on edge: ScreenEdge = .left,
        yAxis: MoonYAxis = .up
    ) -> CGPath {
        let mirror = transform(on: edge, center: center)
        let ySign: CGFloat = yAxis == .up ? -1 : 1
        let path = CGMutablePath()
        for spot in craters.spots {
            let spotRadius = CGFloat(spot.radius) * radius
            let spotCenter = CGPoint(x: center.x + CGFloat(spot.dx) * radius, y: center.y + ySign * CGFloat(spot.dy) * radius)
            let rect = CGRect(x: spotCenter.x - spotRadius, y: spotCenter.y - spotRadius, width: spotRadius * 2, height: spotRadius * 2)
            path.addEllipse(in: rect, transform: mirror)
        }
        return path
    }

    static func transform(on edge: ScreenEdge, center: CGPoint) -> CGAffineTransform {
        edge == .right ? CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: center.x * 2, ty: 0) : .identity
    }
}
```

In `Sources/LaunchdotUI/Moon/MoonView.swift`, keep the build green until Task 5 rewrites the layer: replace `moon.setPulsing(style.pulses && animationsActive)` with `moon.setPulsing(style.glowsWhileActive && animationsActive)`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter MoonStyleTests` then `swift test --filter MoonGeometryTests` then `swift test`
Expected: 7 and 13 tests, 0 failures; the whole suite ends with `0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI/Moon/MoonStyle.swift Sources/LaunchdotUI/Moon/MoonGeometry.swift Sources/LaunchdotUI/Moon/MoonView.swift Tests/LaunchdotUITests/MoonStyleTests.swift Tests/LaunchdotUITests/MoonGeometryTests.swift
git commit -m "feat(ui): derive moon styles and geometry from the brand sheet"
```

---
### Task 4: Motion tokens, reduce-motion policy and the moon animation plan

Motion is decided in pure code. The tokens are durations, curves and springs. `MotionPolicy` maps an intent to a treatment and turns everything into a crossfade or an instant change under reduce motion. `MoonAnimationPlanner` takes the previous and next moon render and returns what animates. The idle guarantee lives here: a new moon never gets a repeating animation, whatever the hover, edge or accessibility state.

**Files:**
- Create: `Sources/LaunchdotUI/Theme/Motion.swift`
- Create: `Sources/LaunchdotUI/Theme/MotionPolicy.swift`
- Create: `Sources/LaunchdotUI/Moon/MoonAnimationPlan.swift`
- Test: `Tests/LaunchdotUITests/MotionTokensTests.swift`
- Test: `Tests/LaunchdotUITests/MotionPolicyTests.swift`
- Test: `Tests/LaunchdotUITests/MoonAnimationPlannerTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotUITests/MotionTokensTests.swift`:

```swift
import XCTest
@testable import LaunchdotUI

final class MotionTokensTests: XCTestCase {
    func testHoverExpansionSettlesWithinTheSpecBudget() {
        XCTAssertLessThanOrEqual(MotionSpring.expand.token.settlingDuration, MotionBudget.hoverExpansion)
    }

    func testCollapseIsAsQuickAsTheExpansionBudgetAllows() {
        XCTAssertLessThanOrEqual(MotionSpring.collapse.token.settlingDuration, MotionBudget.hoverExpansion * 1.5)
    }

    func testGlowCycleMatchesTheBrandSheetKeyframes() {
        XCTAssertEqual(MotionDuration.glowCycle.seconds, 4)
        XCTAssertEqual(MotionCurve.glow.points, CurvePoints(x1: 0.42, y1: 0, x2: 0.58, y2: 1))
    }

    func testEveryDurationIsPositiveAndFinite() {
        for duration in MotionDuration.allCases {
            XCTAssertGreaterThan(duration.seconds, 0, "\(duration)")
            XCTAssertTrue(duration.seconds.isFinite, "\(duration)")
        }
    }

    func testPressIsFasterThanACrossfadeWhichIsFasterThanAPhaseChange() {
        XCTAssertLessThan(MotionDuration.press.seconds, MotionDuration.crossfade.seconds)
        XCTAssertLessThan(MotionDuration.crossfade.seconds, MotionDuration.phaseMorph.seconds)
    }

    func testEverySpringSettles() {
        for spring in MotionSpring.allCases {
            XCTAssertLessThan(spring.token.settlingDuration, 1, "\(spring)")
        }
    }
}
```

`Tests/LaunchdotUITests/MotionPolicyTests.swift`:

```swift
import XCTest
@testable import LaunchdotUI

final class MotionPolicyTests: XCTestCase {
    func testReduceMotionOnlyEverCrossfadesOrSnaps() {
        for intent in MotionIntent.allCases {
            let treatment = MotionPolicy.treatment(for: intent, reduceMotion: true)
            XCTAssertTrue(treatment == .crossfade || treatment == .instant, "\(intent) -> \(treatment)")
        }
    }

    func testReduceMotionDropsThePulseThePressScaleAndTheGlowLoop() {
        XCTAssertEqual(MotionPolicy.treatment(for: .failurePulse, reduceMotion: true), .instant)
        XCTAssertEqual(MotionPolicy.treatment(for: .press, reduceMotion: true), .instant)
        XCTAssertEqual(MotionPolicy.treatment(for: .glowLoop, reduceMotion: true), .instant)
    }

    func testHoverUsesTheExpandSpring() {
        XCTAssertEqual(MotionPolicy.treatment(for: .expand, reduceMotion: false), .spring(.expand))
    }

    func testPhaseChangesMorphWithTheEmphasizedCurve() {
        XCTAssertEqual(MotionPolicy.treatment(for: .phaseMorph, reduceMotion: false), .curve(.phaseMorph, .emphasized))
    }

    func testGlowLoopUsesTheBrandSheetCycle() {
        XCTAssertEqual(MotionPolicy.treatment(for: .glowLoop, reduceMotion: false), .curve(.glowCycle, .glow))
    }

    func testPresentationChangesMapToIntents() {
        XCTAssertEqual(MotionIntent.presentationChange(from: .rest, to: .pill), .expand)
        XCTAssertEqual(MotionIntent.presentationChange(from: .pill, to: .rest), .collapse)
        XCTAssertEqual(MotionIntent.presentationChange(from: .pill, to: .panel), .panelOpen)
        XCTAssertEqual(MotionIntent.presentationChange(from: .rest, to: .panel), .panelOpen)
        XCTAssertEqual(MotionIntent.presentationChange(from: .panel, to: .rest), .panelClose)
    }

    func testInstantHasNoSwiftUIAnimation() {
        XCTAssertNil(MotionTreatment.instant.animation)
        XCTAssertNotNil(MotionTreatment.crossfade.animation)
        XCTAssertNotNil(MotionTreatment.spring(.expand).animation)
    }
}
```

`Tests/LaunchdotUITests/MoonAnimationPlannerTests.swift`:

```swift
import XCTest
@testable import LaunchdotUI

final class MoonAnimationPlannerTests: XCTestCase {
    private func render(
        _ phase: MoonPhase,
        edge: ScreenEdge = .right,
        visible: Bool = true,
        highlighted: Bool = false,
        reduce: Bool = false
    ) -> MoonRender {
        MoonRender(phase: phase, motion: MoonMotionContext(edge: edge, isVisible: visible, isHighlighted: highlighted, reduceMotion: reduce))
    }

    func testFirstRenderSnaps() {
        let plan = MoonAnimationPlanner.plan(from: nil, to: render(.full))
        XCTAssertEqual(plan.lit, .instant)
        XCTAssertEqual(plan.craters, .instant)
        XCTAssertNil(plan.pulse)
    }

    func testIdleNeverRepeats() {
        for edge in [ScreenEdge.left, .right] {
            for highlighted in [false, true] {
                for reduce in [false, true] {
                    for visible in [false, true] {
                        let idle = render(.new, edge: edge, visible: visible, highlighted: highlighted, reduce: reduce)
                        XCTAssertFalse(MoonAnimationPlanner.plan(from: nil, to: idle).repeats)
                        XCTAssertFalse(MoonAnimationPlanner.plan(from: render(.waxing(progress: nil)), to: idle).repeats)
                        XCTAssertFalse(MoonAnimationPlanner.plan(from: render(.full), to: idle).repeats)
                    }
                }
            }
        }
    }

    func testIdleWithoutHoverHasNoGlow() {
        XCTAssertEqual(MoonAnimationPlanner.plan(from: render(.full), to: render(.new)).glow, .off)
    }

    func testBuildingOnAVisibleDisplayBreathes() {
        let plan = MoonAnimationPlanner.plan(from: render(.new), to: render(.waxing(progress: nil)))
        XCTAssertEqual(plan.lit, .curve(.phaseMorph, .emphasized))
        XCTAssertEqual(plan.glow, .breathing)
        XCTAssertTrue(plan.repeats)
    }

    func testBuildingOnAHiddenDisplayStaysStill() {
        let plan = MoonAnimationPlanner.plan(from: render(.new, visible: false), to: render(.waxing(progress: nil), visible: false))
        XCTAssertEqual(plan.glow, .off)
        XCTAssertFalse(plan.repeats)
    }

    func testProgressAdvanceUsesTheProgressStep() {
        let plan = MoonAnimationPlanner.plan(from: render(.waxing(progress: 0.4)), to: render(.waxing(progress: 0.6)))
        XCTAssertEqual(plan.lit, .curve(.progressStep, .standard))
    }

    func testFailurePulsesOnceOnEntry() {
        let entering = MoonAnimationPlanner.plan(from: render(.full), to: render(.blood))
        XCTAssertEqual(entering.pulse, .curve(.failurePulse, .emphasized))
        XCTAssertFalse(entering.repeats)
        XCTAssertNil(MoonAnimationPlanner.plan(from: render(.blood), to: render(.blood, highlighted: true)).pulse)
    }

    func testFailureOnAHiddenDisplayDoesNotPulse() {
        XCTAssertNil(MoonAnimationPlanner.plan(from: render(.full, visible: false), to: render(.blood, visible: false)).pulse)
    }

    func testFullMoonFadesItsCratersIn() {
        let plan = MoonAnimationPlanner.plan(from: render(.waxing(progress: nil)), to: render(.full))
        XCTAssertEqual(plan.craters, .curve(.craterFade, .standard))
    }

    func testEdgeChangeSnaps() {
        let plan = MoonAnimationPlanner.plan(from: render(.waxing(progress: nil), edge: .left), to: render(.full, edge: .right))
        XCTAssertEqual(plan.lit, .instant)
    }

    func testReduceMotionCrossfadesAndHoldsAStillGlow() {
        let building = MoonAnimationPlanner.plan(from: render(.new, reduce: true), to: render(.waxing(progress: nil), reduce: true))
        XCTAssertEqual(building.lit, .crossfade)
        XCTAssertEqual(building.glow, .steady)
        XCTAssertFalse(building.repeats)
        XCTAssertNil(MoonAnimationPlanner.plan(from: render(.full, reduce: true), to: render(.blood, reduce: true)).pulse)
    }

    func testHoverLightsAStillGlow() {
        let plan = MoonAnimationPlanner.plan(from: render(.full), to: render(.full, highlighted: true))
        XCTAssertEqual(plan.glow, .steady)
        XCTAssertEqual(plan.glowFade, .curve(.glowFade, .standard))
        XCTAssertEqual(plan.lit, .instant)
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter MotionTokensTests`
Expected: build failure, `cannot find 'MotionSpring' in scope`.

- [ ] **Step 3: Implement the tokens**

`Sources/LaunchdotUI/Theme/Motion.swift`:

```swift
import QuartzCore
import SwiftUI

public enum MotionBudget {
    public static let hoverExpansion: TimeInterval = 0.15
}

public struct CurvePoints: Equatable, Sendable {
    public let x1: Float
    public let y1: Float
    public let x2: Float
    public let y2: Float
}

public enum MotionCurve: Equatable, Sendable {
    case standard
    case emphasized
    case glow

    public var points: CurvePoints {
        switch self {
        case .standard: return CurvePoints(x1: 0.2, y1: 0, x2: 0, y2: 1)
        case .emphasized: return CurvePoints(x1: 0.3, y1: 0, x2: 0.1, y2: 1)
        case .glow: return CurvePoints(x1: 0.42, y1: 0, x2: 0.58, y2: 1)
        }
    }

    public var timingFunction: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: points.x1, points.y1, points.x2, points.y2)
    }
}

public enum MotionDuration: CaseIterable, Sendable {
    case press
    case crossfade
    case glowFade
    case craterFade
    case progressStep
    case phaseMorph
    case failurePulse
    case glowCycle

    public var seconds: TimeInterval {
        switch self {
        case .press: return 0.08
        case .crossfade: return 0.14
        case .glowFade: return 0.3
        case .craterFade: return 0.28
        case .progressStep: return 0.32
        case .phaseMorph: return 0.48
        case .failurePulse: return 0.64
        case .glowCycle: return 4
        }
    }
}

public struct SpringToken: Equatable, Sendable {
    public let duration: TimeInterval
    public let bounce: Double

    public var spring: Spring {
        Spring(duration: duration, bounce: bounce)
    }

    public var settlingDuration: TimeInterval {
        spring.settlingDuration
    }

    public var animation: Animation {
        .spring(spring)
    }
}

public enum MotionSpring: CaseIterable, Sendable {
    case expand
    case collapse
    case panelOpen
    case panelClose
    case row

    public var token: SpringToken {
        switch self {
        case .expand: return SpringToken(duration: 0.09, bounce: 0)
        case .collapse: return SpringToken(duration: 0.1, bounce: 0)
        case .panelOpen: return SpringToken(duration: 0.26, bounce: 0.14)
        case .panelClose: return SpringToken(duration: 0.16, bounce: 0)
        case .row: return SpringToken(duration: 0.24, bounce: 0.1)
        }
    }
}
```

If `testHoverExpansionSettlesWithinTheSpecBudget` fails on the installed SDK, lower `expand`'s duration in 0.01 s steps until it passes. Never raise `MotionBudget.hoverExpansion`: it is spec §11.1.

`Sources/LaunchdotUI/Theme/MotionPolicy.swift`:

```swift
import SwiftUI

public enum MotionIntent: CaseIterable, Sendable {
    case expand
    case collapse
    case panelOpen
    case panelClose
    case press
    case rowChange
    case valueChange
    case phaseMorph
    case progressStep
    case craterFade
    case failurePulse
    case glowFade
    case glowLoop

    public static func presentationChange(from old: DotPresentation, to new: DotPresentation) -> MotionIntent {
        if new == .panel { return .panelOpen }
        if old == .panel { return .panelClose }
        return DotLayout.isExpansion(from: old, to: new) ? .expand : .collapse
    }
}

public enum MotionTreatment: Equatable, Sendable {
    case spring(MotionSpring)
    case curve(MotionDuration, MotionCurve)
    case crossfade
    case instant

    public var animation: Animation? {
        switch self {
        case .spring(let spring):
            return spring.token.animation
        case .curve(let duration, let curve):
            let points = curve.points
            return .timingCurve(Double(points.x1), Double(points.y1), Double(points.x2), Double(points.y2), duration: duration.seconds)
        case .crossfade:
            return .easeInOut(duration: MotionDuration.crossfade.seconds)
        case .instant:
            return nil
        }
    }
}

public enum MotionPolicy {
    public static func treatment(for intent: MotionIntent, reduceMotion: Bool) -> MotionTreatment {
        reduceMotion ? reduced(intent) : full(intent)
    }

    private static func full(_ intent: MotionIntent) -> MotionTreatment {
        switch intent {
        case .expand: return .spring(.expand)
        case .collapse: return .spring(.collapse)
        case .panelOpen: return .spring(.panelOpen)
        case .panelClose: return .spring(.panelClose)
        case .rowChange: return .spring(.row)
        case .press: return .curve(.press, .standard)
        case .valueChange: return .curve(.progressStep, .standard)
        case .phaseMorph: return .curve(.phaseMorph, .emphasized)
        case .progressStep: return .curve(.progressStep, .standard)
        case .craterFade: return .curve(.craterFade, .standard)
        case .failurePulse: return .curve(.failurePulse, .emphasized)
        case .glowFade: return .curve(.glowFade, .standard)
        case .glowLoop: return .curve(.glowCycle, .glow)
        }
    }

    private static func reduced(_ intent: MotionIntent) -> MotionTreatment {
        switch intent {
        case .press, .failurePulse, .glowLoop:
            return .instant
        case .expand, .collapse, .panelOpen, .panelClose, .rowChange, .valueChange, .phaseMorph, .progressStep, .craterFade, .glowFade:
            return .crossfade
        }
    }
}
```

`Sources/LaunchdotUI/Moon/MoonAnimationPlan.swift`:

```swift
public struct MoonMotionContext: Equatable, Sendable {
    public let edge: ScreenEdge
    public let isVisible: Bool
    public let isHighlighted: Bool
    public let reduceMotion: Bool

    public init(edge: ScreenEdge, isVisible: Bool, isHighlighted: Bool, reduceMotion: Bool) {
        self.edge = edge
        self.isVisible = isVisible
        self.isHighlighted = isHighlighted
        self.reduceMotion = reduceMotion
    }
}

public struct MoonRender: Equatable, Sendable {
    public let style: MoonStyle
    public let motion: MoonMotionContext

    public init(phase: MoonPhase, motion: MoonMotionContext) {
        style = MoonStyle.resolve(phase)
        self.motion = motion
    }
}

public enum GlowState: Equatable, Sendable {
    case off
    case steady
    case breathing
}

public struct MoonAnimationPlan: Equatable, Sendable {
    public let lit: MotionTreatment
    public let craters: MotionTreatment
    public let pulse: MotionTreatment?
    public let glow: GlowState
    public let glowFade: MotionTreatment

    public var repeats: Bool {
        glow == .breathing
    }
}

public enum MoonAnimationPlanner {
    public static func plan(from old: MoonRender?, to new: MoonRender) -> MoonAnimationPlan {
        let glow = glowState(for: new)
        guard let old else {
            return MoonAnimationPlan(lit: .instant, craters: .instant, pulse: nil, glow: glow, glowFade: .instant)
        }
        let reduce = new.motion.reduceMotion
        return MoonAnimationPlan(
            lit: litTreatment(from: old, to: new),
            craters: old.style.craters == new.style.craters ? .instant : MotionPolicy.treatment(for: .craterFade, reduceMotion: reduce),
            pulse: pulseTreatment(from: old, to: new),
            glow: glow,
            glowFade: glowState(for: old) == glow ? .instant : MotionPolicy.treatment(for: .glowFade, reduceMotion: reduce)
        )
    }

    static func glowState(for render: MoonRender) -> GlowState {
        guard render.motion.isVisible else { return .off }
        if render.style.glowsWhileActive {
            return render.motion.reduceMotion ? .steady : .breathing
        }
        return render.motion.isHighlighted ? .steady : .off
    }

    private static func litTreatment(from old: MoonRender, to new: MoonRender) -> MotionTreatment {
        let reduce = new.motion.reduceMotion
        if old.motion.edge != new.motion.edge { return .instant }
        let unchanged = old.style.illumination == new.style.illumination
            && old.style.tone == new.style.tone
            && old.style.disk == new.style.disk
        if unchanged { return .instant }
        if old.style.tone == .wax && new.style.tone == .wax {
            return MotionPolicy.treatment(for: .progressStep, reduceMotion: reduce)
        }
        return MotionPolicy.treatment(for: .phaseMorph, reduceMotion: reduce)
    }

    private static func pulseTreatment(from old: MoonRender, to new: MoonRender) -> MotionTreatment? {
        guard new.style.tone == .eclipse, old.style.tone != .eclipse, new.motion.isVisible else { return nil }
        let treatment = MotionPolicy.treatment(for: .failurePulse, reduceMotion: new.motion.reduceMotion)
        return treatment == .instant ? nil : treatment
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter MotionTokensTests` then `swift test --filter MotionPolicyTests` then `swift test --filter MoonAnimationPlannerTests` then `swift test`
Expected: 6, 7 and 12 tests, 0 failures; the whole suite ends with `0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI/Theme/Motion.swift Sources/LaunchdotUI/Theme/MotionPolicy.swift Sources/LaunchdotUI/Moon/MoonAnimationPlan.swift Tests/LaunchdotUITests/MotionTokensTests.swift Tests/LaunchdotUITests/MotionPolicyTests.swift Tests/LaunchdotUITests/MoonAnimationPlannerTests.swift
git commit -m "feat(ui): add motion tokens, reduce-motion policy and the moon animation plan"
```

---

### Task 5: MoonLayer renders the identity and runs the plan

`MoonLayer` becomes a dumb executor of `MoonAnimationPlan`. It has a radial halo (`CAGradientLayer`) and a body layer (scaled by the failure pulse) that holds the disk, lit shape, craters and rim. Every animation is finite except the halo breath while building. `AppModel` gets `reduceMotion` (wired to the system in Task 7) and builds the moon's motion context. The test drives a real layer headlessly and checks what is scheduled.

**Files:**
- Create: `Sources/LaunchdotUI/Moon/MoonGlow.swift`
- Modify: `Sources/LaunchdotUI/Moon/MoonLayer.swift`
- Modify: `Sources/LaunchdotUI/Moon/MoonView.swift`
- Modify: `Sources/LaunchdotUI/AppModel.swift`
- Modify: `Sources/LaunchdotUI/Views/RestDotView.swift`
- Modify: `Sources/LaunchdotUI/Views/PillView.swift`
- Test: `Tests/LaunchdotUITests/MoonLayerMotionTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotUITests/MoonLayerMotionTests.swift`:

```swift
import XCTest
import QuartzCore
@testable import LaunchdotUI

@MainActor
final class MoonLayerMotionTests: XCTestCase {
    private func makeLayer() -> MoonLayer {
        let layer = MoonLayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 30, height: 30)
        layer.layoutIfNeeded()
        return layer
    }

    private func render(_ phase: MoonPhase, visible: Bool = true, highlighted: Bool = false, reduce: Bool = false) -> MoonRender {
        MoonRender(phase: phase, motion: MoonMotionContext(edge: .right, isVisible: visible, isHighlighted: highlighted, reduceMotion: reduce))
    }

    func testIdleMoonSchedulesNothingThatRepeats() {
        let layer = makeLayer()
        layer.render(render(.new))
        XCTAssertFalse(layer.hasRepeatingAnimation)
        layer.render(render(.waxing(progress: nil)))
        layer.render(render(.new))
        XCTAssertFalse(layer.hasRepeatingAnimation)
        layer.render(render(.new, highlighted: true))
        XCTAssertFalse(layer.hasRepeatingAnimation)
    }

    func testBuildingOnAVisibleDisplayBreathes() {
        let layer = makeLayer()
        layer.render(render(.new))
        layer.render(render(.waxing(progress: 0.4)))
        XCTAssertTrue(layer.hasRepeatingAnimation)
        XCTAssertTrue(layer.scheduledAnimations.contains(.glowBreath))
        XCTAssertTrue(layer.scheduledAnimations.contains(.litPath))
    }

    func testBuildingOnAHiddenDisplayDoesNotBreathe() {
        let layer = makeLayer()
        layer.render(render(.new, visible: false))
        layer.render(render(.waxing(progress: nil), visible: false))
        XCTAssertFalse(layer.hasRepeatingAnimation)
    }

    func testFinishingABuildStopsTheBreath() {
        let layer = makeLayer()
        layer.render(render(.new))
        layer.render(render(.waxing(progress: nil)))
        layer.render(render(.full))
        XCTAssertFalse(layer.hasRepeatingAnimation)
        XCTAssertTrue(layer.scheduledAnimations.contains(.craterOpacity))
    }

    func testFailurePulseIsFinite() {
        let layer = makeLayer()
        layer.render(render(.full))
        layer.render(render(.blood))
        XCTAssertTrue(layer.scheduledAnimations.contains(.failureScale))
        XCTAssertTrue(layer.scheduledAnimations.contains(.failureFlash))
        XCTAssertFalse(layer.hasRepeatingAnimation)
    }

    func testReduceMotionNeverRepeatsOrPulses() {
        let layer = makeLayer()
        layer.render(render(.new, reduce: true))
        layer.render(render(.waxing(progress: nil), reduce: true))
        XCTAssertFalse(layer.hasRepeatingAnimation)
        layer.render(render(.blood, reduce: true))
        XCTAssertFalse(layer.scheduledAnimations.contains(.failureScale))
    }

    func testRepeatingTheSameRenderKeepsAnInFlightMorph() {
        let layer = makeLayer()
        layer.render(render(.new))
        layer.render(render(.full))
        layer.render(render(.full))
        XCTAssertTrue(layer.scheduledAnimations.contains(.litPath))
    }

    func testGlowFollowsTheBrandSheet() {
        XCTAssertEqual(MoonGlow.restingOpacity, 0.55)
        XCTAssertEqual(MoonGlow.peakOpacity, 0.85)
        XCTAssertEqual(MoonGlow.peakAlpha, 0.18)
        XCTAssertEqual(MoonGlow.tint(for: .moonlight), MoonPalette.halo)
        XCTAssertEqual(MoonGlow.tint(for: .wax), Palette.wax)
        XCTAssertEqual(MoonGlow.tint(for: .eclipse), Palette.eclipse)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter MoonLayerMotionTests`
Expected: build failure, `value of type 'MoonLayer' has no member 'render'`.

- [ ] **Step 3: Implement the glow constants and the layer**

`Sources/LaunchdotUI/Moon/MoonGlow.swift`:

```swift
import CoreGraphics
import Foundation

public enum MoonGlow {
    public static let restingOpacity: Float = 0.55
    public static let peakOpacity: Float = 0.85
    public static let peakAlpha: CGFloat = 0.18
    public static let plateau: Float = 0.57

    public static func tint(for tone: MoonTone) -> HexColor {
        switch tone {
        case .wax: return Palette.wax
        case .moonlight: return MoonPalette.halo
        case .eclipse: return Palette.eclipse
        }
    }

    static func colors(for tone: MoonTone) -> [CGColor] {
        let glow = tint(for: tone)
        return [glow.cgColor(alpha: peakAlpha), glow.cgColor(alpha: peakAlpha), glow.cgColor(alpha: 0)]
    }

    static let locations: [NSNumber] = [0, NSNumber(value: plateau), 1]
}

public enum MoonPulse {
    public static let peakScale = 1.12
    public static let peakTime: NSNumber = 0.35
}
```

`Sources/LaunchdotUI/Moon/MoonLayer.swift`:

```swift
import AppKit
import QuartzCore

enum LayerKeyPath: String {
    case path
    case fillColor
    case strokeColor
    case opacity
    case scale = "transform.scale"
}

enum LayerAnimationKey: String, CaseIterable {
    case litPath
    case litColor
    case rimColor
    case craterOpacity
    case crossfade
    case glowFade
    case glowBreath
    case failureScale
    case failureFlash
}

public final class MoonLayer: CALayer {
    private let halo = CAGradientLayer()
    private let moonBody = CALayer()
    private let disk = CAShapeLayer()
    private let lit = CAShapeLayer()
    private let craters = CAShapeLayer()
    private let rim = CAShapeLayer()
    private var current: MoonRender?

    public override init() {
        super.init()
        configure()
    }

    public override init(layer: Any) {
        super.init(layer: layer)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private var outerRadius: CGFloat {
        min(bounds.width, bounds.height) / 2
    }

    private var radius: CGFloat {
        max(outerRadius - MoonGeometry.rimWidth(radius: outerRadius) / 2, 0)
    }

    private var center: CGPoint {
        CGPoint(x: bounds.midX, y: bounds.midY)
    }

    public override func layoutSublayers() {
        super.layoutSublayers()
        withoutActions {
            moonBody.frame = bounds
            for layer in [disk, lit, craters, rim] {
                layer.frame = moonBody.bounds
            }
            let haloSide = radius * 2 * MoonGeometry.haloReach
            halo.bounds = CGRect(x: 0, y: 0, width: haloSide, height: haloSide)
            halo.position = center
            if let current {
                applyGeometry(current)
            }
        }
    }

    public func render(_ next: MoonRender) {
        guard next != current else { return }
        let plan = MoonAnimationPlanner.plan(from: current, to: next)
        let previousLitPath = lit.presentation()?.path ?? lit.path
        let previousLitColor = lit.presentation()?.fillColor ?? lit.fillColor
        let previousRimColor = rim.presentation()?.strokeColor ?? rim.strokeColor
        let previousCraterOpacity = craters.presentation()?.opacity ?? craters.opacity
        let previousHaloOpacity = halo.presentation()?.opacity ?? halo.opacity
        current = next

        withoutActions {
            applyGeometry(next)
            applyColors(next)
            halo.opacity = plan.glow == .off ? 0 : MoonGlow.restingOpacity
        }

        animate(lit, .litPath, keyPath: .path, from: previousLitPath, to: lit.path, treatment: plan.lit)
        animate(lit, .litColor, keyPath: .fillColor, from: previousLitColor, to: lit.fillColor, treatment: plan.lit)
        animate(rim, .rimColor, keyPath: .strokeColor, from: previousRimColor, to: rim.strokeColor, treatment: plan.lit)
        animate(craters, .craterOpacity, keyPath: .opacity, from: previousCraterOpacity, to: craters.opacity, treatment: plan.craters)
        animate(halo, .glowFade, keyPath: .opacity, from: previousHaloOpacity, to: halo.opacity, treatment: plan.glowFade)
        applyBreath(plan.glow)
        if let pulse = plan.pulse {
            runFailurePulse(pulse)
        }
    }

    var hasRepeatingAnimation: Bool {
        Self.repeats(in: self)
    }

    var scheduledAnimations: Set<LayerAnimationKey> {
        Self.keys(in: self)
    }

    private func configure() {
        halo.type = .radial
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        halo.locations = MoonGlow.locations
        halo.opacity = 0
        rim.fillColor = nil
        craters.opacity = 0
        addSublayer(halo)
        addSublayer(moonBody)
        moonBody.addSublayer(disk)
        moonBody.addSublayer(lit)
        moonBody.addSublayer(craters)
        moonBody.addSublayer(rim)
    }

    private func applyGeometry(_ render: MoonRender) {
        let edge = render.motion.edge
        let circle = CGPath(
            ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2),
            transform: nil
        )
        disk.path = circle
        rim.path = circle
        rim.lineWidth = MoonGeometry.rimWidth(radius: outerRadius)
        lit.path = MoonGeometry.litPath(illumination: render.style.illumination, radius: radius, center: center, on: edge)
        if render.style.craters != .none {
            craters.path = MoonGeometry.craterPath(render.style.craters, radius: radius, center: center, on: edge)
        }
    }

    private func applyColors(_ render: MoonRender) {
        let style = render.style
        disk.fillColor = style.disk.fill.cgColor
        lit.fillColor = style.tone.color.cgColor
        rim.strokeColor = style.disk.rim?.cgColor
        if style.craters != .none {
            craters.fillColor = style.craters.color.cgColor
        }
        craters.opacity = style.craters.opacity
        halo.colors = MoonGlow.colors(for: style.tone)
    }

    private func applyBreath(_ glow: GlowState) {
        let key = LayerAnimationKey.glowBreath.rawValue
        guard glow == .breathing else {
            halo.removeAnimation(forKey: key)
            return
        }
        guard halo.animation(forKey: key) == nil,
              case .curve(let duration, let curve) = MotionPolicy.treatment(for: .glowLoop, reduceMotion: false) else { return }
        let breath = CABasicAnimation(keyPath: LayerKeyPath.opacity.rawValue)
        breath.fromValue = MoonGlow.restingOpacity
        breath.toValue = MoonGlow.peakOpacity
        breath.duration = duration.seconds / 2
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = curve.timingFunction
        halo.add(breath, forKey: key)
    }

    private func runFailurePulse(_ treatment: MotionTreatment) {
        guard case .curve(let duration, let curve) = treatment else { return }
        let scale = CAKeyframeAnimation(keyPath: LayerKeyPath.scale.rawValue)
        scale.values = [1, MoonPulse.peakScale, 1]
        scale.keyTimes = [0, MoonPulse.peakTime, 1]
        scale.duration = duration.seconds
        scale.timingFunction = curve.timingFunction
        moonBody.add(scale, forKey: LayerAnimationKey.failureScale.rawValue)

        let flash = CAKeyframeAnimation(keyPath: LayerKeyPath.opacity.rawValue)
        flash.values = [halo.opacity, MoonGlow.peakOpacity, halo.opacity]
        flash.keyTimes = [0, MoonPulse.peakTime, 1]
        flash.duration = duration.seconds
        flash.timingFunction = curve.timingFunction
        halo.add(flash, forKey: LayerAnimationKey.failureFlash.rawValue)
    }

    private func animate(_ layer: CALayer, _ key: LayerAnimationKey, keyPath: LayerKeyPath, from: Any?, to: Any?, treatment: MotionTreatment) {
        switch treatment {
        case .instant:
            layer.removeAnimation(forKey: key.rawValue)
        case .crossfade:
            let fade = CATransition()
            fade.type = .fade
            fade.duration = MotionDuration.crossfade.seconds
            layer.add(fade, forKey: LayerAnimationKey.crossfade.rawValue)
        case .curve(let duration, let curve):
            let animation = CABasicAnimation(keyPath: keyPath.rawValue)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = duration.seconds
            animation.timingFunction = curve.timingFunction
            layer.add(animation, forKey: key.rawValue)
        case .spring(let spring):
            let animation = CASpringAnimation(perceptualDuration: spring.token.duration, bounce: spring.token.bounce)
            animation.keyPath = keyPath.rawValue
            animation.fromValue = from
            animation.toValue = to
            animation.duration = animation.settlingDuration
            layer.add(animation, forKey: key.rawValue)
        }
    }

    private func withoutActions(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    private static func repeats(in layer: CALayer) -> Bool {
        let own = (layer.animationKeys() ?? []).contains { key in
            guard let animation = layer.animation(forKey: key) else { return false }
            return animation.repeatCount > 1 || animation.repeatDuration > 0
        }
        return own || (layer.sublayers ?? []).contains { repeats(in: $0) }
    }

    private static func keys(in layer: CALayer) -> Set<LayerAnimationKey> {
        let own = Set((layer.animationKeys() ?? []).compactMap(LayerAnimationKey.init(rawValue:)))
        return (layer.sublayers ?? []).reduce(own) { $0.union(keys(in: $1)) }
    }
}
```

`Sources/LaunchdotUI/Moon/MoonView.swift`:

```swift
import AppKit
import SwiftUI

final class MoonNSView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override func makeBackingLayer() -> CALayer {
        MoonLayer()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func update(_ render: MoonRender) {
        (layer as? MoonLayer)?.render(render)
    }
}

struct MoonView: NSViewRepresentable {
    let phase: MoonPhase
    let motion: MoonMotionContext

    func makeNSView(context: Context) -> MoonNSView {
        MoonNSView()
    }

    func updateNSView(_ view: MoonNSView, context: Context) {
        view.update(MoonRender(phase: phase, motion: motion))
    }
}
```

In `Sources/LaunchdotUI/AppModel.swift`, add after `public var isDotOnVisibleDisplay = true`:

```swift
    public var reduceMotion = false
```

and after `moonPhase`:

```swift
    public func moonMotion(highlighted: Bool) -> MoonMotionContext {
        MoonMotionContext(edge: edge, isVisible: isDotOnVisibleDisplay, isHighlighted: highlighted, reduceMotion: reduceMotion)
    }
```

In `Sources/LaunchdotUI/Views/RestDotView.swift` replace the `MoonView(...)` line with:

```swift
            MoonView(phase: model.moonPhase, motion: model.moonMotion(highlighted: false))
```

In `Sources/LaunchdotUI/Views/PillView.swift` replace the `MoonView(...)` line with:

```swift
            MoonView(phase: model.moonPhase, motion: model.moonMotion(highlighted: true))
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter MoonLayerMotionTests` then `swift test`
Expected: 8 tests, 0 failures; the whole suite ends with `0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI/Moon/MoonGlow.swift Sources/LaunchdotUI/Moon/MoonLayer.swift Sources/LaunchdotUI/Moon/MoonView.swift Sources/LaunchdotUI/AppModel.swift Sources/LaunchdotUI/Views/RestDotView.swift Sources/LaunchdotUI/Views/PillView.swift Tests/LaunchdotUITests/MoonLayerMotionTests.swift
git commit -m "feat(ui): render the identity moon and its motion in Core Animation"
```

---

### Task 6: Dot, pill and panel sized to the Product board, with shadow room

The Product board draws a 30 px half moon, a 52 px pill and a 360 px panel that floats 24 px from the screen edge. Pill and panel shadows need transparent room in the window, or `DotPanel` clips them. That room goes on the inner side and top/bottom only, never on the screen side, and the rest window has none (§11.3: the collapsed window stays exactly the half dot plus a hit margin). Hover tracking covers only the content rect, so the shadow margin does not keep the pill open. Shadow pixels are not fully transparent, so clicks on them land in Launchdot's window, not the app below, and the global outside-click monitor never sees them. While the panel is open, a local monitor treats a click in the shadow room as an outside click and dismisses the panel. It is a local monitor, so §11.3's two global-monitor cases are unchanged. The window shrinks only after the collapse spring settles, so content never clips mid-animation.

**Files:**
- Modify: `Sources/LaunchdotUI/Dot/DotLayout.swift`
- Modify: `Sources/LaunchdotUI/Dot/DotPanel.swift`
- Modify: `Sources/LaunchdotUI/DotPanelController.swift`
- Create: `Sources/LaunchdotUI/Views/ChromeInsets+SwiftUI.swift`
- Modify: `Sources/LaunchdotUI/Views/DotContentView.swift`
- Modify: `Tests/LaunchdotUITests/DotLayoutTests.swift`

- [ ] **Step 1: Write the failing test**

Replace `Tests/LaunchdotUITests/DotLayoutTests.swift`:

```swift
import XCTest
import CoreGraphics
@testable import LaunchdotUI

final class DotLayoutTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let withDock = CGRect(x: 0, y: 70, width: 1440, height: 830)

    func testRestSizeComesFromTheThirtyPointDot() {
        XCTAssertEqual(DotLayout.dotDiameter, 30)
        XCTAssertEqual(DotLayout.restSize, CGSize(width: 22, height: 42))
    }

    func testRestFrameOnRightEdgeAtMiddleHasNoShadowRoom() {
        let position = DotPosition(edge: .right, verticalFraction: 0.5)
        let content = DotLayout.contentFrame(presentation: .rest, position: position, visibleFrame: visible)
        XCTAssertEqual(content, CGRect(x: 978, y: 379, width: 22, height: 42))
        XCTAssertEqual(DotLayout.frame(presentation: .rest, position: position, visibleFrame: visible), content)
    }

    func testRestFrameOnLeftEdge() {
        let frame = DotLayout.frame(presentation: .rest, position: DotPosition(edge: .left, verticalFraction: 0.5), visibleFrame: visible)
        XCTAssertEqual(frame.minX, 0)
        XCTAssertEqual(frame.width, 22)
    }

    func testContentIsClampedInsideTheVisibleFrame() {
        let top = DotLayout.contentFrame(presentation: .rest, position: DotPosition(edge: .right, verticalFraction: 0), visibleFrame: visible)
        XCTAssertEqual(top.maxY, 800)
        let bottom = DotLayout.contentFrame(presentation: .rest, position: DotPosition(edge: .right, verticalFraction: 1), visibleFrame: visible)
        XCTAssertEqual(bottom.minY, 0)
    }

    func testPillContentRespectsVisibleFrameOriginAndDock() {
        let content = DotLayout.contentFrame(presentation: .pill, position: DotPosition(edge: .right, verticalFraction: 0.5), visibleFrame: withDock)
        XCTAssertEqual(content, CGRect(x: 1068, y: 459, width: 372, height: 52))
    }

    func testPillWindowAddsShadowRoomOnTheInnerSideAndVertically() {
        let frame = DotLayout.frame(presentation: .pill, position: DotPosition(edge: .right, verticalFraction: 0.5), visibleFrame: withDock)
        XCTAssertEqual(frame, CGRect(x: 1036, y: 415, width: 404, height: 140))
        XCTAssertEqual(DotLayout.size(for: .pill), CGSize(width: 404, height: 140))
    }

    func testPanelFloatsOneGapAwayFromTheEdge() {
        let content = DotLayout.contentFrame(presentation: .panel, position: DotPosition(edge: .right, verticalFraction: 0), visibleFrame: visible)
        XCTAssertEqual(content.maxX, 976)
        XCTAssertEqual(content.maxY, 800)
        XCTAssertEqual(content.size, DotLayout.panelSize)
        let left = DotLayout.contentFrame(presentation: .panel, position: DotPosition(edge: .left, verticalFraction: 0), visibleFrame: visible)
        XCTAssertEqual(left.minX, 24)
    }

    func testPanelWindowEndsAtTheScreenEdge() {
        let frame = DotLayout.frame(presentation: .panel, position: DotPosition(edge: .right, verticalFraction: 0.5), visibleFrame: visible)
        XCTAssertEqual(frame.maxX, 1000)
        XCTAssertEqual(frame.width, 444)
        let left = DotLayout.frame(presentation: .panel, position: DotPosition(edge: .left, verticalFraction: 0.5), visibleFrame: visible)
        XCTAssertEqual(left.minX, 0)
    }

    func testContentRectSitsInsideTheShadowRoom() {
        XCTAssertEqual(
            DotLayout.contentRect(presentation: .pill, edge: .right, windowSize: DotLayout.size(for: .pill)),
            CGRect(x: 32, y: 44, width: 372, height: 52)
        )
        XCTAssertEqual(
            DotLayout.contentRect(presentation: .panel, edge: .left, windowSize: DotLayout.size(for: .panel)),
            CGRect(x: 24, y: 84, width: 360, height: 520)
        )
        XCTAssertEqual(
            DotLayout.contentRect(presentation: .rest, edge: .right, windowSize: DotLayout.restSize),
            CGRect(origin: .zero, size: DotLayout.restSize)
        )
    }

    func testPanelNeverExceedsASmallDisplay() {
        let small = CGRect(x: 0, y: 0, width: 300, height: 400)
        let content = DotLayout.contentFrame(presentation: .panel, position: .default, visibleFrame: small)
        XCTAssertLessThanOrEqual(content.width, 300 - DotLayout.panelEdgeGap)
        XCTAssertLessThanOrEqual(content.height, 400)
        XCTAssertGreaterThanOrEqual(content.minY, 0)
    }

    func testPointerInLeftHalfSnapsToLeftEdge() {
        let position = DotLayout.position(forPointer: CGPoint(x: 100, y: 400), in: visible)
        XCTAssertEqual(position, DotPosition(edge: .left, verticalFraction: 0.5))
    }

    func testPointerInRightHalfSnapsToRightEdge() {
        XCTAssertEqual(DotLayout.position(forPointer: CGPoint(x: 900, y: 200), in: visible).edge, .right)
    }

    func testPointerNearTopKeepsTheDotFullyVisible() {
        let position = DotLayout.position(forPointer: CGPoint(x: 900, y: 1000), in: visible)
        XCTAssertEqual(position.verticalFraction, 21.0 / 800.0, accuracy: 0.0001)
    }

    func testExpansionOrder() {
        XCTAssertTrue(DotLayout.isExpansion(from: .rest, to: .pill))
        XCTAssertTrue(DotLayout.isExpansion(from: .pill, to: .panel))
        XCTAssertFalse(DotLayout.isExpansion(from: .panel, to: .rest))
        XCTAssertFalse(DotLayout.isExpansion(from: .pill, to: .pill))
    }

    func testShadowRoomIsTheWindowOutsideTheContent() {
        let panel = DotLayout.size(for: .panel)
        XCTAssertTrue(DotLayout.isInShadowRoom(CGPoint(x: 10, y: 300), presentation: .panel, edge: .right, windowSize: panel))
        XCTAssertFalse(DotLayout.isInShadowRoom(CGPoint(x: 240, y: 344), presentation: .panel, edge: .right, windowSize: panel))
        XCTAssertFalse(DotLayout.isInShadowRoom(CGPoint(x: 500, y: 300), presentation: .panel, edge: .right, windowSize: panel))
        XCTAssertFalse(DotLayout.isInShadowRoom(CGPoint(x: 5, y: 5), presentation: .rest, edge: .right, windowSize: DotLayout.restSize))
    }

    func testShrinkWaitsForTheCollapseToSettle() {
        XCTAssertGreaterThanOrEqual(DotLayout.shrinkDelay, MotionSpring.collapse.token.settlingDuration)
        XCTAssertGreaterThanOrEqual(DotLayout.shrinkDelay, MotionSpring.panelClose.token.settlingDuration)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DotLayoutTests`
Expected: build failure, `type 'DotLayout' has no member 'contentFrame'`.

- [ ] **Step 3: Implement the layout**

`Sources/LaunchdotUI/Dot/DotLayout.swift`:

```swift
import CoreGraphics
import Foundation

public struct ChromeInsets: Equatable, Sendable {
    public static let zero = ChromeInsets(screenSide: 0, innerSide: 0, vertical: 0)

    public let screenSide: CGFloat
    public let innerSide: CGFloat
    public let vertical: CGFloat

    public var horizontal: CGFloat {
        screenSide + innerSide
    }
}

public enum DotLayout {
    public static let dotDiameter: CGFloat = 30
    public static let restHitMargin: CGFloat = 7
    public static let restVerticalMargin: CGFloat = 6
    public static let restSize = CGSize(width: dotDiameter / 2 + restHitMargin, height: dotDiameter + restVerticalMargin * 2)
    public static let pillSize = CGSize(width: 372, height: 52)
    public static let panelSize = CGSize(width: 360, height: 520)
    public static let panelEdgeGap: CGFloat = 24
    public static let contentAnimationDuration: TimeInterval = 0.15
    public static let frameSlack: TimeInterval = 1.0 / 60
    public static let shrinkDelay: TimeInterval = max(
        MotionSpring.collapse.token.settlingDuration,
        MotionSpring.panelClose.token.settlingDuration
    ) + frameSlack

    public static func contentSize(for presentation: DotPresentation) -> CGSize {
        switch presentation {
        case .rest: return restSize
        case .pill: return pillSize
        case .panel: return panelSize
        }
    }

    public static func insets(for presentation: DotPresentation) -> ChromeInsets {
        switch presentation {
        case .rest:
            return .zero
        case .pill:
            return ChromeInsets(screenSide: 0, innerSide: ShadowToken.pill.blur, vertical: ShadowToken.pill.verticalReach)
        case .panel:
            return ChromeInsets(screenSide: panelEdgeGap, innerSide: ShadowToken.panel.blur, vertical: ShadowToken.panel.verticalReach)
        }
    }

    public static func size(for presentation: DotPresentation) -> CGSize {
        let content = contentSize(for: presentation)
        let insets = insets(for: presentation)
        return CGSize(width: content.width + insets.horizontal, height: content.height + insets.vertical * 2)
    }

    public static func isExpansion(from old: DotPresentation, to new: DotPresentation) -> Bool {
        rank(new) > rank(old)
    }

    public static func contentFrame(presentation: DotPresentation, position: DotPosition, visibleFrame: CGRect) -> CGRect {
        let wanted = contentSize(for: presentation)
        let gap = insets(for: presentation).screenSide
        let size = CGSize(
            width: min(wanted.width, visibleFrame.width - gap),
            height: min(wanted.height, visibleFrame.height)
        )
        let x = position.edge == .right ? visibleFrame.maxX - gap - size.width : visibleFrame.minX + gap
        let centerY = visibleFrame.maxY - CGFloat(position.verticalFraction) * visibleFrame.height
        let y = min(max(centerY - size.height / 2, visibleFrame.minY), visibleFrame.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    public static func frame(presentation: DotPresentation, position: DotPosition, visibleFrame: CGRect) -> CGRect {
        let content = contentFrame(presentation: presentation, position: position, visibleFrame: visibleFrame)
        let insets = insets(for: presentation)
        let leading = position.edge == .right ? insets.innerSide : insets.screenSide
        return CGRect(
            x: content.minX - leading,
            y: content.minY - insets.vertical,
            width: content.width + insets.horizontal,
            height: content.height + insets.vertical * 2
        )
    }

    public static func contentRect(presentation: DotPresentation, edge: ScreenEdge, windowSize: CGSize) -> CGRect {
        let insets = insets(for: presentation)
        let leading = edge == .right ? insets.innerSide : insets.screenSide
        return CGRect(
            x: leading,
            y: insets.vertical,
            width: max(windowSize.width - insets.horizontal, 0),
            height: max(windowSize.height - insets.vertical * 2, 0)
        )
    }

    public static func isInShadowRoom(_ point: CGPoint, presentation: DotPresentation, edge: ScreenEdge, windowSize: CGSize) -> Bool {
        let window = CGRect(origin: .zero, size: windowSize)
        let content = contentRect(presentation: presentation, edge: edge, windowSize: windowSize)
        return window.contains(point) && !content.contains(point)
    }

    public static func position(forPointer pointer: CGPoint, in visibleFrame: CGRect) -> DotPosition {
        let edge: ScreenEdge = pointer.x < visibleFrame.midX ? .left : .right
        let halfHeight = restSize.height / 2
        let y = min(max(pointer.y, visibleFrame.minY + halfHeight), visibleFrame.maxY - halfHeight)
        let fraction = Double((visibleFrame.maxY - y) / visibleFrame.height)
        return DotPosition(edge: edge, verticalFraction: fraction)
    }

    private static func rank(_ presentation: DotPresentation) -> Int {
        switch presentation {
        case .rest: return 0
        case .pill: return 1
        case .panel: return 2
        }
    }
}
```

`contentAnimationDuration` stays only until Task 7 replaces its single use in `DotContentView`.

`Sources/LaunchdotUI/Views/ChromeInsets+SwiftUI.swift`:

```swift
import SwiftUI

extension ChromeInsets {
    func edgeInsets(edge: ScreenEdge) -> EdgeInsets {
        EdgeInsets(
            top: vertical,
            leading: edge == .right ? innerSide : screenSide,
            bottom: vertical,
            trailing: edge == .right ? screenSide : innerSide
        )
    }
}
```

In `Sources/LaunchdotUI/Dot/DotPanel.swift`, replace `DotRootView` with:

```swift
final class DotRootView: NSView {
    var onPointerEntered: () -> Void = {}
    var onPointerExited: () -> Void = {}
    var hoverRect: CGRect = .zero {
        didSet {
            if hoverRect != oldValue {
                updateTrackingAreas()
            }
        }
    }
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea {
            removeTrackingArea(hoverArea)
        }
        let area = NSTrackingArea(
            rect: hoverRect,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onPointerEntered()
    }

    override func mouseExited(with event: NSEvent) {
        onPointerExited()
    }
}
```

In `Sources/LaunchdotUI/DotPanelController.swift`, replace `placeFrame()` with:

```swift
    private func placeFrame() {
        guard let screen = currentScreen else { return }
        let frame = DotLayout.frame(presentation: windowPresentation, position: position, visibleFrame: screen.visibleFrame)
        panel.setFrame(frame, display: false)
        rootView.hoverRect = DotLayout.contentRect(presentation: windowPresentation, edge: position.edge, windowSize: frame.size)
    }
```

and, in `dragEnded()`, replace `let pointerInside = panel.frame.contains(NSEvent.mouseLocation)` with:

```swift
        let pointerInside = currentScreen.map {
            DotLayout.contentFrame(presentation: windowPresentation, position: position, visibleFrame: $0.visibleFrame)
                .contains(NSEvent.mouseLocation)
        } ?? false
```

Still in `DotPanelController.swift`, add the stored property `private var shadowClickMonitor: Any?` after `private var outsideClickMonitor: Any?`, and replace `updateOutsideClickMonitor()` with:

```swift
    private func updateOutsideClickMonitor() {
        if model.presentation == .panel {
            guard outsideClickMonitor == nil else { return }
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.handle(.panelDismissed) }
            }
            shadowClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                let location = event.locationInWindow
                let windowNumber = event.windowNumber
                let swallowed = MainActor.assumeIsolated {
                    self?.dismissIfShadowClick(at: location, windowNumber: windowNumber) ?? false
                }
                return swallowed ? nil : event
            }
        } else {
            if let monitor = outsideClickMonitor {
                NSEvent.removeMonitor(monitor)
                outsideClickMonitor = nil
            }
            if let monitor = shadowClickMonitor {
                NSEvent.removeMonitor(monitor)
                shadowClickMonitor = nil
            }
        }
    }

    private func dismissIfShadowClick(at location: CGPoint, windowNumber: Int) -> Bool {
        guard windowNumber == panel.windowNumber,
              DotLayout.isInShadowRoom(location, presentation: windowPresentation, edge: position.edge, windowSize: panel.frame.size) else {
            return false
        }
        model.handle(.panelDismissed)
        return true
    }
```

In `Sources/LaunchdotUI/Views/DotContentView.swift`, pad each child by its own shadow room. In the `.pill` case, insert `.padding(DotLayout.insets(for: .pill).edgeInsets(edge: model.edge))` right after `PillView(model: model)`. In `panel`, insert `.padding(DotLayout.insets(for: .panel).edgeInsets(edge: model.edge))` right after the `.frame(width: DotLayout.panelSize.width, height: DotLayout.panelSize.height)` line.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter DotLayoutTests` then `swift test`
Expected: 16 tests, 0 failures; the whole suite ends with `0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI/Dot/DotLayout.swift Sources/LaunchdotUI/Dot/DotPanel.swift Sources/LaunchdotUI/DotPanelController.swift Sources/LaunchdotUI/Views/ChromeInsets+SwiftUI.swift Sources/LaunchdotUI/Views/DotContentView.swift Tests/LaunchdotUITests/DotLayoutTests.swift
git commit -m "feat(ui): size the dot, pill and panel to the product board with shadow room"
```

---

### Task 7: Dot and pill restyled, with springs, press feedback and reduce motion

The dot and pill get the Product board look through shared design-system components: a chrome surface, a button style with press feedback, a count badge and chrome transitions. They never use inline styles. Presentation changes animate with the spring that `MotionPolicy` picks for the change. The system reduce-motion setting is observed through `NSWorkspace` notifications (event-driven, never polled) and injected into `DotPanelController` by its initializer.

**Files:**
- Create: `Sources/LaunchdotUI/Theme/ReduceMotionSource.swift`
- Create: `Sources/LaunchdotUI/Theme/Components/ChromeButtonStyle.swift`
- Create: `Sources/LaunchdotUI/Theme/Components/ChromeSurface.swift`
- Create: `Sources/LaunchdotUI/Theme/Components/CountBadge.swift`
- Create: `Sources/LaunchdotUI/Theme/Components/ChromeTransition.swift`
- Create: `Sources/LaunchdotUI/PanelHeader.swift`
- Modify: `Sources/LaunchdotUI/AppModel.swift`
- Modify: `Sources/LaunchdotUI/Dot/DotLayout.swift`
- Modify: `Sources/LaunchdotUI/DotPanelController.swift`
- Modify: `Sources/LaunchdotUI/Views/DotContentView.swift`
- Modify: `Sources/LaunchdotUI/Views/PillView.swift`
- Modify: `Sources/LaunchdotUI/Views/RestDotView.swift`
- Test: `Tests/LaunchdotUITests/ChromeMotionTests.swift`
- Test: `Tests/LaunchdotUITests/PanelHeaderTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotUITests/ChromeMotionTests.swift`:

```swift
import XCTest
@testable import LaunchdotUI

final class ChromeMotionTests: XCTestCase {
    func testPressShrinksAndBrightensTheControl() {
        let feedback = PressFeedback.resolve(isPressed: true, isHovering: true, reduceMotion: false)
        XCTAssertEqual(feedback, PressFeedback(scale: PressFeedback.pressedScale, brightness: PressFeedback.pressedBrightness))
    }

    func testPressUnderReduceMotionOnlyBrightens() {
        let feedback = PressFeedback.resolve(isPressed: true, isHovering: false, reduceMotion: true)
        XCTAssertEqual(feedback.scale, 1)
        XCTAssertEqual(feedback.brightness, PressFeedback.pressedBrightness)
    }

    func testHoverBrightensSlightly() {
        XCTAssertEqual(
            PressFeedback.resolve(isPressed: false, isHovering: true, reduceMotion: false),
            PressFeedback(scale: 1, brightness: PressFeedback.hoverBrightness)
        )
    }

    func testRestingControlIsUntouched() {
        XCTAssertEqual(PressFeedback.resolve(isPressed: false, isHovering: false, reduceMotion: false), PressFeedback(scale: 1, brightness: 0))
    }

    func testChromeScalesFromTheEdge() {
        XCTAssertEqual(ChromeTransition.kind(for: .rest, reduceMotion: false), .scaleAndFade(ChromeScale.rest))
        XCTAssertEqual(ChromeTransition.kind(for: .pill, reduceMotion: false), .scaleAndFade(ChromeScale.pill))
        XCTAssertEqual(ChromeTransition.hiddenPanelScale(reduceMotion: false), ChromeScale.panel)
        XCTAssertEqual(ChromeTransition.rowKind(reduceMotion: false), .scaleAndFade(ChromeScale.row))
    }

    func testReduceMotionTransitionsOnlyFade() {
        for presentation in [DotPresentation.rest, .pill, .panel] {
            XCTAssertEqual(ChromeTransition.kind(for: presentation, reduceMotion: true), .fade)
        }
        XCTAssertEqual(ChromeTransition.rowKind(reduceMotion: true), .fade)
        XCTAssertEqual(ChromeTransition.hiddenPanelScale(reduceMotion: true), 1)
    }
}
```

`Tests/LaunchdotUITests/PanelHeaderTests.swift`:

```swift
import XCTest
@testable import LaunchdotUI

final class PanelHeaderTests: XCTestCase {
    func testTitleIsTheSelectedProject() {
        XCTAssertEqual(PanelHeader.title(projectName: "isa-atende"), "isa-atende")
    }

    func testTitleFallsBackToTheWordmark() {
        XCTAssertEqual(PanelHeader.title(projectName: nil), "launchdot")
        XCTAssertEqual(PanelHeader.title(projectName: ""), "launchdot")
    }

    func testSessionCountReadsLikeTheProductBoard() {
        XCTAssertEqual(PanelHeader.sessionCount(0), "No sessions")
        XCTAssertEqual(PanelHeader.sessionCount(1), "1 session")
        XCTAssertEqual(PanelHeader.sessionCount(2), "2 sessions")
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter ChromeMotionTests` and `swift test --filter PanelHeaderTests`
Expected: build failure, `cannot find 'PressFeedback' in scope` and `cannot find 'PanelHeader' in scope`.

- [ ] **Step 3: Implement the components**

`Sources/LaunchdotUI/Theme/Components/ChromeTransition.swift`:

```swift
import SwiftUI

public enum ChromeScale {
    public static let rest: CGFloat = 0.8
    public static let pill: CGFloat = 0.94
    public static let panel: CGFloat = 0.96
    public static let row: CGFloat = 0.98
}

public enum ChromeTransitionKind: Equatable, Sendable {
    case scaleAndFade(CGFloat)
    case fade
}

public enum ChromeTransition {
    public static func kind(for presentation: DotPresentation, reduceMotion: Bool) -> ChromeTransitionKind {
        guard !reduceMotion else { return .fade }
        switch presentation {
        case .rest: return .scaleAndFade(ChromeScale.rest)
        case .pill: return .scaleAndFade(ChromeScale.pill)
        case .panel: return .scaleAndFade(ChromeScale.panel)
        }
    }

    public static func rowKind(reduceMotion: Bool) -> ChromeTransitionKind {
        reduceMotion ? .fade : .scaleAndFade(ChromeScale.row)
    }

    public static func hiddenPanelScale(reduceMotion: Bool) -> CGFloat {
        reduceMotion ? 1 : ChromeScale.panel
    }
}

extension AnyTransition {
    static func chrome(_ kind: ChromeTransitionKind, anchor: UnitPoint) -> AnyTransition {
        switch kind {
        case .fade:
            return .opacity
        case .scaleAndFade(let scale):
            return .opacity.combined(with: .scale(scale: scale, anchor: anchor))
        }
    }
}
```

`Sources/LaunchdotUI/Theme/Components/ChromeButtonStyle.swift`:

```swift
import SwiftUI

public struct PressFeedback: Equatable, Sendable {
    public static let pressedScale: CGFloat = 0.92
    public static let pressedBrightness = 0.08
    public static let hoverBrightness = 0.04

    public let scale: CGFloat
    public let brightness: Double

    public static func resolve(isPressed: Bool, isHovering: Bool, reduceMotion: Bool) -> PressFeedback {
        let brightness = isPressed ? pressedBrightness : (isHovering ? hoverBrightness : 0)
        return PressFeedback(scale: isPressed && !reduceMotion ? pressedScale : 1, brightness: brightness)
    }
}

public enum ChromeButtonRole: Sendable {
    case control
    case primary
    case quiet

    var fill: HexColor {
        switch self {
        case .control: return SurfacePalette.control
        case .primary: return Palette.moonlight
        case .quiet: return SurfacePalette.row
        }
    }

    var foreground: HexColor {
        switch self {
        case .control: return Palette.moonlight
        case .primary: return Palette.night
        case .quiet: return Palette.muted
        }
    }
}

public enum ChromeButtonShape: Sendable {
    case icon
    case compact
    case wide

    var radius: CGFloat {
        switch self {
        case .icon: return Radius.control
        case .compact: return Radius.compactControl
        case .wide: return Radius.primaryButton
        }
    }

    var side: CGFloat? {
        switch self {
        case .icon: return ChromeMetrics.controlSide
        case .compact: return ChromeMetrics.compactControlSide
        case .wide: return nil
        }
    }

    var height: CGFloat {
        side ?? ChromeMetrics.primaryButtonHeight
    }
}

struct ChromeButtonStyle: ButtonStyle {
    let role: ChromeButtonRole
    let shape: ChromeButtonShape

    func makeBody(configuration: Configuration) -> some View {
        ChromeButtonBody(configuration: configuration, role: role, shape: shape)
    }
}

extension ButtonStyle where Self == ChromeButtonStyle {
    static func chrome(_ role: ChromeButtonRole, shape: ChromeButtonShape = .icon) -> ChromeButtonStyle {
        ChromeButtonStyle(role: role, shape: shape)
    }
}

private struct ChromeButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let role: ChromeButtonRole
    let shape: ChromeButtonShape

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    private var outline: RoundedRectangle {
        RoundedRectangle(cornerRadius: shape.radius, style: .continuous)
    }

    var body: some View {
        let feedback = PressFeedback.resolve(isPressed: configuration.isPressed, isHovering: isHovering && isEnabled, reduceMotion: reduceMotion)
        configuration.label
            .foregroundStyle(role.foreground.color)
            .frame(width: shape.side, height: shape.height)
            .frame(maxWidth: shape == .wide ? .infinity : nil)
            .background(outline.fill(role.fill.color))
            .contentShape(outline)
            .brightness(feedback.brightness)
            .scaleEffect(feedback.scale)
            .opacity(isEnabled ? 1 : ChromeMetrics.disabledOpacity)
            .animation(MotionPolicy.treatment(for: .press, reduceMotion: reduceMotion).animation, value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}
```

`Sources/LaunchdotUI/Theme/Components/ChromeSurface.swift`:

```swift
import SwiftUI

struct ChromeSurface<SurfaceShape: Shape>: ViewModifier {
    let shape: SurfaceShape
    let opacity: Double
    let shadow: ShadowToken
    let openEdge: ScreenEdge?

    func body(content: Content) -> some View {
        content
            .background(shape.fill(SurfacePalette.chrome.color(opacity: opacity)))
            .clipShape(shape)
            .overlay(border)
            .compositingGroup()
            .shadow(color: Palette.shadow.color(opacity: shadow.opacity), radius: shadow.swiftUIRadius, x: 0, y: shadow.offsetY)
    }

    @ViewBuilder
    private var border: some View {
        let stroke = shape.stroke(SurfacePalette.chromeBorder.color, lineWidth: ChromeMetrics.borderWidth)
        switch openEdge {
        case .right?:
            stroke.padding(.trailing, -ChromeMetrics.borderWidth)
        case .left?:
            stroke.padding(.leading, -ChromeMetrics.borderWidth)
        case nil:
            stroke
        }
    }
}

extension View {
    func chromeSurface<SurfaceShape: Shape>(
        _ shape: SurfaceShape,
        opacity: Double,
        shadow: ShadowToken,
        openEdge: ScreenEdge? = nil
    ) -> some View {
        modifier(ChromeSurface(shape: shape, opacity: opacity, shadow: shadow, openEdge: openEdge))
    }
}
```

`Sources/LaunchdotUI/Theme/Components/CountBadge.swift`:

```swift
import SwiftUI

struct CountBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(Typography.font(.badge))
            .foregroundStyle(Palette.night.color)
            .padding(.horizontal, ChromeMetrics.badgeHorizontalPadding)
            .frame(minWidth: ChromeMetrics.badgeHeight, minHeight: ChromeMetrics.badgeHeight)
            .background(Capsule().fill(Palette.moonlight.color))
            .accessibilityLabel(PanelHeader.sessionCount(count))
    }
}
```

`Sources/LaunchdotUI/PanelHeader.swift` (the badge's accessibility label now, the panel header in Task 8):

```swift
public enum PanelHeader {
    public static let fallbackTitle = "launchdot"

    public static func title(projectName: String?) -> String {
        guard let projectName, !projectName.isEmpty else { return fallbackTitle }
        return projectName
    }

    public static func sessionCount(_ count: Int) -> String {
        switch count {
        case 0: return "No sessions"
        case 1: return "1 session"
        default: return "\(count) sessions"
        }
    }
}
```

`Sources/LaunchdotUI/Theme/ReduceMotionSource.swift`:

```swift
import AppKit

@MainActor
public protocol ReduceMotionSource: AnyObject {
    var isReduced: Bool { get }
    func observe(_ onChange: @escaping @MainActor (Bool) -> Void)
}

@MainActor
public final class WorkspaceReduceMotionSource: ReduceMotionSource {
    private let workspace: NSWorkspace
    private var observer: NSObjectProtocol?

    public init(workspace: NSWorkspace) {
        self.workspace = workspace
    }

    public var isReduced: Bool {
        workspace.accessibilityDisplayShouldReduceMotion
    }

    public func observe(_ onChange: @escaping @MainActor (Bool) -> Void) {
        if let observer {
            workspace.notificationCenter.removeObserver(observer)
        }
        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                onChange(self.isReduced)
            }
        }
    }
}
```

- [ ] **Step 4: Wire the components into the model, the controller and the views**

In `Sources/LaunchdotUI/AppModel.swift`, replace `public var presentation: DotPresentation = .rest` with:

```swift
    public var presentation: DotPresentation = .rest {
        didSet {
            presentationMotion = MotionIntent.presentationChange(from: oldValue, to: presentation)
        }
    }
    public private(set) var presentationMotion: MotionIntent = .collapse
```

In `Sources/LaunchdotUI/Dot/DotLayout.swift`, delete `public static let contentAnimationDuration: TimeInterval = 0.15`.

In `Sources/LaunchdotUI/DotPanelController.swift`:
- add the stored property `private let reduceMotion: any ReduceMotionSource` after `private let screens: any ScreenProviding`;
- replace both initializers with:

```swift
    public convenience init(model: AppModel) {
        self.init(model: model, screens: SystemScreenProvider(), reduceMotion: WorkspaceReduceMotionSource(workspace: .shared))
    }

    init(model: AppModel, screens: any ScreenProviding, reduceMotion: any ReduceMotionSource) {
        self.model = model
        self.screens = screens
        self.reduceMotion = reduceMotion
    }
```

- in `show()`, call `observeReduceMotion()` right after `installModelHooks()`, and add:

```swift
    private func observeReduceMotion() {
        model.reduceMotion = reduceMotion.isReduced
        reduceMotion.observe { [weak self] reduced in
            self?.model.reduceMotion = reduced
        }
    }
```

`Sources/LaunchdotUI/Views/DotContentView.swift` (the `dotDrag` extension at the bottom stays as it is):

```swift
import SwiftUI

struct DotContentView: View {
    let model: AppModel

    private var alignment: Alignment {
        model.edge == .right ? .trailing : .leading
    }

    private var anchor: UnitPoint {
        model.edge == .right ? .trailing : .leading
    }

    private var isPanelVisible: Bool {
        model.presentation == .panel
    }

    private var presentationAnimation: Animation? {
        MotionPolicy.treatment(for: model.presentationMotion, reduceMotion: model.reduceMotion).animation
    }

    var body: some View {
        Color.clear
            .overlay(alignment: alignment) { dot }
            .overlay(alignment: alignment) { panel }
            .animation(presentationAnimation, value: model.presentation)
            .installDropTarget(model: model)
    }

    @ViewBuilder
    private var dot: some View {
        switch model.presentation {
        case .rest:
            RestDotView(model: model)
                .transition(.chrome(ChromeTransition.kind(for: .rest, reduceMotion: model.reduceMotion), anchor: anchor))
        case .pill:
            PillView(model: model)
                .padding(DotLayout.insets(for: .pill).edgeInsets(edge: model.edge))
                .transition(.chrome(ChromeTransition.kind(for: .pill, reduceMotion: model.reduceMotion), anchor: anchor))
        case .panel:
            EmptyView()
        }
    }

    @ViewBuilder
    private var panel: some View {
        if model.isPanelMounted || isPanelVisible {
            PanelView(model: model)
                .frame(width: DotLayout.panelSize.width, height: DotLayout.panelSize.height)
                .scaleEffect(isPanelVisible ? 1 : ChromeTransition.hiddenPanelScale(reduceMotion: model.reduceMotion), anchor: anchor)
                .opacity(isPanelVisible ? 1 : 0)
                .padding(DotLayout.insets(for: .panel).edgeInsets(edge: model.edge))
                .allowsHitTesting(isPanelVisible)
                .accessibilityHidden(!isPanelVisible)
        }
    }
}
```

`Sources/LaunchdotUI/Views/PillView.swift`:

```swift
import SwiftUI

enum PillSymbol: String {
    case reload = "bolt"
    case restart = "arrow.clockwise"
    case stop = "stop.fill"
    case run = "play.fill"

    var label: String {
        switch self {
        case .reload: return "Hot reload"
        case .restart: return "Hot restart"
        case .stop: return "Stop"
        case .run: return "Run last"
        }
    }
}

struct PillIconButton: View {
    let symbol: PillSymbol
    let enabled: Bool
    var role: ChromeButtonRole = .control
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol.rawValue)
                .font(Typography.font(.pillTitle))
        }
        .buttonStyle(.chrome(role))
        .disabled(!enabled)
        .help(symbol.label)
        .accessibilityLabel(symbol.label)
    }
}

struct PillView: View {
    let model: AppModel

    private var content: PillContent {
        model.pillContent
    }

    private var shape: UnevenRoundedRectangle {
        let radius = Radius.pill
        if model.edge == .right {
            return UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: radius, bottomTrailingRadius: 0, topTrailingRadius: 0, style: .continuous)
        }
        return UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: radius, topTrailingRadius: radius, style: .continuous)
    }

    var body: some View {
        HStack(spacing: ChromeMetrics.pillSpacing) {
            label
            controls
        }
        .padding(.leading, model.edge == .right ? ChromeMetrics.pillInnerPadding : ChromeMetrics.pillEdgePadding)
        .padding(.trailing, model.edge == .right ? ChromeMetrics.pillEdgePadding : ChromeMetrics.pillInnerPadding)
        .frame(width: DotLayout.pillSize.width, height: DotLayout.pillSize.height)
        .chromeSurface(shape, opacity: SurfaceOpacity.pill, shadow: .pill, openEdge: model.edge)
    }

    private var label: some View {
        HStack(spacing: ChromeMetrics.pillSpacing) {
            MoonView(phase: model.moonPhase, motion: model.moonMotion(highlighted: true))
                .frame(width: ChromeMetrics.pillMoonSide, height: ChromeMetrics.pillMoonSide)
            Text(content.title)
                .font(Typography.font(.pillTitle))
                .foregroundStyle(Palette.moonlight.color)
                .lineLimit(1)
                .truncationMode(.tail)
            if let reloadText = content.reloadText {
                Text(reloadText)
                    .font(Typography.font(.metric))
                    .foregroundStyle(Palette.muted.color)
                    .contentTransition(.numericText())
                    .animation(MotionPolicy.treatment(for: .valueChange, reduceMotion: model.reduceMotion).animation, value: reloadText)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { model.handle(.clicked) }
        .dotDrag(model)
    }

    private var controls: some View {
        HStack(spacing: ChromeMetrics.pillSpacing) {
            if content.mode == .session {
                PillIconButton(symbol: .reload, enabled: content.canReload) {
                    Task { await model.reloadActive() }
                }
                PillIconButton(symbol: .restart, enabled: content.canReload) {
                    Task { await model.restartActive() }
                }
                PillIconButton(symbol: .stop, enabled: content.canStop) {
                    Task { await model.stopActive() }
                }
            }
            if content.showsRun {
                PillIconButton(symbol: .run, enabled: true, role: .primary) {
                    Task { await model.runLast() }
                }
            }
        }
    }
}
```

`Sources/LaunchdotUI/Views/RestDotView.swift`:

```swift
import SwiftUI

struct RestDotView: View {
    let model: AppModel

    private var alignment: Alignment {
        model.edge == .right ? .trailing : .leading
    }

    private var overshoot: CGFloat {
        let half = DotLayout.dotDiameter / 2
        return model.edge == .right ? half : -half
    }

    private var sessionCount: Int {
        model.sessions.sessions.count
    }

    var body: some View {
        ZStack(alignment: alignment) {
            MoonView(phase: model.moonPhase, motion: model.moonMotion(highlighted: false))
                .frame(width: DotLayout.dotDiameter, height: DotLayout.dotDiameter)
                .offset(x: overshoot)
            if sessionCount > 1 {
                CountBadge(count: sessionCount)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.edge == .right ? .topLeading : .topTrailing)
                    .transition(.chrome(ChromeTransition.kind(for: .rest, reduceMotion: model.reduceMotion), anchor: .center))
            }
        }
        .frame(width: DotLayout.restSize.width, height: DotLayout.restSize.height, alignment: alignment)
        .contentShape(Rectangle())
        .onTapGesture { model.handle(.clicked) }
        .dotDrag(model)
    }
}
```

`RunSectionView` still uses `PillSymbol.run.rawValue`; that keeps compiling.

- [ ] **Step 5: Run the tests to verify they pass**

Run: `swift test --filter ChromeMotionTests` then `swift test --filter PanelHeaderTests` then `swift test` then `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' build`
Expected: 6 and 3 tests, 0 failures; the whole suite ends with `0 failures`; `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotUI/Theme/ReduceMotionSource.swift Sources/LaunchdotUI/Theme/Components Sources/LaunchdotUI/PanelHeader.swift Tests/LaunchdotUITests/PanelHeaderTests.swift Sources/LaunchdotUI/AppModel.swift Sources/LaunchdotUI/Dot/DotLayout.swift Sources/LaunchdotUI/DotPanelController.swift Sources/LaunchdotUI/Views/DotContentView.swift Sources/LaunchdotUI/Views/PillView.swift Sources/LaunchdotUI/Views/RestDotView.swift Tests/LaunchdotUITests/ChromeMotionTests.swift
git commit -m "feat(ui): restyle the dot and pill with springs and press feedback"
```

---

### Task 8: Panel, session rows and log restyled to the Product board

The panel gets the Product board surface, a header (project in Space Grotesk 600 17 and the session count), stacked pickers with Target and Device side by side, and a Moonlight Run button. Session rows become `#1F242B` cards with the phase glyph drawn from `MoonStyle`/`MoonGeometry`, so there is one moon everywhere. They animate in and out with the row spring. `SessionPalette` and `SessionStatusGlyph` go away. A lint test makes literals in the dot and panel views a test failure from now on. The Settings window stays a native macOS window and is out of scope.

**Files:**
- Create: `Sources/LaunchdotUI/Moon/MoonGlyphView.swift`
- Delete: `Sources/LaunchdotUI/Sessions/SessionStatusGlyph.swift`
- Modify: `Sources/LaunchdotUI/PanelView.swift`
- Modify: `Sources/LaunchdotUI/Views/RunSectionView.swift`
- Modify: `Sources/LaunchdotUI/Sessions/SessionsSectionView.swift`
- Modify: `Sources/LaunchdotUI/Log/LogSectionView.swift`
- Modify: `Sources/LaunchdotUI/Log/LogTextView.swift`
- Modify: `Sources/LaunchdotUI/Processes/*.swift` (`.secondary` only)
- Test: `Tests/LaunchdotUITests/IdentityLintTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotUITests/IdentityLintTests.swift`:

```swift
import XCTest

final class IdentityLintTests: XCTestCase {
    private static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Sources/LaunchdotUI")

    private static let forbidden = [
        ".system(size:",
        ".foregroundStyle(.secondary)",
        "SessionPalette",
        "Color(.sRGB",
        "NSColor(srgbRed",
        "NSColor(red:"
    ]

    static let identityScopes = ["Views", "Sessions", "Log", "Processes", "Moon", "PanelView.swift"]

    private func swiftFiles(in scopes: [String]) throws -> [URL] {
        try scopes.flatMap { scope -> [URL] in
            let url = Self.sources.appendingPathComponent(scope)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return [] }
            guard isDirectory.boolValue else { return [url] }
            return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "swift" }
        }
    }

    func violations(in scopes: [String]) throws -> [String] {
        try swiftFiles(in: scopes).flatMap { file -> [String] in
            let text = try String(contentsOf: file, encoding: .utf8)
            return Self.forbidden.filter { text.contains($0) }.map { "\(file.lastPathComponent): \($0)" }
        }
        .sorted()
    }

    func testDotAndPanelViewsUseIdentityTokens() throws {
        XCTAssertEqual(try violations(in: Self.identityScopes), [])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter IdentityLintTests`
Expected: 1 failure listing `LogSectionView.swift`, `LogTextView.swift`, `Processes` files, `RunSectionView.swift`, `SessionStatusGlyph.swift` and `SessionsSectionView.swift`.

- [ ] **Step 3: Implement the shared glyph and restyle the panel**

`Sources/LaunchdotUI/Moon/MoonGlyphView.swift`:

```swift
import SwiftUI

struct MoonGlyphView: View {
    let phase: MoonPhase
    let label: String
    var size: CGFloat = ChromeMetrics.rowMoonSide

    var body: some View {
        Canvas { context, canvasSize in
            let style = MoonStyle.resolve(phase)
            let outer = min(canvasSize.width, canvasSize.height) / 2
            let rimWidth = MoonGeometry.rimWidth(radius: outer)
            let radius = outer - rimWidth / 2
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let disc = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(disc, with: .color(style.disk.fill.color))
            context.fill(
                Path(MoonGeometry.litPath(illumination: style.illumination, radius: radius, center: center)),
                with: .color(style.tone.color.color)
            )
            if style.craters != .none {
                context.fill(
                    Path(MoonGeometry.craterPath(style.craters, radius: radius, center: center, yAxis: .down)),
                    with: .color(style.craters.color.color(opacity: Double(style.craters.opacity)))
                )
            }
            if let rim = style.disk.rim {
                context.stroke(disc, with: .color(rim.color), lineWidth: rimWidth)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(label)
    }
}
```

```bash
git rm Sources/LaunchdotUI/Sessions/SessionStatusGlyph.swift
```

`Sources/LaunchdotUI/PanelView.swift` (`PanelSection` stays as it is; replace `PanelView`):

```swift
public struct PanelView: View {
    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
    }

    private var selectedProjectName: String? {
        model.projects.first { $0.id == model.selection.projectID }?.project.name
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: ChromeMetrics.panelSpacing) {
                    header
                    ForEach(PanelSection.allCases, id: \.self) { section in
                        sectionView(section)
                    }
                }
                .padding(ChromeMetrics.panelPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
        .font(Typography.font(.body))
        .foregroundStyle(Palette.moonlight.color)
        .chromeSurface(shape, opacity: SurfaceOpacity.panel, shadow: .panel)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: ChromeMetrics.inlineSpacing) {
            Text(PanelHeader.title(projectName: selectedProjectName))
                .font(Typography.font(.panelTitle))
                .foregroundStyle(Palette.moonlight.color)
                .lineLimit(1)
            Spacer(minLength: ChromeMetrics.inlineSpacing)
            Text(PanelHeader.sessionCount(model.sessions.sessions.count))
                .font(Typography.font(.label))
                .foregroundStyle(Palette.muted.color)
                .contentTransition(.numericText())
                .animation(MotionPolicy.treatment(for: .valueChange, reduceMotion: model.reduceMotion).animation, value: model.sessions.sessions.count)
        }
    }

    @ViewBuilder
    private func sectionView(_ section: PanelSection) -> some View {
        switch section {
        case .run:
            RunSectionView(model: model)
        case .sessions:
            SessionsSectionView(model: model)
        case .devices:
            DevicesSectionView(model: model)
        case .processes:
            ProcessesSectionView(model: model)
        case .log:
            LogSectionView(model: model)
        }
    }

    private var footer: some View {
        HStack(spacing: ChromeMetrics.panelSpacing) {
            Button("Settings…") {
                NotificationCenter.default.post(name: .launchdotOpenSettings, object: nil)
            }
            .buttonStyle(.plain)
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
        }
        .font(Typography.font(.label))
        .foregroundStyle(Palette.muted.color)
        .padding(.horizontal, ChromeMetrics.panelPadding)
        .frame(height: ChromeMetrics.footerHeight)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.line.color).frame(height: ChromeMetrics.borderWidth)
        }
    }
}
```

`Sources/LaunchdotUI/Views/RunSectionView.swift`:

```swift
import SwiftUI

enum PanelSymbol: String {
    case chooser = "chevron.up.chevron.down"
}

struct PickerOption: Identifiable, Hashable {
    let id: String
    let label: String
}

struct PickerField: View {
    let title: String
    let options: [PickerOption]
    let selectedID: String?
    let onSelect: (String) -> Void
    var onOpen: () -> Void = {}

    private var selectedLabel: String {
        options.first { $0.id == selectedID }?.label ?? "None"
    }

    private var fieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ChromeMetrics.fieldLabelSpacing) {
            Text(title)
                .font(Typography.font(.label))
                .foregroundStyle(Palette.muted.color)
            Menu {
                ForEach(options) { option in
                    Button(option.label) { onSelect(option.id) }
                }
            } label: {
                HStack(spacing: ChromeMetrics.inlineSpacing) {
                    Text(selectedLabel)
                        .font(Typography.font(.body))
                        .foregroundStyle(Palette.moonlight.color)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: PanelSymbol.chooser.rawValue)
                        .font(Typography.font(.label))
                        .foregroundStyle(Palette.muted.color)
                }
                .padding(.horizontal, ChromeMetrics.fieldHorizontalPadding)
                .frame(height: ChromeMetrics.fieldHeight)
                .background(fieldShape.fill(SurfacePalette.control.color))
                .overlay(fieldShape.stroke(SurfacePalette.controlBorder.color, lineWidth: ChromeMetrics.borderWidth))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .simultaneousGesture(TapGesture().onEnded { onOpen() })
        }
    }
}

struct RunSectionView: View {
    let model: AppModel

    private var targetOptions: [PickerOption] {
        let project = model.projects.first { $0.id == model.selection.projectID }
        return (project?.targets ?? []).map { PickerOption(id: $0.name, label: $0.name) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ChromeMetrics.panelSpacing) {
            if model.projects.isEmpty {
                Text("No projects found yet. Add a scan root in Settings.")
                    .font(Typography.font(.label))
                    .foregroundStyle(Palette.muted.color)
            } else {
                PickerField(
                    title: "Project",
                    options: model.projects.map { PickerOption(id: $0.id, label: $0.project.name) },
                    selectedID: model.selection.projectID,
                    onSelect: model.selectProject
                )
                HStack(alignment: .top, spacing: ChromeMetrics.inlineSpacing) {
                    PickerField(
                        title: "Target",
                        options: targetOptions,
                        selectedID: model.selection.targetName,
                        onSelect: model.selectTarget
                    )
                    .frame(maxWidth: .infinity)
                    PickerField(
                        title: "Device",
                        options: model.devices.map { PickerOption(id: $0.id, label: $0.name) },
                        selectedID: model.selection.deviceID,
                        onSelect: model.selectDevice,
                        onOpen: model.refreshRunDevices
                    )
                    .frame(maxWidth: .infinity)
                }
                if let failure = model.commandDeviceFailure {
                    Text(failure)
                        .font(Typography.font(.log))
                        .foregroundStyle(Palette.eclipse.color)
                        .lineLimit(2)
                }
            }
            runButton
            if let message = model.lastErrorMessage {
                Text(message)
                    .font(Typography.font(.log))
                    .foregroundStyle(Palette.eclipse.color)
                    .lineLimit(3)
            }
        }
        .onAppear { model.refreshRunDevices() }
    }

    private var runButton: some View {
        Button {
            Task { await model.runSelected() }
        } label: {
            Label("Run", systemImage: PillSymbol.run.rawValue)
                .font(Typography.font(.button))
        }
        .buttonStyle(.chrome(.primary, shape: .wide))
        .disabled(model.resolvedChoice == nil)
    }
}
```

`Sources/LaunchdotUI/Sessions/SessionsSectionView.swift`:

```swift
import LaunchdotCore
import SwiftUI

private enum RowAction {
    case reload
    case restart
    case stop
    case openLog
    case openURL
    case dismiss

    var symbol: String {
        switch self {
        case .reload: return "bolt"
        case .restart: return "arrow.clockwise"
        case .stop: return "stop.fill"
        case .openLog: return "doc.text"
        case .openURL: return "safari"
        case .dismiss: return "xmark"
        }
    }

    var help: String {
        switch self {
        case .reload: return "Hot reload"
        case .restart: return "Hot restart"
        case .stop: return "Stop"
        case .openLog: return "Open log in terminal"
        case .openURL: return "Open in browser"
        case .dismiss: return "Dismiss"
        }
    }
}

private extension RunStatus {
    var label: String {
        switch self {
        case .starting: return "Starting"
        case .building: return "Building"
        case .running: return "Running"
        case .reloading: return "Reloading"
        case .stopped: return "Stopped"
        case .failed: return "Failed"
        }
    }

    var isBuilding: Bool {
        self == .starting || self == .building
    }
}

@MainActor
public struct SessionsSectionView: View {
    private let model: AppModel
    @State private var actions: SessionActions

    public init(model: AppModel) {
        self.model = model
        _actions = State(initialValue: SessionActions(model: model))
    }

    public var body: some View {
        let sessions = model.sessions.sessions
        VStack(alignment: .leading, spacing: ChromeMetrics.rowSpacing) {
            if sessions.isEmpty {
                Text("No sessions running")
                    .font(Typography.font(.label))
                    .foregroundStyle(Palette.muted.color)
            } else {
                ForEach(SessionGrouping.projectsOfferingReloadAll(sessions)) { project in
                    Button("Reload all in \(project.name)") { actions.reloadAll(project) }
                        .buttonStyle(.borderless)
                        .font(Typography.font(.label))
                        .foregroundStyle(Palette.moonlight.color)
                }
                LazyVStack(spacing: ChromeMetrics.rowSpacing) {
                    ForEach(sessions) { session in
                        SessionRowView(model: model, session: session, isActive: model.activeSessionID == session.id, actions: actions)
                            .transition(.chrome(ChromeTransition.rowKind(reduceMotion: model.reduceMotion), anchor: .top))
                    }
                }
                .animation(MotionPolicy.treatment(for: .rowChange, reduceMotion: model.reduceMotion).animation, value: sessions.map(\.id))
            }
            if let error = actions.lastError {
                Text(error)
                    .font(Typography.font(.label))
                    .foregroundStyle(Palette.eclipse.color)
            }
        }
    }
}

private struct SessionRowView: View {
    let model: AppModel
    let session: RunSession
    let isActive: Bool
    let actions: SessionActions

    private var rowShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
    }

    private var phase: MoonPhase {
        MoonPhase.aggregate(samples: [MoonPhaseSample(status: session.status, progress: session.buildProgress)])
    }

    var body: some View {
        HStack(spacing: ChromeMetrics.rowGap) {
            MoonGlyphView(phase: phase, label: session.status.label)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(session.target.name) · \(session.device.name)")
                    .font(Typography.font(.body))
                    .foregroundStyle(Palette.moonlight.color)
                    .lineLimit(1)
                Text(session.project.name)
                    .font(Typography.font(.label))
                    .foregroundStyle(Palette.muted.color)
                    .lineLimit(1)
            }
            Spacer(minLength: ChromeMetrics.inlineSpacing)
            trailingStatus
            actionButtons
        }
        .padding(.horizontal, ChromeMetrics.rowHorizontalPadding)
        .padding(.vertical, ChromeMetrics.rowVerticalPadding)
        .background(rowShape.fill(SurfacePalette.row.color))
        .overlay(rowShape.stroke(Palette.moonlight.color(opacity: isActive ? SurfaceOpacity.activeRowStroke : 0), lineWidth: ChromeMetrics.borderWidth))
        .contentShape(rowShape)
        .onTapGesture { actions.select(session) }
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if session.status.isBuilding {
            Text(session.status.label.lowercased())
                .font(Typography.font(.rowMetric))
                .foregroundStyle(Palette.wax.color)
        } else if session.status.isLive {
            VStack(alignment: .trailing, spacing: 0) {
                Text(session.startedAt, style: .timer)
                    .font(Typography.font(.rowMetric))
                    .foregroundStyle(Palette.muted.color)
                SessionMemoryLabel(model: model, sessionID: session.id)
                if let lastReload = session.lastReload {
                    Text(ReloadText.describe(lastReload))
                        .font(Typography.font(.rowMetric))
                        .foregroundStyle(Palette.wax.color)
                        .contentTransition(.numericText())
                }
            }
        } else if session.status == .failed, let summary = session.failureSummary {
            Text(summary)
                .font(Typography.font(.label))
                .foregroundStyle(Palette.eclipse.color)
                .lineLimit(1)
        } else {
            Text(session.status.label)
                .font(Typography.font(.label))
                .foregroundStyle(Palette.muted.color)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 0) {
            button(.reload, enabled: session.status.canReload) { actions.reload(session) }
            button(.restart, enabled: session.status.canReload) { actions.restart(session) }
            button(.stop, enabled: session.status.isLive) { actions.stop(session) }
            button(.openLog, enabled: session.logFileURL != nil) { actions.openLog(session) }
            if session.webURL != nil {
                button(.openURL, enabled: true) { actions.openURL(session) }
            }
            if !session.status.isLive {
                button(.dismiss, enabled: true) { actions.dismiss(session) }
            }
        }
    }

    private func button(_ action: RowAction, enabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: action.symbol)
                .font(Typography.font(.label))
        }
        .buttonStyle(.chrome(.quiet, shape: .compact))
        .disabled(!enabled)
        .help(action.help)
        .accessibilityLabel(action.help)
    }
}
```

Log and Processes, mechanical replacements:

```bash
sed -i '' 's/\.foregroundStyle(\.secondary)/.foregroundStyle(Palette.muted.color)/g' Sources/LaunchdotUI/Processes/*.swift Sources/LaunchdotUI/Log/LogSectionView.swift
sed -i '' -e 's/\.font(\.system(size: 12))/.font(Typography.font(.label))/g' -e 's/\.font(\.system(size: 11))/.font(Typography.font(.log))/g' -e 's/SessionPalette\.eclipse/Palette.eclipse.color/g' -e 's/RoundedRectangle(cornerRadius: 6)/RoundedRectangle(cornerRadius: Radius.field, style: .continuous)/g' Sources/LaunchdotUI/Log/LogSectionView.swift
sed -i '' 's|NSColor(srgbRed: 0xB8 / 255, green: 0x32 / 255, blue: 0x2F / 255, alpha: 0.28)|Palette.eclipse.nsColor(alpha: SurfaceOpacity.logErrorBackground)|' Sources/LaunchdotUI/Log/LogTextView.swift
grep -rn -e '\.system(size:' -e '\.secondary' -e 'SessionPalette' -e 'NSColor(srgbRed' Sources/LaunchdotUI/Log Sources/LaunchdotUI/Processes Sources/LaunchdotUI/Sessions Sources/LaunchdotUI/Views
```

Expected: the last command prints nothing.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter IdentityLintTests` then `swift test` then `xcodebuild -scheme Launchdot -destination 'platform=macOS' build`
Expected: 1 test, 0 failures; the whole suite ends with `0 failures`; `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add -A Sources/LaunchdotUI/Moon/MoonGlyphView.swift Sources/LaunchdotUI/Sessions Sources/LaunchdotUI/PanelView.swift Sources/LaunchdotUI/Views/RunSectionView.swift Sources/LaunchdotUI/Log Sources/LaunchdotUI/Processes Tests/LaunchdotUITests/IdentityLintTests.swift
git commit -m "feat(ui): restyle the panel, session rows and log to the product board"
```

---

### Task 9: Menu bar half moon as a template image

Mark.html: at menu-bar size the squircle drops and only the half moon stays, as a template image. The idle glyph becomes a flat semicircle with no outline. Building is the brand crescent with a faint template rim, running is the full disc, and failed is a non-template eclipse disc with the blood rim. The shapes come from `MoonGeometry`, images are cached per glyph, and `StatusItemController` keeps redrawing only when the glyph changes.

**Files:**
- Modify: `Sources/LaunchdotUI/Chrome/MoonGlyph.swift`
- Modify: `Sources/LaunchdotUI/Chrome/MoonStatusImage.swift`
- Test: `Tests/LaunchdotUITests/MoonStatusImageTests.swift`
- Modify: `Tests/LaunchdotUITests/IdentityLintTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotUITests/MoonStatusImageTests.swift`:

```swift
import XCTest
import AppKit
@testable import LaunchdotUI

@MainActor
final class MoonStatusImageTests: XCTestCase {
    private func alpha(_ image: NSImage, x: Int, y: Int) throws -> CGFloat {
        let side = Int(MoonStatusImage.side)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(rep.colorAt(x: x, y: side - 1 - y)).alphaComponent
    }

    func testImagesFitTheStatusBar() {
        XCTAssertEqual(MoonStatusImage.image(for: .halfMoon).size, NSSize(width: 18, height: 18))
    }

    func testIdleIsTheHalfMoonAloneWithNoOutline() throws {
        let image = MoonStatusImage.image(for: .halfMoon)
        XCTAssertGreaterThan(try alpha(image, x: 8, y: 9), 0.9)
        XCTAssertEqual(try alpha(image, x: 15, y: 9), 0, accuracy: 0.01)
        XCTAssertEqual(try alpha(image, x: 3, y: 9), 0, accuracy: 0.01)
    }

    func testBuildingIsTheBrandCrescentLitOnTheRight() throws {
        let image = MoonStatusImage.image(for: .crescent)
        XCTAssertGreaterThan(try alpha(image, x: 15, y: 9), 0.9)
        XCTAssertLessThan(try alpha(image, x: 6, y: 9), 0.01)
    }

    func testOnlyTheAlertIsInColor() {
        XCTAssertTrue(MoonStatusImage.image(for: .halfMoon).isTemplate)
        XCTAssertTrue(MoonStatusImage.image(for: .crescent).isTemplate)
        XCTAssertTrue(MoonStatusImage.image(for: .disc).isTemplate)
        XCTAssertFalse(MoonStatusImage.image(for: .alert).isTemplate)
    }

    func testImagesAreCachedSoPhaseChangesDoNotRedraw() {
        XCTAssertTrue(MoonStatusImage.image(for: .disc) === MoonStatusImage.image(for: .disc))
    }

    func testEveryGlyphIsDescribedForVoiceOver() {
        for glyph in [MoonGlyph.halfMoon, .crescent, .disc, .alert] {
            XCTAssertFalse(MoonStatusImage.image(for: glyph).accessibilityDescription?.isEmpty ?? true)
        }
    }
}
```

In `Tests/LaunchdotUITests/IdentityLintTests.swift`, change `identityScopes` to:

```swift
    static let identityScopes = ["Views", "Sessions", "Log", "Processes", "Moon", "Chrome", "PanelView.swift"]
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter MoonStatusImageTests` and `swift test --filter IdentityLintTests`
Expected: `testIdleIsTheHalfMoonAloneWithNoOutline` fails (the outline circle and the half filled from x = 2 put alpha at x = 15 and x = 3), the cache and accessibility tests fail, and the lint lists `MoonStatusImage.swift: NSColor(red:`.

- [ ] **Step 3: Implement the glyph images**

`Sources/LaunchdotUI/Chrome/MoonGlyph.swift`:

```swift
enum MoonGlyph: Hashable {
    case halfMoon
    case crescent
    case disc
    case alert

    init(phase: MoonPhase) {
        switch phase {
        case .new: self = .halfMoon
        case .waxing: self = .crescent
        case .full: self = .disc
        case .blood: self = .alert
        }
    }

    var isTemplate: Bool {
        self != .alert
    }

    var accessibilityLabel: String {
        switch self {
        case .halfMoon: return "Launchdot: idle"
        case .crescent: return "Launchdot: building"
        case .disc: return "Launchdot: running"
        case .alert: return "Launchdot: failed"
        }
    }
}
```

`Sources/LaunchdotUI/Chrome/MoonStatusImage.swift`:

```swift
import AppKit

@MainActor
enum MoonStatusImage {
    static let side: CGFloat = 18
    static let moonRadius: CGFloat = 8
    static let templateRimAlpha: CGFloat = 0.35
    private static var cache: [MoonGlyph: NSImage] = [:]

    static func image(for glyph: MoonGlyph) -> NSImage {
        if let cached = cache[glyph] {
            return cached
        }
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return true }
            draw(glyph, in: rect, context: context)
            return true
        }
        image.isTemplate = glyph.isTemplate
        image.accessibilityDescription = glyph.accessibilityLabel
        cache[glyph] = image
        return image
    }

    private static func draw(_ glyph: MoonGlyph, in rect: CGRect, context: CGContext) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let disc = CGRect(x: center.x - moonRadius, y: center.y - moonRadius, width: moonRadius * 2, height: moonRadius * 2)
        let rimWidth = MoonGeometry.rimWidth(radius: moonRadius)
        let ink = Palette.night
        switch glyph {
        case .halfMoon:
            let cut = CGPoint(x: center.x + moonRadius / 2, y: center.y)
            context.setFillColor(ink.cgColor)
            context.addPath(MoonGeometry.litPath(illumination: 0.5, radius: moonRadius, center: cut, on: .right))
            context.fillPath()
        case .crescent:
            context.setStrokeColor(ink.cgColor(alpha: templateRimAlpha))
            context.setLineWidth(rimWidth)
            context.strokeEllipse(in: disc.insetBy(dx: rimWidth / 2, dy: rimWidth / 2))
            context.setFillColor(ink.cgColor)
            context.addPath(MoonGeometry.litPath(illumination: MoonStyle.indeterminateIllumination, radius: moonRadius, center: center))
            context.fillPath()
        case .disc:
            context.setFillColor(ink.cgColor)
            context.fillEllipse(in: disc)
        case .alert:
            context.setFillColor(Palette.eclipse.cgColor)
            context.fillEllipse(in: disc)
            context.setStrokeColor(MoonPalette.bloodRim.cgColor)
            context.setLineWidth(rimWidth)
            context.strokeEllipse(in: disc.insetBy(dx: rimWidth / 2, dy: rimWidth / 2))
        }
    }
}
```

`StatusItemController.render(_:)` already skips unchanged glyphs; it needs no change.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter MoonStatusImageTests` then `swift test --filter MoonGlyphTests` then `swift test --filter IdentityLintTests` then `swift test`
Expected: 6, 6 and 1 tests, 0 failures; the whole suite ends with `0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI/Chrome/MoonGlyph.swift Sources/LaunchdotUI/Chrome/MoonStatusImage.swift Tests/LaunchdotUITests/MoonStatusImageTests.swift Tests/LaunchdotUITests/IdentityLintTests.swift
git commit -m "feat(ui): draw the menu bar half moon from the identity"
```

---

### Task 10: App icon, small icon and DMG background regenerated from the identity

Mark.html defines two icon drawings. The full icon is the night squircle with the moon rising from the right edge, two craters and three stars. The small tile (64, 32 and 16 px) drops everything but the half moon. `render-assets.sh` sends the 16/32/64 px outputs (`icon_16x16.png`, `icon_16x16@2x.png`, `icon_32x32.png`, `icon_32x32@2x.png`) to the small source and everything larger to the full one. The full icon is drawn in the board's own 260-unit coordinates and scaled onto the 1024 px macOS icon grid (824 px body, 100 px margin). The board's `0 24px 48px` drop shadow is scaled to fit that 100 px margin. The DMG background takes the brand sheet's left half: radial night, grey stars, and the half moon with its halo at the right edge, clear of the Applications icon at x 416–544.

**Files:**
- Modify: `Design/AppIcon.svg`
- Create: `Design/AppIcon-small.svg`
- Modify: `Design/dmg-background.svg`
- Modify: `scripts/render-assets.sh`
- Modify: `scripts/tests/icon_test.sh`
- Modify (generated): `Sources/App/Assets.xcassets/AppIcon.appiconset/*.png`, `Design/dmg-background.png`

- [ ] **Step 1: Write the failing test**

In `scripts/tests/icon_test.sh`, replace the `xmllint` line with:

```bash
xmllint --noout "$ROOT/Design/AppIcon.svg" "$ROOT/Design/AppIcon-small.svg" "$ROOT/Design/dmg-background.svg"
```

and, before `finish icon_test`, add:

```bash
rsvg-convert --width 16 --height 16 "$ROOT/Design/AppIcon-small.svg" --output "$WORK/small-16.png"
rsvg-convert --width 64 --height 64 "$ROOT/Design/AppIcon-small.svg" --output "$WORK/small-64.png"
rsvg-convert --width 128 --height 128 "$ROOT/Design/AppIcon.svg" --output "$WORK/full-128.png"
assert_eq "$(shasum -a 256 < "$WORK/small-16.png")" "$(shasum -a 256 < "$WORK/appiconset/icon_16x16.png")" "16 px uses the small tile"
assert_eq "$(shasum -a 256 < "$WORK/small-64.png")" "$(shasum -a 256 < "$WORK/appiconset/icon_32x32@2x.png")" "64 px uses the small tile"
assert_eq "$(shasum -a 256 < "$WORK/full-128.png")" "$(shasum -a 256 < "$WORK/appiconset/icon_128x128.png")" "128 px uses the full icon"
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash scripts/tests/icon_test.sh`
Expected: non-zero exit, `xmllint` reports that `Design/AppIcon-small.svg` does not exist.

- [ ] **Step 3: Write the identity SVG sources**

`Design/AppIcon.svg`:

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <radialGradient id="sky" cx="260" cy="117" r="296.7" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#1A1F2E"/>
      <stop offset="0.7" stop-color="#0A0C12"/>
      <stop offset="1" stop-color="#0A0C12"/>
    </radialGradient>
    <radialGradient id="lit" cx="0.2" cy="0.35" r="0.9">
      <stop offset="0" stop-color="#FBF9F4"/>
      <stop offset="1" stop-color="#CFC9BC"/>
    </radialGradient>
    <clipPath id="squircle">
      <rect width="260" height="260" rx="58" ry="58"/>
    </clipPath>
    <mask id="topHighlight">
      <rect width="260" height="260" rx="58" ry="58" fill="#FFFFFF"/>
      <rect y="1" width="260" height="260" rx="58" ry="58" fill="#000000"/>
    </mask>
    <filter id="drop" x="-30%" y="-30%" width="160%" height="160%">
      <feGaussianBlur stdDeviation="9"/>
    </filter>
  </defs>
  <g transform="translate(100 100) scale(3.169231)">
    <rect y="7.5" width="260" height="260" rx="58" ry="58" fill="#000000" opacity="0.55" filter="url(#drop)"/>
    <g clip-path="url(#squircle)">
      <rect width="260" height="260" fill="url(#sky)"/>
      <circle cx="49.5" cy="59.5" r="1.5" fill="#8B8E98"/>
      <circle cx="87" cy="189" r="1" fill="#8B8E98"/>
      <circle cx="35" cy="141" r="1" fill="#5A5E6A"/>
      <g transform="translate(180 50)">
        <path d="M80 0 A80 80 0 0 0 80 160 Z" fill="url(#lit)"/>
        <circle cx="52" cy="48" r="9" fill="#C9C3B5" opacity="0.6"/>
        <circle cx="40" cy="104" r="6" fill="#C9C3B5" opacity="0.55"/>
      </g>
    </g>
    <rect width="260" height="260" rx="58" ry="58" fill="#FFFFFF" fill-opacity="0.07" mask="url(#topHighlight)"/>
  </g>
</svg>
```

`Design/AppIcon-small.svg`:

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
  <defs>
    <clipPath id="tile">
      <rect width="64" height="64" rx="15" ry="15"/>
    </clipPath>
  </defs>
  <g clip-path="url(#tile)">
    <rect width="64" height="64" fill="#0F121A"/>
    <path d="M64 12 A20 20 0 0 0 64 52 Z" fill="#ECEAE4"/>
  </g>
  <rect x="0.5" y="0.5" width="63" height="63" rx="14.5" ry="14.5" fill="none" stroke="#22262F"/>
</svg>
```

`Design/dmg-background.svg` (crater positions are the brand sheet's four craters scaled from a 230 px to a 90 px moon):

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="660" height="400" viewBox="0 0 660 400">
  <defs>
    <radialGradient id="sky" cx="660" cy="200" r="689.6" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#141824"/>
      <stop offset="0.62" stop-color="#08090D"/>
      <stop offset="1" stop-color="#08090D"/>
    </radialGradient>
    <radialGradient id="halo" cx="660" cy="200" r="128" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#E9E4D8" stop-opacity="0.18"/>
      <stop offset="0.57" stop-color="#E9E4D8" stop-opacity="0.18"/>
      <stop offset="1" stop-color="#E9E4D8" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="lit" cx="638.4" cy="171.2" r="135" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FBF9F4"/>
      <stop offset="0.6" stop-color="#E4DFD3"/>
      <stop offset="1" stop-color="#BDB7AA"/>
    </radialGradient>
  </defs>
  <rect width="660" height="400" fill="url(#sky)"/>
  <circle cx="120" cy="70" r="1.5" fill="#8B8E98"/>
  <circle cx="250" cy="330" r="1" fill="#8B8E98"/>
  <circle cx="70" cy="250" r="1" fill="#5A5E6A"/>
  <circle cx="430" cy="60" r="1" fill="#5A5E6A"/>
  <circle cx="660" cy="200" r="128" fill="url(#halo)" opacity="0.7"/>
  <path d="M660 110 A90 90 0 0 0 660 290 Z" fill="url(#lit)"/>
  <circle cx="628.7" cy="168.7" r="13.3" fill="#CFC9BC" opacity="0.55"/>
  <circle cx="613" cy="223.5" r="8.6" fill="#CFC9BC" opacity="0.5"/>
  <circle cx="648.3" cy="254.8" r="5.5" fill="#CFC9BC" opacity="0.45"/>
  <circle cx="597.4" cy="188.3" r="3.9" fill="#CFC9BC" opacity="0.45"/>
  <path d="M 262 200 L 398 200" stroke="#8B8E98" stroke-width="3" stroke-linecap="round" fill="none"/>
  <path d="M 384 186 L 400 200 L 384 214" stroke="#8B8E98" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" fill="none"/>
  <text x="330" y="352" text-anchor="middle" font-family="Inter, Helvetica Neue, Helvetica, Arial, sans-serif" font-size="15" fill="#8B8E98">Drag Launchdot to Applications</text>
</svg>
```

`rsvg-convert` cannot see the app's bundled fonts, so the caption keeps a system fallback after Inter.

- [ ] **Step 4: Route small sizes to the small tile**

In `scripts/render-assets.sh`, add after `readonly ICON_SIZES=...`:

```bash
readonly SMALL_ICON_MAX_PIXELS=64

icon_source() {
  if (( $1 <= SMALL_ICON_MAX_PIXELS )); then
    echo "$ROOT/Design/AppIcon-small.svg"
  else
    echo "$ROOT/Design/AppIcon.svg"
  fi
}
```

and in `render_icons`, replace the `rsvg-convert` line with:

```bash
    rsvg-convert --width "$pixels" --height "$pixels" "$(icon_source "$pixels")" --output "$ICONSET_DIR/$name"
```

- [ ] **Step 5: Run the test to verify it passes, then regenerate the committed assets**

Run: `bash scripts/tests/icon_test.sh`
Expected: `PASS icon_test (15 assertions)`.

Then:

```bash
scripts/render-assets.sh
bash scripts/tests/run-all.sh
```

Expected: `rendered icons to .../AppIcon.appiconset and background to .../Design/dmg-background.png`, then every script test prints `PASS`. Open `Design/dmg-background.png` and `Sources/App/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png` and compare them with `Design/identity/Mark.html` and `Main.html` side by side.

- [ ] **Step 6: Commit**

```bash
git add Design/AppIcon.svg Design/AppIcon-small.svg Design/dmg-background.svg Design/dmg-background.png scripts/render-assets.sh scripts/tests/icon_test.sh Sources/App/Assets.xcassets/AppIcon.appiconset
git commit -m "feat(design): regenerate the app icon and DMG background from the identity"
```

---

### Task 11: README brand section, hero image and spec updates

The README opens with a hero drawn from the brand sheet: the four phases and the half moon at the edge. It has no text in the SVG, because GitHub shows SVG as an image without webfonts and `rsvg-convert` cannot see the bundled fonts. A brand section documents the concept, phases, palette, type and motion rules. The spec takes the board decisions from this plan's audit, and §3.7 points to `Design/identity/`. The interface contract records the API this plan changed.

**Files:**
- Create: `Design/readme-hero.svg`
- Create (generated): `docs/assets/readme-hero.png`
- Modify: `scripts/render-assets.sh`
- Modify: `scripts/tests/icon_test.sh`
- Modify: `README.md`
- Modify: `docs/specs/2026-12-01-launchdot-design.md`
- Modify: `docs/superpowers/plans/2026-12-01-interfaces.md`

- [ ] **Step 1: Write the failing test**

In `scripts/tests/icon_test.sh`, add `"$ROOT/Design/readme-hero.svg"` to the end of the `xmllint` line, change the render call to:

```bash
"$SCRIPTS/render-assets.sh" "$WORK/appiconset" "$WORK/dmg-background.png" "$WORK/readme-hero.png"
```

and add before `finish icon_test`:

```bash
assert_eq "1280" "$(width_of "$WORK/readme-hero.png")" "readme hero width"
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash scripts/tests/icon_test.sh`
Expected: non-zero exit, `xmllint` reports that `Design/readme-hero.svg` does not exist.

- [ ] **Step 3: Write the hero and render it**

`Design/readme-hero.svg`:

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="400" viewBox="0 0 1280 400">
  <defs>
    <radialGradient id="sky" cx="1280" cy="200" r="1295.5" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#141824"/>
      <stop offset="0.62" stop-color="#08090D"/>
      <stop offset="1" stop-color="#08090D"/>
    </radialGradient>
    <radialGradient id="halo" cx="1280" cy="200" r="227" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#E9E4D8" stop-opacity="0.18"/>
      <stop offset="0.57" stop-color="#E9E4D8" stop-opacity="0.18"/>
      <stop offset="1" stop-color="#E9E4D8" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="lit" cx="1241.6" cy="148.8" r="240" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FBF9F4"/>
      <stop offset="0.6" stop-color="#E4DFD3"/>
      <stop offset="1" stop-color="#BDB7AA"/>
    </radialGradient>
  </defs>
  <rect width="1280" height="400" fill="url(#sky)"/>
  <circle cx="180" cy="90" r="1.5" fill="#8B8E98"/>
  <circle cx="620" cy="330" r="1" fill="#8B8E98"/>
  <circle cx="90" cy="300" r="1" fill="#5A5E6A"/>
  <circle cx="760" cy="70" r="1" fill="#5A5E6A"/>
  <circle cx="1280" cy="200" r="227" fill="url(#halo)" opacity="0.7"/>
  <path d="M1280 40 A160 160 0 0 0 1280 360 Z" fill="url(#lit)"/>
  <circle cx="1224.3" cy="144.3" r="23.7" fill="#CFC9BC" opacity="0.55"/>
  <circle cx="1196.5" cy="241.7" r="15.3" fill="#CFC9BC" opacity="0.5"/>
  <circle cx="1259.1" cy="297.4" r="9.7" fill="#CFC9BC" opacity="0.45"/>
  <circle cx="1168.7" cy="179.1" r="7" fill="#CFC9BC" opacity="0.45"/>
  <g transform="translate(96 164)">
    <circle cx="36" cy="36" r="34" fill="#141722" stroke="#3A3F4D" stroke-width="2"/>
  </g>
  <g transform="translate(200 164)">
    <circle cx="36" cy="36" r="34" fill="#141722"/>
    <path d="M36 2 A34 34 0 0 1 36 70 A18 34 0 0 0 36 2 Z" fill="#F2B544"/>
  </g>
  <g transform="translate(304 164)">
    <circle cx="36" cy="36" r="34" fill="#ECEAE4"/>
    <circle cx="26" cy="26" r="6" fill="#CFC9BC" opacity="0.6"/>
    <circle cx="44" cy="48" r="4" fill="#CFC9BC" opacity="0.6"/>
  </g>
  <g transform="translate(408 164)">
    <circle cx="36" cy="36" r="34" fill="#B8322F"/>
    <circle cx="36" cy="36" r="34" fill="none" stroke="#E5484D" stroke-width="2"/>
    <circle cx="26" cy="26" r="6" fill="#8E2523" opacity="0.7"/>
  </g>
</svg>
```

In `scripts/render-assets.sh`, add after the `DMG_BACKGROUND=` line:

```bash
README_HERO="${3:-$ROOT/docs/assets/readme-hero.png}"
```

add the function:

```bash
render_readme_hero() {
  mkdir -p "$(dirname "$README_HERO")"
  rsvg-convert --width 1280 --height 400 "$ROOT/Design/readme-hero.svg" --output "$README_HERO"
}
```

call `render_readme_hero` after `render_dmg_background`, and change the final log line to:

```bash
log "rendered icons to $ICONSET_DIR, background to $DMG_BACKGROUND and hero to $README_HERO"
```

Run:

```bash
bash scripts/tests/icon_test.sh
scripts/render-assets.sh
```

Expected: `PASS icon_test (16 assertions)`, then the render log line; `docs/assets/readme-hero.png` exists.

- [ ] **Step 4: Write the README brand section**

In `README.md`, insert right after the `# Launchdot` line:

```markdown

<p align="center"><img src="docs/assets/readme-hero.png" alt="The four moon phases of Launchdot and the half moon on the edge of the screen" width="100%"></p>
```

and insert before `## Development`:

```markdown
## Identity

The dot cut by the screen edge is a half moon: the screen edge is the terminator. The boards live in [`Design/identity/`](Design/identity/): `Main.html` (brand sheet), `Mark.html` (mark, app icon, small sizes), `Product.html` (the dot in use).

| State | Phase | Drawing |
|---|---|---|
| Idle | New moon | `#141722` disc, `#3A3F4D` rim |
| Building | Waxing crescent | `#F2B544` crescent that fills with build progress |
| Running | Full moon | `#ECEAE4` disc, two `#CFC9BC` craters |
| Failed | Blood moon | `#B8322F` disc, `#E5484D` rim, one `#8E2523` crater |

| Token | Value |
|---|---|
| Night | `#08090D` |
| Moonlight | `#ECEAE4` |
| Wax | `#F2B544` |
| Eclipse | `#B8322F` |
| Muted text | `#8B8E98` |
| Pill / panel surface | `#161A1F` at 96% / 97%, border `#2E343C` |

Type: Space Grotesk (display, wordmark `launchdot` in 500), Inter (interface), JetBrains Mono (logs, metrics). Tokens live in `Sources/LaunchdotUI/Theme/`; the dot and panel views contain no color, size or font literals (`IdentityLintTests`).

Motion: Core Animation and SwiftUI springs from typed tokens (`Theme/Motion.swift`). Nothing moves at rest: the only repeating animation is the halo breath (4 s) while a build runs on a visible display. With Reduce Motion on, everything becomes a crossfade or an instant change.

Assets: `scripts/render-assets.sh` renders the app icon (`Design/AppIcon.svg`, `Design/AppIcon-small.svg` for 64 px and below), the DMG background and this README's hero.

```

- [ ] **Step 5: Update the spec**

In `docs/specs/2026-12-01-launchdot-design.md`:
- §3.1 table, Rest row: replace `22 px dot, half hidden past the screen edge.` with `30 px dot, half hidden past the screen edge.`
- §3.2, append after the `Footer: settings, diagnostics, quit.` line:

```markdown

The panel floats 24 px from the screen edge, 360 px wide, radius 18, on the `#161A1F` surface at 97% with a `#2E343C` border and a `0 24 60` shadow. A header shows the selected project (Space Grotesk 600) and the session count. The pill is 52 px tall, radius 26 on its inner side, with 36 px controls.
```

- §3.7, replace the line `Reference canvas: https://claude.ai/artifact/Rbxkmu8uRAhrguRoTAuWxS` with:

```markdown
Reference boards: `Design/identity/Main.html` (brand sheet), `Design/identity/Mark.html` (mark, app icon, small sizes), `Design/identity/Product.html` (the dot in use).
```

- §3.7, append to the end of the section:

```markdown
- Phases in detail: idle `#141722` with a `#3A3F4D` rim; building a Wax crescent that fills with build progress; running flat Moonlight with two `#CFC9BC` craters; failed `#B8322F` with a `#E5484D` rim and one `#8E2523` crater.
- Motion: phase changes morph in Core Animation; a failure pulses once; the halo breathes (opacity .55 ↔ .85, 4 s, ease-in-out) only while building on a visible display; hover expands with a spring that settles within 150 ms. Reduce Motion turns every animation into a crossfade or an instant change.
```

- [ ] **Step 6: Record the changed API in the interface contract**

Append to `docs/superpowers/plans/2026-12-01-interfaces.md`:

````markdown

## Plan 14 — Identity and motion

```swift
public enum BuildProgress { public static func fraction(steps: Int) -> Double }
extension RunSession { public var progressSteps: Int { get }; public var buildProgress: Double? { get } }
public struct MoonPhaseSample { public init(status: RunStatus, progress: Double?) }
extension MoonPhase { public static func aggregate(samples: [MoonPhaseSample]) -> MoonPhase }
public struct MoonStyle { public let illumination: Double; public let tone: MoonTone; public let disk: MoonDisk; public let craters: MoonCraters; public let glowsWhileActive: Bool }
public enum MoonGeometry { litPath(illumination:radius:center:on:), craterPath(_:radius:center:on:yAxis:), rimWidth(radius:) }
public enum MotionPolicy { public static func treatment(for: MotionIntent, reduceMotion: Bool) -> MotionTreatment }
public enum MoonAnimationPlanner { public static func plan(from: MoonRender?, to: MoonRender) -> MoonAnimationPlan }
public final class MoonLayer { public func render(_ next: MoonRender) }
public enum DotLayout { contentFrame(presentation:position:visibleFrame:), frame(presentation:position:visibleFrame:) (window with shadow room), contentRect(presentation:edge:windowSize:), insets(for:), shrinkDelay }
@MainActor public protocol ReduceMotionSource { var isReduced: Bool { get }; func observe(_:) }
extension AppModel { public var reduceMotion: Bool; public private(set) var presentationMotion: MotionIntent; public func moonMotion(highlighted: Bool) -> MoonMotionContext }
```

`DotLayout.frame` now returns the window frame including shadow room; callers that need the visible content use `contentFrame`. `MoonStyle.pulses` is gone (`glowsWhileActive`), `MoonLayer.apply(_:facing:animated:)` and `setPulsing(_:)` are replaced by `render(_:)`, and `SessionStatusGlyph`/`SessionPalette` are replaced by `MoonGlyphView` and the Theme palettes.
````

- [ ] **Step 7: Commit**

```bash
git add Design/readme-hero.svg docs/assets/readme-hero.png scripts/render-assets.sh scripts/tests/icon_test.sh README.md docs/specs/2026-12-01-launchdot-design.md docs/superpowers/plans/2026-12-01-interfaces.md
git commit -m "docs: document the launchdot identity and motion"
```

---

### Task 12: Manual verification checklist

The UI is validated manually (spec §12). Build and run the app with `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' build`, launch it, keep `Design/identity/Product.html` open in a browser next to it, and tick each item.

- [ ] **Step 1: Dot at rest**
  - The rest dot is a 30 px half moon cut by the screen edge, on both edges (drag it to the left edge and back).
  - No sessions: `#141722` disc with a `#3A3F4D` rim, no glow, nothing moving.
  - Two sessions: the 18 px Moonlight capsule badge reads `2` in Night Inter 600.

- [ ] **Step 2: Phases and motion**
  - Start a Flutter session. The new moon morphs into a Wax crescent with no jump, and the halo breathes slowly (about 4 s per cycle). The crescent grows in steps as Gradle and Xcode report progress, and never reaches full while building.
  - When the app starts, the crescent morphs into the full moon, the craters fade in, and the breathing stops.
  - Break the build (syntax error, then `r`). The moon turns blood red with its rim and dark crater and pulses once. It never pulses again while it stays failed.
  - Move the dot to a display that is asleep, or cover it with a full-screen app: the breath stops (`isDotOnVisibleDisplay`). It resumes when the dot is visible again.
  - Hover the dot: the pill expands with the spring, the status moon gets a still glow, and the motion feels finished in about 150 ms. Leave it: it collapses with no clipped frame.
  - Click the pill label: the panel scales in from the pill side. Escape: it scales out, and the window shrinks only after the animation ends.
  - Press and hold a pill button: it shrinks slightly and brightens, and springs back on release.
  - Start a second session: its row slides in. Dismiss a stopped session: its row fades out.

- [ ] **Step 3: Reduce Motion**
  - System Settings › Accessibility › Display › Reduce motion on, with Launchdot running and no relaunch. Every change from Step 2 becomes a crossfade or instant: no scale, no spring, no pulse, and a still glow instead of the breath while building.
  - Turn it off: springs come back without a relaunch.

- [ ] **Step 4: Product board conformance**
  - Pill: 52 px tall, `#161A1F` at 96%, `#2E343C` border on three sides and none on the screen side, soft shadow below. Controls are 36 px `#262C34` squares with radius 10. Title in Inter 600 15, reload time in JetBrains Mono 13 `#8B8E98`.
  - Panel: 360 px wide, 24 px from the edge, radius 18, shadow fully visible (not clipped by the window). Header: project in Space Grotesk 600 17 and "N sessions". Target and Device pickers side by side with stacked labels. Moonlight Run button 44 px tall.
  - Session rows: `#1F242B`, radius 10, moon glyph, `target · device`, uptime in mono, "building" in Wax while building.
  - With the panel open, a click in its shadow band (just outside the visible panel) dismisses the panel. A click farther out, beyond the shadow, reaches the app below and also dismisses the panel. With only the pill showing, a click beyond the pill's shadow reaches the app below.

- [ ] **Step 5: Menu bar**
  - Settings › General › Show the menu bar icon. Idle: a flat half moon with no outline, matching light and dark menu bars. Building: the crescent. Running: the full disc. Failed: a red disc with a lighter rim.
  - VoiceOver on the item reads "Launchdot: idle" and so on.

- [ ] **Step 6: Icon, DMG and README**
  - Finder, Dock, ⌘-Tab and Get Info show the new icon. At list-view size the small tile shows only the half moon.
  - `scripts/build-dmg.sh` on a release build: the background shows the half moon at the right, and neither icon overlaps the moon.
  - The README renders the hero and the Identity section on GitHub (check the PR preview).

- [ ] **Step 7: Performance budgets**

```bash
xcodebuild -scheme Launchdot -configuration Release -derivedDataPath build/derived build
Tools/idle-soak.sh build/derived/Build/Products/Release/Launchdot.app 120 30
LAUNCHDOT_IDLE_REPORT=build/idle-soak/idle-soak-report.json swift test -c release -Xswiftc -enable-testing --filter IdleSoakReportTests
Tools/profile.sh hitches build/derived/Build/Products/Release/Launchdot.app 30s
```

Expected: the idle soak report passes, which means `idleWakeupsPerMinute` ≤ 6, `idleCpuMillisecondsPerMinute` ≤ 20 and `idleBackgroundIntervals` = 0 from `Tools/perf-budgets.json`. Hover the dot repeatedly during the hitches capture: Animation Hitches shows no hitch on rest → pill. With Activity Monitor open, an idle Launchdot shows 0.0% CPU with the dot and the menu bar item both visible.

- [ ] **Step 8: Commit any fixes found**

```bash
git add -A
git commit -m "fix(ui): address issues found in identity and motion verification"
```

- [ ] **Step 9: Mark the plan done in the roadmap**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 14 from `[written](2026-12-02-14-identity-motion.md)` to `done`, then:

```bash
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 14 as done"
```

---

## Spec coverage

| Requirement | Task |
|---|---|
| §3.7 palette Night, Moonlight, Wax, Eclipse, muted; type Space Grotesk, Inter, JetBrains Mono | 1 |
| Product board surfaces, borders, shadows, radii and type sizes | 1, 6, 7, 8 |
| §3.1 / §3.7 status as moon phase; crescent fills with build progress | 2, 3 |
| Brand sheet phase drawings (fills, rims, craters, crescent shape) | 3, 5, 8 |
| §11.3 Core Animation only, no continuous animation at rest, halo only while building on a visible display | 4, 5 |
| §11.1 hover → pill ≤ 150 ms, no dropped frames | 4, 7, 12 |
| §11.3 window size follows state; collapsed window is the half dot plus a hit margin | 6 |
| Reduce Motion: crossfade or instant only, event-driven setting | 4, 5, 7 |
| §3.1 rest dot 30 px, badge; §3.2 panel layout and header | 6, 7, 8, 11 |
| §3.4 menu bar half moon as a template image, redrawn only on phase change | 9 |
| §3.7 app icon: night squircle, moon rising from the right edge, two craters, three stars; small sizes | 10 |
| DMG background from the identity | 10 |
| README brand section; spec points to `Design/identity/` | 11 |
| Idle budgets (wakeups, CPU, background intervals) unchanged | 5, 12 |
