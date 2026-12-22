import SwiftUI
import UIKit

/// The touch under a list you can put in order. SwiftUI's own drag and drop can't move the page
/// as you reach its edge, and a drag gesture on a row stops the page scrolling, so this puts two
/// recognisers on the page's scroll view: a row's grip is taken at once, the rest of a row after
/// a short hold. Heights are measured from the top of the list, so they stay right as it scrolls.
struct RowHold: UIViewRepresentable {
    var row: CGFloat
    var began: (CGFloat) -> Void
    var moved: (CGFloat) -> Void
    /// cancelled, and whether it was by the grip
    var ended: (Bool, Bool) -> Void

    func makeUIView(context: Context) -> HoldView { HoldView() }
    func updateUIView(_ v: HoldView, context: Context) { v.began = began; v.moved = moved; v.ended = ended }
    static func dismantleUIView(_ v: HoldView, coordinator: ()) { v.letGoOfPage() }

    final class HoldView: UIView, UIGestureRecognizerDelegate {
        var began: (CGFloat) -> Void = { _ in }
        var moved: (CGFloat) -> Void = { _ in }
        var ended: (Bool, Bool) -> Void = { _, _ in }
        /// how far in from the right the grip reaches
        private let gripWidth: CGFloat = 60
        private weak var page: UIScrollView?
        private lazy var grip = recogniser(0)
        private lazy var hold = recogniser(0.3)
        private weak var live: UIGestureRecognizer?
        private var link: CADisplayLink?

        private func recogniser(_ wait: TimeInterval) -> UILongPressGestureRecognizer {
            let g = UILongPressGestureRecognizer(target: self, action: #selector(changed))
            g.minimumPressDuration = wait
            g.delegate = self
            return g
        }

        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; backgroundColor = .clear }
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { letGoOfPage(); return }
            var v = superview
            while let x = v, !(x is UIScrollView) { v = x.superview }
            guard let s = v as? UIScrollView, s !== page else { return }
            letGoOfPage()
            page = s
            s.addGestureRecognizer(grip)
            s.addGestureRecognizer(hold)
        }

        func letGoOfPage() {
            stop()
            page?.removeGestureRecognizer(grip)
            page?.removeGestureRecognizer(hold)
            page = nil
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool {
            guard live == nil else { return false }
            let p = t.location(in: self)
            guard bounds.contains(p) else { return false }
            return (g === grip) == (p.x > bounds.width - gripWidth)
        }

        @objc private func changed(_ g: UILongPressGestureRecognizer) {
            switch g.state {
            case .began:
                live = g
                // the page keeps still while a row's in hand; it only moves at its edges, below
                page?.panGestureRecognizer.isEnabled = false
                began(g.location(in: self).y)
                let l = CADisplayLink(target: self, selector: #selector(tick))
                l.add(to: .main, forMode: .common)
                link = l
            case .changed: moved(g.location(in: self).y)
            case .ended: stop(); ended(false, g === grip)
            case .cancelled, .failed: if live != nil { stop(); ended(true, g === grip) }
            default: break
            }
        }

        private func stop() {
            link?.invalidate(); link = nil
            live = nil
            page?.panGestureRecognizer.isEnabled = true
        }

        /// near the top or the bottom of the page it scrolls, faster the closer to the edge
        @objc private func tick() {
            guard let g = live, let s = page, let frame = s.superview else { return }
            let y = g.location(in: frame).y - s.frame.minY
            let up: CGFloat = 150, down = s.bounds.height - 170
            var by: CGFloat = 0
            if y < up { by = -min(1, (up - y) / 90) * 13 } else if y > down { by = min(1, (y - down) / 90) * 13 }
            guard by != 0 else { return }
            let low = -s.adjustedContentInset.top
            let high = max(low, s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom)
            let to = min(high, max(low, s.contentOffset.y + by))
            guard to != s.contentOffset.y else { return }
            s.contentOffset.y = to
            moved(g.location(in: self).y)
        }
    }
}
