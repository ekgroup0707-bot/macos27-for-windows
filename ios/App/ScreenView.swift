import UIKit

protocol ScreenViewDelegate: AnyObject {
    func move(_ p: CGPoint)
    func button(_ name: String, down: Bool, at p: CGPoint)
    func wheel(_ n: Int, at p: CGPoint)
}

/// VM の画面と、その上の指、Apple Pencil、マウス。位置は 0 から 1 の割合で渡す
final class ScreenView: UIView, UIPointerInteractionDelegate, UIGestureRecognizerDelegate {
    weak var delegate: ScreenViewDelegate?
    var trackpad = false { didSet { arrow.isHidden = !trackpad } }
    var nextRight = false { didSet { onRight(nextRight) } }
    var onRight: (Bool) -> Void = { _ in }
    var onZoom: (Bool) -> Void = { _ in }

    private let picture = CALayer(), arrow = CAShapeLayer(), ring = CAShapeLayer()
    private var size = CGSize(width: 1280, height: 720)
    private var zoom: CGFloat = 1, origin = CGPoint.zero
    private var cur = CGPoint(x: 0.5, y: 0.5)
    private var pressed: String?
    private var wheelRest: CGFloat = 0

    private enum What { case none, hold, drag, scroll, move }
    private struct One { let touch: UITouch; let start: CGPoint; let from: CGPoint; let at: TimeInterval; var last: CGPoint; var what = What.none; var again = false }
    private struct Two { var mid: CGPoint; var gap: CGFloat; var zoom: CGFloat; var origin: CGPoint; let start: CGPoint; let startGap: CGFloat; let at: TimeInterval; var moved = false, pinch = false, done = false }
    private var fingers: [UITouch] = [], one: One?, two: Two?, holdTimer: Timer?, lastTap: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        accessibilityIdentifier = "screen"
        picture.minificationFilter = .trilinear
        layer.addSublayer(picture)
        let p = UIBezierPath()
        for (i, q) in [(1, 1), (1, 19), (5.6, 14.8), (8.6, 22), (12, 20.6), (9, 13.6), (15.5, 13)].enumerated() {
            let q = CGPoint(x: q.0, y: q.1)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.close()
        arrow.path = p.cgPath
        arrow.fillColor = UIColor.white.cgColor
        arrow.strokeColor = UIColor.black.cgColor
        arrow.lineWidth = 1.3
        arrow.isHidden = true
        layer.addSublayer(arrow)
        ring.path = UIBezierPath(ovalIn: CGRect(x: -36, y: -36, width: 72, height: 72)).cgPath
        ring.fillColor = nil
        ring.strokeColor = UIColor.systemOrange.cgColor
        ring.lineWidth = 4
        ring.isHidden = true
        layer.addSublayer(ring)
        addInteraction(UIPointerInteraction(delegate: self))
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(scrolled))     // マウスのホイールとトラックパッド
        pan.allowedScrollTypesMask = .all
        pan.allowedTouchTypes = []
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) { fatalError() }

    func pointerInteraction(_ i: UIPointerInteraction, styleFor r: UIPointerRegion) -> UIPointerStyle? { .hidden() }

    private func quietly(_ f: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        f()
        CATransaction.commit()
    }

    func show(_ image: CGImage) {
        let s = CGSize(width: image.width, height: image.height)
        if s != size { size = s; place() }
        quietly { picture.contents = image }
    }

    // ---- 表示の位置と拡大
    private var scale: CGFloat { min(bounds.width / size.width, bounds.height / size.height) * zoom }

    override func layoutSubviews() { super.layoutSubviews(); place() }

    private func place() {
        zoom = min(6, max(1, zoom))
        let w = size.width * scale, h = size.height * scale
        origin.x = w <= bounds.width ? (bounds.width - w) / 2 : min(0, max(bounds.width - w, origin.x))
        origin.y = h <= bounds.height ? (bounds.height - h) / 2 : min(0, max(bounds.height - h, origin.y))
        quietly { picture.frame = CGRect(origin: origin, size: CGSize(width: w, height: h)) }
        placeArrow()
        onZoom(zoom > 1)
    }

    private var arrowPoint: CGPoint { CGPoint(x: origin.x + cur.x * size.width * scale, y: origin.y + cur.y * size.height * scale) }
    private func placeArrow() { quietly { arrow.position = arrowPoint } }

    func fit() { zoom = 1; place() }

    private func spot(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(1, max(0, (p.x - origin.x) / (size.width * scale))), y: min(1, max(0, (p.y - origin.y) / (size.height * scale))))
    }

    // 拡大中は、矢印が見えるように画面の方を動かす
    private func follow() {
        guard zoom > 1 else { return }
        let p = arrowPoint, m: CGFloat = 40
        if p.x < m { origin.x += m - p.x }
        if p.x > bounds.width - m { origin.x -= p.x - bounds.width + m }
        if p.y < m { origin.y += m - p.y }
        if p.y > bounds.height - m { origin.y -= p.y - bounds.height + m }
        place()
    }

    // ---- マウスの動き
    private func move(_ p: CGPoint) { cur = p; placeArrow(); delegate?.move(p) }

    private func press(_ b: String, _ p: CGPoint) {
        release()
        cur = p
        placeArrow()
        pressed = b
        delegate?.button(b, down: true, at: p)
    }

    private func release(_ p: CGPoint? = nil) {
        guard let b = pressed else { return }
        pressed = nil
        if let p { cur = p; placeArrow() }
        delegate?.button(b, down: false, at: cur)
    }

    private func click(_ p: CGPoint, _ b: String = "left") {
        var b = b
        if nextRight { b = "right"; nextRight = false }
        move(p)
        press(b, p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.release() }
    }

    // 指を上へ動かすと下の続きが出る (macOS のナチュラルなスクロール)
    private func scroll(_ dy: CGFloat) {
        wheelRest += dy
        let n = Int(wheelRest / 26)
        if n != 0 {
            wheelRest -= CGFloat(n) * 26
            delegate?.wheel(n, at: cur)
        }
    }

    func letGo() {
        release()
        fingers = []
        one = nil
        two = nil
        holdTimer?.invalidate()
        ring.isHidden = true
    }

    @objc private func hover(_ g: UIHoverGestureRecognizer) {
        guard pressed == nil, fingers.isEmpty, g.state == .began || g.state == .changed else { return }
        arrow.isHidden = false
        move(spot(g.location(in: self)))
    }

    @objc private func scrolled(_ g: UIPanGestureRecognizer) {
        scroll(-g.translation(in: self).y)
        g.setTranslation(.zero, in: self)
    }

    // ---- 指
    private func pair() -> (CGPoint, CGFloat) {
        let a = fingers[0].location(in: self), b = fingers[1].location(in: self)
        return (CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), max(1, hypot(a.x - b.x, a.y - b.y)))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let p = t.location(in: self)
            if t.type != .direct {
                arrow.isHidden = !(trackpad || t.type == .indirectPointer)
                let right = nextRight || (event?.buttonMask.contains(.secondary) ?? false)
                nextRight = false
                press(right ? "right" : "left", spot(p))
                continue
            }
            fingers.append(t)
            if fingers.count == 1 {
                one = One(touch: t, start: p, from: spot(p), at: t.timestamp, last: p, again: trackpad && t.timestamp - lastTap < 0.28)
                if !trackpad {
                    holdTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
                        guard let self, self.one?.what == What.none else { return }
                        self.one?.what = .hold
                        self.quietly { self.ring.position = p; self.ring.isHidden = false }
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                }
            } else if fingers.count == 2 {
                holdTimer?.invalidate()
                ring.isHidden = true
                if one?.what == .drag { release() }
                one = nil
                let (m, g) = pair()
                two = Two(mid: m, gap: g, zoom: zoom, origin: origin, start: m, startGap: g, at: t.timestamp)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches where t.type != .direct { move(spot(t.location(in: self))) }
        if var q = two, fingers.count == 2 {
            let (m, g) = pair()
            if hypot(m.x - q.start.x, m.y - q.start.y) > 10 || abs(g - q.startGap) > 14 { q.moved = true }
            if q.moved {
                if trackpad, !q.pinch, abs(g - q.startGap) < 40 {
                    scroll(q.mid.y - m.y)
                    q.mid = m
                } else {
                    if !q.pinch { q.pinch = true; q.mid = m; q.gap = g; q.zoom = zoom; q.origin = origin }
                    zoom = min(6, max(1, q.zoom * g / q.gap))
                    let k = zoom / q.zoom
                    origin = CGPoint(x: m.x - (q.mid.x - q.origin.x) * k, y: m.y - (q.mid.y - q.origin.y) * k)
                    place()
                }
            }
            two = q
            return
        }
        guard var o = one, touches.contains(o.touch) else { return }
        let p = o.touch.location(in: self), far = hypot(p.x - o.start.x, p.y - o.start.y) > 9
        if trackpad {
            if o.what == .none, far {
                o.what = o.again ? .drag : .move
                if o.again { press("left", cur) }
            }
            if o.what != .none {
                let dx = p.x - o.last.x, dy = p.y - o.last.y, v = 1 + min(1.6, hypot(dx, dy) / 14)
                move(CGPoint(x: min(1, max(0, cur.x + dx * v / (size.width * scale))), y: min(1, max(0, cur.y + dy * v / (size.height * scale)))))
                follow()
            }
        } else {
            if o.what == .none, far { holdTimer?.invalidate(); o.what = .scroll; move(o.from) }
            if o.what == .hold, far { o.what = .drag; ring.isHidden = true; press("left", o.from) }
            if o.what == .drag { move(spot(p)) }
            if o.what == .scroll { scroll(o.last.y - p.y) }
        }
        o.last = p
        one = o
    }

    private func lift(_ touches: Set<UITouch>, cancelled: Bool) {
        for t in touches {
            if t.type != .direct { release(spot(t.location(in: self))); continue }
            fingers.removeAll { $0 === t }
            if var q = two {
                if trackpad, !cancelled, !q.moved, !q.done, t.timestamp - q.at < 0.35 { q.done = true; click(cur, "right") }
                two = fingers.isEmpty ? nil : q
                continue
            }
            guard let o = one, o.touch === t else { continue }
            one = nil
            holdTimer?.invalidate()
            ring.isHidden = true
            switch o.what {
            case .drag: release(trackpad ? cur : spot(t.location(in: self)))
            case .hold where !cancelled: click(o.from, "right")
            case .none where !cancelled:
                if !trackpad { click(o.from) } else if t.timestamp - o.at < 0.3 { click(cur); lastTap = t.timestamp }
            default: break
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches, cancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches, cancelled: true) }
}
