import 'package:flutter/material.dart';

class PremiumScreen extends StatefulWidget {
  const PremiumScreen({super.key});

  @override
  State<PremiumScreen> createState() => _PremiumScreenState();
}

enum _Plan {
  monthly('Monthly', '₹99', r'$1'),
  quarterly('3 months', '₹249', r'$2.50'),
  halfYearly('6 months', '₹499', r'$5'),
  yearly('Annual', '₹999', r'$10');

  const _Plan(this.label, this.inr, this.usd);

  final String label;
  final String inr;
  final String usd;
}

class _PremiumScreenState extends State<PremiumScreen> {
  _Plan _selected = _Plan.monthly;

  Future<void> _showBillingPreview({required bool restore}) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          restore ? 'Restore purchases' : 'Continue with ${_selected.label}',
        ),
        content: Text(
          restore
              ? 'Purchase restoration becomes available when store billing is connected.'
              : 'Preview price ${_selected.inr} or ${_selected.usd} USD. '
                    'Store billing is pending, so no payment is taken.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: const Color(0xff0e0e20),
      appBar: AppBar(
        backgroundColor: const Color(0xff0e0e20),
        foregroundColor: const Color(0xfff4edfa),
        scrolledUnderElevation: 0,
        title: const Text('VidLooma Premium'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 22),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PremiumHero(),
                  const SizedBox(height: 22),
                  Semantics(
                    header: true,
                    child: Text(
                      'Choose a plan',
                      style: text.titleLarge?.copyWith(
                        color: const Color(0xfff6eefd),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final plan in _Plan.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: PlanOption(
                        label: plan.label,
                        price: plan.inr,
                        secondaryPrice: plan.usd,
                        selected: _selected == plan,
                        onSelected: () => setState(() => _selected = plan),
                      ),
                    ),
                  Text(
                    'Preview prices in INR and USD. Store billing is pending.',
                    style: text.bodySmall?.copyWith(
                      color: const Color(0xffbab0cf),
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: () => _showBillingPreview(restore: false),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xfff1c694),
                      foregroundColor: const Color(0xff28172d),
                      minimumSize: const Size(0, 52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                      textStyle: text.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('Continue'),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: () => _showBillingPreview(restore: true),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xffe1cbff),
                      minimumSize: const Size(0, 44),
                    ),
                    child: const Text('Restore purchases'),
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

class PremiumHero extends StatelessWidget {
  const PremiumHero({super.key, this.profile = false, this.active = false});

  final bool profile;
  final bool active;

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
                        ? 'Sign in to manage Premium or restore a purchase.'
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
    this.secondaryPrice,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final String price;
  final String? secondaryPrice;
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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        price,
                        style: text.titleMedium?.copyWith(
                          color: selected
                              ? const Color(0xfff1c694)
                              : const Color(0xfff6ecff),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (secondaryPrice != null)
                        Text(
                          secondaryPrice!,
                          style: text.bodySmall?.copyWith(
                            color: const Color(0xffbeb1d2),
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
