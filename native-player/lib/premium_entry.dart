import 'package:flutter/material.dart';

import 'viewer_account.dart';
import 'viewer_profile.dart';

const hubVersion = '1.0.9';

class PremiumEntry extends StatelessWidget {
  const PremiumEntry({
    super.key,
    required this.account,
    required this.onProfile,
  });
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
                            : 'Skip the wait and watch ad-free.',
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
