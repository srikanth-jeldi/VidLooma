import 'package:flutter/material.dart';

class PremiumHero extends StatelessWidget {
  const PremiumHero({
    super.key,
    this.profile = false,
    this.active = false,
    this.freeOnly = false,
  });

  final bool profile;
  final bool active;
  final bool freeOnly;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(25),
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                  colors: [Color(0xff352644), Color(0xff0e0e26)],
                ),
              ),
            ),
          ),
          Positioned(
            top: -35,
            right: -5,
            bottom: -35,
            width: 222,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => const LinearGradient(
                colors: [Colors.transparent, Colors.white],
                stops: [0.03, 0.43],
              ).createShader(bounds),
              child: Image.asset(
                'assets/premium-hero.webp',
                fit: BoxFit.cover,
                alignment: const Alignment(0.12, -0.25),
                excludeFromSemantics: true,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
              ),
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Color(0xfb151226),
                    Color(0x9917112a),
                    Color(0x0817112a),
                  ],
                  stops: [0, 0.48, 1],
                ),
              ),
            ),
          ),
          Container(
            constraints: const BoxConstraints(minHeight: 202),
            padding: const EdgeInsets.fromLTRB(18, 24, 14, 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(25),
              border: Border.all(color: const Color(0xff644d73)),
            ),
            alignment: Alignment.bottomLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 182),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      active
                          ? 'Premium'
                          : profile
                          ? 'Your\nprofile'
                          : freeOnly
                          ? 'Free plan'
                          : 'Watch\nad-free',
                      style: text.displaySmall?.copyWith(
                        color: const Color(0xfffff4ee),
                        fontWeight: FontWeight.w800,
                        height: 0.98,
                        letterSpacing: -1.3,
                      ),
                    ),
                  ),
                  const SizedBox(height: 11),
                  Text(
                    active
                        ? 'Ad-free viewing is active on your account.'
                        : profile
                        ? 'Sign in to manage your viewer account.'
                        : freeOnly
                        ? 'Play local videos and open shared links.'
                        : 'Enjoy shared videos without ad breaks.',
                    style: text.bodyMedium?.copyWith(
                      color: const Color(0xffe9dcee),
                      height: 1.35,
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
}

class PlanOption extends StatelessWidget {
  const PlanOption({
    super.key,
    required this.label,
    required this.price,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final String price;
  final bool selected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? const Color(0xff2e2239) : const Color(0xff19192d),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(
            color: selected ? const Color(0xffc59568) : const Color(0xff3d3754),
          ),
        ),
        child: InkWell(
          onTap: onSelected,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: text.titleMedium?.copyWith(
                      color: const Color(0xfff8efff),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    price,
                    textAlign: TextAlign.end,
                    style: text.titleMedium?.copyWith(
                      color: selected
                          ? const Color(0xfff1c694)
                          : const Color(0xfff6ecff),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: selected
                      ? const Color(0xfff1c694)
                      : const Color(0xff9f93b8),
                  size: 21,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
