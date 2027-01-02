import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/premium_screen.dart';
import 'package:vidlooma/viewer_account.dart';
import 'package:vidlooma/viewer_profile.dart';

class _ProfileAccount extends ViewerAccount {
  _ProfileAccount() {
    connected = true;
    verificationAvailable = true;
  }

  int restores = 0;

  @override
  void profileOpen(bool open) {}

  @override
  Future<void> restore() async => restores++;
}

Future<void> _open(WidgetTester tester, _ProfileAccount account) async {
  addTearDown(account.dispose);
  await tester.binding.setSurfaceSize(const Size(320, 570));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => ViewerProfileScreen(account: account),
              ),
            ),
            child: const Text('Go Premium'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Go Premium'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'savings compare full terms to monthly payments, guest restore opens login',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final account = _ProfileAccount();
      await _open(tester, account);
      expect(find.text(r'Save ₹48 / $0.50'), findsOneWidget);
      expect(find.text(r'Save ₹95 / $1'), findsOneWidget);
      expect(find.text(r'Save ₹189 / $2'), findsOneWidget);
      expect(find.text(r'₹83.00 / $0.83 per month'), findsOneWidget);
      expect(find.text(r'₹83.17 / $0.83 per month'), findsOneWidget);
      expect(find.text(r'₹83.25 / $0.83 per month'), findsOneWidget);
      expect(find.textContaining('Checkout is unavailable'), findsOneWidget);
      expect(find.text('Subscribe with Google Play'), findsNothing);
      await _tap(tester, 'Annual');
      expect(
        tester
            .widget<PlanOption>(find.widgetWithText(PlanOption, 'Annual'))
            .selected,
        isTrue,
      );
      await _tap(tester, 'Restore');
      expect(find.text('Viewer sign in').hitTestable(), findsOneWidget);
      expect(account.restores, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'live plans use store prices alone and top restore checks the account',
    (tester) async {
      final account = _ProfileAccount()
        ..viewer = (id: 'v', displayName: 'Viewer', email: 'viewer@example.com')
        ..billingAvailable = true
        ..prices = {PremiumPlan.yearly: '€11,99'};
      await _open(tester, account);
      expect(find.text('€11,99'), findsOneWidget);
      expect(find.textContaining('€11,99 every year'), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing);
      expect(find.textContaining('Save '), findsNothing);
      expect(find.text('Subscribe with Google Play'), findsOneWidget);
      await _tap(tester, 'Restore');
      expect(account.restores, 1);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('Go Premium'), findsOneWidget);
    },
  );

  testWidgets('help and privacy open native pages and terms open offline', (
    tester,
  ) async {
    const channel = MethodChannel('vidlooma/watch');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opened = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      opened.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _open(tester, _ProfileAccount()..verificationAvailable = false);
    expect(find.text('Restore'), findsNothing);
    await _tap(tester, 'Facing issues?');
    await _tap(tester, 'Privacy Policy');
    await _tap(tester, 'Terms');
    expect(opened, ['openSupport', 'openPrivacy']);
    expect(find.text('Terms of Service'), findsOneWidget);
  });
}
