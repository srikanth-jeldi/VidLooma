import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _watchHost = 'vidlooma.onrender.com';
const _watchChannel = MethodChannel('vidlooma/watch');
const androidAdPreviewEnabled =
    kDebugMode && bool.fromEnvironment('VIDLOOMA_PREVIEW_ADS');
final _watchPath = RegExp(
  r'^/[sv]/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
);

Uri? parseWatchLink(String input, {bool appLink = false}) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      uri.scheme != (appLink ? 'vidlooma' : 'https') ||
      uri.host != (appLink ? 'watch' : _watchHost) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasQuery ||
      uri.hasFragment ||
      !_watchPath.hasMatch(uri.path)) {
    return null;
  }
  return Uri.https(_watchHost, uri.path);
}

Future<void> openWatchLink(Uri link, {bool allowAds = false}) {
  return _watchChannel.invokeMethod<void>('open', {
    'uri': link.toString(),
    'allowAds': allowAds,
    'previewAds': allowAds && androidAdPreviewEnabled,
  });
}

Future<void> openPrivacyPolicy() {
  return _watchChannel.invokeMethod<void>('openPrivacy');
}

Future<void> openSupport() {
  return _watchChannel.invokeMethod<void>('openSupport');
}

class WatchLinkScreen extends StatefulWidget {
  const WatchLinkScreen({required this.link, super.key});

  final Uri link;

  @override
  State<WatchLinkScreen> createState() => _WatchLinkScreenState();
}

class _WatchLinkScreenState extends State<WatchLinkScreen> {
  bool _opening = false;

  Future<void> _open() async {
    setState(() => _opening = true);
    try {
      await openWatchLink(widget.link);
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message ?? 'Could not open this video.')),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Shared video')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Play this shared VidLooma video.'),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _opening ? null : _open,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Open video'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
