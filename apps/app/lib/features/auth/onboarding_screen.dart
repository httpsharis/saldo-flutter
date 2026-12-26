/// Minimal 4-step Saldo° v3 onboarding (Currency -> Cycle -> Wallet -> All Set).
library;

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import '../../state/app_scope.dart';

const _currencies = [
  (code: 'PKR', name: 'Pakistani Rupee'), (code: 'USD', name: 'US Dollar'),
  (code: 'EUR', name: 'Euro'), (code: 'GBP', name: 'British Pound'),
  (code: 'AED', name: 'UAE Dirham'), (code: 'SAR', name: 'Saudi Riyal'),
  (code: 'INR', name: 'Indian Rupee'), (code: 'CAD', name: 'Canadian Dollar'),
];

/// Four-page calm onboarding flow wired directly to [LedgerController.completeOnboarding].
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageCtrl = PageController();
  final _searchCtrl = TextEditingController();
  final _walletNameCtrl = TextEditingController(text: 'Cash');
  final _balanceCtrl = TextEditingController();

  int _step = 0, _monthStartDay = 1, _walletKindIdx = 0;
  String _currency = 'PKR', _weekStartDay = 'Monday';
  bool _skippedWallet = false, _saving = false;
  String? _balanceError, _submitError;

  @override
  void dispose() {
    _pageCtrl.dispose(); _searchCtrl.dispose(); _walletNameCtrl.dispose(); _balanceCtrl.dispose();
    super.dispose();
  }

  bool _validateWalletBalance() {
    final raw = _balanceCtrl.text.trim();
    if (_skippedWallet || raw.isEmpty) { if (_balanceError != null) setState(() => _balanceError = null); return true; }
    final parsed = Money.parseToMinor(raw, currency: _currency);
    if (parsed == null || parsed < 0) { setState(() => _balanceError = 'Enter a valid non-negative balance or skip for now.'); return false; }
    if (_balanceError != null) setState(() => _balanceError = null);
    return true;
  }

  void _goTo(int next) {
    FocusScope.of(context).unfocus();
    final target = next.clamp(0, 3);
    if (_step == 2 && target == 3 && !_validateWalletBalance()) return;
    setState(() { _step = target; _submitError = null; });
    _pageCtrl.animateToPage(target, duration: SaldoMotion.normal, curve: SaldoMotion.curve);
  }

  void _handlePageChanged(int idx) {
    FocusScope.of(context).unfocus();
    if (idx == 3 && !_skippedWallet && !_validateWalletBalance()) {
      setState(() => _step = 2);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageCtrl.hasClients) _pageCtrl.animateToPage(2, duration: SaldoMotion.fast, curve: SaldoMotion.curve);
      });
      return;
    }
    setState(() { if (idx == 3 && _balanceCtrl.text.trim().isNotEmpty) _skippedWallet = false; _step = idx; _submitError = null; });
  }

  int get _balanceMinor {
    if (_skippedWallet) return 0;
    final parsed = Money.parseToMinor(_balanceCtrl.text.trim(), currency: _currency);
    return (parsed == null || parsed < 0) ? 0 : parsed;
  }

  String get _walletName {
    if (_skippedWallet) return 'Cash';
    final raw = _walletNameCtrl.text.trim();
    return raw.isEmpty ? (_walletKindIdx == 0 ? 'Cash' : 'Bank') : raw;
  }

  Future<void> _finish() async {
    if (_saving) return;
    if (!_validateWalletBalance()) { _goTo(2); return; }
    setState(() { _saving = true; _submitError = null; });
    final wallet = LedgerAccount(
      id: 'wallet_primary', name: _walletName, accountClass: AccountClass.asset,
      subtype: _skippedWallet ? 'cash' : (_walletKindIdx == 0 ? 'cash' : 'bank'),
      currency: _currency, balanceMinor: _balanceMinor, isPrimary: true,
    );
    try {
      await AppScope.ledgerOf(context).completeOnboarding(
        currency: _currency, monthStartDay: _monthStartDay, weekStartDay: _weekStartDay, wallets: [wallet],
      );
    } catch (_) {
      if (mounted) setState(() => _submitError = 'Could not save your setup right now. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: SaldoColors.canvas,
        body: SafeArea(child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  for (var i = 0; i < 4; i++) ...[
                    Expanded(child: AnimatedContainer(
                      duration: SaldoMotion.normal, curve: SaldoMotion.curve, height: 4,
                      decoration: BoxDecoration(color: i <= _step ? SaldoColors.emerald : SaldoColors.hairline, borderRadius: BorderRadius.circular(999)),
                    )),
                    if (i < 3) const SizedBox(width: 6),
                  ],
                ]),
                const SizedBox(height: 12),
                Text('Step ${_step + 1} of 4', style: SaldoText.numeral(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted))),
              ]),
            ),
            Expanded(child: PageView(
              controller: _pageCtrl, physics: _saving ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: _handlePageChanged, children: [_currencyStep(), _cycleStep(), _walletStep(), _summaryStep()],
            )),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Row(children: [
                if (_step > 0) ...[OutlinedButton(onPressed: _saving ? null : () => _goTo(_step - 1), child: const Text('Back')), const SizedBox(width: 12)],
                Expanded(
                  child: _saving
                      ? const SaldoSkeleton(height: 52, radius: 999)
                      : FilledButton(
                          onPressed: _step < 3 ? () { if (_step == 2) _skippedWallet = false; _goTo(_step + 1); } : _finish,
                          child: Text(_step < 3 ? 'Continue' : 'Open Saldo'),
                        ),
                ),
              ]),
            ),
          ]),
        ))),
      );

  Widget _stepPage(String title, String subtitle, List<Widget> body) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 20),
          ...body,
        ]),
      );

  Widget _currencyStep() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final matches = _currencies.where((c) => q.isEmpty || c.code.toLowerCase().contains(q) || c.name.toLowerCase().contains(q)).toList();
    return _stepPage('Choose your currency', 'Used as your default across wallets, budgets, and monthly summaries.', [
      TextField(
        controller: _searchCtrl, enabled: !_saving, onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'Search currency...', prefixIcon: Icon(Icons.search_rounded, color: SaldoColors.inkMuted, size: 20)),
      ),
      const SizedBox(height: 16),
      if (matches.isEmpty)
        const SaldoCard(child: SaldoEmptyState(icon: Icons.search_off_rounded, title: 'No matching currency', subtitle: 'Try searching by code such as PKR, USD, or EUR.'))
      else
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final c in matches)
            SaldoPressable(
              selected: _currency == c.code, onTap: _saving ? null : () => setState(() => _currency = c.code),
              child: AnimatedContainer(
                duration: SaldoMotion.fast, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: _currency == c.code ? SaldoColors.emeraldSoft : SaldoColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _currency == c.code ? SaldoColors.emerald : SaldoColors.hairline, width: _currency == c.code ? 1.4 : 1),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(c.code, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _currency == c.code ? SaldoColors.emerald : SaldoColors.ink)),
                  const SizedBox(width: 6),
                  Text(Money.symbolFor(c.code), style: const TextStyle(fontSize: 13, color: SaldoColors.inkMuted)),
                ]),
              ),
            ),
        ]),
    ]);
  }

  Widget _cycleStep() => _stepPage('Set your monthly cycle', 'Align your monthly view with your payday or start on the 1st.', [
        SaldoCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Month starts on', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final day in const [1, 15, 25])
                SaldoPressable(
                  selected: _monthStartDay == day, onTap: _saving ? null : () => setState(() => _monthStartDay = day),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(color: _monthStartDay == day ? SaldoColors.emeraldSoft : SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(999)),
                    child: Text(_ordinal(day), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _monthStartDay == day ? SaldoColors.emerald : SaldoColors.ink)),
                  ),
                ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              _stepperBtn(Icons.remove_rounded, 'Decrease day', (!_saving && _monthStartDay > 1) ? () => setState(() => _monthStartDay--) : null),
              Expanded(child: Center(child: Text('Day $_monthStartDay', style: SaldoText.numeral(const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: SaldoColors.ink))))),
              _stepperBtn(Icons.add_rounded, 'Increase day', (!_saving && _monthStartDay < 28) ? () => setState(() => _monthStartDay++) : null),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        SaldoCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Week starts on', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 14),
            SaldoSlidingTabs(
              labels: const ['Monday', 'Sunday'], enabled: !_saving,
              selectedIndex: _weekStartDay == 'Sunday' ? 1 : 0,
              onChanged: (idx) => setState(() => _weekStartDay = idx == 1 ? 'Sunday' : 'Monday'),
            ),
          ]),
        ),
      ]);

  Widget _walletStep() => _stepPage('Add your first wallet', 'Optional — start at zero now or enter your current balance.', [
        SaldoCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SaldoSlidingTabs(
              labels: const ['Cash', 'Bank'], selectedIndex: _walletKindIdx, enabled: !_saving,
              onChanged: (idx) => setState(() {
                _skippedWallet = false;
                final prev = _walletKindIdx == 0 ? 'Cash' : 'Bank';
                _walletKindIdx = idx;
                if (_walletNameCtrl.text.trim().isEmpty || _walletNameCtrl.text.trim() == prev) {
                  _walletNameCtrl.text = idx == 0 ? 'Cash' : 'Bank';
                }
              }),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _walletNameCtrl, enabled: !_saving, onChanged: (_) => _skippedWallet = false,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Wallet name', hintText: 'Cash or Main Bank'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _balanceCtrl, enabled: !_saving,
              onChanged: (_) => setState(() { _skippedWallet = false; _balanceError = null; }),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: SaldoText.numeral(const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
              decoration: InputDecoration(labelText: 'Starting balance (optional)', hintText: '0', prefixText: '${Money.symbolFor(_currency)} ', errorText: _balanceError),
            ),
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: _saving ? null : () { setState(() { _skippedWallet = true; _balanceError = null; _balanceCtrl.clear(); }); _goTo(3); },
                child: const Text('Skip for now'),
              ),
            ),
          ]),
        ),
      ]);

  Widget _summaryStep() {
    final bal = Money.formatCompactMinor(_balanceMinor, currency: _currency);
    return _stepPage('All set', 'Everything is ready. You can adjust any of these in Settings later.', [
      if (_submitError != null) ...[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: SaldoColors.terracottaSoft, borderRadius: BorderRadius.circular(14)),
          child: Text(_submitError!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: SaldoColors.terracotta)),
        ),
        const SizedBox(height: 14),
      ],
      SaldoCard(
        child: Column(children: [
          _summaryRow('Currency', '$_currency (${Money.symbolFor(_currency)})'),
          const Divider(height: 24),
          _summaryRow('Month starts', '${_ordinal(_monthStartDay)} of each month'),
          const Divider(height: 24),
          _summaryRow('Week starts', _weekStartDay),
          const Divider(height: 24),
          _summaryRow('Starting wallet', '$_walletName · $bal', tabular: true),
        ]),
      ),
    ]);
  }

  Widget _stepperBtn(IconData icon, String label, VoidCallback? onTap) => SaldoPressable(
        onTap: onTap, semanticLabel: label, excludeSemantics: true,
        child: Container(
          width: 44, height: 44,
          decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(14)),
          child: Icon(icon, size: 20, color: onTap == null ? SaldoColors.inkWhisper : SaldoColors.ink),
        ),
      );

  Widget _summaryRow(String label, String value, {bool tabular = false}) {
    const base = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink);
    return Row(children: [
      Expanded(child: Text(label, style: const TextStyle(fontSize: 14, color: SaldoColors.inkMuted))),
      const SizedBox(width: 12),
      Flexible(child: Text(value, textAlign: TextAlign.end, style: tabular ? SaldoText.numeral(base) : base)),
    ]);
  }

  static String _ordinal(int d) => switch (d) { 1 || 21 => '${d}st', 2 || 22 => '${d}nd', 3 || 23 => '${d}rd', _ => '${d}th' };
}
