import 'package:discount_buddy/core/duo/adaptive_back_button.dart';
import 'package:discount_buddy/core/duo/duo_display_service.dart';
import 'package:discount_buddy/core/duo/duo_vertical_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final service = DuoDisplayService.instance;

  tearDown(service.debugReset);

  test('a trailing bar frame sits on the right', () {
    const geometry = DuoDisplayGeometry(
      usesVerticalNavigation: true,
      verticalBarEdge: 'trailing',
      layoutDirection: 'ltr',
      viewSize: Size(466, 678),
      safeArea: EdgeInsets.only(right: 84, bottom: 34),
      barFrame: Rect.fromLTWH(382, 0, 84, 644),
      barExtent: 84,
      occlusionRegions: [],
      divisionRegions: [],
    );

    expect(geometry.placesOnRight, isTrue);
    expect(geometry.hasBarFrame, isTrue);
  });

  testWidgets('regular phones keep the in-page back button', (tester) async {
    await tester.pumpWidget(_host(const Text('in-page-back')));

    expect(find.text('in-page-back'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('duo-vertical-nav')),
      findsNothing,
    );
  });

  testWidgets('iPhone Duo moves the shell tabs into the right rail', (
    tester,
  ) async {
    service.debugSetGeometry(_duoGeometry);
    final taps = <int>[];
    final id = service.allocateChromeId();
    service.upsertShellTabs(
      id: id,
      route: null,
      currentIndex: 0,
      tabs: const [
        DuoNavTab(
          label: 'Home',
          icon: Icons.home_outlined,
          activeIcon: Icons.home,
        ),
        DuoNavTab(
          label: 'Search',
          icon: Icons.search_outlined,
          activeIcon: Icons.search,
        ),
        DuoNavTab(
          label: 'Bookings',
          icon: Icons.calendar_today_outlined,
          activeIcon: Icons.calendar_today,
        ),
        DuoNavTab(
          label: 'Profile',
          icon: Icons.person_outline,
          activeIcon: Icons.person,
        ),
      ],
      onTabSelected: taps.add,
    );

    await tester.pumpWidget(_host(const SizedBox.shrink()));
    await tester.pump();

    final bar = tester.widget<Positioned>(
      find.byKey(const ValueKey<String>('duo-vertical-nav')),
    );
    expect(bar.left, 382);
    expect(bar.width, 84);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Bookings'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    await tester.tap(find.text('Search'));
    await tester.pump();
    expect(taps, [1]);
  });

  testWidgets('iPhone Duo moves the back control into the rail', (
    tester,
  ) async {
    service.debugSetGeometry(_duoGeometry);
    var taps = 0;
    await tester.pumpWidget(
      _host(
        AdaptiveBackButton(
          onPressed: () => taps++,
          icon: Icons.arrow_back_rounded,
          child: const Text('in-page-back'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('in-page-back'), findsNothing);
    expect(find.bySemanticsLabel('Back'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('a pushed page keeps the shell tabs out of the rail', (
    tester,
  ) async {
    service.debugSetGeometry(_duoGeometry);
    service.upsertShellTabs(
      id: service.allocateChromeId(),
      route: null,
      currentIndex: 0,
      tabs: const [DuoNavTab(label: 'Home', icon: Icons.home_outlined)],
      onTabSelected: (_) {},
    );
    final page = MaterialPageRoute<void>(
      builder: (context) => const SizedBox.shrink(),
    );
    service.onRoutePushed(page);
    service.upsertBack(
      id: service.allocateChromeId(),
      route: page,
      onPressed: () {},
      icon: Icons.arrow_back_rounded,
      iconColor: const Color(0xFF111827),
      iconSize: 20,
      backgroundColor: const Color(0xFFFFFFFF),
    );

    await tester.pumpWidget(_host(const Text('page')));
    await tester.pump();

    expect(find.text('Home'), findsNothing);
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
  });
}

const _duoGeometry = DuoDisplayGeometry(
  usesVerticalNavigation: true,
  verticalBarEdge: 'trailing',
  layoutDirection: 'ltr',
  viewSize: Size(466, 678),
  safeArea: EdgeInsets.only(right: 84, bottom: 34),
  barFrame: Rect.fromLTWH(382, 0, 84, 644),
  barExtent: 84,
  occlusionRegions: [],
  divisionRegions: [],
);

Widget _host(Widget child) {
  return MediaQuery(
    data: const MediaQueryData(size: Size(466, 678)),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(children: [child, const DuoVerticalNavHost()]),
    ),
  );
}
