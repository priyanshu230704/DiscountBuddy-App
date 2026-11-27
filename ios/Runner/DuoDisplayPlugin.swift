import Flutter
import UIKit

/// Reads iOS 27.1 vertical-bar placement and reserved-region geometry and
/// streams it to Flutter. Detection uses `UITraitCollection.verticalBarEdge`
/// and `UIView.reservedRegions`, never a device name or a screen-size check.
final class DuoDisplayPlugin: NSObject, FlutterStreamHandler {
  static let shared = DuoDisplayPlugin()

  private let methodChannelName = "com.discountbuddy.iosapp/duo_display"
  private let eventChannelName = "com.discountbuddy.iosapp/duo_display/events"

  private var eventSink: FlutterEventSink?
  private var lastSignature: String?
  private var probe: UIView?
  private var flutterView: UIView?
  private var publishScheduled = false

  private override init() {
    super.init()
  }

  func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let methodChannel = FlutterMethodChannel(
      name: methodChannelName,
      binaryMessenger: messenger
    )
    methodChannel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      if call.method == "getGeometry" {
        result(self.currentPayload())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let eventChannel = FlutterEventChannel(
      name: eventChannelName,
      binaryMessenger: messenger
    )
    eventChannel.setStreamHandler(self)
  }

  func attachToFlutterViewIfNeeded() {
    guard probe == nil else {
      schedulePublish()
      return
    }
    guard let controller = Self.flutterViewController(),
          let view = controller.view else {
      return
    }
    flutterView = view

    if #available(iOS 27.1, *) {
      let probeView = DuoDisplayProbeView(frame: view.bounds)
      probeView.translatesAutoresizingMaskIntoConstraints = false
      probeView.onGeometryChange = { [weak self] in
        self?.schedulePublish()
      }
      view.insertSubview(probeView, at: 0)
      NSLayoutConstraint.activate([
        probeView.topAnchor.constraint(equalTo: view.topAnchor),
        probeView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        probeView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        probeView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      ])
      probe = probeView
      probeView.setNeedsUpdateConstraints()
    }

    schedulePublish()
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    lastSignature = nil
    attachToFlutterViewIfNeeded()
    events(currentPayload())
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func schedulePublish() {
    if publishScheduled { return }
    publishScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.publishScheduled = false
      self.publish()
    }
  }

  private func publish() {
    let payload = currentPayload()
    let signature = String(describing: payload)
    if signature == lastSignature { return }
    lastSignature = signature
    eventSink?(payload)
  }

  private func currentPayload() -> [String: Any] {
    if #available(iOS 27.1, *) {
      let source = probe ?? flutterView
      if let source {
        return Self.geometryPayload(from: source, flutterView: flutterView ?? source)
      }
    }
    return Self.inactivePayload()
  }

  @available(iOS 27.1, *)
  private static func geometryPayload(from source: UIView, flutterView: UIView) -> [String: Any] {
    let edge = source.traitCollection.verticalBarEdge
    let edgeName = edgeLabel(edge)
    let usesVertical = edge != .unspecified
    let bounds = flutterView.bounds
    let safe = flutterView.safeAreaInsets

    var payload: [String: Any] = [
      "usesVerticalNavigation": usesVertical,
      "verticalBarEdge": edgeName,
      "layoutDirection": flutterView.effectiveUserInterfaceLayoutDirection == .rightToLeft
        ? "rtl" : "ltr",
      "viewWidth": rounded(bounds.width),
      "viewHeight": rounded(bounds.height),
      "safeArea": insetsMap(safe),
      "occlusionRegions": regionMaps(
        source.reservedRegions(kind: .occlusion, options: .includeInactive),
        from: source,
        to: flutterView,
        kind: "occlusion"
      ),
      "divisionRegions": regionMaps(
        source.reservedRegions(kind: .division, options: .includeInactive),
        from: source,
        to: flutterView,
        kind: "division"
      ),
    ]

    guard usesVertical else {
      payload["barFrame"] = NSNull()
      payload["barExtent"] = 0
      return payload
    }

    let extent = barExtent(edge: edge, in: source, flutterView: flutterView)
    payload["barExtent"] = rounded(extent)
    guard extent > 1 else {
      payload["barFrame"] = NSNull()
      return payload
    }

    let directional: NSDirectionalRectEdge = edge == .leading ? .leading : .trailing
    let region = UIView.LayoutRegion.bar(onEdge: directional, extent: extent)
    let guide = source.layoutGuide(for: region)
    let guideFrame = source.convert(guide.layoutFrame, to: flutterView)
    // System vertical bars sit in the trailing/leading safe-area inset, outside
    // the content safe area. The layout guide can describe a second region
    // inside that safe area; use it only when it actually lies in the inset.
    let strip = synthesizedBarFrame(extent: extent, edge: edge, in: flutterView)
    let guideOverlap = strip.intersection(guideFrame)
    let guideMatchesStrip =
      !guideFrame.isNull &&
      guideOverlap.width >= guideFrame.width * 0.8 &&
      guideOverlap.height >= guideFrame.height * 0.8 &&
      guideFrame.width > 1 &&
      guideFrame.height > 1
    var frame = guideMatchesStrip ? guideFrame : strip
    frame = frame.intersection(flutterView.bounds)
    frame = excluding(
      frame,
      regions: source.reservedRegions(kind: .occlusion, options: []),
      from: source,
      to: flutterView,
      mode: .verticalSlice
    )
    frame = excluding(
      frame,
      regions: source.reservedRegions(kind: .division, options: []),
      from: source,
      to: flutterView,
      mode: .horizontalSlice
    )

    if frame.width < 1 || frame.height < 1 || frame.isNull || frame.isInfinite {
      payload["barFrame"] = NSNull()
    } else {
      payload["barFrame"] = rectMap(frame)
    }
    return payload
  }

  @available(iOS 27.1, *)
  private static func barExtent(
    edge: UIVerticalBarEdge,
    in source: UIView,
    flutterView: UIView
  ) -> CGFloat {
    let onRight = barIsOnRight(edge: edge, in: flutterView)
    let safe = flutterView.safeAreaInsets
    let inset = onRight ? safe.right : safe.left
    if inset > 1 {
      return inset
    }

    // The vertical status bar is an occlusion region on the bar edge. Its
    // frame already includes the system's margins, so its width is the
    // reserved strip when the safe-area inset has not been applied yet.
    var width: CGFloat = 0
    let regions = source.reservedRegions(kind: .occlusion, options: .includeInactive)
    for region in regions {
      let frame = source.convert(region.frame, to: flutterView)
      let touchesEdge = onRight
        ? frame.maxX >= flutterView.bounds.maxX - 1
        : frame.minX <= flutterView.bounds.minX + 1
      if touchesEdge {
        width = max(width, frame.width)
      }
    }
    return width
  }

  @available(iOS 27.1, *)
  private static func barIsOnRight(edge: UIVerticalBarEdge, in view: UIView) -> Bool {
    let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
    switch edge {
    case .leading:
      return rtl
    case .trailing:
      return !rtl
    default:
      return true
    }
  }

  @available(iOS 27.1, *)
  private static func synthesizedBarFrame(
    extent: CGFloat,
    edge: UIVerticalBarEdge,
    in view: UIView
  ) -> CGRect {
    let onRight = barIsOnRight(edge: edge, in: view)
    let safe = view.safeAreaInsets
    let x = onRight ? view.bounds.width - extent : 0
    let y = safe.top
    let height = max(0, view.bounds.height - safe.top - safe.bottom)
    return CGRect(x: x, y: y, width: extent, height: height)
  }

  private enum SliceMode {
    case verticalSlice
    case horizontalSlice
  }

  @available(iOS 27.1, *)
  private static func excluding(
    _ frame: CGRect,
    regions: [UIView.ReservedRegion],
    from source: UIView,
    to flutterView: UIView,
    mode: SliceMode
  ) -> CGRect {
    var result = frame
    for region in regions where region.isActive {
      let reserved = source.convert(region.frame, to: flutterView)
      let overlap = result.intersection(reserved)
      if overlap.isNull || overlap.isEmpty { continue }
      switch mode {
      case .verticalSlice:
        let above = CGRect(
          x: result.minX,
          y: result.minY,
          width: result.width,
          height: max(0, overlap.minY - result.minY)
        )
        let below = CGRect(
          x: result.minX,
          y: overlap.maxY,
          width: result.width,
          height: max(0, result.maxY - overlap.maxY)
        )
        if below.height >= above.height && below.height > 1 {
          result = below
        } else if above.height > 1 {
          result = above
        }
      case .horizontalSlice:
        if result.midX >= reserved.midX {
          let x = max(result.minX, reserved.maxX)
          result = CGRect(
            x: x,
            y: result.minY,
            width: max(0, result.maxX - x),
            height: result.height
          )
        } else {
          let maxX = min(result.maxX, reserved.minX)
          result = CGRect(
            x: result.minX,
            y: result.minY,
            width: max(0, maxX - result.minX),
            height: result.height
          )
        }
      }
    }
    return result
  }

  @available(iOS 27.1, *)
  private static func regionMaps(
    _ regions: [UIView.ReservedRegion],
    from source: UIView,
    to flutterView: UIView,
    kind: String
  ) -> [[String: Any]] {
    regions.map { region in
      let frame = source.convert(region.frame, to: flutterView)
      return [
        "kind": kind,
        "id": region.id.description,
        "isActive": region.isActive,
        "x": rounded(frame.origin.x),
        "y": rounded(frame.origin.y),
        "width": rounded(frame.width),
        "height": rounded(frame.height),
        "marginTop": rounded(region.margins.top),
        "marginLeft": rounded(region.margins.left),
        "marginBottom": rounded(region.margins.bottom),
        "marginRight": rounded(region.margins.right),
      ]
    }
  }

  @available(iOS 27.1, *)
  private static func edgeLabel(_ edge: UIVerticalBarEdge) -> String {
    switch edge {
    case .leading:
      return "leading"
    case .trailing:
      return "trailing"
    default:
      return "unspecified"
    }
  }

  private static func inactivePayload() -> [String: Any] {
    [
      "usesVerticalNavigation": false,
      "verticalBarEdge": "unspecified",
      "layoutDirection": "ltr",
      "viewWidth": 0,
      "viewHeight": 0,
      "safeArea": insetsMap(.zero),
      "occlusionRegions": [[String: Any]](),
      "divisionRegions": [[String: Any]](),
      "barFrame": NSNull(),
      "barExtent": 0,
    ]
  }

  private static func flutterViewController() -> FlutterViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    for scene in scenes {
      for window in scene.windows where window.isKeyWindow {
        if let controller = window.rootViewController as? FlutterViewController {
          return controller
        }
      }
    }
    for scene in scenes {
      for window in scene.windows {
        if let controller = window.rootViewController as? FlutterViewController {
          return controller
        }
      }
    }
    return nil
  }

  private static func rectMap(_ rect: CGRect) -> [String: Double] {
    [
      "x": rounded(rect.origin.x),
      "y": rounded(rect.origin.y),
      "width": rounded(rect.width),
      "height": rounded(rect.height),
    ]
  }

  private static func insetsMap(_ insets: UIEdgeInsets) -> [String: Double] {
    [
      "top": rounded(insets.top),
      "left": rounded(insets.left),
      "bottom": rounded(insets.bottom),
      "right": rounded(insets.right),
    ]
  }

  private static func rounded(_ value: CGFloat) -> Double {
    (Double(value) * 100).rounded() / 100
  }
}

@available(iOS 27.1, *)
private final class DuoDisplayProbeView: UIView {
  var onGeometryChange: (() -> Void)?
  private var traitRegistration: (any UITraitChangeRegistration)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .clear
    isOpaque = false
    isAccessibilityElement = false
    traitRegistration = registerForTraitChanges(
      UITraitCollection.systemTraitsAffectingVerticalBarEdge,
      action: #selector(handleVerticalBarTraits)
    )
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  @objc private func handleVerticalBarTraits() {
    onGeometryChange?()
  }

  override func updateConstraints() {
    // Reading reserved regions here subscribes UIKit to geometry changes.
    _ = reservedRegions(kind: .occlusion, options: .includeInactive)
    _ = reservedRegions(kind: .division, options: .includeInactive)
    super.updateConstraints()
    onGeometryChange?()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    onGeometryChange?()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    onGeometryChange?()
  }

  override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
    super.traitCollectionDidChange(previousTraitCollection)
    onGeometryChange?()
  }
}
