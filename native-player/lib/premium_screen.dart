import 'package:flutter/material.dart';

const _gold = Color(0xffffd595);
const _goldGradient = LinearGradient(
  colors: [Color(0xffffe9ad), Color(0xffffc572), Color(0xffffaf79)],
);

class PremiumHero extends StatelessWidget {
  const PremiumHero({super.key, this.active = false, this.freeOnly = false});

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
            padding: const EdgeInsets.all(20),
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
                  Row(
                    children: [
                      const Icon(
                        Icons.workspace_premium_rounded,
                        size: 21,
                        color: _gold,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'VIDLOOMA PREMIUM',
                          style: text.labelSmall?.copyWith(
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w800,
                            color: _gold,
                          ),
                        ),
                      ),
                    ],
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
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xff443651)),
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff2a2033), Color(0xff17172e)],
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
                  color: _gold,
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
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0x19ffc37e),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Icon(icon, size: 18, color: _gold),
                      ),
                    ),
                    const SizedBox(width: 12),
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
    this.savings,
    this.monthlyRate,
  });

  final String label;
  final String price;
  final bool selected;
  final VoidCallback? onSelected;
  final String? savings;
  final String? monthlyRate;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      checked: selected,
      enabled: onSelected != null,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: const Color(0xff18182d),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(19),
          side: BorderSide(
            width: selected ? 1.8 : 1,
            color: selected ? _gold : const Color(0xff36334e),
          ),
        ),
        child: InkWell(
          onTap: onSelected,
          child: Ink(
            decoration: BoxDecoration(
              gradient: selected
                  ? const LinearGradient(
                      colors: [Color(0xff402d2c), Color(0xff252039)],
                    )
                  : null,
            ),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: selected ? _gold : const Color(0xff9f93b8),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OverflowBar(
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
                              color: selected ? _gold : const Color(0xfff6ecff),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      if (monthlyRate != null || savings != null) ...[
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (savings != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  gradient: _goldGradient,
                                ),
                                child: Text(
                                  savings!,
                                  style: text.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xff362030),
                                  ),
                                ),
                              ),
                            if (monthlyRate != null)
                              Text(
                                monthlyRate!,
                                style: text.bodySmall?.copyWith(
                                  color: const Color(0xffd5cde0),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PremiumAction extends StatelessWidget {
  const PremiumAction({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style:
        FilledButton.styleFrom(
          backgroundColor: _gold,
          foregroundColor: const Color(0xff22172d),
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          textStyle: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ).copyWith(
          backgroundBuilder: (context, states, child) =>
              states.contains(WidgetState.disabled)
              ? child!
              : Ink(
                  decoration: const ShapeDecoration(
                    gradient: _goldGradient,
                    shape: StadiumBorder(),
                  ),
                  child: child,
                ),
        ),
    child: Text(label, textAlign: TextAlign.center),
  );
}
