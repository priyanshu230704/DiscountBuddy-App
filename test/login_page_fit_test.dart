import 'package:discount_buddy/pages/auth/login_page.dart';
import 'package:discount_buddy/providers/connectivity_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    const method = MethodChannel('dev.fluttercommunity.plus/connectivity');
    const events = MethodChannel(
      'dev.fluttercommunity.plus/connectivity_status',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(method, (call) async {
      if (call.method == 'check') return <String>['wifi'];
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(events, (call) async => null);
  });

  Future<void> pumpLogin(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        home: ChangeNotifierProvider(
          create: (_) => ConnectivityProvider(),
          child: const LoginPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
  }

  void expectOnScreen(WidgetTester tester, String text) {
    final finder = find.text(text);
    expect(finder, findsOneWidget);
    final topLeft = tester.getTopLeft(finder);
    final bottomRight = tester.getBottomRight(finder);
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(topLeft.dy, greaterThanOrEqualTo(0));
    expect(bottomRight.dy, lessThanOrEqualTo(size.height + 0.5));
    expect(topLeft.dx, greaterThanOrEqualTo(0));
    expect(bottomRight.dx, lessThanOrEqualTo(size.width + 0.5));
  }

  testWidgets('a regular phone keeps the scrollable login layout', (
    tester,
  ) async {
    await pumpLogin(tester, const Size(390, 844));

    expect(find.byType(SingleChildScrollView), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('wide Duo login shows the other methods without scrolling', (
    tester,
  ) async {
    await pumpLogin(tester, const Size(951, 520));

    expectOnScreen(tester, 'OR');
    expectOnScreen(tester, 'Create account');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('taller Duo login shows the other methods without scrolling', (
    tester,
  ) async {
    await pumpLogin(tester, const Size(420, 700));

    expectOnScreen(tester, 'OR');
    expectOnScreen(tester, 'Create account');
    final error = tester.takeException();
    if (error != null) {
      // ignore: avoid_print
      print(error);
    }
    expect(error, isNull);
    await tester.pump(const Duration(seconds: 3));
  });
}
