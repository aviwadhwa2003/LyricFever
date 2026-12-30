//
//  LyricAnimations.swift
//  Lyric Fever
//
//  The fullscreen lyrics' motion. Delays are given to Core Animation as `beginTime`, never as a
//  delayed block: a block fires later with the values of an older line change.
//

#if os(macOS)
import AppKit

enum LyricAnimations {
    private static let focusFadeDuration: CFTimeInterval = 0.4
    private static let maximumDelay = 0.3
    /// Lines start this far apart when the lyrics scroll (measured off Apple Music).
    private static let staggerPerLine = 0.04

    static func staggerDelay(linesBehind: Int) -> CFTimeInterval {
        min(Double(max(0, linesBehind)) * staggerPerLine, maximumDelay)
    }

    // MARK: Focus

    /// Sets the view's opacity, fading from what is on screen now.
    static func fade(_ view: NSView, to opacity: CGFloat) {
        guard let layer = view.layer else { view.alphaValue = opacity; return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = layer.presentation()?.opacity ?? Float(view.alphaValue)
        animation.toValue = Float(opacity)
        animation.duration = focusFadeDuration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        view.alphaValue = opacity
        layer.add(animation, forKey: "focusFade")
    }

    static let fadeKey = "focusFade"

    /// Sets the layer's Gaussian blur, animating from `previous` if the radius changed.
    static func blur(_ layer: CALayer, from previous: CGFloat, to radius: CGFloat,
                     animated: Bool, withScroll: Bool = false) {
        let changes = animated && previous != radius
        // A zero-radius filter stays installed while it animates, and is removed afterwards.
        setBlur(layer, radius: radius, keepingZero: changes)
        guard changes else {
            if !animated { layer.removeAnimation(forKey: "blur") }
            return
        }

        // Apple Music's curve was traced on small steps only. The large jump when the first line
        // becomes current looked dim for too long with it, so that uses a gentler one.
        let isSmallStep = abs(radius - previous) <= 3
        let keyPath = "filters.CIGaussianBlur.inputRadius"
        let animation: CABasicAnimation
        if withScroll {
            // The line just sung blurs on the spring that scrolls it up, so the two read as one movement.
            let spring = scrollSpring(keyPath: keyPath)
            spring.duration = spring.settlingDuration
            animation = spring
        } else {
            animation = CABasicAnimation(keyPath: keyPath)
            animation.duration = isSmallStep ? 0.12 : 0.4
            animation.timingFunction = isSmallStep
                ? CAMediaTimingFunction(controlPoints: 0.33, 0, 0.2, 0.1)
                : CAMediaTimingFunction(name: .easeInEaseOut)
        }
        animation.fromValue = previous
        animation.toValue = radius
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak layer] in
            // Only if no later change is still using the filter.
            guard let layer, layer.animation(forKey: "blur") == nil,
                  let filter = layer.filters?.first as? CIFilter,
                  (filter.value(forKey: kCIInputRadiusKey) as? CGFloat) == 0 else { return }
            layer.filters = []
        }
        layer.add(animation, forKey: "blur")
        CATransaction.commit()
    }

    private static func setBlur(_ layer: CALayer, radius: CGFloat, keepingZero: Bool) {
        guard radius > 0 || keepingZero, let filter = CIFilter(name: "CIGaussianBlur") else {
            layer.filters = []
            return
        }
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        layer.filters = [filter]
    }

    // MARK: Scrolling

    /// The spring a line change scrolls with.
    private static func scrollSpring(keyPath: String) -> CASpringAnimation {
        let spring = CASpringAnimation(keyPath: keyPath)
        spring.mass = 1
        spring.stiffness = 100
        spring.damping = 18
        return spring
    }

    /// Moves a line from `offset` below its new place into it, with the spring traced off Apple
    /// Music (damping ratio 0.9, settles in about 0.89s).
    static func scroll(_ layer: CALayer, from offset: CGFloat, delay: CFTimeInterval) {
        // Start from where the line appears to be, so an interrupted scroll doesn't jump.
        let residual = (layer.presentation()?.value(forKeyPath: "transform.translation.y") as? CGFloat) ?? 0
        layer.removeAnimation(forKey: "scroll")
        layer.transform = CATransform3DIdentity

        let animation = scrollSpring(keyPath: "transform.translation.y")
        animation.fromValue = offset + residual
        animation.toValue = 0.0
        animation.beginTime = CACurrentMediaTime() + delay
        animation.duration = animation.settlingDuration
        animation.fillMode = .backwards
        layer.add(animation, forKey: "scroll")
    }

    // MARK: Showing and hiding translations

    /// How the lines move when a translation is shown or hidden. Measured off Apple Music, the
    /// lines leave at once and glide to a stop rather than starting from rest like a spring does:
    /// about 17% of the way after 25ms, 63% after 125ms, 90% after 260ms, settled by 0.5s. This
    /// cubic bezier over 0.6s fits those samples (and those of hiding) to within a few percent.
    static func tuck(_ layer: CALayer, from offset: CGFloat, key: String) {
        let animation = CABasicAnimation(keyPath: "transform.translation.y")
        animation.fromValue = offset
        animation.toValue = 0.0
        animation.isAdditive = true
        animation.duration = 0.6
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 1.0, 0.5, 1.0)
        animation.fillMode = .backwards
        layer.add(animation, forKey: key)
    }

    /// A translation coming in fades in while dropping into place from behind the lyric.
    static func appear(_ layer: CALayer, scale: CGFloat) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.duration = 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.fillMode = .backwards
        layer.add(fade, forKey: "translationFade")
        tuck(layer, from: -18 * scale, key: "translationTuck")
    }

    /// A translation going away fades out quickly while tucking up into the lyric.
    static func disappear(_ layer: CALayer, opacity: CGFloat, scale: CGFloat, completion: @escaping () -> Void) {
        func leaving(_ keyPath: String, from: CGFloat, to: CGFloat) -> CABasicAnimation {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = 0.08
            animation.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animation.fillMode = .forwards
            animation.isRemovedOnCompletion = false
            return animation
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        layer.add(leaving("opacity", from: opacity, to: 0), forKey: "ghostFade")
        layer.add(leaving("transform.translation.y", from: 0, to: -8 * scale), forKey: "ghostRise")
        CATransaction.commit()
    }
}
#endif
