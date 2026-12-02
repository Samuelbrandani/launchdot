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
