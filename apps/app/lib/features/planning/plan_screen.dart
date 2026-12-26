/// Plan tab toggling Monthly Budgets and Recurring Packages with 1-tap payment.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/ai_local_resolver.dart';
import '../../domain/analytics_engine.dart';
import '../../domain/models.dart';
import '../../state/app_scope.dart';
import '../../state/state_models.dart';
import '../home/entry_sheets.dart';

/// Plan screen switching between category Budgets and recurring Packages.
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  int _tab = 0;
  final Set<String> _loggingIds = {};

  Future<void> _logPackagePayment(RecurringPlan pkg) async {
    if (_loggingIds.contains(pkg.id)) return;
    final ledger = AppScope.ledgerOf(context);
    final primaryId = ledger.state.accounts.where((w) => w.isPrimary).firstOrNull?.id ?? ledger.state.accounts.firstOrNull?.id ?? '';
    final wId = (pkg.walletId != null && ledger.state.accounts.any((a) => a.id == pkg.walletId)) ? pkg.walletId! : primaryId;
    if (wId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Add a wallet first to log payments.'), behavior: SnackBarBehavior.floating,
        action: SnackBarAction(label: 'Add wallet', onPressed: () => showWalletFormSheet(context)),
      ));
      return;
    }
    setState(() => _loggingIds.add(pkg.id));
    try {
      await ledger.addExpense(amountMinor: pkg.amountMinor, category: pkg.category, memo: pkg.name, walletId: wId, currency: pkg.currency);
      final nextDue = pkg.nextDueAt.add(Duration(days: pkg.cycleDays));
      await ledger.upsertSubscription(pkg.copyWith(nextDueAt: nextDue));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Logged ${pkg.name} · Next due ${DateFormat('MMM d').format(nextDue.toLocal())}'), behavior: SnackBarBehavior.floating));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), behavior: SnackBarBehavior.floating));
    } finally {
      if (mounted) setState(() => _loggingIds.remove(pkg.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = AppScope.ledgerOf(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: ledger,
        builder: (ctx, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
              children: [
                Row(children: [
                  Expanded(child: Text('Plan', style: Theme.of(ctx).textTheme.headlineMedium)),
                  saldoPill(_tab == 0 ? 'New budget' : 'Add package', active: true, icon: Icons.add_rounded, onTap: () => _tab == 0 ? _showBudgetSheet(ctx) : _showPackageSheet(ctx)),
                ]),
                const SizedBox(height: 14),
                SaldoSlidingTabs(labels: const ['Budgets', 'Packages'], selectedIndex: _tab, onChanged: (i) => setState(() => _tab = i)),
                const SizedBox(height: 16),
                if (_tab == 0) ..._buildBudgets(ctx, ledger.state) else ..._buildPackages(ctx, ledger.state),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBudgets(BuildContext context, LedgerViewState st) {
    final ccy = st.currency, bounds = AiLocalResolver.cycleBounds(DateTime.now(), st.monthStartDay);
    final rollup = AnalyticsEngine.computeMonthlyRollup(st.entries, bounds.thisStart, bounds.nextStart);
    int spentFor(String cat) => rollup.byCategoryMinor.entries.where((e) => e.key.trim().toLowerCase() == cat.trim().toLowerCase()).fold(0, (s, e) => s + e.value);
    final totalLimit = st.budgets.fold(0, (s, b) => s + b.limitMinor);
    final totalSpent = st.budgets.fold(0, (s, b) => s + spentFor(b.category));
    final totalPct = totalLimit <= 0 ? 0.0 : totalSpent / totalLimit;
    final diff = totalLimit - totalSpent;

    return [
      SaldoCard(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Monthly budgets', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Flexible(child: Text(Money.formatCompactMinor(totalSpent, currency: ccy), maxLines: 1, overflow: TextOverflow.ellipsis, style: SaldoText.numeral(const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.7, color: SaldoColors.ink)))),
            const SizedBox(width: 8),
            Text('of ${Money.formatCompactMinor(totalLimit, currency: ccy)}', style: SaldoText.numeral(const TextStyle(fontSize: 14, color: SaldoColors.inkMuted))),
          ]),
          const SizedBox(height: 12), _progressBar(totalPct), const SizedBox(height: 8),
          Text(
            totalLimit == 0 ? 'Set category limits to track monthly pacing.' : (diff >= 0 ? '${Money.formatCompactMinor(diff, currency: ccy)} remaining this cycle' : 'Over budget by ${Money.formatCompactMinor(-diff, currency: ccy)}'),
            style: SaldoText.numeral(TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: diff >= 0 ? SaldoColors.emerald : SaldoColors.terracotta)),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      if (st.budgets.isEmpty)
        SaldoCard(child: SaldoEmptyState(icon: Icons.pie_chart_outline_rounded, title: 'No budgets yet', subtitle: 'Create a calm monthly limit for groceries, dining, or bills.', actionLabel: 'New budget', onAction: () => _showBudgetSheet(context)))
      else
        for (final b in st.budgets) ...[_budgetCard(context, b, spentFor(b.category)), const SizedBox(height: 12)],
    ];
  }

  Widget _budgetCard(BuildContext context, BudgetLimit b, int spent) {
    final pct = b.limitMinor <= 0 ? 0.0 : spent / b.limitMinor, rem = b.limitMinor - spent, color = _barColor(pct);
    return SaldoCard(
      padding: const EdgeInsets.all(16), radius: 20, onTap: () => _showBudgetSheet(context, existing: b),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 36, height: 36, decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(11)), child: Icon(categoryIcon(b.category), size: 18, color: SaldoColors.ink)),
          const SizedBox(width: 12),
          Expanded(child: Text(b.category, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
          Text('${(pct * 100).round()}%', style: SaldoText.numeral(TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color))),
        ]),
        const SizedBox(height: 12), _progressBar(pct), const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text('${Money.formatCompactMinor(spent, currency: b.currency)} / ${Money.formatCompactMinor(b.limitMinor, currency: b.currency)}', style: SaldoText.numeral(const TextStyle(fontSize: 13, color: SaldoColors.inkMuted)))),
          Text(rem >= 0 ? '${Money.formatCompactMinor(rem, currency: b.currency)} left' : 'Over ${Money.formatCompactMinor(-rem, currency: b.currency)}', style: SaldoText.numeral(TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color))),
        ]),
      ]),
    );
  }

  List<Widget> _buildPackages(BuildContext context, LedgerViewState st) {
    final active = st.subscriptions.where((s) => s.active).toList()..sort((a, b) => a.nextDueAt.compareTo(b.nextDueAt));
    final monthlyTotal = active.fold(0, (s, p) => s + (p.amountMinor * 30 / (p.cycleDays <= 0 ? 30 : p.cycleDays)).round());
    return [
      SaldoCard(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Monthly recurring', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
          const SizedBox(height: 8),
          Text(Money.formatCompactMinor(monthlyTotal, currency: st.currency), style: SaldoText.numeral(const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.7, color: SaldoColors.ink))),
          const SizedBox(height: 6),
          Text('${active.length} active ${active.length == 1 ? 'package' : 'packages'}', style: SaldoText.numeral(const TextStyle(fontSize: 13, color: SaldoColors.inkMuted))),
        ]),
      ),
      const SizedBox(height: 14),
      if (active.isEmpty)
        SaldoCard(child: SaldoEmptyState(icon: Icons.autorenew_rounded, title: 'No packages yet', subtitle: 'Track mobile bundles, streaming plans, or recurring bills and log renewals in one tap.', actionLabel: 'Add package', onAction: () => _showPackageSheet(context)))
      else
        for (final p in active) ...[_packageCard(context, p), const SizedBox(height: 12)],
    ];
  }

  Widget _packageCard(BuildContext context, RecurringPlan p) {
    final now = DateTime.now(), dueLocal = p.nextDueAt.toLocal();
    final days = DateTime.utc(dueLocal.year, dueLocal.month, dueLocal.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final dueLabel = days < 0 ? 'Overdue ${-days}d' : (days == 0 ? 'Due today' : (days == 1 ? 'Due tomorrow' : 'Due in $days days'));
    final dueBg = days <= 0 ? SaldoColors.terracottaSoft : (days <= 3 ? SaldoColors.amberSoft : SaldoColors.surfaceMuted);
    final dueFg = days <= 0 ? SaldoColors.terracotta : (days <= 3 ? SaldoColors.amber : SaldoColors.inkMuted);
    final logging = _loggingIds.contains(p.id);
    return SaldoCard(
      padding: const EdgeInsets.all(16), radius: 20,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SaldoPressable(
          semanticLabel: 'Edit ${p.name}', onTap: () => _showPackageSheet(context, existing: p),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
              Text('Every ${p.cycleDays} days · ${DateFormat('MMM d').format(dueLocal)}', style: SaldoText.numeral(const TextStyle(fontSize: 12, color: SaldoColors.inkMuted))),
            ])),
            Text(Money.formatCompactMinor(p.amountMinor, currency: p.currency), style: SaldoText.numeral(const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SaldoColors.ink))),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: dueBg, borderRadius: BorderRadius.circular(999)), child: Text(dueLabel, style: SaldoText.numeral(TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: dueFg)))),
          const Spacer(),
          saldoPill(logging ? 'Logging...' : 'Log payment', active: true, onTap: logging ? null : () => _logPackagePayment(p)),
        ]),
      ]),
    );
  }

  Widget _progressBar(double ratio) => ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: 8, color: SaldoColors.surfaceMuted, alignment: Alignment.centerLeft,
          child: AnimatedFractionallySizedBox(duration: SaldoMotion.normal, curve: SaldoMotion.curve, widthFactor: ratio.clamp(0.0, 1.0), child: Container(decoration: BoxDecoration(color: _barColor(ratio), borderRadius: BorderRadius.circular(999)))),
        ),
      );

  static Color _barColor(double pct) => pct >= 1.0 ? SaldoColors.terracotta : (pct >= 0.8 ? SaldoColors.amber : SaldoColors.emerald);

  Future<void> _showBudgetSheet(BuildContext context, {BudgetLimit? existing}) => showSaldoSheet<void>(context: context, title: existing == null ? 'New budget' : 'Edit budget', builder: (_) => _BudgetForm(existing: existing));
  Future<void> _showPackageSheet(BuildContext context, {RecurringPlan? existing}) => showSaldoSheet<void>(context: context, title: existing == null ? 'Add package' : 'Edit package', builder: (_) => _PackageForm(existing: existing));
}

class _BudgetForm extends StatefulWidget {
  const _BudgetForm({this.existing});
  final BudgetLimit? existing;
  @override
  State<_BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends State<_BudgetForm> {
  late String _category = widget.existing?.category ?? 'Food';
  late final _limitCtrl = TextEditingController(text: widget.existing == null ? '' : Money.formatEditable(widget.existing!.limitMinor, currency: widget.existing!.currency));
  String? _error;
  bool _saving = false;

  @override
  void dispose() { _limitCtrl.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving) return;
    final ledger = AppScope.ledgerOf(context), ccy = widget.existing?.currency ?? ledger.state.currency;
    final limit = Money.parseToMinor(_limitCtrl.text, currency: ccy);
    if (limit == null || limit <= 0) { setState(() => _error = 'Enter a monthly limit above zero.'); return; }
    setState(() { _saving = true; _error = null; });
    try {
      final existingId = widget.existing?.id ?? ledger.state.budgets.where((b) => b.category.toLowerCase() == _category.toLowerCase()).firstOrNull?.id;
      await ledger.upsertBudget(BudgetLimit(id: existingId ?? newScopedId('bud'), category: _category, limitMinor: limit, currency: ccy));
      if (mounted) Navigator.of(context).pop();
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [for (final c in kExpenseCategories) saldoPill(c, active: _category == c, onTap: () => setState(() => _category = c))]),
        const SizedBox(height: 14),
        TextField(controller: _limitCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Monthly limit', hintText: 'e.g. 15000')),
        if (_error != null) ...[const SizedBox(height: 8), Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13)))],
        const SizedBox(height: 18),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('Save budget')),
      ]);
}

class _PackageForm extends StatefulWidget {
  const _PackageForm({this.existing});
  final RecurringPlan? existing;
  @override
  State<_PackageForm> createState() => _PackageFormState();
}

class _PackageFormState extends State<_PackageForm> {
  late final _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
  late final _amtCtrl = TextEditingController(text: widget.existing == null ? '' : Money.formatEditable(widget.existing!.amountMinor, currency: widget.existing!.currency));
  late int _cycleDays = widget.existing?.cycleDays ?? 30;
  late DateTime _nextDue = widget.existing?.nextDueAt.toLocal() ?? DateTime.now().add(const Duration(days: 7));
  String? _error;
  bool _saving = false;

  @override
  void dispose() { _nameCtrl.dispose(); _amtCtrl.dispose(); super.dispose(); }

  Future<void> _pickDue() async {
    final p = await showDatePicker(context: context, initialDate: _nextDue, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 730)));
    if (p != null && mounted) setState(() => _nextDue = p);
  }

  Future<void> _save() async {
    if (_saving) return;
    final ledger = AppScope.ledgerOf(context), name = _nameCtrl.text.trim(), ccy = widget.existing?.currency ?? ledger.state.currency;
    final amt = Money.parseToMinor(_amtCtrl.text, currency: ccy);
    if (name.isEmpty) { setState(() => _error = 'Enter a package name.'); return; }
    if (amt == null || amt <= 0) { setState(() => _error = 'Enter an amount above zero.'); return; }
    setState(() { _saving = true; _error = null; });
    try {
      await ledger.upsertSubscription(RecurringPlan(
        id: widget.existing?.id ?? newScopedId('pkg'), name: name, amountMinor: amt, nextDueAt: _nextDue.toUtc(),
        currency: ccy, category: widget.existing?.category ?? 'Subscriptions', cycleDays: _cycleDays, walletId: widget.existing?.walletId,
      ));
      if (mounted) Navigator.of(context).pop();
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Package name', hintText: 'e.g. Spotify, Fiber Internet')),
        const SizedBox(height: 12),
        TextField(controller: _amtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount', hintText: 'e.g. 1200')),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final d in const [(7, 'Weekly'), (30, 'Monthly'), (90, 'Quarterly'), (365, 'Yearly')]) saldoPill(d.$2, active: _cycleDays == d.$1, onTap: () => setState(() => _cycleDays = d.$1)),
          saldoPill('Due ${DateFormat('MMM d').format(_nextDue)}', active: false, onTap: _pickDue, icon: Icons.calendar_today_outlined),
        ]),
        if (_error != null) ...[const SizedBox(height: 8), Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13)))],
        const SizedBox(height: 18),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('Save package')),
      ]);
}
