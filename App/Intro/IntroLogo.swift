import UIKit

/// The logo of the intro and its movement: the P comes in, its arcs are drawn, it slides left while the
/// word comes out from behind it, then all of it fades. Every number is that of the web and Android intros
/// (portalcast-tv-android tools/gen_intro_avd.py). Core Animation moves it, so it stays smooth while
/// the app is being built.
final class IntroLogo: UIView {
    static let length: TimeInterval = 1.84
    /// The slide is over: building the app no longer disturbs it.
    static let isStill: TimeInterval = 1.3

    private static let ground = UIColor(red: 0x05 / 255, green: 0x07 / 255, blue: 0x0F / 255, alpha: 1)
    /// The logo's own units: 42 % of a screen of 1920 by 1080.
    private static let screen = CGSize(width: 1920, height: 1080)
    private static let unit = screen.width * 0.42 / 398
    private static let slide = 167 / 1.1
    private static let symbolScale = 0.84

    /// Everything, in a screen of 1920 by 1080.
    private let canvas = CALayer()
    private let opening = CAShapeLayer()
    private let sliding = CALayer()
    private let symbol = CALayer()
    private let arcs = [CAShapeLayer(), CAShapeLayer()]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Self.ground
        canvas.bounds = CGRect(origin: .zero, size: Self.screen)
        layer.addSublayer(canvas)
        let logo = Self.group(x: Self.screen.width / 2 - 199 * Self.unit, y: Self.screen.height / 2 - 48 * Self.unit, scale: Self.unit)
        let inner = Self.group(x: 32, y: 6, scale: 1.1)
        canvas.addSublayer(logo)
        logo.addSublayer(inner)

        let word = Self.group(x: -12, y: 0, scale: 1)
        word.addSublayer(Self.stroke(Self.letters, width: 7, color: UIColor(red: 0xEA / 255, green: 0xF2 / 255, blue: 1, alpha: 1)))
        opening.path = Self.opened(1)
        word.mask = opening
        inner.addSublayer(word)

        inner.addSublayer(sliding)
        // Grows around its own middle.
        symbol.bounds = CGRect(x: 46, y: 52, width: 0, height: 0)
        symbol.anchorPoint = .zero
        symbol.position = CGPoint(x: 0, y: 40)
        symbol.transform = CATransform3DMakeScale(Self.symbolScale, Self.symbolScale, 1)
        sliding.addSublayer(symbol)
        addSymbol()
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let scale = bounds.width / Self.screen.width
        canvas.transform = CATransform3DMakeScale(scale, scale, 1)
        CATransaction.commit()
    }

    // MARK: Movement

    func play() {
        let begin = CACurrentMediaTime()
        func move(_ layer: CALayer, _ key: String, from: Any, to: Any, at start: Double, for length: Double, _ curve: CAMediaTimingFunction) {
            let step = CABasicAnimation(keyPath: key)
            step.fromValue = from
            step.toValue = to
            step.beginTime = layer.convertTime(begin, from: nil) + start
            step.duration = length
            step.timingFunction = curve
            step.fillMode = .both
            step.isRemovedOnCompletion = false
            layer.add(step, forKey: key)
        }
        let comesIn = CAMediaTimingFunction(controlPoints: 0, 0, 0.2, 1)
        let goesOver = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        move(symbol, "opacity", from: 0, to: 1, at: 0, for: 0.42, comesIn)
        move(symbol, "transform.scale", from: Self.symbolScale * 0.85, to: Self.symbolScale, at: 0, for: 0.42, comesIn)
        move(arcs[0], "strokeEnd", from: 0, to: 1, at: 0.3, for: 0.28, comesIn)
        move(arcs[1], "strokeEnd", from: 0, to: 1, at: 0.44, for: 0.3, comesIn)
        move(sliding, "transform.translation.x", from: Self.slide, to: 0, at: 0.74, for: 0.52, goesOver)
        move(opening, "path", from: Self.opened(0), to: Self.opened(1), at: 0.74, for: 0.52, goesOver)
        // The ground too: the app is under it.
        move(layer, "opacity", from: 1, to: 0, at: 1.58, for: 0.26, CAMediaTimingFunction(name: .linear))
    }

    // MARK: Drawing

    /// Moves and enlarges what is in it, from the top left.
    private static func group(x: Double, y: Double, scale: Double) -> CALayer {
        let layer = CALayer()
        layer.anchorPoint = .zero
        layer.position = CGPoint(x: x, y: y)
        layer.transform = CATransform3DMakeScale(scale, scale, 1)
        return layer
    }

    private static func stroke(_ path: CGPath, width: Double, color: UIColor = .black) -> CAShapeLayer {
        let shape = CAShapeLayer()
        shape.path = path
        shape.fillColor = nil
        shape.strokeColor = color.cgColor
        shape.lineWidth = width
        shape.lineCap = .round
        shape.lineJoin = .round
        // Drawn sharp at the size it is shown.
        shape.contentsScale = 4
        return shape
    }

    /// Where the word shows: a window that opens to the right as the P leaves.
    private static func opened(_ part: Double) -> CGPath {
        let left = (25.9 + 167) / 1.1 + 2 - (slide + 20) * part
        return CGPath(rect: CGRect(x: left, y: -20, width: 345 * part, height: 120), transform: nil)
    }

    private func addSymbol() {
        let disc = CAShapeLayer()
        disc.path = Self.path { $0.arc(46, 52, 17, from: 0, to: 360) }
        disc.fillColor = UIColor(red: 0x0B / 255, green: 0x12 / 255, blue: 0x26 / 255, alpha: 1).cgColor

        let colors = CAGradientLayer()
        colors.anchorPoint = .zero
        colors.bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        colors.startPoint = CGPoint(x: 0.16, y: 0.1)
        colors.endPoint = CGPoint(x: 0.88, y: 0.92)
        colors.colors = [
            UIColor(red: 0x22 / 255, green: 0xD3 / 255, blue: 0xEE / 255, alpha: 1), UIColor(red: 0x3B / 255, green: 0x82 / 255, blue: 0xF6 / 255, alpha: 1),
            UIColor(red: 0x7C / 255, green: 0x5C / 255, blue: 1, alpha: 1),
        ].map(\.cgColor)
        let shapes = CALayer()
        let stem = Self.path {
            $0.move(to: CGPoint(x: 24, y: 52))
            $0.addLine(to: CGPoint(x: 24, y: 88))
        }
        shapes.addSublayer(Self.stroke(stem, width: 12))
        shapes.addSublayer(Self.stroke(Self.path { $0.arc(46, 52, 22, from: -20, to: 290) }, width: 12))
        arcs[0].path = Self.path { $0.arc(46, 52, 35, from: -62, to: -28) }
        arcs[1].path = Self.path { $0.arc(46, 52, 46, from: -57, to: -33) }
        arcs[1].opacity = 0.55
        for arc in arcs {
            arc.fillColor = nil
            arc.strokeColor = UIColor.black.cgColor
            arc.lineWidth = 6.5
            arc.lineCap = .round
            arc.contentsScale = 4
            shapes.addSublayer(arc)
        }
        colors.mask = shapes

        let play = Self.stroke(Self.path {
            $0.addLines(between: [CGPoint(x: 41.5, y: 44), CGPoint(x: 55.5, y: 52), CGPoint(x: 41.5, y: 60)])
            $0.closeSubpath()
        }, width: 4, color: .white)
        play.fillColor = UIColor.white.cgColor
        for part in [disc, colors, play] as [CALayer] { symbol.addSublayer(part) }
    }

    private static func path(_ draw: (CGMutablePath) -> Void) -> CGPath {
        let path = CGMutablePath()
        draw(path)
        return path
    }

    /// "ortalcast"; the P is the symbol.
    private static let letters = path { p in
        func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
            p.move(to: CGPoint(x: x1, y: y1))
            p.addLine(to: CGPoint(x: x2, y: y2))
        }
        func t(_ x: Double) {
            p.move(to: CGPoint(x: x, y: 8))
            p.addLine(to: CGPoint(x: x, y: 46))
            p.arc(x + 10, 46, 10, from: 180, to: 90, joined: true)
            p.addLine(to: CGPoint(x: x + 12, y: 56))
            line(x - 8, 24, x + 10, 24)
        }
        p.arc(61, 40, 16, from: 0, to: 360)
        line(90, 56, 90, 24)
        p.arc(104, 38, 14, from: 180, to: 270)
        t(121)
        p.arc(162, 40, 16, from: 0, to: 360)
        line(178, 24, 178, 56)
        line(191, 4, 191, 56)
        p.arc(220, 40, 16, from: -40, to: -320)
        p.arc(261, 40, 16, from: 0, to: 360)
        line(277, 24, 277, 56)
        p.arc(300, 32, 10, height: 8, from: -30, to: -270)
        p.arc(300, 48, 10, height: 8, from: -90, to: 150, joined: true)
        t(323)
    }
}

private extension CGMutablePath {
    /// Degrees, clockwise on screen from the right; `to` below `from` goes the other way round.
    func arc(_ x: Double, _ y: Double, _ width: Double, height: Double? = nil, from: Double, to: Double, joined: Bool = false) {
        let height = height ?? width
        let (a, b) = (from * .pi / 180, to * .pi / 180)
        if !joined { move(to: CGPoint(x: x + width * cos(a), y: y + height * sin(a))) }
        // Short pieces: no question of which way round a circle goes.
        let steps = max(Int((abs(to - from) / 3).rounded(.up)), 1)
        for i in 1...steps {
            let angle = a + (b - a) * Double(i) / Double(steps)
            addLine(to: CGPoint(x: x + width * cos(angle), y: y + height * sin(angle)))
        }
    }
}
