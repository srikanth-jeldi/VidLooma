import 'package:flutter/material.dart';

class PremiumHero extends StatelessWidget {
  const PremiumHero({
    super.key,
    this.active = false,
    this.freeOnly = false,
  });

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
            constraints: const BoxConstraints(minHeight: 148),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(25),
              border: Border.all(color: const Color(0xff644d73)),
            ),
            alignment: Alignment.bottomLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 238),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'VIDLOOMA PREMIUM',
                    style: text.labelSmall?.copyWith(
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xffffcf92),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Semantics(
                    header: true,
                    child: Text(
                      active
                          ? 'Premium active'
                          : freeOnly
                          ? 'Free plan'
                          : 'Watch\nad-free',
                      style: text.headlineLarge?.copyWith(
                        color: const Color(0xfffff4ee),
                        fontWeight: FontWeight.w800,
                        height: 0.98,
                        letterSpacing: -1.3,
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
}

class PremiumBenefits extends StatelessWidget {
  const PremiumBenefits({super.key});

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xffffcf92);
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xff63483e)),
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          colors: [Color(0xff312330), Color(0xff201c34)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Premium benefits',
                style: text.titleMedium?.copyWith(
                  color: gold,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final (icon, label) in const [
              (Icons.block_rounded, 'No ads before, during or after videos'),
              (Icons.bolt_rounded, 'Skip the 10-second countdown'),
              (Icons.workspace_premium_outlined, 'Gold crown on your profile'),
            ])
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Row(
                  children: [
                    Icon(icon, size: 19, color: gold),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        style: text.bodyMedium?.copyWith(
                          color: const Color(0xfffaedf5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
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
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    spacing: 8,
                    overflowSpacing: 3,
                    children: [
                      Text(
                        label,
                        style: text.titleMedium?.copyWith(
                          color: const Color(0xfff8efff),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        price,
                        style: text.titleMedium?.copyWith(
                          color: selected
                              ? const Color(0xfff1c694)
                              : const Color(0xfff6ecff),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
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
