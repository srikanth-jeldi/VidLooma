import 'package:flutter/material.dart';

import 'connection_help.dart';
import 'watch_link.dart';

Future<void> showViewerTerms(BuildContext context) {
  return Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => const _ViewerTerms()));
}

class _ViewerTerms extends StatelessWidget {
  const _ViewerTerms();

  // Keep this offline summary aligned with policy-pages.mjs.
  static const _sections = [
    (
      'Sharing videos',
      'Only share videos you own or have permission to distribute. '
          'Ask before sharing private or identifying information about others.',
    ),
    (
      'Community guidelines',
      'VidLooma prohibits child sexual abuse or exploitation, sexually explicit '
          'content, graphic violence, harassment, hate speech, threats, scams, spam '
          'and copyright infringement. These rules cover videos, titles, channels '
          'and links. Where available, use Safety options on a watch page to '
          'report content or block a channel.',
    ),
    (
      'Playback and privacy',
      'Local playback stays on your device. A shared video may play from the '
          'creator’s hosting service, which receives your playback requests and '
          'may apply its own privacy policy.',
    ),
    (
      'Premium on Android',
      'Google Play manages subscription renewals, cancellations and refund '
          'requests. To restore Premium, use the same Google Play account and '
          'VidLooma viewer profile you used to subscribe.',
    ),
    (
      'Deleting a viewer account',
      'Deleting your profile removes your sessions and subscription records. '
          'A new profile cannot restore that purchase. To stop future charges, '
          'cancel the subscription separately in Google Play.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: const Color(0xff0b0c19),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Terms of Service', overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Using VidLooma',
                    style: text.headlineSmall?.copyWith(
                      color: const Color(0xff93e8fd),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  for (final (title, body) in _sections) ...[
                    const SizedBox(height: 22),
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      body,
                      style: text.bodyLarge?.copyWith(
                        color: const Color(0xffc7c6db),
                        height: 1.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Divider(),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => openHubAction(
                          context,
                          openPrivacyPolicy,
                          'Could not open the privacy policy.',
                        ),
                        child: const Text('Privacy Policy'),
                      ),
                      TextButton(
                        onPressed: () => openHubAction(
                          context,
                          openSupport,
                          'Could not open VidLooma support.',
                        ),
                        child: const Text('Help & Support'),
                      ),
                    ],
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
