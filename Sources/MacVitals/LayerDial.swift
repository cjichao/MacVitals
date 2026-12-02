import AppKit
import SwiftUI

struct LayerDial: NSViewRepresentable {
    let fraction: Double?
    let accent: Color
    let dark: Bool
    let reduceMotion: Bool
    func makeNSView(context: Context) -> DialView { DialView(frame: .zero) }

    func updateNSView(_ view: DialView, context: Context) {
        view.update(fraction: fraction, accent: accent, dark: dark, reduceMotion: reduceMotion)
    }

    final class DialView: NSView {
        private let content = CALayer()
        private let meter = CALayer()
        private let arc = CAShapeLayer()
        private let arcGlow = CAShapeLayer()
        private let needle = CALayer()
        private let needleFill = CAGradientLayer()
        private let hub = CAShapeLayer()
        private let pin = CAShapeLayer()
        private var style: (accent: Color, dark: Bool)?
        private var fraction: Double?
        private var lastSize: CGSize?
        private static let radiansPerDegree = CGFloat.pi / 180

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            content.bounds = CGRect(origin: .zero, size: DialGeometry.size)
            layer?.addSublayer(content)
            meter.frame = content.bounds
            content.addSublayer(meter)
            for shape in [arc, arcGlow] {
                configureArc(shape, radius: 104, width: 4)
            }
            arcGlow.shadowRadius = 5
            arcGlow.shadowOffset = .zero

            let needlePath = CGMutablePath()
            needlePath.addLines(between: [CGPoint(x: 109, y: 10), CGPoint(x: 15, y: 13.2),
                                         CGPoint(x: 0, y: 10), CGPoint(x: 15, y: 6.8)])
            needlePath.closeSubpath()
            needle.bounds = CGRect(x: 0, y: 0, width: 109, height: 20)
            needle.anchorPoint = CGPoint(x: 15.0 / 109, y: 0.5)
            needle.shadowPath = needlePath
            needle.shadowRadius = 6
            needle.shadowOffset = .zero
            needleFill.frame = needle.bounds
            needleFill.startPoint = CGPoint(x: 0, y: 0.5)
            needleFill.endPoint = CGPoint(x: 1, y: 0.5)
            let mask = CAShapeLayer()
            mask.frame = needle.bounds
            mask.path = needlePath
            needleFill.mask = mask
            needle.addSublayer(needleFill)

            let pivot = DialGeometry.center
            needle.position = pivot
            hub.lineWidth = 1.4
            hub.path = circle(at: pivot, radius: 6.5)
            pin.path = circle(at: pivot, radius: 2)
            for sublayer in [arcGlow, arc, needle, hub, pin] { meter.addSublayer(sublayer) }
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            guard lastSize != bounds.size else { return }
            lastSize = bounds.size
            let scale = min(bounds.width / DialGeometry.size.width, bounds.height / DialGeometry.size.height)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            content.position = CGPoint(x: bounds.midX, y: bounds.midY)
            content.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
            CATransaction.commit()
        }
        func update(fraction: Double?, accent: Color, dark: Bool, reduceMotion: Bool) {
            let oldFraction = self.fraction
            let changed = oldFraction != fraction
            let visibleFraction = changed
                ? arc.presentation()?.strokeEnd ?? oldFraction.map { CGFloat($0) } : nil
            CATransaction.begin()
            defer { CATransaction.commit() }
            CATransaction.setDisableActions(true)
            meter.isHidden = fraction == nil
            self.fraction = fraction

            if style?.accent != accent || style?.dark != dark {
                let color = NSColor(accent)
                arc.strokeColor = color.cgColor
                arcGlow.isHidden = !dark
                arcGlow.strokeColor = color.withAlphaComponent(0.72).cgColor
                arcGlow.shadowColor = color.cgColor
                arcGlow.shadowOpacity = 0.85
                needleFill.colors = [color.withAlphaComponent(0.45).cgColor, color.cgColor,
                                     (dark ? NSColor.white : color).cgColor]
                needle.shadowColor = color.cgColor
                needle.shadowOpacity = dark ? 0.65 : 0
                hub.fillColor = (dark ? NSColor.black : .white).cgColor
                hub.strokeColor = color.cgColor
                pin.fillColor = color.cgColor
                style = (accent, dark)
            }

            if changed, let fraction {
                arc.strokeEnd = fraction
                arcGlow.strokeEnd = fraction
                needle.setAffineTransform(CGAffineTransform(rotationAngle: angle(at: fraction)))
            }
            if reduceMotion || fraction == nil {
                arc.removeAnimation(forKey: "strokeEnd")
                arcGlow.removeAnimation(forKey: "strokeEnd")
                needle.removeAnimation(forKey: "transform.rotation.z")
            } else if let fraction, let visibleFraction, oldFraction != nil {
                animate(arc, key: "strokeEnd", from: visibleFraction, to: fraction)
                if dark { animate(arcGlow, key: "strokeEnd", from: visibleFraction, to: fraction) }
                animate(needle, key: "transform.rotation.z",
                        from: angle(at: visibleFraction), to: angle(at: fraction))
            }

        }

        private func configureArc(_ shape: CAShapeLayer, radius: CGFloat, width: CGFloat) {
            let path = CGMutablePath()
            path.addRelativeArc(center: DialGeometry.center, radius: radius, startAngle: angle(at: 0),
                                delta: -DialGeometry.sweep * Self.radiansPerDegree)
            shape.path = path
            shape.lineWidth = width
            shape.lineCap = .round
            shape.fillColor = nil
            shape.strokeEnd = 0
        }

        private func animate(_ layer: CALayer, key: String, from: CGFloat, to: CGFloat) {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = 0.46
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: key)
        }

        private func angle(at fraction: CGFloat) -> CGFloat {
            -(DialGeometry.start + fraction * DialGeometry.sweep) * Self.radiansPerDegree
        }

        private func circle(at point: CGPoint, radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius,
                                     width: radius * 2, height: radius * 2), transform: nil)
        }
    }
}
