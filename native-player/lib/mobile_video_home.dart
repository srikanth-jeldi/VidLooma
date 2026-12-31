import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'viewer_account.dart';
import 'viewer_profile.dart';
import 'watch_link.dart';

class MobileVideoHome extends StatelessWidget {
  const MobileVideoHome({
    required this.linkController,
    required this.onOpenLink,
    required this.onOpenFiles,
    required this.showAdPreviews,
    this.account,
    this.onProfile,
    super.key,
  });

  final TextEditingController linkController;
  final VoidCallback? onOpenLink;
  final VoidCallback? onOpenFiles;
  final bool showAdPreviews;
  final ViewerAccount? account;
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
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 238,
                    child: _CinematicBackdrop(),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 213),
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 98, 8, 15),
                              child: Semantics(
                                header: true,
                                child: Text(
                                  'Open a\nshared video',
                                  style: text.displaySmall?.copyWith(
                                    color: const Color(0xfffcf7ff),
                                    fontWeight: FontWeight.w800,
                                    height: 1.02,
                                    letterSpacing: -1.25,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xff1d2140), Color(0xff13182a)],
                            ),
                            borderRadius: BorderRadius.circular(21),
                            border: Border.all(color: const Color(0xff505073)),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x71020614),
                                blurRadius: 26,
                                offset: Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: linkController,
                                  keyboardType: TextInputType.url,
                                  textInputAction: TextInputAction.go,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  onSubmitted: (_) => onOpenLink?.call(),
                                  style: text.bodyLarge?.copyWith(
                                    color: const Color(0xfffaf4ff),
                                  ),
                                  decoration: InputDecoration(
                                    labelText: 'VidLooma link',
                                    floatingLabelBehavior:
                                        FloatingLabelBehavior.never,
                                    labelStyle: text.bodyMedium?.copyWith(
                                      color: const Color(0xffc6c8e4),
                                    ),
                                    prefixIcon: const Icon(
                                      Icons.link_rounded,
                                      size: 21,
                                      color: Color(0xffada9d7),
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xff0f1326),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: const BorderSide(
                                        color: Color(0xff474b6b),
                                      ),
                                    ),
                                    suffixIcon: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Tooltip(
                                        message: 'Paste from clipboard',
                                        child: TextButton(
                                          onPressed: () => _pasteLink(context),
                                          style: TextButton.styleFrom(
                                            foregroundColor: const Color(
                                              0xffeddfff,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            minimumSize: const Size(48, 44),
                                          ),
                                          child: const Text('Paste'),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                FilledButton.icon(
                                  onPressed: onOpenLink,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xffdac6ff),
                                    foregroundColor: const Color(0xff221437),
                                    minimumSize: const Size(0, 48),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    textStyle: text.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Open video'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (account != null && onProfile != null) ...[
                const SizedBox(height: 16),
                _PremiumEntry(account: account!, onProfile: onProfile!),
              ],
              const SizedBox(height: 12),
              Material(
                color: const Color(0xff121c31),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: Color(0xff30445f)),
                ),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 5,
                  ),
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xff1b4d5b), Color(0xff213454)],
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.video_library_outlined,
                      color: Color(0xffa5f1f5),
                    ),
                  ),
                  title: Text(
                    'Play from this device',
                    style: text.titleSmall?.copyWith(
                      color: const Color(0xfff1f7ff),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'Choose one or more videos',
                    style: text.bodySmall?.copyWith(
                      color: const Color(0xffb1c3d9),
                    ),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_rounded,
                    size: 20,
                    color: Color(0xffa5f1f5),
                  ),
                  onTap: onOpenFiles,
                ),
              ),
              const SizedBox(height: 8),
              TextButtonTheme(
                data: TextButtonThemeData(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xffcbd2ec),
                    minimumSize: const Size(0, 48),
                  ),
                ),
                child: Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: () => _openPage(
                        context,
                        openPrivacyPolicy,
                        'Could not open the privacy policy.',
                      ),
                      icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                      label: const Text('Privacy Policy'),
                    ),
                    TextButton.icon(
                      onPressed: () => _openPage(
                        context,
                        openSupport,
                        'Could not open support.',
                      ),
                      icon: const Icon(Icons.help_outline, size: 18),
                      label: const Text('Support'),
                    ),
                  ],
                ),
              ),
              if (showAdPreviews && (account?.allowAds ?? true)) ...[
                const SizedBox(height: 23),
                const _AdPreview(
                  title: 'Banner preview',
                  color: Color(0xff6d66d3),
                  compact: true,
                ),
                const SizedBox(height: 10),
                const _AdPreview(
                  title: 'Inline ad preview',
                  color: Color(0xff387ea8),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PremiumEntry extends StatelessWidget {
  const _PremiumEntry({required this.account, required this.onProfile});
  final ViewerAccount account;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final active = account.premium;
    final checking = account.pending || account.restoreRequired;
    return Material(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xffb88a55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff503523), Color(0xff372633), Color(0xff201b34)],
          ),
        ),
        child: InkWell(
          onTap: onProfile,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xff302032),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xffb88a55)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: active ? const PremiumCrown() : const CrownMark(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.viewer?.displayName ?? 'My VidLooma',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(
                          color: const Color(0xffffe3c2),
                        ),
                      ),
                      Text(
                        active
                            ? 'Premium active'
                            : checking
                            ? 'Check Premium'
                            : 'Go Premium',
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xffffd79d),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        active
                            ? 'Ad-free viewing · Manage subscription'
                            : checking
                            ? 'Review your Google Play purchase'
                            : 'Skip the 10-second wait and watch ad-free.',
                        style: text.bodySmall?.copyWith(
                          color: const Color(0xfff1dfe5),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 24,
                  color: Color(0xffffd79d),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
                  Color(0x14100d24),
                  Color(0x550c101f),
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
