import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:discount_buddy/design/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Fits the existing phone UI to the window iOS actually provides.
///
/// Windows up to [fullBleedMaxWidth] — current iPhones, and the iPhone Duo
/// outer display — stay full-bleed. A camera or status strip on one side is
/// taken from that side's safe-area inset only, so the opposite edge does
/// not move. The app background fills the strip; foreground content does not.
///
/// The unfolded inner display is a landscape window. iOS will not rotate
/// that window to portrait, so a portrait-only lock turns the whole UI
/// sideways inside it. While the window is landscape and wider than
/// [fullBleedMaxWidth], this frame accepts landscape so the UI stays
/// upright, and the content fills that window. A side inset, when iOS
/// reports one, is taken from that edge only. The scaffold colour shows
/// in that strip; the other side runs to the edge of the window.
///
/// On iPhone Duo that strip is the system vertical bar. The vertical nav
/// host draws the shell tabs and the page back control there, and this
/// frame keeps every page in the space beside it.
class AdaptiveWindowFrame extends StatefulWidget {
  const AdaptiveWindowFrame({super.key, required this.child});

  final Widget child;

  @override
  State<AdaptiveWindowFrame> createState() => _AdaptiveWindowFrameState();

  /// Widest window that keeps the current full-bleed phone layout.
  ///
  /// iPhone Pro Max is 440pt. The Duo outer display is 466pt. The unfolded
  /// inner display is 669pt or 951pt. 500 sits in the gap between those.
  static const double fullBleedMaxWidth = 500;

  /// Duo parks the status bar in the side rail, so the top inset is 0 and
  /// the header sits on the glass. Phones already report about 59pt and
  /// are left alone because they fill the window.
  static const double minTopInset = 20;
}

class _AdaptiveWindowFrameState extends State<AdaptiveWindowFrame>
    with WidgetsBindingObserver {
  AdaptiveOrientation? _applied;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncOrientation());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    _syncOrientation();
  }

  /// Portrait stays locked on phone-shaped windows. A landscape window wider
  /// than a phone is the Duo inner display: matching it keeps the UI upright.
  /// Requesting portrait there, or leaving rotation free, turns this screen.
  void _syncOrientation() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final view = views.first;
    final dpr = view.devicePixelRatio;
    if (dpr == 0) return;
    final size = view.physicalSize / dpr;
    final policy = resolveAdaptiveOrientation(size: size);
    if (policy == _applied) return;
    _applied = policy;
    SystemChrome.setPreferredOrientations(policy.orientations);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final window = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : media.size.width,
          constraints.hasBoundedHeight
              ? constraints.maxHeight
              : media.size.height,
        );
        final placement = resolveAdaptiveWindow(
          window: window,
          padding: media.padding,
          viewPadding: media.viewPadding,
          features: media.displayFeatures,
        );
        // The child stays in this same slot when the window resizes, so a
        // fold does not rebuild the navigator or drop tab and form state.
        return ColoredBox(
          color: AppColors.background,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fromRect(
                rect: placement.contentRect,
                child: MediaQuery(
                  data: placement.mediaQueryFor(media),
                  child: widget.child,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Portrait on a phone. Landscape only for the unfolded inner display, where
/// both sides are past a phone. A closed Duo that is still landscape because
/// of that lock is phone-tall, and must return to portrait instead of keeping
/// the wide layout.
enum AdaptiveOrientation { portraitOnly, landscapeOnly }

extension on AdaptiveOrientation {
  List<DeviceOrientation> get orientations {
    switch (this) {
      case AdaptiveOrientation.portraitOnly:
        return const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ];
      case AdaptiveOrientation.landscapeOnly:
        return const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ];
    }
  }
}

AdaptiveOrientation resolveAdaptiveOrientation({required Size size}) {
  final short = math.min(size.width, size.height);
  final unfolded =
      size.width > size.height &&
      size.width > AdaptiveWindowFrame.fullBleedMaxWidth &&
      short > AdaptiveWindowFrame.fullBleedMaxWidth;
  if (unfolded) return AdaptiveOrientation.landscapeOnly;
  return AdaptiveOrientation.portraitOnly;
}

/// Where the phone UI sits inside a window, in logical pixels.
class AdaptiveWindowPlacement {
  const AdaptiveWindowPlacement({
    required this.window,
    required this.contentRect,
  });

  final Size window;
  final Rect contentRect;

  bool get fillsWindow =>
      contentRect.left.abs() < 0.5 &&
      contentRect.top.abs() < 0.5 &&
      (contentRect.width - window.width).abs() < 0.5 &&
      (contentRect.height - window.height).abs() < 0.5;

  /// [media] unchanged when the content fills the window, so existing
  /// iPhones keep their safe areas and edge-to-edge artwork.
  MediaQueryData mediaQueryFor(MediaQueryData media) {
    if (fillsWindow) return media;
    return media.copyWith(
      size: contentRect.size,
      padding: _verticalInsets(media.padding),
      viewPadding: _verticalInsets(media.viewPadding),
      displayFeatures: const [],
    );
  }

  EdgeInsets _verticalInsets(EdgeInsets insets) {
    var top = contentRect.top <= 0
        ? insets.top
        : math.max(0.0, insets.top - contentRect.top);
    if (top < AdaptiveWindowFrame.minTopInset) {
      top = AdaptiveWindowFrame.minTopInset;
    }
    final below = window.height - contentRect.bottom;
    final bottom = below <= 0
        ? insets.bottom
        : math.max(0.0, insets.bottom - below);
    return EdgeInsets.only(top: top, bottom: bottom);
  }
}

/// Resolves [window] into a content rect from the live insets and hinges.
///
/// Side insets use the larger of [padding] and [viewPadding] on each edge
/// separately. Nothing here is a fixed Duo margin.
AdaptiveWindowPlacement resolveAdaptiveWindow({
  required Size window,
  required EdgeInsets padding,
  EdgeInsets viewPadding = EdgeInsets.zero,
  List<DisplayFeature> features = const [],
}) {
  if (window.width <= 0 || window.height <= 0) {
    return AdaptiveWindowPlacement(window: window, contentRect: Rect.zero);
  }

  var left = _inset(math.max(padding.left, viewPadding.left), window.width);
  var right = _inset(math.max(padding.right, viewPadding.right), window.width);
  for (final feature in features) {
    if (feature.type == DisplayFeatureType.hinge ||
        feature.type == DisplayFeatureType.fold) {
      continue;
    }
    final bounds = feature.bounds;
    if (bounds.right >= window.width - 1 && bounds.left > 0) {
      right = math.max(right, _inset(window.width - bounds.left, window.width));
    } else if (bounds.left <= 0 && bounds.right < window.width) {
      left = math.max(left, _inset(bounds.right, window.width));
    }
  }
  if (left + right > window.width) {
    final scale = window.width / (left + right);
    left *= scale;
    right *= scale;
  }

  final usable = Rect.fromLTRB(left, 0, window.width - right, window.height);
  final clear = _largestClearRect(usable, features);
  return AdaptiveWindowPlacement(window: window, contentRect: clear);
}

double _inset(double value, double limit) {
  if (value.isNaN || value <= 0 || limit <= 0) return 0;
  return math.min(value, limit);
}

/// Largest region of [space] that does not cross a half-open hinge or fold.
///
/// A flat hinge is the seam on a fully open display and does not move content.
/// This Flutter version does not report iOS display features; the branch is
/// here for when the engine starts sending them.
Rect _largestClearRect(Rect space, List<DisplayFeature> features) {
  var regions = <Rect>[space];
  for (final feature in features) {
    final blocks =
        feature.state == DisplayFeatureState.postureHalfOpened &&
        (feature.type == DisplayFeatureType.hinge ||
            feature.type == DisplayFeatureType.fold ||
            feature.type == DisplayFeatureType.unknown);
    if (!blocks) continue;
    final next = <Rect>[];
    for (final region in regions) {
      next.addAll(_subtract(region, feature.bounds));
    }
    if (next.isNotEmpty) regions = next;
  }
  regions.sort((a, b) {
    final byArea = (b.width * b.height).compareTo(a.width * a.height);
    if (byArea != 0) return byArea;
    return a.left.compareTo(b.left);
  });
  return regions.first;
}

List<Rect> _subtract(Rect space, Rect obstacle) {
  final hit = space.intersect(obstacle);
  if (hit.width <= 0 || hit.height <= 0) return [space];
  final parts = <Rect>[
    if (hit.top > space.top)
      Rect.fromLTRB(space.left, space.top, space.right, hit.top),
    if (hit.bottom < space.bottom)
      Rect.fromLTRB(space.left, hit.bottom, space.right, space.bottom),
    if (hit.left > space.left)
      Rect.fromLTRB(space.left, hit.top, hit.left, hit.bottom),
    if (hit.right < space.right)
      Rect.fromLTRB(hit.right, hit.top, space.right, hit.bottom),
  ];
  return [
    for (final part in parts)
      if (part.width > 1 && part.height > 1) part,
  ];
}
