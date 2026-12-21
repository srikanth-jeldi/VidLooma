import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/mobile_video_home.dart';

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

  testWidgets('shows four priced plans and explains preview billing', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 570));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
            showPremiumPreview: true,
          ),
        ),
      ),
    );
    final premium = find.text('Premium preview');
    await tester.ensureVisible(premium);
    await tester.pump();
    await tester.tap(premium);
    await tester.pumpAndSettle();
    expect(find.text('VidLooma Premium'), findsOneWidget);
    for (final (label, inr, usd) in [
      ('Monthly', '₹99', r'$1'),
      ('3 months', '₹249', r'$2.50'),
      ('6 months', '₹499', r'$5'),
      ('Annual', '₹999', r'$10'),
    ]) {
      final tile = find.ancestor(
        of: find.text(label),
        matching: find.byType(InkWell),
      );
      expect(tile, findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.text(inr)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile, matching: find.text(usd)),
        findsOneWidget,
      );
    }
    expect(
      find.textContaining('Preview prices in INR and USD'),
      findsOneWidget,
    );

    final annual = find.text('Annual');
    await tester.ensureVisible(annual);
    await tester.pump();
    await tester.tap(annual);
    await tester.pump();
    final continueButton = find.text('Continue');
    await tester.ensureVisible(continueButton);
    await tester.pump();
    await tester.tap(continueButton);
    await tester.pumpAndSettle();
    expect(find.text('Continue with Annual'), findsOneWidget);
    expect(find.textContaining(r'₹999 or $10 USD'), findsOneWidget);
    expect(find.textContaining('no payment is taken'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    final restore = find.text('Restore purchases');
    await tester.ensureVisible(restore);
    await tester.pump();
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Purchase restoration becomes available'),
      findsOneWidget,
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(premium, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
