//
//  CodexSprite.swift
//  EncoreNotch
//
//  Codex in the closed notch: a blue ">_" in a ring, and a pulsing blue dot
//  in place of Claude Code's asterisk. Like Clawd, frames are drawn once and
//  played by Core Animation.
//

import AppKit
import ClaudeMonitorKit
import SwiftUI

let codexBlue = NSColor(red: 0.30, green: 0.56, blue: 1.0, alpha: 1)

extension ClaudeSessionState {
    /// The dot's colour: blue while Codex works, as the spinner is orange for Claude.
    var codexDotColor: NSColor {
        switch self {
        case .working: return codexBlue
        case .compacting: return NSColor(red: 0.55, green: 0.62, blue: 1, alpha: 1)
        case .waitingForApproval: return NSColor(red: 1, green: 0.76, blue: 0.2, alpha: 1)
        case .failed: return .systemRed
        case .waitingForInput: return .gray
        }
    }
}

enum CodexTiming {
    /// The cursor blinks fast before turning into a check mark.
    static let quickBlink: TimeInterval = 0.3
    /// Petals spin away while a green ring and check mark take their place.
    static let morph: TimeInterval = 0.45
    static let hold: TimeInterval = 0.85
    static let vanish: TimeInterval = 0.4
    static var vanishStart: TimeInterval { quickBlink + morph + hold }
    static var end: TimeInterval { vanishStart + vanish }
    /// How long the island shows a completed Codex task.
    static var celebration: TimeInterval { end + 0.6 }

    /// The spectrum returns as the check mark fades.
    static func spectrumAppears(for prop: ClawdProp) -> TimeInterval? {
        switch prop {
        case .spectrum, .swap: return vanishStart + vanish / 2
        case .asterisk: return nil
        }
    }
}

// MARK: - The dot

/// Replaces Claude Code's asterisk for Codex: a small blue dot that breathes
/// while Codex works and holds still while it waits.
struct CodexDot: NSViewRepresentable {
    let state: ClaudeSessionState
    var size: CGFloat = 13

    func makeNSView(context: Context) -> CodexDotView {
        CodexDotView()
    }

    func updateNSView(_ view: CodexDotView, context: Context) {
        view.configure(color: state.codexDotColor, animates: state.spinnerAnimates, size: size)
    }
}

final class CodexDotView: NSView {
    private let dot = CALayer()
    private var color = NSColor.clear
    private var animates = false
    private var size: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(dot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil(size * 1.3), height: ceil(size * 1.3))
    }

    func configure(color: NSColor, animates: Bool, size: CGFloat) {
        guard color != self.color || animates != self.animates || size != self.size else { return }
        let sizeChanged = size != self.size
        self.color = color
        self.animates = animates
        self.size = size
        if sizeChanged { invalidateIntrinsicContentSize() }
        applyAppearance()
    }

    override func layout() {
        super.layout()
        applyAppearance()
    }

    /// Core Animation drops animations when a view leaves its window.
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
        dot.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        dot.position = CGPoint(x: bounds.midX, y: bounds.midY)
        dot.contentsScale = window.backingScaleFactor
        dot.contents = CodexRenderer(scale: window.backingScaleFactor).dot(side: side, color: color)
        dot.removeAllAnimations()
        dot.opacity = 1
        guard animates else { return }

        let breathe = CAAnimationGroup()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0.35
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = 0.78
        breathe.animations = [fade, shrink]
        breathe.duration = 0.8
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breathe.isRemovedOnCompletion = false
        dot.add(breathe, forKey: "breathe")
    }
}

// MARK: - Drawing

let codexGreen = NSColor(red: 0.30, green: 0.85, blue: 0.45, alpha: 1)
/// While Codex waits for an answer, everything turns yellow and holds still.
let codexYellow = NSColor(red: 1, green: 0.76, blue: 0.2, alpha: 1)

struct CodexRenderer {
    let scale: CGFloat

    private func image(side: CGFloat, draw: @escaping (CGRect) -> Void) -> CGImage? {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            draw(rect)
            return true
        }
        var rect = NSRect(x: 0, y: 0, width: side, height: side)
        let hints: [NSImageRep.HintKey: Any] = [
            .ctm: NSAffineTransform(transform: AffineTransform(scaleByX: scale, byY: scale)),
        ]
        return image.cgImage(forProposedRect: &rect, context: nil, hints: hints)
    }

    /// A plain dot, half the width of its frame so it sits small beside the notch.
    func dot(side: CGFloat, color: NSColor) -> CGImage? {
        image(side: side) { rect in
            let diameter = side * 0.5
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: rect.midX - diameter / 2, y: rect.midY - diameter / 2, width: diameter, height: diameter)).fill()
        }
    }

    private func lineWidth(_ side: CGFloat) -> CGFloat { max(1, side * 0.08) }

    /// Six round petals around a centre, after Codex's earlier app icon: an
    /// outline in blue, filled black so nothing shows through.
    func petals(side: CGFloat, color: NSColor = codexBlue) -> CGImage? {
        image(side: side) { rect in
            let width = lineWidth(side)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let petal = side * 0.27
            let distance = side / 2 - petal - width / 2
            func blossom(petalRadius: CGFloat, coreRadius: CGFloat) -> NSBezierPath {
                let path = NSBezierPath(ovalIn: CGRect(x: center.x - coreRadius, y: center.y - coreRadius, width: coreRadius * 2, height: coreRadius * 2))
                for index in 0..<6 {
                    let angle = CGFloat(index) * .pi / 3 + .pi / 6
                    let c = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
                    path.append(NSBezierPath(ovalIn: CGRect(x: c.x - petalRadius, y: c.y - petalRadius, width: petalRadius * 2, height: petalRadius * 2)))
                }
                path.windingRule = .nonZero
                return path
            }
            color.setFill()
            blossom(petalRadius: petal, coreRadius: distance).fill()
            NSColor.black.setFill()
            blossom(petalRadius: petal - width, coreRadius: distance).fill()
        }
    }

    /// The finished task: a green ring, filled black.
    func ring(side: CGFloat, color: NSColor) -> CGImage? {
        image(side: side) { rect in
            let width = lineWidth(side)
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: width / 2, dy: width / 2))
            ring.lineWidth = width
            NSColor.black.setFill()
            ring.fill()
            color.setStroke()
            ring.stroke()
        }
    }

    /// Text drawn in the middle, on a clear background so the petals can turn
    /// behind it: ">_", "> ", ">?", ">!" or "✓".
    func glyph(side: CGFloat, text: String, color: NSColor = codexBlue) -> CGImage? {
        image(side: side) { rect in
            let isCheck = text == "✓"
            let font = isCheck
                ? NSFont.systemFont(ofSize: side * 0.5, weight: .heavy)
                : NSFont.monospacedSystemFont(ofSize: side * 0.36, weight: .bold)
            let string = NSAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: color,
            ])
            let size = string.size()
            string.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        }
    }
}

// MARK: - The mascot

/// Codex's counterpart to Clawd, driven by the same scripts.
struct CodexSprite: NSViewRepresentable {
    let script: ClawdScript
    let unit: CGFloat
    /// For whole-island scripts: the width of the right slot holding the dot.
    var slotWidth: CGFloat = 0

    func makeNSView(context: Context) -> CodexSpriteView {
        CodexSpriteView()
    }

    func updateNSView(_ view: CodexSpriteView, context: Context) {
        view.configure(script: script, unit: unit, slotWidth: slotWidth)
    }
}

final class CodexSpriteView: NSView {
    private var script: ClawdScript?
    private var unit: CGFloat = 0
    private var slotWidth: CGFloat = 0
    private var playedSize: CGSize = .zero
    private var playedScale: CGFloat = 0

    /// The petals, which turn slowly, or the green ring once a task is done.
    private let shell = CALayer()
    /// The text, which stays upright while the petals turn.
    private let glyph = CALayer()
    private let dot = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        for sublayer in [dot, shell, glyph] {
            sublayer.contentsGravity = .resize
            layer?.addSublayer(sublayer)
        }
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

    /// The petals' width, a little shorter than Clawd so they fit the row.
    private var side: CGFloat { 15 * unit }
    /// Where the mascot sits: the left of the canvas, like Clawd.
    private var center: CGPoint { CGPoint(x: unit + side / 2, y: bounds.midY) }

    private func play() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        for sublayer in [shell, glyph, dot] {
            sublayer.removeAllAnimations()
            sublayer.contents = nil
            sublayer.opacity = 1
            sublayer.transform = CATransform3DIdentity
        }
        guard let script, let window, unit > 0, bounds.width > 0 else { return }
        playedSize = bounds.size
        playedScale = window.backingScaleFactor
        let renderer = CodexRenderer(scale: playedScale)
        for sublayer in [shell, glyph, dot] {
            sublayer.contentsScale = playedScale
            sublayer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            sublayer.position = center
        }
        shell.contents = renderer.petals(side: side)

        switch script {
        case .typing:
            spinPetals()
            loop(glyphs: [">_", "> "], renderer, each: 0.5)
        case .idle:
            glyph.contents = renderer.glyph(side: side, text: ">_")
        case .alert(let question):
            shell.contents = renderer.petals(side: side, color: codexYellow)
            loop(glyphs: [">_", question ? ">?" : ">!"], renderer, each: 0.45, color: codexYellow)
        case .enterThenAlert(let question):
            shell.contents = renderer.petals(side: side, color: codexYellow)
            popIn()
            loop(glyphs: [">_", question ? ">?" : ">!"], renderer, each: 0.45, color: codexYellow)
        case .celebrate(let prop):
            playCelebration(renderer, prop: prop)
        }
    }

    private func spinPetals(period: CFTimeInterval = 9) {
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * CGFloat.pi
        spin.duration = period
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        shell.add(spin, forKey: "spin")
    }

    /// Appears with a small bounce, for taking over the island to ask.
    private func popIn() {
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [0, 1.15, 1]
        pop.keyTimes = [0, 0.7, 1]
        pop.duration = 0.35
        // The petals hold still while Codex waits, so they bounce in with the text.
        for layer in [shell, glyph] { layer.add(pop, forKey: "pop") }
    }

    private func loop(glyphs: [String], _ renderer: CodexRenderer, each: TimeInterval, color: NSColor = codexBlue) {
        let images = glyphs.compactMap { renderer.glyph(side: side, text: $0, color: color) }
        guard let first = images.first else { return }
        glyph.contents = first
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = images
        animation.calculationMode = .discrete
        animation.duration = each * TimeInterval(images.count)
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        glyph.add(animation, forKey: "loop")
    }

    private func add(_ animation: CAKeyframeAnimation?, to layer: CALayer, key: String, begin: CFTimeInterval) {
        guard let animation else { return }
        animation.beginTime = begin
        layer.add(animation, forKey: key)
    }

    private func playCelebration(_ renderer: CodexRenderer, prop kind: ClawdProp) {
        let duration = CodexTiming.celebration
        let blinkEnd = CodexTiming.quickBlink
        let morphEnd = blinkEnd + CodexTiming.morph
        let vanishStart = CodexTiming.vanishStart
        let end = CodexTiming.end
        let begin = shell.convertTime(CACurrentMediaTime(), from: nil)

        // The cursor blinks fast, shrinks away, and a green check pops up.
        var glyphContents = Track<CGImage>()
        let blink = [">_", "> ", ">_", "> "].compactMap { renderer.glyph(side: side, text: $0) }
        for (index, image) in blink.enumerated() {
            glyphContents.add(image, at: blinkEnd / Double(blink.count) * Double(index))
        }
        let checkAt = blinkEnd + CodexTiming.morph * 0.4
        if let check = renderer.glyph(side: side, text: "✓", color: codexGreen) {
            glyphContents.add(check, at: checkAt)
        }
        var glyphScale = Track<NSNumber>()
        glyphScale.add(1, at: 0)
        glyphScale.add(1, at: blinkEnd)
        glyphScale.add(0.2, at: checkAt)
        glyphScale.add(1.25, at: checkAt + 0.15)
        glyphScale.add(1, at: morphEnd)
        glyphScale.add(1, at: vanishStart)
        glyphScale.add(0.4, at: end)

        // The petals spin quickly and fade while the green ring grows in.
        var shellContents = Track<CGImage>()
        if let petals = renderer.petals(side: side) { shellContents.add(petals, at: 0) }
        if let ring = renderer.ring(side: side, color: codexGreen) { shellContents.add(ring, at: checkAt) }
        var shellTransform = Track<NSValue>()
        func turn(_ angle: CGFloat, scale: CGFloat) -> NSValue {
            NSValue(caTransform3D: CATransform3DScale(CATransform3DMakeRotation(angle, 0, 0, 1), scale, scale, 1))
        }
        shellTransform.add(turn(0, scale: 1), at: 0)
        shellTransform.add(turn(-0.5, scale: 1), at: blinkEnd)
        shellTransform.add(turn(-2.2, scale: 0.6), at: checkAt)
        shellTransform.add(turn(0, scale: 0.75), at: checkAt + 0.001)
        shellTransform.add(turn(0, scale: 1.12), at: checkAt + 0.15)
        shellTransform.add(turn(0, scale: 1), at: morphEnd)
        shellTransform.add(turn(0, scale: 1), at: vanishStart)
        shellTransform.add(turn(0, scale: 0.4), at: end)

        var fade = Track<NSNumber>()
        fade.add(1, at: 0)
        fade.add(1, at: vanishStart)
        fade.add(0, at: end)

        add(glyphContents.animation(keyPath: "contents", duration: duration, discrete: true), to: glyph, key: "contents", begin: begin)
        add(glyphScale.animation(keyPath: "transform.scale", duration: duration, discrete: false), to: glyph, key: "scale", begin: begin)
        add(shellContents.animation(keyPath: "contents", duration: duration, discrete: true), to: shell, key: "contents", begin: begin)
        add(shellTransform.animation(keyPath: "transform", duration: duration, discrete: false), to: shell, key: "transform", begin: begin)
        for layer in [shell, glyph] {
            add(fade.animation(keyPath: "opacity", duration: duration, discrete: false), to: layer, key: "fade", begin: begin)
        }

        // In the whole island, the dot in the right slot fades with the check;
        // with music playing the spectrum takes its place.
        guard kind != .spectrum else { return }
        let dotSide = ceil(15 * 1.3)
        dot.bounds = CGRect(x: 0, y: 0, width: dotSide, height: dotSide)
        dot.position = CGPoint(x: bounds.width - max(slotWidth, dotSide) / 2, y: bounds.midY)
        dot.contents = renderer.dot(side: dotSide, color: codexBlue)
        // The dot turns green with the check mark, then fades with it.
        var dotContents = Track<CGImage>()
        if let blue = renderer.dot(side: dotSide, color: codexBlue) { dotContents.add(blue, at: 0) }
        if let green = renderer.dot(side: dotSide, color: codexGreen) { dotContents.add(green, at: checkAt) }
        add(dotContents.animation(keyPath: "contents", duration: duration, discrete: true), to: dot, key: "contents", begin: begin)
        add(fade.animation(keyPath: "opacity", duration: duration, discrete: false), to: dot, key: "fade", begin: begin)
    }
}
