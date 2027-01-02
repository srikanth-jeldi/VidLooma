import 'package:flutter/material.dart';

import 'connection_help.dart';
import 'premium_entry.dart';
import 'viewer_account.dart';
import 'viewer_library.dart';
import 'viewer_terms.dart';
import 'watch_link.dart';

const _cyan = Color(0xff8cecff);
const _violet = Color(0xffc2a6ff);

class HubMore extends StatelessWidget {
  const HubMore({
    super.key,
    required this.account,
    required this.onProfile,
    required this.library,
  });

  final ViewerAccount? account;
  final VoidCallback? onProfile;
  final ViewerLibrary library;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account ?? library,
    builder: (context, _) => _content(context),
  );

  Widget _content(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final profile = account;
    final openProfile = onProfile;
    return SingleChildScrollView(
      key: const PageStorageKey('hub-more'),
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: Image.asset(
                      'assets/logo.png',
                      width: 52,
                      height: 52,
                      excludeFromSemantics: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'VidLooma',
                        style: text.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Watch, edit and share your videos.',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: const Color(0xffc3c0d9),
                ),
              ),
              if (profile != null && openProfile != null) ...[
                const SizedBox(height: 21),
                PremiumEntry(account: profile, onProfile: openProfile),
              ],
              _Group('General', _cyan, [
                if (profile != null && openProfile != null)
                  (
                    Icons.account_circle_outlined,
                    profile.viewer == null
                        ? 'Viewer sign in'
                        : 'Viewer profile',
                    openProfile,
                  ),
                (
                  Icons.tune_rounded,
                  'Settings',
                  () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _HistorySettings(library),
                    ),
                  ),
                ),
                (
                  Icons.wifi_find_rounded,
                  'Connection help',
                  () => showConnectionHelp(context),
                ),
                (
                  Icons.support_agent_rounded,
                  'Help & Support',
                  () => openHubAction(
                    context,
                    openSupport,
                    'Could not open VidLooma support.',
                  ),
                ),
              ]),
              _Group('Spread the word', _violet, [
                (
                  Icons.star_outline_rounded,
                  'Rate VidLooma',
                  () => openHubAction(
                    context,
                    () => HubPlatform.action('rateApp'),
                    'Could not open Google Play.',
                  ),
                ),
                (
                  Icons.ios_share_rounded,
                  'Share VidLooma',
                  () => openHubAction(
                    context,
                    () => HubPlatform.action('shareApp'),
                    'Could not open the share menu.',
                  ),
                ),
              ]),
              _Group('Legal & privacy', _cyan, [
                (
                  Icons.privacy_tip_outlined,
                  'Privacy Policy',
                  () => openHubAction(
                    context,
                    openPrivacyPolicy,
                    'Could not open the privacy policy.',
                  ),
                ),
                (
                  Icons.article_outlined,
                  'Terms of Service',
                  () => showViewerTerms(context),
                ),
                (
                  Icons.person_remove_outlined,
                  'Account deletion',
                  () => openHubAction(
                    context,
                    () => HubPlatform.action('accountDeletion'),
                    'Could not open the account deletion instructions.',
                  ),
                ),
              ]),
              const SizedBox(height: 24),
              Text(
                'VidLooma · v$hubVersion',
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: const Color(0xffa19db9)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.accent, this.entries);
  final String title;
  final Color accent;
  final List<(IconData, String, VoidCallback)> entries;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 22, 4, 9),
          child: Semantics(
            header: true,
            child: Text(
              title.toUpperCase(),
              style: text.labelMedium?.copyWith(
                color: const Color(0xffb0adc8),
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
              ),
            ),
          ),
        ),
        Material(
          color: const Color(0xff19192e),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xff312e48)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (index, (icon, label, action)) in entries.indexed) ...[
                if (index != 0)
                  const Divider(
                    height: 1,
                    indent: 62,
                    color: Color(0xff302f45),
                  ),
                Semantics(
                  button: true,
                  child: InkWell(
                    onTap: action,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(7),
                              child: Icon(icon, color: accent, size: 21),
                            ),
                          ),
                          const SizedBox(width: 13),
                          Expanded(child: Text(label, style: text.titleMedium)),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Color(0xffa7a4c2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HistorySettings extends StatefulWidget {
  const _HistorySettings(this.library);
  final ViewerLibrary library;

  @override
  State<_HistorySettings> createState() => _HistorySettingsState();
}

class _HistorySettingsState extends State<_HistorySettings> {
  bool _saving = false;

  Future<void> _save({bool? remember}) async {
    if (_saving) return;
    if (remember != true) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(
            remember == false ? 'Turn off history?' : 'Clear history?',
          ),
          content: const Text(
            'This removes recent shared videos and creators from this device. Your downloads stay here.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(remember == false ? 'Turn off and clear' : 'Clear'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      if (remember == null) {
        await widget.library.clearHistory();
      } else {
        await widget.library.setRememberHistory(remember);
      }
      if (mounted && widget.library.saveFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'History changes could not be saved. Please try again.',
            ),
          ),
        );
      } else if (mounted && remember != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('History cleared on this device.')),
        );
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update history. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff0b0c19),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Settings'),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.library,
          builder: (context, _) => SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Material(
                  color: const Color(0xff19192e),
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        title: const Text('Remember history'),
                        subtitle: const Text(
                          'Keep recent shared videos and creators on this device.',
                        ),
                        value: widget.library.rememberHistory,
                        onChanged: _saving
                            ? null
                            : (value) => _save(remember: value),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(
                          Icons.history_rounded,
                          color: _cyan,
                        ),
                        title: const Text('Clear history'),
                        onTap: _saving ? null : _save,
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
}
