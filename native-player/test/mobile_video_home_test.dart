import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/mobile_video_home.dart';
import 'package:vidlooma/viewer_account.dart';
import 'package:vidlooma/viewer_profile.dart';

void main() {
  testWidgets('opens fixed privacy and support pages from mobile home', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    const channel = MethodChannel('vidlooma/watch');
    final messenger = tester.binding.defaultBinaryMessenger;
    final requests = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      requests.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileVideoHome(
            linkController: controller,
            onOpenLink: null,
            onOpenFiles: null,
            showAdPreviews: false,
          ),
        ),
      ),
    );
    expect(requests, isEmpty);
    for (final label in ['Privacy Policy', 'Support']) {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(requests.map((call) => call.method), ['openPrivacy', 'openSupport']);
    expect(requests.map((call) => call.arguments), everyElement(isNull));
  });

  testWidgets('keeps link and local video actions usable on a narrow phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 570));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final opened = <String>[];
    var openedFiles = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileVideoHome(
            linkController: controller,
            onOpenLink: () => opened.add(controller.text),
            onOpenFiles: () => openedFiles++,
            showAdPreviews: true,
          ),
        ),
      ),
    );
    const link =
        'https://vidlooma.onrender.com/s/abcd1234-1234-3456-789a-0123456789ab';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' ? {'text': link} : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.tap(find.byTooltip('Paste from clipboard'));
    await tester.pump();
    expect(controller.text, link);
    await tester.tap(find.text('Open video'));
    final localAction = find.text('Play from this device');
    await tester.ensureVisible(localAction);
    await tester.pump();
    await tester.tap(localAction);
    expect(opened, [link]);
    expect(openedFiles, 1);
    expect(find.text('Test advertisement'), findsNWidgets(2));
    await tester.ensureVisible(find.text('Inline ad preview'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps monetisation previews out of the default home', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileVideoHome(
            linkController: controller,
            onOpenLink: null,
            onOpenFiles: null,
            showAdPreviews: false,
          ),
        ),
      ),
    );
    expect(find.text('Test advertisement'), findsNothing);
    expect(find.text('Premium preview'), findsNothing);
    expect(find.text('Go Premium'), findsNothing);
    expect(find.text('Open video'), findsOneWidget);
  });

  testWidgets('keeps actions reachable with large system text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 570));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: MobileVideoHome(
            linkController: controller,
            onOpenLink: () => opened = true,
            onOpenFiles: () {},
            showAdPreviews: true,
          ),
        ),
      ),
    );
    final openAction = find.text('Open video');
    await tester.ensureVisible(openAction);
    await tester.pump();
    await tester.tap(openAction);
    expect(opened, isTrue);
    await tester.ensureVisible(find.text('Inline ad preview'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Android Premium opens the viewer sign-in flow even with test ads',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      const channel = MethodChannel('com.vidlooma.vidlooma/premium');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final requests = <String>[];
      final account = ViewerAccount(
        request: (route, {token, body}) async {
          requests.add(route);
          return {
            'viewer': null,
            'registrationOpen': true,
            'billingAvailable': true,
          };
        },
      );
      addTearDown(account.dispose);
      await account.start(() {});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => MobileVideoHome(
                linkController: controller,
                onOpenLink: null,
                onOpenFiles: null,
                showAdPreviews: true,
                account: account,
                onProfile: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ViewerProfileScreen(account: account),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final profile = find.text('Go Premium');
      expect(find.text('My VidLooma'), findsOneWidget);
      expect(find.byType(CrownMark), findsOneWidget);
      expect(find.byType(PremiumCrown), findsNothing);
      expect(find.text('Premium preview'), findsNothing);
      await tester.ensureVisible(profile);
      await tester.pump();
      await tester.tap(profile);
      await tester.pumpAndSettle();
      expect(requests, ['session']);
      expect(find.byType(ViewerProfileScreen), findsOneWidget);
      expect(find.text('Premium benefits'), findsOneWidget);
      expect(find.text('No ads before, during or after videos'), findsOneWidget);
      expect(find.text('Skip the 10-second countdown'), findsOneWidget);
      expect(find.text('Gold crown on your profile'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Compare Premium plans')).dy,
        lessThan(tester.getTopLeft(find.text('Viewer sign in')).dy),
      );
      final jump = find.text('Sign in to subscribe or restore');
      await tester.ensureVisible(jump);
      await tester.pumpAndSettle();
      await tester.tap(jump);
      await tester.pumpAndSettle();
      expect(find.text('Viewer sign in').hitTestable(), findsOneWidget);
      expect(find.text('Viewer sign in'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('Preview price'), findsNothing);
      expect(find.textContaining('Store billing is pending'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
