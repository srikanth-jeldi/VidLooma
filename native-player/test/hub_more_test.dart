import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/connection_help.dart';
import 'package:vidlooma/hub_more.dart';
import 'package:vidlooma/premium_entry.dart';
import 'package:vidlooma/viewer_account.dart';
import 'package:vidlooma/viewer_library.dart';

Future<void> _tap(WidgetTester tester, String label) async {
  final item = find.text(label);
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Future<void> _show(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(320, 570),
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const watch = MethodChannel('vidlooma/watch');
  late List<String> methods;
  late String status;
  late ViewerLibrary library;
  late ViewerAccount account;
  late bool failSave;

  // Construct the library's serial queue inside each widget test's clock.
  void prepare() {
    library = ViewerLibrary();
    account = ViewerAccount();
    status = 'offline';
    failSave = false;
    methods = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(watch, (call) async {
      methods.add(call.method);
      return null;
    });
    messenger.setMockMethodCallHandler(HubPlatform.channel, (call) async {
      methods.add(call.method);
      if (call.method == 'networkStatus') return status;
      if (call.method == 'writeLibrary' && failSave) {
        throw PlatformException(code: 'save_failed');
      }
      if (call.method == 'readLibrary') {
        return jsonEncode({
          'owner': 'guest',
          'downloads': [
            {'name': 'Local', 'uri': 'content://videos/123'},
          ],
          'history': [
            {
              'url': 'https://vidlooma.onrender.com/s/abcd1234-1234-3456-789a-0123456789ab',
              'title': 'Demo',
              'creator': 'Channel',
            },
          ],
        });
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(HubPlatform.channel, null);
      messenger.setMockMethodCallHandler(watch, null);
      library.dispose();
      account.dispose();
    });
  }

  testWidgets(
    'More opens Premium, sign-in, external actions and offline terms with large text',
    (tester) async {
      prepare();
      var profiles = 0;
      await _show(
        tester,
        HubMore(
          account: account,
          onProfile: () => profiles++,
          library: library,
        ),
        scale: 2,
      );
      await _tap(tester, 'Go Premium');
      await _tap(tester, 'Viewer sign in');
      expect(profiles, 2);
      for (final label in [
        'Help & Support',
        'Rate VidLooma',
        'Share VidLooma',
        'Privacy Policy',
        'Account deletion',
      ]) {
        await _tap(tester, label);
      }
      expect(find.text('VidLooma · v$hubVersion'), findsOneWidget);
      await _tap(tester, 'Terms of Service');
      expect(find.text('Community guidelines'), findsOneWidget);
      await _tap(tester, 'Privacy Policy');
      expect(methods, [
        'openSupport',
        'rateApp',
        'shareApp',
        'openPrivacy',
        'accountDeletion',
        'openPrivacy',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('More reflects a verified profile on tablet', (tester) async {
    prepare();
    account.viewer = (id: '1', displayName: 'Ravi', email: 'ravi@example.com');
    account.accessUntil = DateTime.now().add(const Duration(days: 1));
    await _show(
      tester,
      HubMore(account: account, onProfile: () {}, library: library),
      size: const Size(1024, 800),
    );
    expect(find.text('Viewer profile'), findsOneWidget);
    expect(find.text('Premium active'), findsOneWidget);
    expect(find.text('Go Premium'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Settings asks before turning off history and preserves downloads',
    (tester) async {
      prepare();
      await library.refresh(null);
      await _show(
        tester,
        HubMore(account: null, onProfile: null, library: library),
        scale: 2,
      );
      await _tap(tester, 'Settings');
      await _tap(tester, 'Clear history');
      await _tap(tester, 'Cancel');
      expect(library.history, hasLength(1));
      expect(methods, isNot(contains('clearVisits')));
      await _tap(tester, 'Remember history');
      await _tap(tester, 'Turn off and clear');
      expect(library.rememberHistory, isFalse);
      expect(library.history, isEmpty);
      expect(library.downloads, hasLength(1));
      expect(methods, containsAllInOrder(['clearVisits', 'writeLibrary']));
      await _tap(tester, 'Remember history');
      expect(library.rememberHistory, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Storage failure does not claim history was cleared', (
    tester,
  ) async {
    prepare();
    await library.refresh(null);
    failSave = true;
    await _show(
      tester,
      HubMore(account: null, onProfile: null, library: library),
    );
    await _tap(tester, 'Settings');
    await _tap(tester, 'Clear history');
    await _tap(tester, 'Clear');
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(find.text('History cleared on this device.'), findsNothing);
  });

  testWidgets(
    'Connection help checks again before retrying, including with a VPN',
    (tester) async {
      prepare();
      bool? retry;
      await _show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => retry = await showConnectionHelp(context),
            child: const Text('Help'),
          ),
        ),
        scale: 2,
      );
      await _tap(tester, 'Help');
      expect(find.text('You’re offline'), findsOneWidget);
      await _tap(tester, 'Open settings');
      await _tap(tester, 'Contact support');
      expect(
        methods,
        containsAllInOrder(['networkStatus', 'networkSettings', 'openSupport']),
      );
      await _tap(tester, 'Retry');
      expect(retry, isNull);
      expect(find.text('Still offline'), findsOneWidget);
      status = 'vpn';
      await _tap(tester, 'Retry');
      expect(retry, isTrue);
      status = 'proxy';
      await _tap(tester, 'Help');
      expect(find.text('Proxy configured'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(retry, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
