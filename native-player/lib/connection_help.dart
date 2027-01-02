import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'viewer_library.dart';
import 'watch_link.dart';

/// A failed handoff to Android should leave the current screen usable.
Future<void> openHubAction(
  BuildContext context,
  Future<void> Function() action,
  String failureMessage,
) async {
  try {
    await action();
    return;
  } on PlatformException {
    // Android may have no installed handler for this action.
  } on MissingPluginException {
    // The current build may lack the native integration.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(failureMessage)));
  }
}

/// The caller should retry the watch link only on explicit confirmation.
Future<bool> showConnectionHelp(BuildContext context) async {
  return await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const _ConnectionHelp()),
      ) ??
      false;
}

class _ConnectionHelp extends StatefulWidget {
  const _ConnectionHelp();

  @override
  State<_ConnectionHelp> createState() => _ConnectionHelpState();
}

class _ConnectionHelpState extends State<_ConnectionHelp> {
  late final AppLifecycleListener _lifecycle;
  String? _status;
  String? _retryMessage;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _check);
    _check();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check({bool retry = false}) async {
    if (_checking) return;
    setState(() => _checking = true);
    final status = await HubPlatform.networkStatus();
    if (!mounted) return;
    final connected = const {'online', 'vpn', 'proxy'}.contains(status);
    setState(() {
      _checking = false;
      _status = status;
      _retryMessage = !retry || connected
          ? null
          : status == 'offline'
          ? 'Still offline'
          : 'Could not confirm your connection.';
    });
    // A VPN or proxy is an informational detail, never a reason to block.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (retry && connected) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (icon, title, message) = switch (_status) {
      null => (
        Icons.wifi_find_rounded,
        'Checking your connection',
        'Reading network status from Android…',
      ),
      'offline' => (
        Icons.wifi_off_rounded,
        'You’re offline',
        'Turn on Wi-Fi or mobile data, then tap Retry. You can still play videos saved on this device.',
      ),
      'vpn' => (
        Icons.vpn_lock_rounded,
        'VPN connected',
        'You can retry with your VPN on. If the video still won’t load, check your VPN settings or try another trusted network.',
      ),
      'proxy' => (
        Icons.lan_rounded,
        'Proxy configured',
        'You can retry with this connection. If playback still fails, check the proxy settings or try another trusted network.',
      ),
      'online' => (
        Icons.wifi_rounded,
        'Network connected',
        'If a video still won’t play, check the link with the person who shared it.',
      ),
      _ => (
        Icons.wifi_find_rounded,
        'Connection unknown',
        'Android couldn’t confirm a connection. Check Wi-Fi or mobile data and try again.',
      ),
    };
    const accent = Color(0xff8bebff);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: const Color(0xff0b0c19),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Connection help', overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0xff3b3558)),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xff271f41),
                    Color(0xff151628),
                    Color(0xff131b2d),
                  ],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xff1e3349),
                        border: Border.all(color: const Color(0xff386580)),
                        boxShadow: const [
                          BoxShadow(color: Color(0x246adcff), blurRadius: 32),
                        ],
                      ),
                      child: _checking
                          ? const Padding(
                              padding: EdgeInsets.all(24),
                              child: CircularProgressIndicator(),
                            )
                          : Icon(icon, size: 38, color: accent),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: text.bodyLarge?.copyWith(
                      color: const Color(0xffc8c6da),
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: const Color(0xff101d31),
                      minimumSize: const Size(0, 52),
                    ),
                    onPressed: () => openHubAction(
                      context,
                      () => HubPlatform.action('networkSettings'),
                      'Open network settings from your device settings.',
                    ),
                    child: const Text(
                      'Open settings',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                    ),
                    onPressed: _checking ? null : () => _check(retry: true),
                    child: const Text('Retry'),
                  ),
                  if (_retryMessage case final message?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          textAlign: TextAlign.center,
                          style: text.bodyMedium?.copyWith(
                            color: const Color(0xffffcf93),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => openHubAction(
                      context,
                      openSupport,
                      'Could not open VidLooma support.',
                    ),
                    child: const Text(
                      'Contact support',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
