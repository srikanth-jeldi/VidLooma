import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vidlooma/mobile_hub.dart';
import 'package:vidlooma/viewer_account.dart';
import 'package:vidlooma/viewer_library.dart';
import 'package:vidlooma/viewer_profile.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'Hub navigation, local files, creator activity and Premium at scale $scale',
      (tester) async {
        await tester.binding.setSurfaceSize(
          scale == 1 ? const Size(390, 844) : const Size(320, 570),
        );
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const link =
            'https://vidlooma.onrender.com/s/abcd1234-1234-3456-789a-0123456789ab';
        final library = ViewerLibrary();
        final controller = TextEditingController();
        final account = ViewerAccount(
          request: (route, {token, body}) async => {
            'viewer': null,
            'registrationOpen': true,
            'billingAvailable': false,
          },
        );
        const channel = MethodChannel('com.vidlooma.vidlooma/premium');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async => null);
        messenger.setMockMethodCallHandler(HubPlatform.channel, (call) async {
          switch (call.method) {
            case 'networkStatus':
              return 'offline';
            case 'takeVisits':
              return [
                {
                  'url': link,
                  'title': 'A morning in the hills',
                  'creator': 'Studio Indigo',
                },
                {
                  'url': link.replaceFirst('/s/', '/v/'),
                  'title': 'Monsoon diaries',
                  'creator': 'Blue Sky',
                },
              ];
            case 'pickDownload':
              return {
                'uri': 'content://downloads/document/4',
                'persisted': true,
                'name': 'Coastline.mp4',
              };
            case 'canReadDownload':
              return true;
            default:
              return null;
          }
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          messenger.setMockMethodCallHandler(HubPlatform.channel, null);
          library.dispose();
          controller.dispose();
          account.dispose();
        });
        await account.start(() {});
        await library.refresh(null);
        var tab = HubTab.home;
        var joins = 0;
        LocalVideo? played;
        String? opened;
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: Brightness.dark,
              colorSchemeSeed: const Color(0xff86e6fa),
              scaffoldBackgroundColor: const Color(0xff0b1020),
              useMaterial3: true,
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: StatefulBuilder(
              builder: (context, update) => MobileHub(
                account: account,
                library: library,
                tab: tab,
                select: (next) => update(() => tab = next),
                onProfile: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ViewerProfileScreen(account: account),
                  ),
                ),
                onJoin: () => joins++,
                link: controller,
                openLink: () => opened = controller.text,
                openFiles: () {},
                play: (file) => played = file,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder item) async {
          await tester.ensureVisible(item);
          await tester.pumpAndSettle();
          await tester.tap(item);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        expect(find.text('Advertisement · VidLooma'), findsOneWidget);
        await tap(find.text('Join clips'));
        expect(joins, 1);
        await tap(find.text('Your downloads'));
        expect(tab, HubTab.library);
        await tap(find.text('Add a video'));
        expect(library.fileCount, 3);
        await tap(find.text('Coastline.mp4'));
        expect(played?.name, 'Coastline.mp4');
        await tap(find.byTooltip('You'));
        expect(find.text('3'), findsOneWidget);
        await tap(find.text('View all'));
        await tap(find.text('Studio Indigo').last);
        await tap(find.text('A morning in the hills'));
        expect(opened, link);
        await tap(find.byTooltip('Remove Blue Sky'));
        await tap(find.text('Remove'));
        expect(library.creators, ['Studio Indigo']);
        await tap(find.byTooltip('More'));
        expect(find.text('Connection help'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(tab, HubTab.home);
        account.viewer = (
          id: '1',
          displayName: 'Looma',
          email: 'viewer@example.test',
        );
        account.accessUntil = DateTime.now().add(const Duration(days: 1));
        await tap(find.byTooltip('You'));
        expect(find.text('Advertisement · VidLooma'), findsNothing);
        expect(find.text('Premium member'), findsOneWidget);
        await tap(find.byTooltip('Home'));
        expect(find.text('Advertisement · VidLooma'), findsNothing);
        expect(find.text('Premium active'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
