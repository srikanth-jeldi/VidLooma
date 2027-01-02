import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/viewer_library.dart';

const link =
    'https://vidlooma.onrender.com/s/abcd1234-1234-3456-789a-0123456789ab';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ViewerLibrary library;
  String? saved;
  late List<Object?> visits;
  late List<MethodCall> requests;
  const uri = 'content://com.android.providers.downloads.documents/document/4';
  var persist = true;

  setUp(() {
    saved = null;
    requests = [];
    visits = [];
    persist = true;
    library = ViewerLibrary();
    messenger.setMockMethodCallHandler(HubPlatform.channel, (call) async {
      requests.add(call);
      switch (call.method) {
        case 'readLibrary':
          return saved;
        case 'writeLibrary':
          saved = call.arguments;
          return null;
        case 'takeVisits':
          final batch = visits;
          visits = [];
          return batch;
        case 'clearVisits':
          visits = [];
          return null;
        case 'pickDownload':
          return {'uri': uri, 'name': 'River.mp4', 'persisted': persist};
        case 'canReadDownload':
          return call.arguments == uri;
      }
      return null;
    });
  });
  tearDown(() {
    library.dispose();
    messenger.setMockMethodCallHandler(HubPlatform.channel, null);
  });

  test(
    'accepts validated links only and deduplicates recent creators and files',
    () async {
      visits = [
        {'url': link, 'title': 'Old', 'creator': 'River'},
        {'url': '$link?password=secret', 'title': 'secret'},
        {'url': 'https://other.example/private', 'title': 'private'},
        {
          'url': link.replaceFirst('/s/', '/v/'),
          'title': 'Part two',
          'creator': 'River',
        },
        {'url': link, 'title': 'New', 'creator': 'River', 'token': 'secret'},
        18,
      ];
      await library.refresh(null);
      expect(library.history.map((v) => v.title), ['New', 'Part two']);
      expect(library.creators, ['River']);
      expect(library.fileCount, 2);
      expect(saved, isNot(contains('secret')));
      final second = ViewerLibrary();
      addTearDown(second.dispose);
      await second.refresh(null);
      expect(second.history, library.history);
      await second.removeCreator('River');
      expect(second.history, isEmpty);
      expect(second.creators, isEmpty);
    },
  );

  test('temporary file is played once, persistent selection survives restarting and releases the grant on removal', () async {
    await library.refresh(null);
    persist = false;
    expect((await library.pickDownload())?.uri.toString(), uri);
    expect(library.downloads, isEmpty);
    persist = true;
    await library.pickDownload();
    await library.pickDownload();
    final second = ViewerLibrary();
    addTearDown(second.dispose);
    await second.refresh(null);
    final file = second.downloads.single;
    expect(await second.canRead(file), isTrue);
    await second.forgetDownload(file);
    expect(requests.last.method, 'forgetDownload');
    expect(requests.last.arguments, uri);
    expect(jsonDecode(saved!)['downloads'], isEmpty);
  });

  test('opting out clears history but keeps selected downloads, switching viewers releases them', () async {
    visits = [
      {'url': link, 'creator': 'Morning'},
    ];
    await library.refresh('one');
    await library.pickDownload();
    await library.setRememberHistory(false);
    visits = [
      {'url': link, 'creator': 'Morning'},
    ];
    await library.refresh('one');
    expect(library.history, isEmpty);
    expect(library.fileCount, 1);
    await library.refresh(null);
    expect(library.downloads, isEmpty);
    expect(library.rememberHistory, isFalse);
    expect(requests.where((c) => c.method == 'forgetDownload'), hasLength(1));
    expect(saved, isNot(contains('Morning')));
  });

  test('concurrent resume and clear do not restore removed visits', () async {
    saved = 'malformed';
    visits = [
      {'url': link, 'creator': 'Sunset'},
    ];
    await Future.wait([library.refresh(null), library.clearHistory()]);
    expect(jsonDecode(saved!)['history'], isEmpty);
    expect(library.fileCount, 0);
  });
}
