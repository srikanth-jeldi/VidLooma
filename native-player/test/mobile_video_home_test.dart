import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/mobile_video_home.dart';

void main() {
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
    await tester.tap(find.text('Play from this device'));
    expect(opened, [link]);
    expect(openedFiles, 1);
    expect(find.text('Test advertisement'), findsNWidgets(2));
    await tester.ensureVisible(find.text('Inline ad preview'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('omits both test ads when preview is disabled', (tester) async {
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
    expect(find.text('Open video'), findsOneWidget);
  });
}
