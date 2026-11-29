import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class MobileVideoHome extends StatelessWidget {
  const MobileVideoHome({
    required this.linkController,
    required this.onOpenLink,
    required this.onOpenFiles,
    required this.showAdPreviews,
    super.key,
  });

  final TextEditingController linkController;
  final VoidCallback? onOpenLink;
  final VoidCallback? onOpenFiles;
  final bool showAdPreviews;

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
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xff241947), Color(0xff12253a)],
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xff574779)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Open a shared video',
                      style: text.headlineSmall?.copyWith(
                        color: const Color(0xfffaf5ff),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: linkController,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.go,
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) => onOpenLink?.call(),
                      decoration: InputDecoration(
                        labelText: 'VidLooma link',
                        prefixIcon: const Icon(Icons.link),
                        filled: true,
                        fillColor: const Color(0xff100e20),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                        suffixIcon: IconButton(
                          tooltip: 'Paste from clipboard',
                          onPressed: () => _pasteLink(context),
                          icon: const Icon(Icons.content_paste),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: onOpenLink,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xffd7befc),
                        foregroundColor: const Color(0xff211436),
                        minimumSize: const Size(0, 48),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Open video'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Card.outlined(
                elevation: 0,
                color: const Color(0xff121b2f),
                margin: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  leading: const Icon(
                    Icons.video_library_outlined,
                    color: Color(0xff96ebec),
                  ),
                  title: const Text('Play from this device'),
                  subtitle: const Text('Choose one or more videos'),
                  trailing: const Icon(Icons.arrow_forward_rounded),
                  onTap: onOpenFiles,
                ),
              ),
              if (showAdPreviews) ...[
                const SizedBox(height: 24),
                const _AdPreview(format: 'Banner preview', height: 76),
                const SizedBox(height: 12),
                const _AdPreview(format: 'Inline ad preview', height: 118),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AdPreview extends StatelessWidget {
  const _AdPreview({required this.format, required this.height});

  final String format;
  final double height;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      constraints: BoxConstraints(minHeight: height),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xff16182a),
        border: Border.all(color: const Color(0xff42415c)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.ad_units_rounded, color: Color(0xffb4a8dc)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Test advertisement', style: text.labelMedium),
                Text(format, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
