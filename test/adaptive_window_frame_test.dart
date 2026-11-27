import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:discount_buddy/core/layout/adaptive_window_frame.dart';
import 'package:discount_buddy/design/app_colors.dart';

void main() {
  testWidgets('a current iPhone stays full-bleed, including its top inset', (
    tester,
  ) async {
    const window = Size(402, 874);
    const padding = EdgeInsets.only(top: 59, bottom: 34);
    await _pump(tester, window: window, padding: padding);

    expect(_origin(tester), Offset.zero);
    expect(_probeSize(tester), window);
    final media = _media(tester);
    expect(media.padding, padding);
    expect(media.size, window);
  });

  testWidgets('Pro Max and the Duo outer display stay full-bleed', (
    tester,
  ) async {
    for (final window in const [Size(440, 956), Size(466, 678)]) {
      await _pump(tester, window: window);
      expect(_probeSize(tester), window);
      expect(_origin(tester), Offset.zero);
    }
  });

  testWidgets(
    'closed Duo window measured on the simulator stays beside the rail',
    (tester) async {
      // iPhone Duo simulator, closed, Flutter MediaQuery on 29 Oct 2026:
      // 466×678, padding right 84, bottom 34, top 0, no display features.
      const window = Size(466, 678);
      const padding = EdgeInsets.only(right: 84, bottom: 34);
      await _pump(tester, window: window, padding: padding);

      final origin = _origin(tester);
      final size = _probeSize(tester);
      expect(origin, Offset.zero);
      expect(size, const Size(382, 678));
      final media = _media(tester);
      expect(media.padding.right, 0);
      expect(media.padding.top, AdaptiveWindowFrame.minTopInset);
      expect(media.padding.bottom, 34);
    },
  );

  testWidgets('outer display keeps each side inset on its own edge', (
    tester,
  ) async {
    const window = Size(466, 678);
    const padding = EdgeInsets.only(left: 20, top: 16, right: 70, bottom: 24);
    await _pump(tester, window: window, padding: padding);

    final origin = _origin(tester);
    final size = _probeSize(tester);
    expect(origin.dx, 20);
    expect(origin.dy, 0);
    expect(size.width, 466 - 20 - 70);
    expect(size.height, 678);
    expect(origin.dx + size.width, 466 - 70);

    final media = _media(tester);
    expect(media.padding.left, 0);
    expect(media.padding.right, 0);
    expect(media.padding.top, AdaptiveWindowFrame.minTopInset);
    expect(media.padding.bottom, 24);
  });

  testWidgets('a tall inner display stays full-bleed', (tester) async {
    const window = Size(669, 951);
    await _pump(tester, window: window);
    expect(_origin(tester), Offset.zero);
    expect(_probeSize(tester), window);
  });

  testWidgets('unfolded inner display fills the width beside a side inset', (
    tester,
  ) async {
    const window = Size(951, 669);
    const padding = EdgeInsets.only(right: 59, bottom: 21);
    await _pump(tester, window: window, padding: padding);

    final origin = _origin(tester);
    final size = _probeSize(tester);
    expect(origin, Offset.zero);
    expect(size, const Size(951 - 59, 669));

    final media = _media(tester);
    expect(media.padding.left, 0);
    expect(media.padding.right, 0);
    expect(media.padding.top, AdaptiveWindowFrame.minTopInset);
    expect(media.viewPadding.top, AdaptiveWindowFrame.minTopInset);
    expect(media.padding.bottom, 21);
    expect(media.viewInsets.bottom, 120);
  });

  testWidgets('a landscape Duo keeps a reported top inset that is already larger', (
    tester,
  ) async {
    const window = Size(678, 466);
    const padding = EdgeInsets.only(top: 48, right: 84, bottom: 21);
    await _pump(tester, window: window, padding: padding);

    expect(_media(tester).padding.top, 48);
  });

  testWidgets('asymmetric insets are not mirrored', (tester) async {
    const window = Size(951, 669);
    const padding = EdgeInsets.only(left: 12, right: 80);
    await _pump(tester, window: window, padding: padding);

    final origin = _origin(tester);
    final size = _probeSize(tester);
    expect(origin.dx, 12);
    expect(size.width, 951 - 80 - 12);
    expect(origin.dx + size.width, 951 - 80);
  });

  testWidgets('a half-open hinge is left clear of the content', (tester) async {
    const window = Size(951, 669);
    const hinge = Rect.fromLTRB(455, 0, 495, 669);
    await _pump(
      tester,
      window: window,
      features: const [
        DisplayFeature(
          bounds: hinge,
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureHalfOpened,
        ),
      ],
    );

    final origin = _origin(tester);
    final size = _probeSize(tester);
    final content = Rect.fromLTWH(
      origin.dx,
      origin.dy,
      size.width,
      size.height,
    );
    expect(content.overlaps(hinge), isFalse);
    // The right pane is 1pt wider, so the UI sits there rather than on the hinge.
    expect(origin.dx, greaterThanOrEqualTo(hinge.right));
    expect(size.width, 456);
  });

  testWidgets('a flat hinge does not shrink the open display', (tester) async {
    const window = Size(951, 669);
    await _pump(
      tester,
      window: window,
      features: const [
        DisplayFeature(
          bounds: Rect.fromLTRB(455, 0, 495, 669),
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureFlat,
        ),
      ],
    );

    expect(_origin(tester), Offset.zero);
    expect(_probeSize(tester), window);
  });

  testWidgets('a right-edge cutout keeps foreground out of its bounds', (
    tester,
  ) async {
    const window = Size(951, 669);
    const cutout = Rect.fromLTRB(880, 180, 951, 420);
    await _pump(
      tester,
      window: window,
      features: const [
        DisplayFeature(
          bounds: cutout,
          type: DisplayFeatureType.cutout,
          state: DisplayFeatureState.unknown,
        ),
      ],
    );

    final origin = _origin(tester);
    final size = _probeSize(tester);
    expect(origin.dx + size.width, lessThanOrEqualTo(cutout.left));
  });

  testWidgets('resizing the window keeps the child state', (tester) async {
    await _pump(tester, window: const Size(402, 874), child: const _Counter());
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);

    await _pump(tester, window: const Size(951, 669), child: const _Counter());
    expect(find.text('1'), findsOneWidget);
    expect(_probeSize(tester).width, 951);

    await _pump(tester, window: const Size(466, 678), child: const _Counter());
    expect(find.text('1'), findsOneWidget);
    expect(_probeSize(tester).width, 466);
  });

  testWidgets('gutters use the scaffold colour', (tester) async {
    await _pump(tester, window: const Size(951, 669));
    final gutter = tester.widget<ColoredBox>(find.byType(ColoredBox).first);
    expect(gutter.color, AppColors.background);
  });

  test('phones stay portrait and the wide Duo window stays landscape', () {
    expect(
      resolveAdaptiveOrientation(size: const Size(402, 874)),
      AdaptiveOrientation.portraitOnly,
    );
    expect(
      resolveAdaptiveOrientation(size: const Size(440, 956)),
      AdaptiveOrientation.portraitOnly,
    );
    expect(
      resolveAdaptiveOrientation(size: const Size(466, 678)),
      AdaptiveOrientation.portraitOnly,
    );
    expect(
      resolveAdaptiveOrientation(size: const Size(678, 466)),
      AdaptiveOrientation.portraitOnly,
    );
    expect(
      resolveAdaptiveOrientation(size: const Size(951, 669)),
      AdaptiveOrientation.landscapeOnly,
    );
  });

  test('placement matches the widget for a short wide window', () {
    final placement = resolveAdaptiveWindow(
      window: const Size(800, 360),
      padding: EdgeInsets.zero,
    );
    expect(placement.contentRect, const Rect.fromLTWH(0, 0, 800, 360));
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required Size window,
  EdgeInsets padding = EdgeInsets.zero,
  List<DisplayFeature> features = const [],
  Widget child = const _Probe(),
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = window;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    _host(window: window, padding: padding, features: features, child: child),
  );
}

Widget _host({
  required Size window,
  EdgeInsets padding = EdgeInsets.zero,
  List<DisplayFeature> features = const [],
  Widget child = const _Probe(),
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: window,
      padding: padding,
      viewPadding: padding,
      viewInsets: const EdgeInsets.only(bottom: 120),
      displayFeatures: features,
    ),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: window.width,
        height: window.height,
        child: AdaptiveWindowFrame(child: child),
      ),
    ),
  );
}

class _Probe extends StatelessWidget {
  const _Probe();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return SizedBox(
      key: const Key('probe'),
      width: size.width,
      height: size.height,
    );
  }
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return SizedBox(
      key: const Key('probe'),
      width: size.width,
      height: size.height,
      child: TextButton(
        onPressed: () => setState(() => count += 1),
        child: Text('$count'),
      ),
    );
  }
}

MediaQueryData _media(WidgetTester tester) {
  return tester
      .widget<MediaQuery>(
        find.descendant(
          of: find.byType(AdaptiveWindowFrame),
          matching: find.byType(MediaQuery),
        ),
      )
      .data;
}

Size _probeSize(WidgetTester tester) =>
    tester.renderObject<RenderBox>(find.byKey(const Key('probe'))).size;

Offset _origin(WidgetTester tester) => tester
    .renderObject<RenderBox>(find.byKey(const Key('probe')))
    .localToGlobal(Offset.zero);
