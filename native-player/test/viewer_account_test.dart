import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/mobile_video_home.dart';
import 'package:vidlooma/premium_screen.dart';
import 'package:vidlooma/viewer_account.dart';
import 'package:vidlooma/viewer_profile.dart';

const _channel = MethodChannel('com.vidlooma.vidlooma/premium');
const _viewer = (
  id: '96a18b81-d812-4a39-8073-5bce36498671',
  email: 'viewer@example.com',
  displayName: 'New viewer',
);
const _password = 'test-password-only';
final _token = 'a' * 64;
const _receipt = {'state': 'purchased', 'purchaseToken': 'test-order'};

class _Fixture {
  _Fixture(this.tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, native);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    account = ViewerAccount(request: server, now: tester.binding.clock.now);
    addTearDown(account.dispose);
  }

  final WidgetTester tester;
  late final ViewerAccount account;
  String? stored = _token;
  bool paid = false;
  bool acceptOrder = false;
  bool recoveredOrder = false;
  bool cannotClear = false;
  bool expired = false;
  bool offline = false;
  bool billing = true;
  bool? verification;
  bool openPremium = false;
  Duration lifetime = const Duration(days: 10);
  Map<String, dynamic> purchase = _receipt;
  List<Map<String, dynamic>> receipts = [];
  List<MethodCall> calls = [];
  List<String> requests = [];
  Map<String, String>? credentials;
  Map<String, String>? lastVerification;
  bool delayVerification = false;
  bool storeOffline = false;
  bool checkoutTimedOut = false;
  ViewerError? verificationFailure;

  Future<Object?> native(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'consumeOpenPremium':
        return openPremium;
      case 'readSession':
        return stored;
      case 'saveSession':
        stored = call.arguments['token'] as String;
        return null;
      case 'clearSession':
        if (cannotClear) throw PlatformException(code: 'session');
        stored = null;
        return null;
      case 'plans':
        return [
          {'basePlanId': 'monthly', 'price': '₹97.50'},
          {'basePlanId': 'annual', 'price': '₹989'},
          {'basePlanId': 'trial', 'price': 'unsupported'},
        ];
      case 'purchase':
        if (checkoutTimedOut) {
          throw PlatformException(code: 'billing', message: 'Order timeout.');
        }
        return purchase;
      case 'restore':
        if (storeOffline) throw PlatformException(code: 'billing');
        return receipts;
      case 'refundHelp':
      case 'manage':
      case 'returnFromPremium':
        return null;
      default:
        throw MissingPluginException();
    }
  }

  Future<Map<String, dynamic>> server(
    String route, {
    String? token,
    Map<String, String>? body,
  }) async {
    requests.add(route);
    if (offline) throw TimeoutException('network');
    final login = route == 'login' || route == 'register';
    if (login) credentials = body;
    if (route == 'delete' || route == 'logout') {
      if (token != _token) throw const ViewerError(401, 'Unexpected account');
      if (route == 'delete' && body?['password'] != _password) {
        throw const ViewerError(403, 'Incorrect password.');
      }
      return {'ok': true};
    }
    if (route == 'restore') {
      if (token != _token || body == null || body.isNotEmpty) {
        throw const ViewerError(401, 'Unexpected restore request');
      }
      if (recoveredOrder) paid = true;
    }
    if (route == 'verify') {
      if (token != _token) throw const ViewerError(401, 'Unexpected account');
      lastVerification = body;
      if (body?['purchaseToken'] == 'old-receipt') {
        throw const ViewerError(400, 'This purchase is no longer available.');
      }
      if (delayVerification) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (verificationFailure != null) throw verificationFailure!;
      if (acceptOrder) paid = true;
    }
    return {
      if (login) 'token': _token,
      'registrationOpen': true,
      'billingAvailable': billing,
      'verificationAvailable': ?verification,
      'viewer': login || (token == _token && !expired)
          ? {
              'id': _viewer.id,
              'email': _viewer.email,
              'displayName': _viewer.displayName,
            }
          : null,
      'premiumActive': paid,
      'expiresAtMs': paid
          ? tester.binding.clock.now().add(lifetime).millisecondsSinceEpoch
          : null,
      'basePlanId': paid ? 'monthly' : null,
    };
  }

  Future<void> startProfile() async {
    await account.start(() {});
    await tester.pumpWidget(
      MaterialApp(home: ViewerProfileScreen(account: account)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'guest startup uses no network and honors the native premium intent',
    (tester) async {
      final fixture = _Fixture(tester)
        ..stored = null
        ..openPremium = true;
      var opened = false;
      expect(fixture.account.allowAds, isFalse);
      await fixture.account.start(() => opened = true);
      expect(opened, isTrue);
      expect(fixture.account.allowAds, isTrue);
      expect(fixture.requests, isEmpty);
    },
  );

  testWidgets('register, use localized Play prices, purchase and sign out', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 570));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fixture = _Fixture(tester)..stored = null;
    await fixture.startProfile();
    expect(find.text('Subscribe with Google Play'), findsNothing);
    await fixture.tap('Create viewer account');
    await tester.enterText(
      find.byType(TextFormField).at(0),
      _viewer.displayName,
    );
    await tester.enterText(find.byType(TextFormField).at(1), _viewer.email);
    const password = 'Test123!';
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(2), 'Test123');
    await fixture.tap('Create account');
    expect(fixture.credentials, isNull);
    await tester.enterText(find.byType(TextFormField).at(2), password);
    await fixture.tap('Create account');
    expect(fixture.stored, _token);
    expect(fixture.credentials, {
      'displayName': _viewer.displayName,
      'email': _viewer.email,
      'password': password,
    });
    expect(find.text('₹97.50'), findsOneWidget);
    expect(find.textContaining('₹99'), findsNothing);
    expect(find.text('Unavailable'), findsNWidgets(2));
    expect(find.textContaining('Compare Premium plans'), findsNothing);
    await fixture.tap('6 months');
    expect(find.textContaining('₹97.50 every month'), findsOneWidget);
    expect(find.text('unsupported'), findsNothing);
    await fixture.tap('Annual');
    expect(find.textContaining('₹989 every year'), findsOneWidget);
    fixture.acceptOrder = true;
    await fixture.tap('Subscribe with Google Play');
    expect(fixture.calls.singleWhere((c) => c.method == 'purchase').arguments, {
      'viewerId': _viewer.id,
      'basePlanId': 'annual',
    });
    expect(fixture.lastVerification, {'purchaseToken': 'test-order'});
    expect(find.byType(PremiumCrown), findsOneWidget);
    expect(find.text('Subscribe with Google Play'), findsNothing);
    await fixture.tap('Manage subscription in Google Play');
    await fixture.tap('Request a refund');
    expect(
      fixture.calls.map((c) => c.method),
      containsAll(['manage', 'refundHelp']),
    );
    await fixture.tap('Sign out');
    expect(fixture.requests.last, 'logout');
    expect(fixture.stored, isNull);
    expect(find.text(_viewer.email), findsNothing);
    expect(find.byType(PremiumCrown), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'guests and free viewers compare four plans without activating checkout',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 570));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final fixture = _Fixture(tester)
        ..stored = null
        ..billing = false
        ..verification = true;
      await fixture.startProfile();
      expect(find.text('Sign in to restore purchases'), findsOneWidget);
      const plans = {
        'Monthly': r'₹99 / $1',
        '3 months': r'₹249 / $2.50',
        '6 months': r'₹499 / $5',
        'Annual': r'₹999 / $10',
      };
      for (final signedIn in [false, true]) {
        if (signedIn) {
          await tester.enterText(
            find.byType(TextFormField).at(0),
            _viewer.email,
          );
          await tester.enterText(find.byType(TextFormField).at(1), _password);
          await fixture.tap('Sign in');
          expect(
            find.textContaining('Checkout is unavailable'),
            findsOneWidget,
          );
        }
        expect(find.text('Compare Premium plans'), findsOneWidget);
        expect(find.textContaining('estimates'), findsOneWidget);
        for (final entry in plans.entries) {
          final option = find.widgetWithText(PlanOption, entry.key);
          expect(
            find.descendant(of: option, matching: find.text(entry.value)),
            findsOneWidget,
          );
          await fixture.tap(entry.key);
          expect(tester.widget<PlanOption>(option).selected, isTrue);
        }
        expect(find.byType(PremiumCrown), findsNothing);
        expect(find.text('Subscribe with Google Play'), findsNothing);
        expect(fixture.account.prices, isEmpty);
        expect(fixture.calls.map((c) => c.method), isNot(contains('plans')));
        expect(fixture.calls.map((c) => c.method), isNot(contains('purchase')));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a successful callback cannot grant access or start duplicate checkout',
    (tester) async {
      final fixture = _Fixture(tester);
      await fixture.startProfile();
      final account = fixture.account;
      fixture.delayVerification = true;
      unawaited(account.purchase(PremiumPlan.monthly));
      await tester.pump();
      unawaited(account.purchase(PremiumPlan.monthly));
      await tester.pump();
      expect(fixture.calls.where((c) => c.method == 'purchase'), hasLength(1));
      expect(account.premium, isFalse);
      expect(account.allowAds, isFalse);
      fixture.verificationFailure = const ViewerError(
        403,
        'Purchase belongs to a different account.',
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(account.premium, isFalse);
      expect(account.message, 'Purchase belongs to a different account.');
      expect(
        find.text('Purchase belongs to a different account.'),
        findsOneWidget,
      );
      expect(find.byType(PremiumCrown), findsNothing);
    },
  );

  testWidgets(
    'cancellation and pending checkout do not verify until Play confirms on resume',
    (tester) async {
      final fixture = _Fixture(tester)..purchase = {'state': 'cancelled'};
      await fixture.startProfile();
      await fixture.tap('Subscribe with Google Play');
      expect(find.text('Checkout cancelled.'), findsOneWidget);
      fixture.purchase = {'state': 'pending'};
      await fixture.tap('Subscribe with Google Play');
      expect(fixture.account.pending, isTrue);
      expect(fixture.account.allowAds, isFalse);
      expect(find.text('Subscribe with Google Play'), findsNothing);
      expect(fixture.lastVerification, isNull);
      fixture.receipts = [_receipt, _receipt];
      fixture.delayVerification = true;
      fixture.account.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      fixture.paid = true;
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(fixture.requests.where((r) => r == 'verify'), hasLength(1));
      expect(fixture.account.message, isNull);
      expect(fixture.account.pending, isFalse);
      expect(fixture.account.premium, isTrue);
      await fixture.account.signOut();
    },
  );

  testWidgets(
    'restore checks Play before enabling an existing purchase, revocation removes the crown',
    (tester) async {
      final fixture = _Fixture(tester);
      await fixture.startProfile();
      fixture.receipts = [_receipt];
      fixture.paid = true;
      await fixture.tap('Restore purchases');
      expect(fixture.lastVerification, {'purchaseToken': 'test-order'});
      expect(fixture.account.allowAds, isFalse);
      expect(find.byType(PremiumCrown), findsOneWidget);
      await fixture.account.returnFromPremium();
      expect(fixture.calls.last.method, 'returnFromPremium');
      expect(fixture.calls.last.arguments, {'allowAds': false});
      fixture.paid = false;
      fixture.receipts = [];
      fixture.account.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fixture.account.allowAds, isTrue);
      await fixture.account.returnFromPremium();
      expect(fixture.calls.last.arguments, {'allowAds': true});
      expect(find.byType(PremiumCrown), findsNothing);
      expect(find.text('Subscribe with Google Play'), findsOneWidget);
    },
  );

  testWidgets(
    'expiry refreshes entitlement and updates ads and badge on the home screen',
    (tester) async {
      final fixture = _Fixture(tester)
        ..paid = true
        ..lifetime = const Duration(seconds: 5);
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await fixture.account.start(() {});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MobileVideoHome(
              linkController: controller,
              onOpenLink: null,
              onOpenFiles: null,
              showAdPreviews: true,
              account: fixture.account,
              onProfile: () {},
            ),
          ),
        ),
      );
      expect(find.byType(PremiumCrown), findsOneWidget);
      expect(find.text('Premium active'), findsOneWidget);
      expect(find.text('Go Premium'), findsNothing);
      expect(find.text('Test advertisement'), findsNothing);
      fixture.paid = false;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(fixture.account.premium, isFalse);
      expect(find.byType(PremiumCrown), findsNothing);
      expect(find.text('Go Premium'), findsOneWidget);
      expect(find.text('Test advertisement'), findsNWidgets(2));
    },
  );

  testWidgets(
    'offline suppresses ads and checkout without dropping the stored session',
    (tester) async {
      final fixture = _Fixture(tester)..offline = true;
      await fixture.startProfile();
      expect(fixture.stored, _token);
      expect(fixture.account.allowAds, isFalse);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Subscribe with Google Play'), findsNothing);
      fixture.offline = false;
      fixture.expired = true;
      await fixture.tap('Try again');
      expect(fixture.stored, isNull);
      expect(find.text('Viewer sign in'), findsOneWidget);
    },
  );

  testWidgets(
    'checkout checks the active viewer again before opening Google Play',
    (tester) async {
      final fixture = _Fixture(tester);
      await fixture.startProfile();
      fixture.expired = true;
      await fixture.tap('Subscribe with Google Play');
      expect(fixture.calls.map((c) => c.method), isNot(contains('purchase')));
      expect(fixture.stored, isNull);
      expect(find.text('Viewer sign in'), findsOneWidget);
    },
  );

  testWidgets(
    'an uncertain order disables checkout until a successful restore',
    (tester) async {
      final fixture = _Fixture(tester);
      await fixture.startProfile();
      fixture.verificationFailure = const ViewerError(503, 'Unavailable');
      await fixture.tap('Subscribe with Google Play');
      expect(fixture.account.allowAds, isFalse);
      expect(fixture.account.premium, isFalse);
      expect(find.text('Subscribe with Google Play'), findsNothing);
      fixture.receipts = [_receipt];
      fixture.verificationFailure = null;
      fixture.acceptOrder = true;
      await fixture.tap('Restore purchases');
      expect(fixture.account.premium, isTrue);
      expect(fixture.account.restoreRequired, isFalse);
      await fixture.account.signOut();
    },
  );

  testWidgets(
    'explicit restore without a device receipt asks server to recheck access',
    (tester) async {
      final fixture = _Fixture(tester)..paid = true;
      await fixture.startProfile();
      await fixture.tap('Restore purchases');
      expect(fixture.requests.last, 'restore');
      expect(find.text('Premium is already active.'), findsOneWidget);
      fixture.cannotClear = true;
      await fixture.account.signOut();
      expect(fixture.requests.last, 'logout');
      expect(fixture.account.hasSession, isFalse);
      expect(fixture.account.viewer, isNull);
    },
  );

  testWidgets(
    'manual restore recovers a held server order without a local receipt',
    (tester) async {
      final fixture = _Fixture(tester)
        ..billing = false
        ..verification = true
        ..recoveredOrder = true;
      await fixture.startProfile();
      expect(fixture.account.premium, isFalse);
      expect(fixture.requests, isNot(contains('restore')));
      await fixture.tap('Restore purchases');
      expect(fixture.requests.last, 'restore');
      expect(find.text('Premium restored.'), findsOneWidget);
      expect(find.byType(PremiumCrown), findsOneWidget);
      expect(fixture.account.allowAds, isFalse);
      await fixture.account.signOut();
    },
  );

  testWidgets(
    'manual restore distinguishes no server order from a pending Play order',
    (tester) async {
      final fixture = _Fixture(tester);
      await fixture.startProfile();
      await fixture.tap('Restore purchases');
      expect(fixture.requests.last, 'restore');
      expect(find.textContaining('No active subscription'), findsOneWidget);
      fixture.receipts = [
        {'state': 'pending'},
      ];
      await fixture.tap('Restore purchases');
      expect(fixture.requests.where((r) => r == 'restore'), hasLength(2));
      expect(find.textContaining('Payment pending'), findsOneWidget);
      expect(find.textContaining('No active subscription'), findsNothing);
      expect(fixture.account.premium, isFalse);
    },
  );

  testWidgets('restore skips stale receipts and verifies the current order', (
    tester,
  ) async {
    final fixture = _Fixture(tester);
    await fixture.startProfile();
    fixture.receipts = [
      {'state': 'purchased', 'purchaseToken': 'old-receipt'},
      _receipt,
    ];
    fixture.acceptOrder = true;
    await fixture.tap('Restore purchases');
    expect(fixture.requests.where((r) => r == 'verify'), hasLength(2));
    expect(fixture.account.premium, isTrue);
    await fixture.account.signOut();
  });

  testWidgets(
    'verification-only mode restores and manages purchases without querying plans',
    (tester) async {
      final fixture = _Fixture(tester)
        ..billing = false
        ..verification = true;
      await fixture.startProfile();
      expect(
        find.textContaining('New subscriptions are paused'),
        findsOneWidget,
      );
      expect(find.text('Subscribe with Google Play'), findsNothing);
      expect(fixture.calls.map((c) => c.method), contains('restore'));
      await fixture.account.purchase(PremiumPlan.monthly);
      fixture.receipts = [_receipt];
      fixture.acceptOrder = true;
      await fixture.tap('Restore purchases');
      expect(fixture.requests.last, 'verify');
      expect(find.byType(PremiumCrown), findsOneWidget);
      expect(fixture.account.allowAds, isFalse);
      await fixture.tap('Manage subscription in Google Play');
      expect(fixture.calls.last.method, 'manage');
      expect(fixture.calls.map((c) => c.method), isNot(contains('plans')));
      expect(fixture.calls.map((c) => c.method), isNot(contains('purchase')));
      await fixture.account.signOut();
    },
  );

  testWidgets(
    'verification-only login checks pending orders and verifies on resume',
    (tester) async {
      final fixture = _Fixture(tester)
        ..stored = null
        ..billing = false
        ..verification = true
        ..receipts = [
          {'state': 'pending'},
        ];
      await fixture.startProfile();
      await tester.enterText(find.byType(TextFormField).at(0), _viewer.email);
      await tester.enterText(find.byType(TextFormField).at(1), _password);
      await fixture.tap('Sign in');
      expect(fixture.account.pending, isTrue);
      expect(fixture.account.premium, isFalse);
      fixture.receipts = [_receipt];
      fixture.acceptOrder = true;
      fixture.account.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fixture.account.premium, isTrue);
      expect(fixture.account.pending, isFalse);
      expect(fixture.calls.map((c) => c.method), isNot(contains('plans')));
      await fixture.account.signOut();
    },
  );

  testWidgets('a Play outage still allows server-confirmed recovery', (
    tester,
  ) async {
    final fixture = _Fixture(tester)
      ..storeOffline = true
      ..recoveredOrder = true;
    await fixture.startProfile();
    expect(fixture.account.premium, isFalse);
    expect(fixture.account.restoreRequired, isTrue);
    expect(find.text('Subscribe with Google Play'), findsNothing);
    await fixture.tap('Restore purchases');
    expect(fixture.requests.last, 'restore');
    expect(find.text('Premium restored.'), findsOneWidget);
    expect(find.byType(PremiumCrown), findsOneWidget);
    expect(fixture.account.allowAds, isFalse);
    await fixture.account.signOut();
  });

  testWidgets('a checkout timeout requires a Play receipt check before retry', (
    tester,
  ) async {
    final fixture = _Fixture(tester)..checkoutTimedOut = true;
    await fixture.startProfile();
    await fixture.tap('Subscribe with Google Play');
    expect(find.text('Subscribe with Google Play'), findsNothing);
    expect(fixture.account.allowAds, isFalse);
    fixture.storeOffline = true;
    await fixture.tap('Restore purchases');
    expect(fixture.account.restoreRequired, isTrue);
    expect(fixture.account.premium, isFalse);
    expect(find.text('Subscribe with Google Play'), findsNothing);
    fixture.storeOffline = false;
    await fixture.tap('Restore purchases');
    expect(fixture.account.restoreRequired, isFalse);
    expect(find.text('Subscribe with Google Play'), findsOneWidget);
    expect(fixture.calls.where((c) => c.method == 'purchase'), hasLength(1));
  });

  testWidgets('missing verification prevents offers even if sales flag is on', (
    tester,
  ) async {
    final fixture = _Fixture(tester)..verification = false;
    await fixture.startProfile();
    expect(fixture.account.billingAvailable, isFalse);
    expect(find.text('Free plan'), findsOneWidget);
    expect(find.text('Subscribe with Google Play'), findsNothing);
    expect(fixture.calls.map((c) => c.method), isNot(contains('plans')));
    expect(find.text('Restore purchases'), findsNothing);
  });

  testWidgets('checkout stops if sales pause while the plan screen is open', (
    tester,
  ) async {
    final fixture = _Fixture(tester)..verification = true;
    await fixture.startProfile();
    fixture.billing = false;
    await fixture.tap('Subscribe with Google Play');
    expect(fixture.calls.map((c) => c.method), isNot(contains('purchase')));
    expect(fixture.account.prices, isEmpty);
    expect(find.text('Subscribe with Google Play'), findsNothing);
    expect(find.text('Restore purchases'), findsOneWidget);
  });

  testWidgets(
    'sign in and password-confirmed deletion work with purchases disabled',
    (tester) async {
      final fixture = _Fixture(tester)
        ..stored = null
        ..billing = false;
      await fixture.startProfile();
      await tester.enterText(find.byType(TextFormField).at(0), _viewer.email);
      await tester.enterText(find.byType(TextFormField).at(1), _password);
      await fixture.tap('Sign in');
      expect(fixture.requests.last, 'login');
      expect(fixture.account.viewer, _viewer);
      expect(find.text('Free plan'), findsOneWidget);
      expect(find.text('My VidLooma'), findsOneWidget);
      expect(find.textContaining('Preview price'), findsNothing);
      expect(find.text('Subscribe with Google Play'), findsNothing);
      expect(fixture.calls.map((c) => c.method), isNot(contains('plans')));
      await fixture.tap('Delete viewer account');
      expect(
        find.textContaining('cannot be restored to a new account'),
        findsOneWidget,
      );
      await fixture.tap('Keep account');
      expect(fixture.account.viewer, _viewer);
      await fixture.account.delete('wrong');
      await tester.pumpAndSettle();
      expect(find.text('Incorrect password.'), findsOneWidget);
      expect(fixture.account.viewer, _viewer);
      expect(fixture.stored, _token);
      await fixture.tap('Delete viewer account');
      await tester.enterText(find.byType(TextField), _password);
      await fixture.tap('Delete permanently');
      expect(fixture.account.viewer, isNull);
      expect(fixture.stored, isNull);
    },
  );
}
