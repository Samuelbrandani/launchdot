import AppKit
import QuartzCore

enum LayerKeyPath: String {
    case path
    case fillColor
    case opacity
    case scale = "transform.scale"
}

enum LayerAnimationKey: String {
    case pulseOpacity
    case pulseScale
    case pathChange
    case colorChange
}

public final class MoonLayer: CALayer {
    private static let phaseDuration: CFTimeInterval = 0.35
    private static let pulseDuration: CFTimeInterval = 1.2
    private static let pulsePeakOpacity: Float = 0.55
    private static let pulsePeakScale = 1.35
    private static let rimWidth: CGFloat = 1

    private let halo = CAShapeLayer()
    private let disk = CAShapeLayer()
    private let lit = CAShapeLayer()
    private var moonStyle = MoonStyle.resolve(.new)
    private var hasAppliedStyle = false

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

    public override func layoutSublayers() {
        super.layoutSublayers()
        let size = bounds.size
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = max(min(size.width, size.height) / 2 - Self.rimWidth, 0)
        let circle = CGPath(
            ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2),
            transform: nil
        )
        withoutImplicitActions {
            for layer in [halo, disk, lit] {
                layer.bounds = CGRect(origin: .zero, size: size)
                layer.position = center
            }
            halo.path = circle
            disk.path = circle
            lit.path = MoonGeometry.litPath(illumination: moonStyle.illumination, radius: radius, center: center)
        }
    }

    public func apply(_ newStyle: MoonStyle, facing edge: ScreenEdge, animated: Bool) {
        let shouldAnimate = animated && hasAppliedStyle
        let oldPath = lit.path
        let oldColor = lit.fillColor
        moonStyle = newStyle
        hasAppliedStyle = true

        let size = bounds.size
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = max(min(size.width, size.height) / 2 - Self.rimWidth, 0)
        let newPath = MoonGeometry.litPath(illumination: newStyle.illumination, radius: radius, center: center)
        let newColor = Self.color(for: newStyle.tone)

        withoutImplicitActions {
            lit.setAffineTransform(edge == .right ? CGAffineTransform(scaleX: -1, y: 1) : .identity)
            lit.isHidden = newStyle.illumination <= 0
            lit.path = newPath
            lit.fillColor = newColor
        }

        if shouldAnimate {
            lit.add(transition(.path, from: oldPath, to: newPath), forKey: LayerAnimationKey.pathChange.rawValue)
            lit.add(transition(.fillColor, from: oldColor, to: newColor), forKey: LayerAnimationKey.colorChange.rawValue)
        }
    }

    public func setPulsing(_ pulsing: Bool) {
        let opacityKey = LayerAnimationKey.pulseOpacity.rawValue
        let scaleKey = LayerAnimationKey.pulseScale.rawValue
        if pulsing {
            guard halo.animation(forKey: opacityKey) == nil else { return }
            halo.add(pulse(.opacity, from: 0, to: Double(Self.pulsePeakOpacity)), forKey: opacityKey)
            halo.add(pulse(.scale, from: 1, to: Self.pulsePeakScale), forKey: scaleKey)
        } else {
            halo.removeAnimation(forKey: opacityKey)
            halo.removeAnimation(forKey: scaleKey)
        }
    }

    private func configure() {
        disk.fillColor = Palette.night.cgColor
        disk.strokeColor = Palette.muted.cgColor
        disk.lineWidth = Self.rimWidth
        halo.fillColor = Palette.wax.cgColor
        halo.opacity = 0
        lit.fillColor = Palette.moonlight.cgColor
        lit.isHidden = true
        addSublayer(halo)
        addSublayer(disk)
        addSublayer(lit)
    }

    private func withoutImplicitActions(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    private func transition(_ keyPath: LayerKeyPath, from: Any?, to: Any?) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath.rawValue)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = Self.phaseDuration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return animation
    }

    private func pulse(_ keyPath: LayerKeyPath, from: Double, to: Double) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath.rawValue)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = Self.pulseDuration
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return animation
    }

    private static func color(for tone: MoonTone) -> CGColor {
        switch tone {
        case .wax: return Palette.wax.cgColor
        case .moonlight: return Palette.moonlight.cgColor
        case .eclipse: return Palette.eclipse.cgColor
        }
    }
}
