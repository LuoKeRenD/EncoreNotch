//
//  AntigravitySprite.swift
//  EncoreNotch
//
//  Antigravity in the closed notch: the official sculpted arch mark with a
//  rising violet-cyan aurora flow while working, a calm stationary yellow
//  mark with a pulsing ! / ? nested in the bottom arch while waiting, and a
//  smooth 3-stage green wash -> clockwise ring -> checkmark completion.
//

import AppKit
import ClaudeMonitorKit
import QuartzCore
import SwiftUI

let antigravityViolet = NSColor(red: 0.56, green: 0.45, blue: 1.0, alpha: 1)
let antigravityCyan = NSColor(red: 0.31, green: 0.77, blue: 1.0, alpha: 1)
let antigravityIndigo = NSColor(red: 0.26, green: 0.22, blue: 0.79, alpha: 1)
let antigravityGreen = NSColor(red: 0.30, green: 0.85, blue: 0.45, alpha: 1)
let antigravityYellow = NSColor(red: 1.0, green: 0.76, blue: 0.20, alpha: 1)

extension ClaudeSessionState {
    var antigravitySparkColor: NSColor {
        switch self {
        case .working: return antigravityViolet
        case .compacting: return antigravityCyan
        case .waitingForApproval: return antigravityYellow
        case .failed: return .systemRed
        case .waitingForInput: return .gray
        }
    }
}

enum AntigravityTiming {
    static let washDuration: TimeInterval = 0.55
    static let ringStart: TimeInterval = 0.46
    static let ringDuration: TimeInterval = 0.54
    static let dissolveStart: TimeInterval = 0.52
    static let dissolveDuration: TimeInterval = 0.48
    static let checkStart: TimeInterval = 0.78
    static let checkDuration: TimeInterval = 0.34
    static let holdEnd: TimeInterval = 2.05
    static let fadeDuration: TimeInterval = 0.45
    static var end: TimeInterval { holdEnd + fadeDuration }
    static var celebration: TimeInterval { end + 0.45 }

    static func spectrumAppears(for prop: ClawdProp) -> TimeInterval? {
        switch prop {
        case .spectrum, .swap: return holdEnd + fadeDuration / 2
        case .asterisk: return nil
        }
    }
}

// MARK: - Official Path Geometry

private enum AntigravityGeometry {
    /// Official Google Antigravity mark in a 24x24 box, converted to AppKit
    /// (y-up) coordinates and scaled to fit `side`.
    static func officialMarkPath(in side: CGFloat, insetFraction: CGFloat = 0.08) -> CGPath {
        let pad = side * insetFraction
        let drawSize = side - pad * 2
        let scale = drawSize / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: pad + x * scale, y: pad + (24.0 - y) * scale)
        }

        let path = CGMutablePath()
        path.move(to: pt(19.94, 20.59))
        path.addCurve(to: pt(21.17, 19.36), control1: pt(21.03, 21.41), control2: pt(22.67, 20.86))
        path.addCurve(to: pt(12.03, 3.00), control1: pt(16.67, 15.00), control2: pt(17.62, 3.00))
        path.addCurve(to: pt(2.89, 19.36), control1: pt(6.44, 3.00), control2: pt(7.39, 15.00))
        path.addCurve(to: pt(4.12, 20.59), control1: pt(1.25, 21.00), control2: pt(3.03, 21.41))
        path.addCurve(to: pt(12.03, 12.68), control1: pt(8.35, 17.73), control2: pt(8.07, 12.68))
        path.addCurve(to: pt(19.94, 20.59), control1: pt(15.99, 12.68), control2: pt(15.71, 17.73))
        path.closeSubpath()
        return path
    }

    /// Four-point star (✦) centered in a `side x side` square.
    static func fourPointStarPath(in side: CGFloat, outerRadiusFraction: CGFloat = 0.42, innerRadiusFraction: CGFloat = 0.13) -> CGPath {
        let cx = side / 2
        let cy = side / 2
        let rOuter = side * outerRadiusFraction
        let rInner = side * innerRadiusFraction
        let path = CGMutablePath()
        for i in 0..<8 {
            let angle = CGFloat(i) * .pi / 4
            let r = (i % 2 == 0) ? rOuter : rInner
            let p = CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r)
            if i == 0 {
                path.move(to: p)
            } else {
                path.addLine(to: p)
            }
        }
        path.closeSubpath()
        return path
    }

    /// Clockwise ring starting at 12 o'clock (in y-up AppKit coordinates,
    /// clockwise visually is decreasing angle from +pi/2 to -3*pi/2).
    static func ringPath(in side: CGFloat) -> CGPath {
        let center = CGPoint(x: side / 2, y: side / 2)
        let path = CGMutablePath()
        path.addArc(
            center: center,
            radius: side * 0.34,
            startAngle: .pi / 2,
            endAngle: -.pi * 1.5,
            clockwise: true
        )
        return path
    }

    /// Checkmark path centered in `side x side` (y-up coordinates).
    static func checkPath(in side: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: side * 0.34, y: side * 0.49))
        path.addLine(to: CGPoint(x: side * 0.46, y: side * 0.37))
        path.addLine(to: CGPoint(x: side * 0.67, y: side * 0.61))
        return path
    }
}

// MARK: - Right-side Status Spark (✦)

/// Replaces Claude Code's asterisk and Codex's dot for Antigravity: a sleek
/// four-point star that breathes with a violet-cyan gradient while working.
struct AntigravitySpark: NSViewRepresentable {
    let state: ClaudeSessionState
    var size: CGFloat = 13

    func makeNSView(context: Context) -> AntigravitySparkView {
        AntigravitySparkView()
    }

    func updateNSView(_ view: AntigravitySparkView, context: Context) {
        view.configure(state: state, size: size)
    }
}

final class AntigravitySparkView: NSView {
    private let gradient = CAGradientLayer()
    private let maskShape = CAShapeLayer()
    private var state: ClaudeSessionState = .waitingForInput
    private var size: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        gradient.mask = maskShape
        layer?.addSublayer(gradient)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil(size * 1.3), height: ceil(size * 1.3))
    }

    func configure(state: ClaudeSessionState, size: CGFloat) {
        guard state != self.state || size != self.size else { return }
        let sizeChanged = size != self.size
        self.state = state
        self.size = size
        if sizeChanged { invalidateIntrinsicContentSize() }
        applyAppearance()
    }

    override func layout() {
        super.layout()
        applyAppearance()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyAppearance()
    }

    private func applyAppearance() {
        guard let window, size > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let side = ceil(size * 1.3)
        let scale = window.backingScaleFactor
        gradient.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        gradient.position = CGPoint(x: bounds.midX, y: bounds.midY)
        gradient.contentsScale = scale
        maskShape.frame = gradient.bounds
        maskShape.contentsScale = scale
        maskShape.path = AntigravityGeometry.fourPointStarPath(in: side)
        gradient.removeAllAnimations()
        gradient.opacity = 1
        gradient.transform = CATransform3DIdentity

        if case .working = state {
            gradient.colors = [
                NSColor(red: 0.70, green: 0.53, blue: 1.0, alpha: 1).cgColor,
                NSColor(red: 0.49, green: 0.55, blue: 1.0, alpha: 1).cgColor,
                NSColor(red: 0.31, green: 0.77, blue: 1.0, alpha: 1).cgColor,
            ]
            gradient.startPoint = CGPoint(x: 0.1, y: 0.9)
            gradient.endPoint = CGPoint(x: 0.9, y: 0.1)
        } else {
            let color = state.antigravitySparkColor.cgColor
            gradient.colors = [color, color]
        }

        guard state.spinnerAnimates else { return }

        let breathe = CAAnimationGroup()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.52
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1.0
        shrink.toValue = 0.80
        breathe.animations = [fade, shrink]
        breathe.duration = 0.78
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breathe.isRemovedOnCompletion = false
        gradient.add(breathe, forKey: "breathe")
    }
}

// MARK: - Main Mascot Sprite

struct AntigravitySprite: NSViewRepresentable {
    let script: ClawdScript
    let unit: CGFloat
    var slotWidth: CGFloat = 0

    func makeNSView(context: Context) -> AntigravitySpriteView {
        AntigravitySpriteView()
    }

    func updateNSView(_ view: AntigravitySpriteView, context: Context) {
        view.configure(script: script, unit: unit, slotWidth: slotWidth)
    }
}

final class AntigravitySpriteView: NSView {
    private var script: ClawdScript?
    private var unit: CGFloat = 0
    private var slotWidth: CGFloat = 0
    private var playedSize: CGSize = .zero
    private var playedScale: CGFloat = 0

    /// Base mark container (handles micro-float and celebration dissolve).
    private let markContainer = CALayer()
    /// Official mark filled with flowing aurora gradient or solid state color.
    private let markGradient = CAGradientLayer()
    private let markMask = CAShapeLayer()
    /// Rising emerald wash clipped inside the official mark during celebration.
    private let washGradient = CAGradientLayer()
    private let washMask = CAShapeLayer()
    /// Alert symbol (! or ?) nested inside the bottom arch recess.
    private let badgeLayer = CATextLayer()
    /// Celebration green ring & checkmark.
    private let ringContainer = CALayer()
    private let ringLayer = CAShapeLayer()
    private let checkLayer = CAShapeLayer()
    /// Right-side four-point star shown during whole-island celebration.
    private let sparkContainer = CALayer()
    private let sparkBrandLayer = CAGradientLayer()
    private let sparkBrandMask = CAShapeLayer()
    private let sparkGreenLayer = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false

        markGradient.mask = markMask
        washGradient.mask = washMask
        markContainer.addSublayer(markGradient)
        markContainer.addSublayer(washGradient)

        ringLayer.fillColor = nil
        ringLayer.lineCap = .round
        checkLayer.fillColor = nil
        checkLayer.lineCap = .round
        checkLayer.lineJoin = .round
        ringContainer.addSublayer(ringLayer)
        ringContainer.addSublayer(checkLayer)

        sparkBrandLayer.mask = sparkBrandMask
        sparkContainer.addSublayer(sparkBrandLayer)
        sparkContainer.addSublayer(sparkGreenLayer)

        badgeLayer.alignmentMode = .center
        badgeLayer.isWrapped = false

        layer?.addSublayer(markContainer)
        layer?.addSublayer(badgeLayer)
        layer?.addSublayer(ringContainer)
        layer?.addSublayer(sparkContainer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(script: ClawdScript, unit: CGFloat, slotWidth: CGFloat) {
        guard script != self.script || unit != self.unit || slotWidth != self.slotWidth else { return }
        self.script = script
        self.unit = unit
        self.slotWidth = slotWidth
        play()
    }

    override func layout() {
        super.layout()
        if bounds.size != playedSize { play() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        play()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if window?.backingScaleFactor != playedScale { play() }
    }

    private var side: CGFloat { 15 * unit }
    private var center: CGPoint { CGPoint(x: unit + side / 2, y: bounds.midY) }

    private func play() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        for sub in [markContainer, markGradient, washGradient, badgeLayer, ringContainer, ringLayer, checkLayer, sparkContainer, sparkBrandLayer, sparkGreenLayer] {
            sub.removeAllAnimations()
            sub.opacity = 0
            sub.transform = CATransform3DIdentity
        }

        guard let script, let window, unit > 0, bounds.width > 0, bounds.height > 0 else { return }
        playedSize = bounds.size
        playedScale = window.backingScaleFactor
        let scale = playedScale
        let s = side
        let box = CGRect(x: 0, y: 0, width: s, height: s)
        let markPath = AntigravityGeometry.officialMarkPath(in: s)

        // Position all containers at the left slot center (matching CodexSprite).
        for container in [markContainer, ringContainer] {
            container.bounds = box
            container.position = center
            container.contentsScale = scale
        }

        markGradient.frame = box
        markGradient.contentsScale = scale
        markMask.frame = box
        markMask.contentsScale = scale
        markMask.path = markPath

        washGradient.frame = box
        washGradient.contentsScale = scale
        washMask.frame = box
        washMask.contentsScale = scale
        washMask.path = markPath

        ringLayer.frame = box
        ringLayer.contentsScale = scale
        ringLayer.path = AntigravityGeometry.ringPath(in: s)
        ringLayer.strokeColor = antigravityGreen.cgColor
        ringLayer.lineWidth = s * 0.088
        ringLayer.strokeEnd = 1

        checkLayer.frame = box
        checkLayer.contentsScale = scale
        checkLayer.path = AntigravityGeometry.checkPath(in: s)
        checkLayer.strokeColor = antigravityGreen.cgColor
        checkLayer.lineWidth = s * 0.098
        checkLayer.strokeEnd = 1

        switch script {
        case .typing:
            playWorking(side: s)
        case .idle:
            playIdle()
        case .alert(let question), .enterThenAlert(let question):
            playAlert(question: question, side: s, scale: scale)
        case .celebrate(let prop):
            playCelebrate(prop: prop, scale: scale)
        }
    }

    private func applyBrandGradient(to layer: CAGradientLayer) {
        layer.colors = [
            NSColor(red: 0.70, green: 0.53, blue: 1.0, alpha: 1).cgColor,
            NSColor(red: 0.49, green: 0.55, blue: 1.0, alpha: 1).cgColor,
            NSColor(red: 0.31, green: 0.77, blue: 1.0, alpha: 1).cgColor,
        ]
        layer.locations = [0.0, 0.52, 1.0]
        layer.startPoint = CGPoint(x: 0.12, y: 0.92)
        layer.endPoint = CGPoint(x: 0.88, y: 0.08)
    }

    private func playWorking(side s: CGFloat) {
        markContainer.opacity = 1
        markGradient.opacity = 1

        // High-contrast deep-indigo -> violet -> electric-cyan -> luminous-crest wave
        // sweeping continuously upward from bottom wings to top apex.
        markGradient.colors = [
            antigravityIndigo.cgColor,
            NSColor(red: 0.55, green: 0.36, blue: 0.96, alpha: 1).cgColor,
            NSColor(red: 0.38, green: 0.77, blue: 1.0, alpha: 1).cgColor,
            NSColor(red: 0.90, green: 0.98, blue: 1.0, alpha: 1).cgColor,
            NSColor(red: 0.49, green: 0.55, blue: 1.0, alpha: 1).cgColor,
            antigravityIndigo.cgColor,
        ]
        markGradient.locations = [0.0, 0.24, 0.44, 0.54, 0.68, 1.0]
        markGradient.startPoint = CGPoint(x: 0.5, y: -1.1)
        markGradient.endPoint = CGPoint(x: 0.5, y: 0.2)

        let flowStart = CABasicAnimation(keyPath: "startPoint")
        flowStart.fromValue = NSValue(point: NSPoint(x: 0.5, y: -1.1))
        flowStart.toValue = NSValue(point: NSPoint(x: 0.5, y: 0.9))

        let flowEnd = CABasicAnimation(keyPath: "endPoint")
        flowEnd.fromValue = NSValue(point: NSPoint(x: 0.5, y: 0.2))
        flowEnd.toValue = NSValue(point: NSPoint(x: 0.5, y: 2.2))

        let flowGroup = CAAnimationGroup()
        flowGroup.animations = [flowStart, flowEnd]
        flowGroup.duration = 1.55
        flowGroup.repeatCount = .infinity
        flowGroup.isRemovedOnCompletion = false
        markGradient.add(flowGroup, forKey: "auroraFlow")

        // Subtle magnetic-levitation micro-float (calm, not bouncy)
        let floatAnim = CABasicAnimation(keyPath: "transform.translation.y")
        floatAnim.fromValue = -s * 0.018
        floatAnim.toValue = s * 0.018
        floatAnim.duration = 1.3
        floatAnim.autoreverses = true
        floatAnim.repeatCount = .infinity
        floatAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        floatAnim.isRemovedOnCompletion = false
        markContainer.add(floatAnim, forKey: "levitate")
    }

    private func playIdle() {
        markContainer.opacity = 0.72
        markGradient.opacity = 1
        applyBrandGradient(to: markGradient)
    }

    private func playAlert(question: Bool, side s: CGFloat, scale: CGFloat) {
        // Completely stationary bright yellow mark; pulsing ! or ? nested in bottom arch.
        markContainer.opacity = 1
        markContainer.transform = CATransform3DConcat(
            CATransform3DMakeScale(0.96, 0.96, 1),
            CATransform3DMakeTranslation(0, s * 0.03, 0)
        )
        markGradient.opacity = 1
        markGradient.colors = [antigravityYellow.cgColor, antigravityYellow.cgColor]
        markGradient.locations = [0, 1]

        let fontSize = max(7, s * 0.35)
        let font = NSFont.systemFont(ofSize: fontSize, weight: .heavy)
        badgeLayer.string = NSAttributedString(
            string: question ? "?" : "!",
            attributes: [
                .font: font,
                .foregroundColor: antigravityYellow,
            ]
        )
        badgeLayer.contentsScale = scale
        let badgeHeight = ceil(fontSize * 1.15)
        badgeLayer.bounds = CGRect(x: 0, y: 0, width: s * 0.5, height: badgeHeight)
        // Nested cleanly inside the natural bottom arch recess (y-up coordinates)
        badgeLayer.position = CGPoint(x: center.x, y: center.y - s * 0.25)
        badgeLayer.opacity = 1

        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.42
        pulse.duration = 0.6
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.isRemovedOnCompletion = false
        badgeLayer.add(pulse, forKey: "alertPulse")
    }

    private func playCelebrate(prop: ClawdProp, scale: CGFloat) {
        let now = CACurrentMediaTime()
        let easeInOut = CAMediaTimingFunction(name: .easeInEaseOut)
        let easeOut = CAMediaTimingFunction(name: .easeOut)

        // Stage 1: Brand mark receives an upward emerald green wash (0.00 - 0.55s)
        markContainer.opacity = 1
        markGradient.opacity = 1
        applyBrandGradient(to: markGradient)

        washGradient.opacity = 1
        washGradient.colors = [
            antigravityGreen.cgColor,
            NSColor(red: 0.65, green: 0.95, blue: 0.82, alpha: 1).cgColor,
            antigravityGreen.withAlphaComponent(0).cgColor,
        ]
        washGradient.locations = [0.0, 0.72, 1.0]
        washGradient.startPoint = CGPoint(x: 0.5, y: -1.1)
        washGradient.endPoint = CGPoint(x: 0.5, y: -0.1)

        let washStart = CABasicAnimation(keyPath: "startPoint")
        washStart.fromValue = NSValue(point: NSPoint(x: 0.5, y: -1.1))
        washStart.toValue = NSValue(point: NSPoint(x: 0.5, y: 0.95))
        let washEnd = CABasicAnimation(keyPath: "endPoint")
        washEnd.fromValue = NSValue(point: NSPoint(x: 0.5, y: -0.1))
        washEnd.toValue = NSValue(point: NSPoint(x: 0.5, y: 1.95))
        let washGroup = CAAnimationGroup()
        washGroup.animations = [washStart, washEnd]
        washGroup.duration = AntigravityTiming.washDuration
        washGroup.timingFunction = easeInOut
        washGroup.fillMode = .forwards
        washGroup.isRemovedOnCompletion = false
        washGradient.add(washGroup, forKey: "greenWash")

        // Stage 2a: Green mark softly dissolves inward (0.52 - 1.00s)
        let markFade = CABasicAnimation(keyPath: "opacity")
        markFade.fromValue = 1.0
        markFade.toValue = 0.0
        let markShrink = CABasicAnimation(keyPath: "transform.scale")
        markShrink.fromValue = 1.0
        markShrink.toValue = 0.84
        let dissolve = CAAnimationGroup()
        dissolve.animations = [markFade, markShrink]
        dissolve.beginTime = now + AntigravityTiming.dissolveStart
        dissolve.duration = AntigravityTiming.dissolveDuration
        dissolve.timingFunction = easeInOut
        dissolve.fillMode = .forwards
        dissolve.isRemovedOnCompletion = false
        markContainer.add(dissolve, forKey: "dissolve")

        // Stage 2b: Clockwise green ring sweeps around (0.46 - 1.00s)
        ringContainer.opacity = 1
        ringLayer.opacity = 1
        ringLayer.strokeEnd = 0
        let ringDraw = CABasicAnimation(keyPath: "strokeEnd")
        ringDraw.fromValue = 0.0
        ringDraw.toValue = 1.0
        ringDraw.beginTime = now + AntigravityTiming.ringStart
        ringDraw.duration = AntigravityTiming.ringDuration
        ringDraw.timingFunction = easeOut
        ringDraw.fillMode = .forwards
        ringDraw.isRemovedOnCompletion = false
        ringLayer.add(ringDraw, forKey: "ringDraw")

        // Stage 3: Checkmark draws inside the ring (0.78 - 1.12s)
        checkLayer.opacity = 1
        checkLayer.strokeEnd = 0
        let checkDraw = CABasicAnimation(keyPath: "strokeEnd")
        checkDraw.fromValue = 0.0
        checkDraw.toValue = 1.0
        checkDraw.beginTime = now + AntigravityTiming.checkStart
        checkDraw.duration = AntigravityTiming.checkDuration
        checkDraw.timingFunction = easeOut
        checkDraw.fillMode = .forwards
        checkDraw.isRemovedOnCompletion = false
        checkLayer.add(checkDraw, forKey: "checkDraw")

        // Gentle fade-out after hold (2.05 - 2.50s)
        let fadeOut = CABasicAnimation(keyPath: "opacity")
        fadeOut.fromValue = 1.0
        fadeOut.toValue = 0.0
        let fadeScale = CABasicAnimation(keyPath: "transform.scale")
        fadeScale.fromValue = 1.0
        fadeScale.toValue = 0.92
        let vanish = CAAnimationGroup()
        vanish.animations = [fadeOut, fadeScale]
        vanish.beginTime = now + AntigravityTiming.holdEnd
        vanish.duration = AntigravityTiming.fadeDuration
        vanish.timingFunction = easeInOut
        vanish.fillMode = .forwards
        vanish.isRemovedOnCompletion = false
        ringContainer.add(vanish, forKey: "vanish")

        // In the whole island, keep the right-side four-point star visible:
        // it transitions smoothly from violet-cyan to emerald green with the
        // wash, then fades out together with the ring and checkmark.
        guard prop != .spectrum else { return }
        let sparkSide = ceil(15 * 1.3)
        let sparkBox = CGRect(x: 0, y: 0, width: sparkSide, height: sparkSide)
        let starPath = AntigravityGeometry.fourPointStarPath(in: sparkSide)

        sparkContainer.bounds = sparkBox
        sparkContainer.position = CGPoint(x: bounds.width - max(slotWidth, sparkSide) / 2, y: bounds.midY)
        sparkContainer.contentsScale = scale
        sparkContainer.opacity = 1

        sparkBrandLayer.frame = sparkBox
        sparkBrandLayer.contentsScale = scale
        applyBrandGradient(to: sparkBrandLayer)
        sparkBrandMask.frame = sparkBox
        sparkBrandMask.contentsScale = scale
        sparkBrandMask.path = starPath
        sparkBrandLayer.opacity = 1

        sparkGreenLayer.frame = sparkBox
        sparkGreenLayer.contentsScale = scale
        sparkGreenLayer.path = starPath
        sparkGreenLayer.fillColor = antigravityGreen.cgColor
        sparkGreenLayer.opacity = 0

        let sparkToGreen = CABasicAnimation(keyPath: "opacity")
        sparkToGreen.fromValue = 0.0
        sparkToGreen.toValue = 1.0
        sparkToGreen.beginTime = now + 0.25
        sparkToGreen.duration = 0.30
        sparkToGreen.timingFunction = easeInOut
        sparkToGreen.fillMode = .forwards
        sparkToGreen.isRemovedOnCompletion = false
        sparkGreenLayer.add(sparkToGreen, forKey: "sparkToGreen")

        let sparkFadeOut = CABasicAnimation(keyPath: "opacity")
        sparkFadeOut.fromValue = 1.0
        sparkFadeOut.toValue = 0.0
        sparkFadeOut.beginTime = now + AntigravityTiming.holdEnd
        sparkFadeOut.duration = AntigravityTiming.fadeDuration
        sparkFadeOut.timingFunction = easeInOut
        sparkFadeOut.fillMode = .forwards
        sparkFadeOut.isRemovedOnCompletion = false
        sparkContainer.add(sparkFadeOut, forKey: "sparkVanish")
    }
}
