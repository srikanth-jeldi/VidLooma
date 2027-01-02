import 'dart:convert';

import 'package:flutter/material.dart';

import 'connection_help.dart';
import 'premium_screen.dart';
import 'viewer_account.dart';
import 'viewer_terms.dart';
import 'watch_link.dart';

const _gold = Color(0xffffcf92);
const _minimumPasswordLength = 8;
const _passwordHint = 'Use at least $_minimumPasswordLength characters.';

// Display only. Never populate ViewerAccount.prices with these amounts.
const _referencePrices = {
  PremiumPlan.monthly: _PriceEstimate(1, 99, 100),
  PremiumPlan.quarterly: _PriceEstimate(3, 249, 250),
  PremiumPlan.halfYearly: _PriceEstimate(6, 499, 500),
  PremiumPlan.yearly: _PriceEstimate(12, 999, 1000),
};

class _PriceEstimate {
  const _PriceEstimate(this.months, this.rupees, this.usCents);

  final int months;
  final int rupees;
  final int usCents;

  String _format(int inr, int cents) {
    final dollars = (cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2);
    return '₹$inr / \$$dollars';
  }

  String get total => _format(rupees, usCents);

  String? get savings {
    if (months == 1) return null;
    final monthly = _referencePrices[PremiumPlan.monthly]!;
    return 'Save ${_format(monthly.rupees * months - rupees, monthly.usCents * months - usCents)}';
  }

  String? get monthlyRate => months == 1
      ? null
      : '₹${(rupees / months).toStringAsFixed(2)} / \$${(usCents / 100 / months).toStringAsFixed(2)} per month';
}

class PremiumCrown extends StatelessWidget {
  const PremiumCrown({super.key});

  @override
  Widget build(BuildContext context) =>
      Semantics(label: 'Premium member', image: true, child: const CrownMark());
}

// Decorative artwork does not imply a verified subscription.
class CrownMark extends StatelessWidget {
  const CrownMark({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size.square(26), painter: _CrownPainter());
}

class _CrownPainter extends CustomPainter {
  const _CrownPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = _gold;
    canvas.drawPath(
      Path()
        ..moveTo(4, 19)
        ..lineTo(1, 6)
        ..lineTo(8, 11)
        ..lineTo(13, 2)
        ..lineTo(18, 11)
        ..lineTo(25, 6)
        ..lineTo(22, 19)
        ..close(),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(4, 21, 18, 3),
        const Radius.circular(1.5),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CrownPainter oldDelegate) => false;
}

class ViewerProfileScreen extends StatefulWidget {
  const ViewerProfileScreen({super.key, required this.account});
  final ViewerAccount account;

  @override
  State<ViewerProfileScreen> createState() => _ViewerProfileScreenState();
}

class _ViewerProfileScreenState extends State<ViewerProfileScreen> {
  ViewerAccount get account => widget.account;
  PremiumPlan? selected;
  final _scroll = ScrollController();
  final _login = GlobalKey();
  bool? _previousPremium;
  String? _previousViewer;

  void _showLogin() {
    final login = _login.currentContext;
    if (login != null) {
      Scrollable.ensureVisible(
        login,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  void _showResult() {
    if (account.busy) return;
    final changed =
        _previousViewer != account.viewer?.id ||
        _previousPremium != null && _previousPremium != account.premium;
    _previousPremium = account.premium;
    _previousViewer = account.viewer?.id;
    if (!changed && account.message == null && !account.pending) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _scroll.hasClients &&
          ModalRoute.of(context)?.isCurrent == true) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    account.addListener(_showResult);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) account.profileOpen(true);
    });
  }

  @override
  void dispose() {
    account.profileOpen(false);
    account.removeListener(_showResult);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final before = account.viewer?.id;
    var password = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Delete viewer account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This permanently deletes your viewer profile and signs you out on all devices. '
              'Premium cannot be restored to a new account. Deleting your account does not '
              'cancel Google Play billing. Cancel your subscription separately in Google Play first.',
            ),
            const SizedBox(height: 12),
            TextField(
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              onChanged: (value) => password = value,
              decoration: const InputDecoration(labelText: 'Current password'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Keep account'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialog).colorScheme.error,
            ),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    if (confirmed == true &&
        mounted &&
        before != null &&
        before == account.viewer?.id) {
      await account.delete(password);
    }
  }

  Widget _plans(BuildContext context, {required bool compareOnly}) {
    // Google Play returns localized display strings. Never parse them to
    // calculate a discount or mix in estimates while checkout is available.
    final prices = account.prices;
    final plan = compareOnly
        ? selected ?? PremiumPlan.monthly
        : prices.containsKey(selected)
        ? selected!
        : prices.keys.first;
    final text = Theme.of(context).textTheme;
    final guest = account.viewer == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            compareOnly ? 'Compare Premium plans' : 'Choose a plan',
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        if (compareOnly) ...[
          const SizedBox(height: 6),
          Text(
            'India and US price estimates. Savings are compared with paying monthly. Google Play confirms your local price.',
            style: text.bodySmall?.copyWith(
              color: const Color(0xffc7bfd9),
              height: 1.45,
            ),
          ),
        ],
        const SizedBox(height: 12),
        for (final option in PremiumPlan.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PlanOption(
              label: option.label,
              price: compareOnly
                  ? _referencePrices[option]!.total
                  : prices[option] ?? 'Unavailable',
              savings: compareOnly ? _referencePrices[option]!.savings : null,
              monthlyRate: compareOnly
                  ? _referencePrices[option]!.monthlyRate
                  : null,
              selected: plan == option,
              onSelected:
                  account.busy || (!compareOnly && !prices.containsKey(option))
                  ? null
                  : () => setState(() => selected = option),
            ),
          ),
        if (compareOnly) ...[
          Text(
            guest && account.billingAvailable
                ? 'Sign in to check availability. Selecting a plan here is free.'
                : 'For comparison only. Checkout is unavailable.',
            style: text.bodyMedium?.copyWith(color: _gold),
          ),
          if (guest) ...[
            const SizedBox(height: 14),
            PremiumAction(
              label: account.billingAvailable
                  ? 'Sign in to subscribe or restore'
                  : account.verificationAvailable
                  ? 'Sign in to restore purchases'
                  : 'Go to viewer sign in',
              onPressed: account.busy ? null : _showLogin,
            ),
          ],
        ] else ...[
          Text(
            'Google Play charges ${prices[plan]} every ${plan.period}. '
            'Renews automatically until you cancel in Google Play. '
            'Premium is optional. You can keep watching for free.',
            style: text.bodyMedium?.copyWith(height: 1.45),
          ),
          const SizedBox(height: 14),
          PremiumAction(
            label: 'Subscribe with Google Play',
            onPressed: account.busy ? null : () => account.purchase(plan),
          ),
        ],
      ],
    );
  }

  Widget _membershipHelp(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.support_agent_rounded, size: 20),
          label: const Text('Facing issues?'),
          onPressed: () => openHubAction(
            context,
            openSupport,
            'Could not open VidLooma support.',
          ),
        ),
        if (account.connected && account.verificationAvailable)
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xff251f2d),
              border: Border.all(color: const Color(0xff473441)),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(Icons.restore_rounded, color: _gold),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'New phone? Use the same Google Play and VidLooma viewer accounts, then tap Restore.',
                    style: text.bodySmall?.copyWith(
                      color: const Color(0xffebdcde),
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (account.prices.isEmpty ||
            account.pending ||
            account.restoreRequired) ...[
          const SizedBox(height: 14),
          Text(
            'Subscriptions renew automatically until cancelled. Manage or cancel in Google Play.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(
              color: const Color(0xffc7bfd9),
              height: 1.45,
            ),
          ),
        ],
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          children: [
            TextButton(
              onPressed: () => showViewerTerms(context),
              child: const Text('Terms'),
            ),
            TextButton(
              onPressed: () => openHubAction(
                context,
                openPrivacyPolicy,
                'Could not open the privacy policy.',
              ),
              child: const Text('Privacy Policy'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _profile(BuildContext context, Viewer viewer) {
    final theme = Theme.of(context);
    final canVerify = account.connected && account.verificationAvailable;
    final expires = account.accessUntil;
    final plan = account.activePlan?.label ?? 'Premium';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: account.premium
              ? const Color(0xff382736)
              : const Color(0xff1d203a),
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                if (account.premium)
                  const PremiumCrown()
                else
                  const Icon(Icons.person_outline),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        viewer.displayName,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(viewer.email, style: theme.textTheme.bodySmall),
                      if (account.premium && expires != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          '$plan · Access through ${MaterialLocalizations.of(context).formatMediumDate(expires)}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: _gold,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (account.restoreRequired && canVerify)
          const Text(
            'Check your order with Restore purchases before starting another checkout.',
          )
        else if (account.pending)
          const Text(
            'Payment pending in Google Play. Premium starts after verification.',
          )
        else if (!account.premium && !account.billingAvailable)
          Text(
            canVerify
                ? 'New subscriptions are paused. You can still restore a previous purchase.'
                : 'You can keep watching for free. Google Play subscriptions are currently unavailable.',
          ),
        if (!account.premium && !account.pending && account.connected) ...[
          if (!account.billingAvailable ||
              (!account.busy &&
                  account.prices.isEmpty &&
                  !account.restoreRequired)) ...[
            const SizedBox(height: 16),
            _plans(context, compareOnly: true),
          ] else if (!account.restoreRequired && account.prices.isNotEmpty)
            _plans(context, compareOnly: false),
        ],
        const SizedBox(height: 12),
        if (canVerify)
          OutlinedButton(
            onPressed: account.busy ? null : account.restore,
            child: const Text('Restore purchases'),
          ),
        if (account.verificationAvailable || account.premium || account.pending)
          TextButton(
            onPressed: account.busy ? null : account.manage,
            child: const Text('Manage subscription in Google Play'),
          ),
        if (account.verificationAvailable || account.premium || account.pending)
          TextButton(
            onPressed: account.busy ? null : account.refundHelp,
            child: const Text('Request a refund'),
          ),
        _membershipHelp(context),
        const Divider(height: 28),
        OutlinedButton(
          onPressed: account.busy ? null : account.signOut,
          child: const Text('Sign out'),
        ),
        TextButton(
          onPressed: account.busy ? null : _delete,
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          child: const Text('Delete viewer account'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account,
    builder: (context, _) {
      final viewer = account.viewer;
      final canRestore =
          account.connected &&
          account.verificationAvailable &&
          (viewer != null || !account.hasSession);
      final freeOnly =
          viewer != null &&
          !account.premium &&
          !account.pending &&
          !account.verificationAvailable;
      return Scaffold(
        backgroundColor: const Color(0xff0e0e20),
        appBar: AppBar(
          leading: Navigator.canPop(context) ? const CloseButton() : null,
          titleSpacing: 8,
          title: Text(
            viewer == null || freeOnly ? 'My VidLooma' : 'VidLooma Premium',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          backgroundColor: const Color(0xff0e0e20),
          actions: [
            if (canRestore)
              TextButton(
                onPressed: account.busy
                    ? null
                    : viewer == null
                    ? _showLogin
                    : account.restore,
                style: TextButton.styleFrom(foregroundColor: _gold),
                child: const Text('Restore'),
              ),
            IconButton(
              tooltip: 'Refresh account',
              onPressed: account.busy
                  ? null
                  : () => account.refresh(restore: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PremiumHero(active: account.premium, freeOnly: freeOnly),
                    const SizedBox(height: 12),
                    const PremiumBenefits(),
                    const SizedBox(height: 16),
                    if (account.busy)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Checking account',
                      ),
                    if (account.message != null)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            account.message!,
                            style: const TextStyle(color: _gold),
                          ),
                        ),
                      ),
                    if (!account.connected && !account.busy)
                      FilledButton(
                        onPressed: () => account.refresh(restore: true),
                        child: const Text('Try again'),
                      ),
                    const SizedBox(height: 8),
                    if (viewer != null)
                      _profile(context, viewer)
                    else ...[
                      if (account.hasSession)
                        OutlinedButton(
                          onPressed: account.busy ? null : account.signOut,
                          child: const Text('Sign out on this device'),
                        )
                      else if (account.connected)
                        _plans(context, compareOnly: true),
                      _membershipHelp(context),
                      if (!account.hasSession && account.connected) ...[
                        const Divider(height: 28),
                        _ViewerLogin(key: _login, account: account),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _ViewerLogin extends StatefulWidget {
  const _ViewerLogin({super.key, required this.account});
  final ViewerAccount account;

  @override
  State<_ViewerLogin> createState() => _ViewerLoginState();
}

class _ViewerLoginState extends State<_ViewerLogin> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _visible = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final account = widget.account;
    if (account.busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    await account.authenticate(
      email: _email.text,
      password: _password.text,
      displayName: _register && account.registrationOpen ? _name.text : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final register = _register && account.registrationOpen;
    return AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              register ? 'Create a viewer account' : 'Viewer sign in',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            const Text(
              'Use your viewer account here. Creator Studio has a separate sign-in.',
            ),
            const SizedBox(height: 18),
            if (register) ...[
              TextFormField(
                controller: _name,
                enabled: !account.busy,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                decoration: const InputDecoration(
                  labelText: 'Display name',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final name = value?.trim() ?? '';
                  return name.isEmpty || name.length > 80
                      ? 'Enter a name up to 80 characters.'
                      : null;
                },
              ),
              const SizedBox(height: 14),
            ],
            TextFormField(
              controller: _email,
              enabled: !account.busy,
              textInputAction: TextInputAction.next,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              decoration: const InputDecoration(
                labelText: 'Email',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                final email = value?.trim() ?? '';
                return !email.contains('@') || email.length > 254
                    ? 'Enter your email.'
                    : null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              enabled: !account.busy,
              textInputAction: TextInputAction.done,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: !_visible,
              autofillHints: [
                register ? AutofillHints.newPassword : AutofillHints.password,
              ],
              decoration: InputDecoration(
                labelText: 'Password',
                border: const OutlineInputBorder(),
                helperText: register ? _passwordHint : null,
                helperMaxLines: 3,
                errorMaxLines: 3,
                suffixIcon: IconButton(
                  tooltip: _visible ? 'Hide password' : 'Show password',
                  icon: Icon(
                    _visible ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () => setState(() => _visible = !_visible),
                ),
              ),
              validator: (value) {
                final password = value ?? '';
                if (password.isEmpty) return 'Enter your password.';
                if (register &&
                    password.runes.length < _minimumPasswordLength) {
                  return _passwordHint;
                }
                if (utf8.encode(password).length > 256) {
                  return 'Use a shorter password.';
                }
                return null;
              },
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: account.busy ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: Text(register ? 'Create account' : 'Sign in'),
            ),
            if (account.registrationOpen)
              TextButton(
                onPressed: account.busy
                    ? null
                    : () {
                        _form.currentState?.reset();
                        _password.clear();
                        setState(() {
                          _register = !register;
                          _visible = false;
                        });
                      },
                child: Text(
                  register
                      ? 'Already a viewer? Sign in'
                      : 'Create viewer account',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
