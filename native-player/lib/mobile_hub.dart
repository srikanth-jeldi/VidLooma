import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'hub_more.dart';
import 'mobile_video_home.dart';
import 'premium_entry.dart';
import 'viewer_account.dart';
import 'viewer_library.dart';
import 'viewer_profile.dart';
import 'watch_link.dart';

const _cyan = Color(0xff91ecff);
const _lilac = Color(0xffc6b6ff);
const _muted = Color(0xffaab6d2);
const _panel = Color(0xff161f35);

enum HubTab {
  home('Home', Icons.home_rounded),
  library('Library', Icons.video_library_rounded),
  you('You', Icons.person_rounded),
  more('More', Icons.more_horiz_rounded);

  const HubTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class MobileHub extends StatelessWidget {
  const MobileHub({
    super.key,
    required this.account,
    required this.library,
    required this.tab,
    required this.select,
    required this.onProfile,
    required this.onJoin,
    required this.link,
    required this.openLink,
    required this.openFiles,
    required this.play,
  });

  final ViewerAccount account;
  final ViewerLibrary library;
  final HubTab tab;
  final ValueChanged<HubTab> select;
  final VoidCallback onProfile;
  final VoidCallback? onJoin;
  final TextEditingController link;
  final VoidCallback? openLink;
  final VoidCallback? openFiles;
  final ValueChanged<LocalVideo> play;

  void _openShared(SharedVideo video) {
    link.text = video.url.toString();
    openLink?.call();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: tab == HubTab.home,
    onPopInvokedWithResult: (popped, result) {
      if (!popped && tab != HubTab.home) select(HubTab.home);
    },
    child: Scaffold(
      backgroundColor: const Color(0xff090e1c),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.85, -1.05),
            radius: 1.3,
            colors: [Color(0xff282047), Color(0xff0d1428), Color(0xff090e1c)],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: SizedBox.expand(
            child: ListenableBuilder(
              listenable: Listenable.merge([library, account]),
              builder: (context, _) => switch (tab) {
                HubTab.home => MobileVideoHome(
                  linkController: link,
                  onOpenLink: openLink,
                  onOpenFiles: openFiles,
                  showAdPreviews: androidAdPreviewEnabled,
                  account: account,
                  onProfile: onProfile,
                  onJoin: onJoin,
                  onDownloads: () => select(HubTab.library),
                ),
                HubTab.library => _LibraryPage(
                  library: library,
                  play: play,
                  returnHome: () => select(HubTab.home),
                  open: openLink == null ? null : _openShared,
                ),
                HubTab.you => _YouPage(
                  account: account,
                  library: library,
                  onProfile: onProfile,
                  onJoin: onJoin,
                  open: openLink == null ? null : _openShared,
                  onLibrary: () => select(HubTab.library),
                ),
                HubTab.more => HubMore(
                  account: account,
                  onProfile: onProfile,
                  library: library,
                ),
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Material(
              color: const Color(0xff161d31),
              shape: const StadiumBorder(
                side: BorderSide(color: Color(0xff2a3551)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Row(
                  children: [
                    for (final item in HubTab.values)
                      Expanded(
                        flex: item == tab ? 2 : 1,
                        child: Semantics(
                          selected: item == tab,
                          button: true,
                          label: item.label,
                          child: Tooltip(
                            message: item.label,
                            excludeFromSemantics: true,
                            child: InkWell(
                              customBorder: const StadiumBorder(),
                              onTap: () {
                                FocusScope.of(context).unfocus();
                                select(item);
                              },
                              child: ExcludeSemantics(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  height: 50,
                                  decoration: ShapeDecoration(
                                    shape: const StadiumBorder(),
                                    color: tab == item
                                        ? const Color(0xff263e59)
                                        : Colors.transparent,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        item.icon,
                                        size: 24,
                                        color: tab == item ? _cyan : _muted,
                                      ),
                                      if (tab == item) ...[
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              item.label,
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                color: _cyan,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Page extends StatelessWidget {
  const _Page(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: PageStorageKey(title),
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 26),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
              ),
            ),
            const SizedBox(height: 18),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class _LibraryPage extends StatefulWidget {
  const _LibraryPage({
    required this.library,
    required this.play,
    required this.open,
    required this.returnHome,
  });
  final ViewerLibrary library;
  final ValueChanged<LocalVideo> play;
  final ValueChanged<SharedVideo>? open;
  final VoidCallback returnHome;

  @override
  State<_LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<_LibraryPage> {
  bool _busy = false;

  Future<void> _access([LocalVideo? video]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (video == null) {
        final once = await widget.library.pickDownload();
        if (once != null && mounted) {
          _message(
            'This file can only be opened once. Choose it again to replay.',
          );
          widget.play(once);
        }
      } else if (await widget.library.canRead(video)) {
        if (mounted) widget.play(video);
      } else if (mounted) {
        _message('This file moved or access expired. Add the video again.');
      }
    } on PlatformException {
      if (mounted) {
        _message('Could not access the video. Try a different file.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final library = widget.library;
    final history = library.history;
    return _Page('Library', [
      Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xff223b59), Color(0xff252344)],
          ),
          border: Border.all(color: const Color(0xff3d5570)),
          borderRadius: BorderRadius.circular(24),
        ),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.downloading_rounded, color: _cyan, size: 34),
            const SizedBox(height: 12),
            const Text(
              'Your downloads',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Choose videos saved on your phone. Removing one here keeps the original file.',
              style: TextStyle(color: Color(0xffc3d2eb)),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _busy || !library.ready ? null : () => _access(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add a video'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: _cyan,
                foregroundColor: const Color(0xff0b1b32),
              ),
            ),
          ],
        ),
      ),
      if (library.saveFailed)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('Could not save this library on your device.'),
        ),
      for (final file in library.downloads)
        _Item(
          icon: Icons.play_circle_fill_rounded,
          title: file.name,
          caption: 'On this device',
          tap: _busy ? null : () => _access(file),
          remove: () => library.forgetDownload(file),
        ),
      const SizedBox(height: 26),
      const _Heading('Recent links'),
      if (history.isEmpty)
        _Empty(
          icon: Icons.link_rounded,
          text: library.rememberHistory
              ? 'Shared videos you open will appear here.'
              : 'History is off. You can enable it in More → Settings.',
          action: widget.returnHome,
          label: 'Open a link',
        ),
      for (final video in history)
        _Item(
          icon: Icons.link_rounded,
          title: video.title,
          caption: video.creator,
          tap: widget.open == null ? null : () => widget.open!(video),
          remove: () => library.forgetVisit(video.url),
        ),
    ]);
  }
}

class _Item extends StatelessWidget {
  const _Item({
    required this.icon,
    required this.title,
    required this.caption,
    required this.tap,
    this.remove,
  });
  final IconData icon;
  final String title;
  final String caption;
  final VoidCallback? tap;
  final VoidCallback? remove;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 9),
    child: Material(
      color: _panel,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
          child: Row(
            children: [
              Icon(icon, size: 26, color: _cyan),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    if (caption.isNotEmpty)
                      Text(
                        caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 13),
                      ),
                  ],
                ),
              ),
              if (remove != null)
                IconButton(
                  tooltip: 'Remove from library',
                  onPressed: remove,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: _muted,
                    size: 19,
                  ),
                )
              else
                const Icon(Icons.chevron_right_rounded, color: _muted),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      fontSize: 19,
      color: Colors.white,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.text,
    required this.icon,
    required this.action,
    required this.label,
  });
  final String text;
  final String label;
  final IconData icon;
  final VoidCallback action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, left: 14, right: 14),
    child: Column(
      children: [
        Icon(icon, size: 35, color: _lilac),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _muted),
        ),
        TextButton(onPressed: action, child: Text(label)),
      ],
    ),
  );
}

class _YouPage extends StatelessWidget {
  const _YouPage({
    required this.account,
    required this.library,
    required this.onProfile,
    required this.onJoin,
    required this.open,
    required this.onLibrary,
  });
  final ViewerAccount account;
  final ViewerLibrary library;
  final VoidCallback onProfile;
  final VoidCallback? onJoin;
  final ValueChanged<SharedVideo>? open;
  final VoidCallback onLibrary;

  Future<void> _creators(BuildContext context, [String? creator]) async {
    final selected = await showModalBottomSheet<Object>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: const Color(0xff0e162b),
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.7,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _Heading(creator ?? 'All creators'),
              if (creator == null)
                for (final name in library.creators)
                  _Item(
                    icon: Icons.person_rounded,
                    title: name,
                    caption: 'View shared videos',
                    tap: () => Navigator.pop(sheet, name),
                  )
              else
                for (final video in library.history.where(
                  (v) => v.creator == creator,
                ))
                  _Item(
                    icon: Icons.play_circle_outline_rounded,
                    title: video.title,
                    caption: '',
                    tap: () => Navigator.pop(sheet, video),
                  ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted) return;
    if (selected is String) await _creators(context, selected);
    if (selected is SharedVideo) open?.call(selected);
  }

  Future<void> _forget(BuildContext context, String name) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove creator?'),
        content: Text(
          'Clear recent links from $name on this device? Your downloads will stay in your library.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (remove == true && context.mounted) await library.removeCreator(name);
  }

  @override
  Widget build(BuildContext context) {
    final viewer = account.viewer;
    final creators = library.creators;
    return _Page('You', [
      Material(
        color: _panel,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: onProfile,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    _Avatar(viewer?.displayName, size: 54),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            viewer?.displayName ?? 'Guest viewer',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              fontSize: 19,
                            ),
                          ),
                          Text(
                            account.premium
                                ? 'Premium member'
                                : viewer == null
                                ? 'Sign in or create an account'
                                : 'Manage your account',
                            style: const TextStyle(color: _cyan, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    if (account.premium) const PremiumCrown(),
                    const Icon(Icons.chevron_right_rounded, color: _muted),
                  ],
                ),
              ),
            ),
            const Divider(
              height: 1,
              color: Color(0xff303a54),
              indent: 16,
              endIndent: 16,
            ),
            InkWell(
              onTap: onLibrary,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 8,
                ),
                child: Row(
                  children: [
                    for (final (label, count) in [
                      ('Downloads', library.downloads.length),
                      ('Files', library.fileCount),
                      ('Creators', creators.length),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            children: [
                              Text(
                                '$count',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 25,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  label,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      PremiumEntry(account: account, onProfile: onProfile),
      if (account.allowAds && onJoin != null) ...[
        const SizedBox(height: 16),
        HouseBanner(onTap: onJoin!),
      ],
      const SizedBox(height: 24),
      Row(
        children: [
          const Expanded(child: _Heading('Recent creators')),
          if (creators.isNotEmpty)
            TextButton(
              onPressed: () => _creators(context),
              child: const Text('View all'),
            ),
        ],
      ),
      if (creators.isEmpty)
        _Empty(
          icon: Icons.people_alt_outlined,
          text: library.rememberHistory
              ? 'Creators appear here when you open their shared videos.'
              : 'Creator history is turned off.',
          label: 'Go to library',
          action: onLibrary,
        )
      else
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final name in creators.take(8))
                SizedBox(
                  width: 104,
                  child: Stack(
                    children: [
                      InkWell(
                        onTap: () => _creators(context, name),
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(5, 18, 5, 10),
                          child: Column(
                            children: [
                              _Avatar(name, size: 64),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: 94,
                                child: Text(
                                  name,
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: IconButton(
                          tooltip: 'Remove $name',
                          onPressed: () => _forget(context, name),
                          icon: const CircleAvatar(
                            backgroundColor: Color(0xff26314b),
                            radius: 12,
                            child: Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
    ]);
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {required this.size});
  final String? name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = name?.trim() ?? '';
    final colors = const [
      [Color(0xff8acafa), Color(0xffa698fa)],
      [Color(0xff86edde), Color(0xff77b0fc)],
      [Color(0xffffd3a2), Color(0xffeaa6cc)],
      [Color(0xffdaaeff), Color(0xff88d4fc)],
    ];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors[text.hashCode % colors.length],
        ),
      ),
      child: text.isEmpty
          ? const Icon(Icons.person_rounded, size: 30, color: _panel)
          : Text(
              text.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: size * 0.4,
                color: _panel,
                fontWeight: FontWeight.w800,
              ),
            ),
    );
  }
}
