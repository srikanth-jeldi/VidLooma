import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'ai_export.dart';
import 'connection_help.dart';
import 'mobile_hub.dart';
import 'mobile_video_home.dart';
import 'viewer_account.dart';
import 'viewer_library.dart';
import 'viewer_profile.dart';
import 'watch_link.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const VidLooma());
}

class VidLooma extends StatefulWidget {
  const VidLooma({super.key});

  @override
  State<VidLooma> createState() => _VidLoomaState();
}

class _VidLoomaState extends State<VidLooma> with WidgetsBindingObserver {
  final _navigator = GlobalKey<NavigatorState>();

  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    if (_mobile) WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    if (_mobile) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation info) async {
    if (info.uri.scheme != 'vidlooma') return false;
    _showIncomingLink(info.uri.toString());
    return true;
  }

  void _showIncomingLink(String raw) {
    final link = parseWatchLink(raw, appLink: true);
    if (link == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigator.currentState?.push<void>(
        MaterialPageRoute(builder: (_) => WatchLinkScreen(link: link)),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  List<Route<dynamic>> _initialRoutes(String raw) {
    final link = parseWatchLink(raw, appLink: true);
    return [
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/'),
        builder: (_) => const PlayerScreen(),
      ),
      if (link != null)
        MaterialPageRoute<void>(builder: (_) => WatchLinkScreen(link: link)),
    ];
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navigator,
    onGenerateInitialRoutes: _mobile ? _initialRoutes : null,
    title: 'VidLooma',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      colorSchemeSeed: const Color(0xff86e6fa),
      scaffoldBackgroundColor: const Color(0xff0b1020),
      useMaterial3: true,
    ),
    routes: {'/': (_) => const PlayerScreen()},
  );
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

enum _SoundProfile {
  original('Original', 'Play the original sound mix.', ''),
  dialogue(
    'Dialogue',
    'Reduce low rumble and bring voices forward.',
    'highpass=f=95,equalizer=f=2300:t=o:w=2:g=3.5,'
        'alimiter=limit=0.93:level=false:latency=true',
    androidFilter:
        'equalizer=f=120:t=o:w=2.4:g=-4,equalizer=f=650:t=o:w=2:g=-1.5',
  ),
  night(
    'Night',
    'Soften loud peaks while keeping quiet passages easier to hear.',
    'acompressor=threshold=0.125:ratio=3:attack=10:release=180:makeup=1.4:link=maximum,'
        'alimiter=limit=0.89:level=false:latency=true',
  );

  const _SoundProfile(
    this.label,
    this.description,
    this.filter, {
    this.androidFilter,
  });

  final String label;
  final String description;
  final String filter;
  final String? androidFilter;
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final _player = Player();
  late final _controller = VideoController(_player);
  final _videoKey = GlobalKey<VideoState>();
  late final StreamSubscription<String> _errors;
  List<LocalVideo> _files = [];
  final _library = ViewerLibrary();
  AppLifecycleListener? _lifecycle;
  HubTab _tab = HubTab.home;
  bool _picking = false;
  bool _openingWatchLink = false;
  final _watchLink = TextEditingController();
  final ViewerAccount? _account = Platform.isAndroid ? ViewerAccount() : null;
  bool _showingProfile = false;
  final _soundSettings = ValueNotifier((
    profile: _SoundProfile.original,
    applying: false,
  ));

  Future<void> _refreshLibrary() async {
    final account = _account;
    if (!mounted ||
        account == null ||
        !account.sessionLoaded ||
        account.busy ||
        (account.hasSession && account.viewer == null)) {
      return;
    }
    try {
      await _library.refresh(account.viewer?.id);
    } on PlatformException {
      _showError('Could not load your library. Try opening it again.');
    }
  }

  void _selectTab(HubTab tab) {
    setState(() => _tab = tab);
    if (tab == HubTab.library || tab == HubTab.you) {
      unawaited(_refreshLibrary());
    }
  }

  Future<void> _openProfile() async {
    if (_showingProfile || !mounted || _account == null) return;
    _showingProfile = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ViewerProfileScreen(account: _account),
        ),
      );
    } finally {
      _showingProfile = false;
      if (mounted) await _account.returnFromPremium();
    }
  }

  // The bundled Android libmpv has an equalizer but no compressor or limiter.
  Iterable<_SoundProfile> get _soundProfiles => Platform.isAndroid
      ? const [_SoundProfile.original, _SoundProfile.dialogue]
      : _SoundProfile.values;

  Future<void> _openWatchLink() async {
    if (_openingWatchLink) return;
    final link = parseWatchLink(_watchLink.text);
    if (link == null) {
      _showError('Enter a valid VidLooma watch link.');
      return;
    }
    setState(() => _openingWatchLink = true);
    try {
      FocusScope.of(context).unfocus();
      if (Platform.isAndroid && await _library.networkStatus() == 'offline') {
        if (!mounted || !await showConnectionHelp(context)) return;
      }
      if (!mounted) return;
      await openWatchLink(link, allowAds: _account?.allowAds ?? false);
    } on PlatformException catch (error) {
      _showError(error.message ?? 'Could not open the watch link.');
    } finally {
      if (mounted) setState(() => _openingWatchLink = false);
    }
  }

  bool _exporting = false;
  List<PlatformFile> _joinDraft = [];
  StreamSubscription<Duration>? _trimPreview;
  static const _editor = MethodChannel('vidlooma/editor');

  Future<void> _showCutter() async {
    final index = _player.state.playlist.index;
    final duration = _player.state.duration.inMilliseconds;
    if (_exporting || index < 0 || index >= _files.length || duration < 100) {
      return;
    }
    final file = _files[index];
    var range = RangeValues(0, duration.toDouble());
    final selected = await showModalBottomSheet<RangeValues>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: StatefulBuilder(
          builder: (context, setSheetState) => Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Cut video',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                RangeSlider(
                  values: range,
                  max: duration.toDouble(),
                  labels: RangeLabels(
                    _editTime(range.start),
                    _editTime(range.end),
                  ),
                  onChanged: (value) => setSheetState(() => range = value),
                ),
                Text('${_editTime(range.start)} – ${_editTime(range.end)}'),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: range.end - range.start < 100
                      ? null
                      : () async {
                          await _trimPreview?.cancel();
                          await _player.seek(
                            Duration(milliseconds: range.start.round()),
                          );
                          if (!mounted || !sheetContext.mounted) return;
                          final end = range.end.round();
                          _trimPreview = _player.stream.position.listen((
                            position,
                          ) {
                            if (position.inMilliseconds >= end) {
                              unawaited(_player.pause());
                              unawaited(_trimPreview?.cancel());
                              _trimPreview = null;
                            }
                          });
                          await _player.play();
                        },
                  child: const Text('Preview cut'),
                ),
                FilledButton(
                  onPressed: range.end - range.start < 100
                      ? null
                      : () => Navigator.pop(sheetContext, range),
                  child: const Text('Save MP4'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (_trimPreview != null) {
      await _trimPreview?.cancel();
      _trimPreview = null;
      await _player.pause();
    }
    if (selected == null || !mounted) return;
    await _exportEdit('trim', {
      'uri': file.uri.toString(),
      'startMs': selected.start.round(),
      'endMs': selected.end.round(),
    });
  }

  Future<void> _exportEdit(String method, Map<String, Object> arguments) async {
    if (!mounted || _exporting) return;
    setState(() => _exporting = true);
    try {
      final name = await _editor.invokeMethod<String>(method, arguments);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved to Movies / VidLooma: $name')),
        );
      }
    } on PlatformException catch (error) {
      _showError(error.message ?? 'Could not export the video.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _showJoiner() async {
    if (_picking || _exporting) return;
    var clips = List<PlatformFile>.of(_joinDraft);
    if (clips.isEmpty) {
      setState(() => _picking = true);
      try {
        clips = (await FilePicker.pickFiles())
            .where(
              (file) =>
                  file.uri.isScheme('file') || file.uri.isScheme('content'),
            )
            .toList();
      } catch (_) {
        _showError('Could not open the selected clips.');
        return;
      } finally {
        if (mounted) setState(() => _picking = false);
      }
    }
    if (!mounted || clips.isEmpty) return;
    if (clips.length < 2 || clips.length > 30) {
      _showError('Choose two to thirty video clips.');
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.78,
          child: StatefulBuilder(
            builder: (context, setSheetState) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Join videos',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Text('Drag clips into the order you want.'),
                  Expanded(
                    child: ReorderableListView.builder(
                      itemCount: clips.length,
                      onReorderItem: (oldIndex, newIndex) => setSheetState(() {
                        clips.insert(newIndex, clips.removeAt(oldIndex));
                      }),
                      itemBuilder: (context, index) => ListTile(
                        key: ValueKey(clips[index]),
                        leading: Text('${index + 1}'),
                        title: Text(clips[index].name),
                      ),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.pop(sheetContext, 'preview'),
                    child: const Text('Preview clip order'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext, 'replace'),
                    child: const Text('Choose other clips'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(sheetContext, 'save'),
                    child: const Text('Save joined MP4'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'replace') {
      _joinDraft = [];
      await _showJoiner();
      return;
    }
    _joinDraft = clips;
    if (action == 'preview') {
      await _playVideos(clips.map(_localVideo).toList());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Previewing ordered clips. Open Join again to save this order.',
            ),
          ),
        );
      }
    } else if (action == 'save') {
      await _exportEdit('join', {
        'uris': clips.map((file) => file.uri.toString()).toList(),
      });
    }
  }

  Future<void> _showWindowsAiExport() {
    final index = _player.state.playlist.index;
    final uri = index >= 0 && index < _files.length ? _files[index].uri : null;
    return showAiExportDialog(
      context,
      input: uri != null && uri.isScheme('file') ? uri.toFilePath() : null,
    );
  }

  Future<void> _showEnhanceExport() async {
    final index = _player.state.playlist.index;
    if (_exporting || index < 0 || index >= _files.length) return;
    final file = _files[index];
    final preset = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  'Enhance video',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                subtitle: Text(
                  file.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.brightness_6_outlined),
                title: const Text('Brighten low light'),
                trailing: const Icon(Icons.save_alt),
                onTap: () => Navigator.pop(sheetContext, 'low-light'),
              ),
              ListTile(
                leading: const Icon(Icons.contrast),
                title: const Text('Boost contrast'),
                trailing: const Icon(Icons.save_alt),
                onTap: () => Navigator.pop(sheetContext, 'contrast'),
              ),
            ],
          ),
        ),
      ),
    );
    if (preset != null && mounted) {
      await _exportEdit('enhance', {
        'uri': file.uri.toString(),
        'preset': preset,
      });
    }
  }

  String _editTime(double milliseconds) {
    final ms = milliseconds.round();
    final minutes = ms ~/ 60000;
    final seconds = (ms ~/ 1000 % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds.${ms ~/ 100 % 10}';
  }

  bool _queue = false;
  bool _enhancing = false;
  String _enhancement = 'Original';

  static const _filters = {
    'Original': '',
    'Low light': 'hqdn3d=2:1.5:3:2.25,eq=gamma=1.15',
    'Clean and sharpen': 'hqdn3d=2:1.5:3:2.25,unsharp=5:5:0.45',
    '4K upscale': 'scale=3840:2160:force_original_aspect_ratio=decrease:force_divisible_by=2:flags=lanczos',
  };

  Future<void> _applyEnhancement(String preset) async {
    final native = _player.platform;
    if (native is! NativePlayer || _enhancing) return;
    setState(() => _enhancing = true);
    try {
      final filter = _filters[preset]!;
      await native.setProperty('vf', filter.isEmpty ? '' : 'lavfi=[$filter]');
      final applied = await native.getProperty('vf');
      if (filter.isEmpty
          ? applied.isNotEmpty && applied != '[]'
          : !applied.contains('lavfi')) {
        throw StateError('Video filter was not applied');
      }
      if (mounted) setState(() => _enhancement = preset);
    } catch (_) {
      _showError('This enhancement is unavailable on this device.');
    } finally {
      if (mounted) setState(() => _enhancing = false);
    }
  }

  Future<void> _applySoundProfile(_SoundProfile profile) async {
    final native = _player.platform;
    final current = _soundSettings.value;
    if (native is! NativePlayer ||
        current.applying ||
        current.profile == profile) {
      return;
    }
    _soundSettings.value = (profile: current.profile, applying: true);
    var selected = current.profile;
    try {
      final previousFilter = await native.getProperty('af');
      if (!mounted) return;
      final filter = Platform.isAndroid
          ? profile.androidFilter ?? profile.filter
          : profile.filter;
      await native.setProperty('af', filter.isEmpty ? '' : 'lavfi=[$filter]');
      if (!mounted) return;
      final applied = await native.getProperty('af');
      if (filter.isEmpty
          ? applied.isNotEmpty && applied != '[]'
          : !applied.contains(filter)) {
        if (mounted && applied != previousFilter) {
          await native.setProperty(
            'af',
            previousFilter == '[]' ? '' : previousFilter,
          );
        }
        throw StateError('Audio filter was not applied');
      }
      selected = profile;
    } catch (_) {
      _showError('This sound profile is unavailable on this device.');
    } finally {
      if (mounted) _soundSettings.value = (profile: selected, applying: false);
    }
  }

  Future<void> _closeMedia() async {
    await _player.stop();
    if (mounted) {
      setState(() {
        _files = [];
        _queue = false;
      });
    }
  }

  Widget _desktopMenu() {
    final loaded = _files.isNotEmpty;
    return Material(
      color: const Color(0xff151e32),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: MenuBar(
            style: const MenuStyle(
              elevation: WidgetStatePropertyAll(0),
              backgroundColor: WidgetStatePropertyAll(Colors.transparent),
            ),
            children: [
              SubmenuButton(
                menuChildren: [
                  MenuItemButton(
                    onPressed: _picking ? null : _openFiles,
                    child: const Text('Open files…'),
                  ),
                  MenuItemButton(
                    onPressed: loaded ? _closeMedia : null,
                    child: const Text('Close video'),
                  ),
                ],
                child: const Text('Media'),
              ),
              SubmenuButton(
                menuChildren: [
                  MenuItemButton(
                    onPressed: loaded ? _player.playOrPause : null,
                    child: const Text('Play / pause'),
                  ),
                  MenuItemButton(
                    onPressed: loaded ? () => _seek(-10) : null,
                    child: const Text('Back 10 seconds'),
                  ),
                  MenuItemButton(
                    onPressed: loaded ? () => _seek(10) : null,
                    child: const Text('Forward 10 seconds'),
                  ),
                  MenuItemButton(
                    onPressed: loaded ? _player.previous : null,
                    child: const Text('Previous video'),
                  ),
                  MenuItemButton(
                    onPressed: loaded ? _player.next : null,
                    child: const Text('Next video'),
                  ),
                ],
                child: const Text('Playback'),
              ),
              SubmenuButton(
                menuChildren: [
                  MenuItemButton(
                    onPressed: loaded ? _showSettings : null,
                    child: const Text('Volume, sound profiles and tracks…'),
                  ),
                  MenuItemButton(
                    onPressed: loaded ? () => _player.setVolume(0) : null,
                    child: const Text('Mute'),
                  ),
                ],
                child: const Text('Audio'),
              ),
              SubmenuButton(
                menuChildren: [
                  MenuItemButton(
                    onPressed: loaded ? _showSettings : null,
                    child: const Text('Playback speed…'),
                  ),
                  MenuItemButton(
                    onPressed: loaded
                        ? () => _videoKey.currentState?.enterFullscreen()
                        : null,
                    child: const Text('Fullscreen'),
                  ),
                  MenuItemButton(
                    onPressed: loaded
                        ? () => setState(() => _queue = !_queue)
                        : null,
                    child: Text(_queue ? 'Hide playlist' : 'Show playlist'),
                  ),
                ],
                child: const Text('Video'),
              ),
              SubmenuButton(
                menuChildren: [
                  MenuItemButton(
                    onPressed: loaded ? _showSettings : null,
                    child: const Text('Choose subtitle track…'),
                  ),
                  MenuItemButton(
                    onPressed: loaded ? _openSubtitle : null,
                    child: const Text('Open subtitle file…'),
                  ),
                ],
                child: const Text('Subtitles'),
              ),
              SubmenuButton(
                menuChildren: [
                  if (Platform.isWindows)
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.auto_awesome, size: 16),
                      onPressed: _showWindowsAiExport,
                      child: const Text('AI enhance & export…'),
                    ),
                  for (final preset in _filters.keys)
                    MenuItemButton(
                      leadingIcon: Icon(
                        preset == _enhancement
                            ? Icons.check
                            : Icons.circle_outlined,
                        size: 16,
                      ),
                      onPressed: loaded && !_enhancing
                          ? () => _applyEnhancement(preset)
                          : null,
                      child: Text(preset),
                    ),
                ],
                child: const Text('✦ Enhance'),
              ),
              SubmenuButton(
                menuChildren: [
                  MenuItemButton(
                    onPressed: () => showAboutDialog(
                      context: context,
                      applicationName: 'VidLooma',
                      applicationIcon: Image.asset(
                        'assets/logo.png',
                        width: 48,
                      ),
                    ),
                    child: const Text('About VidLooma'),
                  ),
                ],
                child: const Text('Help'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _errors = _player.stream.error.listen(_showError);
    if (_account != null) {
      _account.addListener(_refreshLibrary);
      _lifecycle = AppLifecycleListener(onResume: _refreshLibrary);
    }
    unawaited(_account?.start(_openProfile));
  }

  void _showError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _account?.removeListener(_refreshLibrary);
    _library.dispose();
    _watchLink.dispose();
    _account?.dispose();
    _soundSettings.dispose();
    unawaited(_errors.cancel());
    unawaited(_trimPreview?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  LocalVideo _localVideo(PlatformFile file) => (uri: file.uri, name: file.name);

  Future<void> _playVideos(List<LocalVideo> files) async {
    setState(() => _files = files);
    try {
      await _player.open(
        Playlist(files.map((file) => Media(file.uri.toString())).toList()),
      );
    } catch (_) {
      if (!mounted) return;
      _showError('Could not play this video.');
      await _closeMedia();
    }
  }

  Future<void> _openFiles() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final result = await FilePicker.pickFiles();
      if (!mounted) return;
      final files = result
          .where(
            (file) => file.uri.isScheme('file') || file.uri.isScheme('content'),
          )
          .toList();
      if (files.isEmpty) return;
      await _playVideos(files.map(_localVideo).toList());
    } catch (_) {
      _showError('Could not open the selected media.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _seek(int seconds) async {
    final current = _player.state.position.inMilliseconds;
    final duration = _player.state.duration.inMilliseconds;
    if (duration <= 0) return;
    await _player.seek(
      Duration(milliseconds: (current + seconds * 1000).clamp(0, duration)),
    );
  }

  Future<void> _openSubtitle() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'ass', 'ssa', 'vtt'],
      );
      if (files.isEmpty || !mounted) return;
      final file = files.first;
      final size = await file.length();
      if (size == null || size > 10 * 1024 * 1024) {
        _showError('Choose a subtitle file up to 10 MB.');
        return;
      }
      final subtitle = utf8.decode(
        await file.readAsBytes(),
        allowMalformed: true,
      );
      if (mounted) {
        await _player.setSubtitleTrack(
          SubtitleTrack.data(subtitle, title: file.name),
        );
      }
    } catch (_) {
      _showError('Could not open the subtitle file.');
    }
  }

  String _trackName(String id, String? title, String? language, String kind) {
    if (id == 'auto') return 'Automatic';
    if (id == 'no') return 'Off';
    for (final label in [title, language]) {
      if (label != null && label.trim().isNotEmpty) return label.trim();
    }
    return '$kind $id';
  }

  void _showSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 520),
      backgroundColor: const Color(0xff141c2d),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: 0.86,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Playback settings',
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close settings',
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _settingsLabel('Volume'),
              StreamBuilder<double>(
                stream: _player.stream.volume,
                initialData: _player.state.volume,
                builder: (context, snapshot) {
                  final volume = (snapshot.data ?? 100)
                      .clamp(0.0, 100.0)
                      .toDouble();
                  return Row(
                    children: [
                      IconButton(
                        tooltip: 'Volume down',
                        onPressed: () => _player.setVolume(
                          (volume - 10).clamp(0.0, 100.0).toDouble(),
                        ),
                        icon: const Icon(Icons.volume_down),
                      ),
                      Expanded(
                        child: Slider(
                          value: volume,
                          max: 100,
                          semanticFormatterCallback: (value) =>
                              '${value.round()} percent',
                          onChanged: _player.setVolume,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Volume up',
                        onPressed: () => _player.setVolume(
                          (volume + 10).clamp(0.0, 100.0).toDouble(),
                        ),
                        icon: const Icon(Icons.volume_up),
                      ),
                    ],
                  );
                },
              ),
              if (_player.platform is NativePlayer) ...[
                const SizedBox(height: 8),
                _settingsLabel('Sound profile'),
                ValueListenableBuilder(
                  valueListenable: _soundSettings,
                  builder: (context, settings, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final profile in _soundProfiles)
                              ChoiceChip(
                                label: Text(profile.label),
                                selected: settings.profile == profile,
                                onSelected: settings.applying
                                    ? null
                                    : (_) => _applySoundProfile(profile),
                              ),
                          ],
                        ),
                        Text(settings.profile.description),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              _settingsLabel('Playback speed'),
              const SizedBox(height: 6),
              StreamBuilder<double>(
                stream: _player.stream.rate,
                initialData: _player.state.rate,
                builder: (context, snapshot) => Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                      .map(
                        (rate) => ChoiceChip(
                          label: Text(rate == 1 ? '1×' : '$rate×'),
                          selected: snapshot.data == rate,
                          onSelected: (_) => _player.setRate(rate),
                        ),
                      )
                      .toList(),
                ),
              ),
              const Divider(height: 26),
              StreamBuilder<Tracks>(
                stream: _player.stream.tracks,
                initialData: _player.state.tracks,
                builder: (context, available) => StreamBuilder<Track>(
                  stream: _player.stream.track,
                  initialData: _player.state.track,
                  builder: (context, selection) {
                    final tracks = available.data;
                    final selected = selection.data;
                    if (tracks == null || selected == null) {
                      return const SizedBox.shrink();
                    }
                    return Column(
                      children: [
                        _trackSection<AudioTrack>(
                          title: 'Audio tracks',
                          icon: Icons.hearing,
                          tracks: tracks.audio,
                          selectedId: selected.audio.id,
                          id: (track) => track.id,
                          label: (track) => _trackName(
                            track.id,
                            track.title,
                            track.language,
                            'Audio',
                          ),
                          onSelected: _player.setAudioTrack,
                        ),
                        const SizedBox(height: 8),
                        _trackSection<SubtitleTrack>(
                          title: 'Subtitles',
                          icon: Icons.subtitles_outlined,
                          tracks: tracks.subtitle,
                          selectedId: selected.subtitle.id,
                          id: (track) => track.id,
                          label: (track) => _trackName(
                            track.id,
                            track.title,
                            track.language,
                            'Subtitle',
                          ),
                          onSelected: _player.setSubtitleTrack,
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.file_open_outlined),
                title: const Text('Open subtitle file'),
                onTap: _openSubtitle,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingsLabel(String label) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
  );

  Widget _trackSection<T>({
    required String title,
    required IconData icon,
    required List<T> tracks,
    required String selectedId,
    required String Function(T) id,
    required String Function(T) label,
    required Future<void> Function(T) onSelected,
  }) {
    final selectedLabel = tracks
        .where((track) => id(track) == selectedId)
        .map(label)
        .firstOrNull;
    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xff1c273b),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: selectedLabel == null ? null : Text(selectedLabel),
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          if (tracks.isEmpty)
            const ListTile(title: Text('No tracks available')),
          for (final track in tracks)
            ListTile(
              title: Text(label(track), softWrap: true),
              trailing: Icon(
                id(track) == selectedId
                    ? Icons.check_circle
                    : Icons.circle_outlined,
              ),
              selected: id(track) == selectedId,
              onTap: () async {
                try {
                  await onSelected(track);
                } catch (_) {
                  _showError('Could not select this track.');
                }
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_account != null && _files.isEmpty) {
      return MobileHub(
        account: _account,
        library: _library,
        tab: _tab,
        select: _selectTab,
        onProfile: _openProfile,
        onJoin: _picking || _exporting ? null : _showJoiner,
        link: _watchLink,
        openLink: _openingWatchLink ? null : _openWatchLink,
        openFiles: _picking ? null : _openFiles,
        play: (file) => _playVideos([file]),
      );
    }
    if (!Platform.isAndroid) return _playerPage();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_closeMedia());
      },
      child: _playerPage(),
    );
  }

  Widget _playerPage() => Scaffold(
    appBar: AppBar(
      leading: Platform.isAndroid ? BackButton(onPressed: _closeMedia) : null,
      title: Row(
        children: [
          Image.asset('assets/logo.png', width: 34, height: 34),
          const SizedBox(width: 10),
          const Flexible(
            child: Text(
              'VidLooma',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      actions: [
        if (Platform.isAndroid)
          PopupMenuButton<String>(
            tooltip: 'Video tools',
            enabled: !_exporting && !_picking,
            icon: const Icon(Icons.video_settings_outlined),
            onSelected: (tool) {
              switch (tool) {
                case 'cut':
                  _showCutter();
                case 'join':
                  _showJoiner();
                case 'enhance':
                  _showEnhanceExport();
                case 'profile':
                  _openProfile();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'cut',
                enabled: _files.isNotEmpty,
                child: const Text('Cut video'),
              ),
              const PopupMenuItem(value: 'join', child: Text('Join videos')),
              PopupMenuItem(
                value: 'enhance',
                enabled: _files.isNotEmpty,
                child: const Text('Enhance video'),
              ),
              if (_files.isNotEmpty)
                const PopupMenuItem(
                  value: 'profile',
                  child: Text('My VidLooma'),
                ),
            ],
          ),
        IconButton(
          onPressed: _picking ? null : _openFiles,
          tooltip: 'Open files',
          icon: const Icon(Icons.folder_open),
        ),
        IconButton(
          onPressed: _files.isEmpty
              ? null
              : () => setState(() => _queue = !_queue),
          tooltip: 'Playlist',
          icon: const Icon(Icons.queue_music),
        ),
        IconButton(
          onPressed: _files.isEmpty ? null : _showSettings,
          tooltip: 'Playback settings',
          icon: const Icon(Icons.auto_awesome),
        ),
      ],
    ),
    body: Column(
      children: [
        if (Platform.isWindows || Platform.isMacOS || Platform.isLinux)
          _desktopMenu(),
        Expanded(
          child: SafeArea(
            child: _files.isEmpty
                ? Platform.isIOS
                      ? MobileVideoHome(
                          linkController: _watchLink,
                          onOpenLink: _openingWatchLink ? null : _openWatchLink,
                          onOpenFiles: _picking ? null : _openFiles,
                          showAdPreviews: false,
                        )
                      : Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(24),
                                child: Image.asset(
                                  'assets/logo.png',
                                  width: 104,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                'Open a video',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium,
                              ),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                onPressed: _picking ? null : _openFiles,
                                icon: const Icon(Icons.folder_open),
                                label: const Text('Choose files'),
                              ),
                            ],
                          ),
                        )
                : Column(
                    children: [
                      Expanded(
                        child: Video(key: _videoKey, controller: _controller),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed: _player.previous,
                            tooltip: 'Previous',
                            icon: const Icon(Icons.skip_previous),
                          ),
                          IconButton(
                            onPressed: () => _seek(-10),
                            tooltip: 'Back 10 seconds',
                            icon: const Icon(Icons.replay_10),
                          ),
                          IconButton(
                            onPressed: () => _seek(10),
                            tooltip: 'Forward 10 seconds',
                            icon: const Icon(Icons.forward_10),
                          ),
                          IconButton(
                            onPressed: _player.next,
                            tooltip: 'Next',
                            icon: const Icon(Icons.skip_next),
                          ),
                        ],
                      ),
                      if (_queue)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height * 0.27,
                          ),
                          child: StreamBuilder<Playlist>(
                            stream: _player.stream.playlist,
                            initialData: _player.state.playlist,
                            builder: (context, snapshot) => ListView.builder(
                              shrinkWrap: true,
                              itemCount: _files.length,
                              itemBuilder: (context, index) => ListTile(
                                dense: true,
                                selected: snapshot.data?.index == index,
                                title: Text(
                                  _files[index].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => _player.jump(index),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    ),
  );
}
