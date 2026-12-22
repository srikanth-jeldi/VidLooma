import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/watch_link.dart';

const id = 'abcd1234-1234-3456-789a-0123456789ab';
const host = 'vidlooma.onrender.com';

void main() {
  test('accepts both VidLooma browser routes', () {
    for (final route in ['s', 'v']) {
      final expected = 'https://$host/$route/$id';
      expect(parseWatchLink(' $expected '), Uri.parse(expected));
    }
  });

  test('maps both custom routes to the validated HTTPS destination', () {
    for (final route in ['s', 'v']) {
      expect(
        parseWatchLink('vidlooma://watch/$route/$id', appLink: true),
        Uri.parse('https://$host/$route/$id'),
      );
    }
  });

  test('rejects links that could leave the supported watch routes', () {
    for (final input in [
      'http://$host/v/$id',
      'https://vidlooma.onrender.com.example.com/v/$id',
      'https://other.example@$host/v/$id',
      'https://$host:8443/v/$id',
      'https://$host/media/$id',
      'https://$host/v/not-a-video',
      'https://$host/s/$id?next=https://elsewhere.example',
      'https://$host/v/$id#extra',
      'vidlooma://watch/s/$id',
    ]) {
      expect(parseWatchLink(input), isNull, reason: input);
    }
    expect(parseWatchLink('vidlooma://other/s/$id', appLink: true), isNull);
    expect(parseWatchLink('https://$host/s/$id', appLink: true), isNull);
  });

  testWidgets('opens a shared video only after a user tap', (tester) async {
    final channel = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    channel.setMockMethodCallHandler(const MethodChannel('vidlooma/watch'), (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    final link = Uri.parse('https://$host/s/$id');
    await tester.pumpWidget(MaterialApp(home: WatchLinkScreen(link: link)));
    expect(calls, isEmpty);
    await tester.tap(find.text('Open video'));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    expect(calls.single.method, 'open');
    expect(calls.single.arguments, {
      'uri': link.toString(),
      'allowAds': false,
      'previewAds': false,
    });
    await openWatchLink(link, allowAds: true);
    expect(calls.last.arguments['allowAds'], isTrue);
    expect(calls.last.arguments['previewAds'], isFalse);
  });
}
