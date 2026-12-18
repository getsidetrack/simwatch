import SwiftUI

// Use the live window's controls as the ruler, including when the sidebar collapses.
struct UpgradeLight: NSViewRepresentable {
  let version: String?
  let action: () -> Void

  func makeNSView(context: Context) -> Anchor { Anchor() }
  func updateNSView(_ view: Anchor, context: Context) {
    view.action = action
    view.version = version
    view.position()
  }
  static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.remove() }

  final class Anchor: NSView {
    var version: String?
    var action: (() -> Void)?
    private let light = Light()
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      remove()
      guard let window else { return }
      light.target = self
      light.action = #selector(pressed)
      for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification,
                   NSWindow.didResignKeyNotification, NSWindow.didExitFullScreenNotification,
                   NSWindow.didEnterFullScreenNotification] {
        NotificationCenter.default.addObserver(self, selector: #selector(position), name: name, object: window)
      }
      position()
    }
    override func layout() {
      super.layout()
      position()
    }
    func remove() {
      NotificationCenter.default.removeObserver(self)
      light.removeFromSuperview()
    }
    @objc private func pressed() { action?() }
    @objc func position() {
      guard let version, let window,
            let green = window.standardWindowButton(.zoomButton),
            let yellow = window.standardWindowButton(.miniaturizeButton),
            !green.isHiddenOrHasHiddenAncestor else {
        light.removeFromSuperview()
        return
      }
      let zoom = green.convert(green.bounds, to: nil)
      let minimize = yellow.convert(yellow.bounds, to: nil)
      let step = zoom.midX - minimize.midX
      guard abs(step) > 0 else { return }
      let frame = zoom.offsetBy(dx: step, dy: 0)
      var ancestor = green.superview
      while let parent = ancestor, !parent.bounds.contains(parent.convert(frame, from: nil)) {
        ancestor = parent.superview
      }
      guard let parent = ancestor else { return }
      if light.superview !== parent { parent.addSubview(light) }
      light.frame = parent.convert(frame, from: nil)
      light.toolTip = "Upgrade to Simwatch " + version
      light.setAccessibilityLabel(light.toolTip)
      light.needsDisplay = true
    }
  }

  private final class Light: NSButton {
    private var hovering = false
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      if let tracking { removeTrackingArea(tracking) }
      let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                owner: self, userInfo: nil)
      tracking = area
      addTrackingArea(area)
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
      let size = min(bounds.width, bounds.height)
      let circle = NSBezierPath(ovalIn: NSRect(x: bounds.midX - size/2, y: bounds.midY - size/2,
                                              width: size, height: size).insetBy(dx: 0.25, dy: 0.25))
      let purple = NSColor(srgbRed: 0.68, green: 0.34, blue: 0.96, alpha: 1)
      (isHighlighted ? purple.shadow(withLevel: 0.23) ?? purple : purple).setFill()
      circle.fill()
      NSColor.black.withAlphaComponent(0.18).setStroke()
      circle.lineWidth = 0.5
      circle.stroke()
      if hovering || isHighlighted {
        let arrow = NSBezierPath()
        let x = bounds.midX, y = bounds.midY
        arrow.move(to: .init(x: x, y: y - 3))
        arrow.line(to: .init(x: x, y: y + 3))
        arrow.move(to: .init(x: x - 2.5, y: y + 0.5))
        arrow.line(to: .init(x: x, y: y + 3))
        arrow.line(to: .init(x: x + 2.5, y: y + 0.5))
        arrow.lineWidth = 1.4
        arrow.lineCapStyle = .round
        NSColor.black.withAlphaComponent(0.65).setStroke()
        arrow.stroke()
      }
    }
  }
}
