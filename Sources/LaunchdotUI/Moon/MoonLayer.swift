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
