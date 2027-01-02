import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'viewer_account.dart';
import 'premium_entry.dart';
import 'watch_link.dart';

class MobileVideoHome extends StatelessWidget {
  const MobileVideoHome({
    required this.linkController,
    required this.onOpenLink,
    required this.onOpenFiles,
    required this.showAdPreviews,
    this.account,
    this.onDownloads,
    this.onJoin,
    this.onProfile,
    super.key,
  });

  final TextEditingController linkController;
  final VoidCallback? onOpenLink;
  final VoidCallback? onOpenFiles;
  final bool showAdPreviews;
  final ViewerAccount? account;
  final VoidCallback? onDownloads;
  final VoidCallback? onJoin;
  final VoidCallback? onProfile;

  Future<void> _openPage(
    BuildContext context,
    Future<void> Function() open,
    String fallback,
  ) async {
    try {
      await open();
    } on PlatformException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message ?? fallback)));
    }
  }

  Future<void> _pasteLink(BuildContext context) async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    if (!context.mounted) return;
    final link = clipboard?.text?.trim() ?? '';
    if (link.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Clipboard is empty.')));
      return;
    }
    linkController.value = TextEditingValue(
      text: link,
      selection: TextSelection.collapsed(offset: link.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewer = account;
    if (viewer == null) return _content(context);
    return ListenableBuilder(
      listenable: viewer,
      builder: (context, _) => _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final hasAds = account?.allowAds ?? showAdPreviews;
    final narrow = MediaQuery.sizeOf(context).width < 360;
    return SingleChildScrollView(
      key: const PageStorageKey('home'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (onDownloads != null) ...[
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/logo.png',
                        width: 38,
                        height: 38,
                      ),
                    ),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'VidLooma',
                          style: TextStyle(
                            fontSize: 24,
                            height: 1.2,
                            color: Colors.white,
                            letterSpacing: -1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    Flexible(
                      child: TextButton.icon(
                        onPressed: onJoin,
                        icon: const Icon(Icons.movie_edit, size: 18),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Join clips'),
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xffc5ccff),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              Stack(
                children: [
                  const Positioned.fill(child: _CinematicBackdrop()),
                  Padding(
                    padding: EdgeInsets.fromLTRB(14, narrow ? 56 : 75, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 18),
                          child: Semantics(
                            header: true,
                            child: Text.rich(
                              TextSpan(
                                children: const [
                                  TextSpan(text: 'Paste a link.\n'),
                                  TextSpan(
                                    text: 'Press play.',
                                    style: TextStyle(color: Color(0xff94f8fa)),
                                  ),
                                ],
                              ),
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: narrow ? 30 : 36,
                                letterSpacing: -1.2,
                                height: 1.03,
                                fontWeight: FontWeight.w800,
                                shadows: const [
                                  Shadow(
                                    blurRadius: 16,
                                    color: Color(0xff060a1a),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        TextField(
                          controller: linkController,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.go,
                          autocorrect: false,
                          enableSuggestions: false,
                          onSubmitted: (_) => onOpenLink?.call(),
                          style: const TextStyle(color: Colors.white),
                          decoration: InputDecoration(
                            hintText: 'VidLooma link',
                            hintStyle: const TextStyle(
                              fontSize: 14,
                              color: Color(0xffb5bad7),
                            ),
                            filled: true,
                            fillColor: const Color(0xf5090e20),
                            prefixIcon: const Icon(
                              Icons.link_rounded,
                              color: Color(0xffa0aada),
                            ),
                            suffixIcon: IconButton(
                              tooltip: 'Paste from clipboard',
                              icon: const Icon(
                                Icons.content_paste_rounded,
                                color: Color(0xff99efff),
                                size: 20,
                              ),
                              onPressed: () => _pasteLink(context),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: const BorderSide(
                                color: Color(0xff575d7b),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: const BorderSide(
                                color: Color(0xff8df1ff),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: onOpenLink,
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Open video'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            backgroundColor: const Color(0xff92ebff),
                            foregroundColor: const Color(0xff08182c),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            textStyle: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (hasAds && showAdPreviews) ...[
                const SizedBox(height: 14),
                const _AdPreview(
                  title: 'Banner preview',
                  color: Color(0xff6d66d3),
                  compact: true,
                ),
              ] else if (hasAds && onJoin != null) ...[
                const SizedBox(height: 14),
                HouseBanner(onTap: onJoin!),
              ],
              const SizedBox(height: 16),
              Material(
                color: const Color(0xff161e34),
                borderRadius: BorderRadius.circular(22),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    _QuickAction(
                      icon: Icons.play_circle_outline_rounded,
                      color: const Color(0xff93ebff),
                      title: 'Play from this device',
                      onTap: onOpenFiles,
                    ),
                    if (onDownloads != null) ...[
                      const Divider(
                        height: 1,
                        indent: 66,
                        endIndent: 16,
                        color: Color(0xff303953),
                      ),
                      _QuickAction(
                        icon: Icons.download_rounded,
                        color: const Color(0xffbbafff),
                        title: 'Your downloads',
                        onTap: onDownloads,
                      ),
                    ],
                  ],
                ),
              ),
              if (account != null && onProfile != null) ...[
                const SizedBox(height: 16),
                PremiumEntry(account: account!, onProfile: onProfile!),
              ],
              const SizedBox(height: 28),
              const Text(
                'WHY VIDLOOMA',
                style: TextStyle(
                  color: Color(0xffa0b1d0),
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.8,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 17),
              LayoutBuilder(
                builder: (context, bounds) {
                  final single =
                      bounds.maxWidth < 310 ||
                      MediaQuery.textScalerOf(context).scale(14) > 17;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 16,
                    children: [
                      for (final (icon, label) in const [
                        (Icons.link_rounded, 'Shared links'),
                        (Icons.playlist_play_rounded, 'Local playlists'),
                        (Icons.graphic_eq_rounded, 'Dialogue boost'),
                        (Icons.subtitles_outlined, 'Subtitles'),
                        (Icons.content_cut_rounded, 'Trim clips'),
                        (Icons.auto_awesome_rounded, 'Video enhancement'),
                      ])
                        if (onDownloads != null ||
                            icon == Icons.link_rounded ||
                            icon == Icons.playlist_play_rounded ||
                            icon == Icons.subtitles_outlined)
                          SizedBox(
                            width: single
                                ? bounds.maxWidth
                                : (bounds.maxWidth - 14) / 2,
                            child: Row(
                              children: [
                                Icon(
                                  icon,
                                  color: const Color(0xff8ae5f2),
                                  size: 21,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    label,
                                    style: const TextStyle(
                                      color: Color(0xffced6ef),
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  );
                },
              ),
              if (hasAds && showAdPreviews) ...[
                const SizedBox(height: 22),
                const _AdPreview(
                  title: 'Inline ad preview',
                  color: Color(0xff387ea8),
                ),
              ],
              const SizedBox(height: 28),
              const Center(
                child: Text(
                  'VidLooma  ·  v$hubVersion',
                  style: TextStyle(
                    color: Color(0xff9da9c4),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => _openPage(
                      context,
                      openPrivacyPolicy,
                      'Could not open the privacy policy.',
                    ),
                    child: const Text('Privacy Policy'),
                  ),
                  TextButton(
                    onPressed: () => _openPage(
                      context,
                      openSupport,
                      'Could not open support.',
                    ),
                    child: const Text('Support'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color, size: 23),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Color(0xff97a2c1)),
        ],
      ),
    ),
  );
}

/// First-party placement, with no ad SDK requests or third-party impressions.
class HouseBanner extends StatelessWidget {
  const HouseBanner({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff201e3e),
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
        child: Row(
          children: [
            const Icon(Icons.movie_creation_outlined, color: Color(0xffcfb9ff)),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Advertisement · VidLooma',
                    style: TextStyle(fontSize: 11, color: Color(0xffc1b5e6)),
                  ),
                  Text(
                    'Join clips into one video',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_outward_rounded,
              size: 19,
              color: Color(0xffc1b5e6),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CinematicBackdrop extends StatelessWidget {
  const _CinematicBackdrop();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  Color(0xff565297),
                  Color(0xff20345e),
                  Color(0xff141329),
                ],
              ),
            ),
          ),
          Image.asset(
            'assets/mobile-home-hero.webp',
            fit: BoxFit.cover,
            alignment: const Alignment(0.18, -0.36),
            excludeFromSemantics: true,
            errorBuilder: (context, error, stackTrace) =>
                const SizedBox.shrink(),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x03100d24),
                  Color(0x74100d24),
                  Color(0xad0c101f),
                  Color(0xff0d1427),
                ],
                stops: [0, 0.35, 0.77, 1],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xff555372)),
              borderRadius: BorderRadius.circular(26),
            ),
          ),
        ],
      ),
    );
  }
}

class _AdPreview extends StatelessWidget {
  const _AdPreview({
    required this.title,
    required this.color,
    this.compact = false,
  });

  final String title;
  final Color color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xff16192c),
        border: Border.all(color: const Color(0xff363953)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: EdgeInsets.all(compact ? 8 : 10),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(7, 3, 7, 3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Test advertisement',
                      style: text.labelSmall?.copyWith(
                        color: const Color(0xffc8b7f3),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      style: text.bodyMedium?.copyWith(
                        color: const Color(0xfff2effa),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: CustomPaint(
                size: Size(compact ? 74 : 112, compact ? 49 : 75),
                painter: _AdArtwork(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdArtwork extends CustomPainter {
  const _AdArtwork({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [const Color(0xff162240), color],
        ).createShader(bounds),
    );
    final stroke = Paint()
      ..color = const Color(0x66e2efff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    for (var line = 0; line < 6; line++) {
      final shift = line * size.height * 0.16;
      canvas.drawPath(
        Path()
          ..moveTo(-4, size.height + shift)
          ..cubicTo(
            size.width * 0.23,
            size.height * 0.46 + shift,
            size.width * 0.54,
            size.height * 0.45 + shift,
            size.width + 3,
            -size.height * 0.38 + shift,
          ),
        stroke,
      );
    }
    canvas.drawCircle(
      Offset(size.width * 0.72, size.height * 0.29),
      size.height * 0.13,
      Paint()..color = const Color(0x81e5f0ff),
    );
  }

  @override
  bool shouldRepaint(_AdArtwork oldDelegate) => oldDelegate.color != color;
}
