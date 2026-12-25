/// Dedicated Packages & Subscriptions tracker for weekly SIM bundles,
/// internet plans, streaming services, and recurring bills.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';

/// Supported package & subscription categories.
const List<String> kPackageCategories = [
  'Mobile Package',
  'Internet & Wi-Fi',
  'Streaming',
  'Utility',
  'Subscription',
];

/// Supported billing cycles including weekly carrier bundles.
const List<String> kPackageCycles = [
  'Weekly',
  'Biweekly',
  'Monthly',
  'Yearly',
];

class _PackagePreset {
  const _PackagePreset({
    required this.name,
    required this.category,
    required this.cycle,
    required this.suggestedAmount,
  });

  final String name;
  final String category;
  final String cycle;
  final double suggestedAmount;
}

const List<_PackagePreset> _kPresets = [
  _PackagePreset(
    name: 'Weekly Mobile Package',
    category: 'Mobile Package',
    cycle: 'Weekly',
    suggestedAmount: 350,
  ),
  _PackagePreset(
    name: 'Monthly SIM Bundle',
    category: 'Mobile Package',
    cycle: 'Monthly',
    suggestedAmount: 1200,
  ),
  _PackagePreset(
    name: 'Home Fiber / Wi-Fi',
    category: 'Internet & Wi-Fi',
    cycle: 'Monthly',
    suggestedAmount: 3500,
  ),
  _PackagePreset(
    name: 'Netflix',
    category: 'Streaming',
    cycle: 'Monthly',
    suggestedAmount: 1100,
  ),
  _PackagePreset(
    name: 'Spotify / YouTube',
    category: 'Streaming',
    cycle: 'Monthly',
    suggestedAmount: 450,
  ),
];

/// Dedicated management page for weekly/monthly packages and subscriptions.
class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  String _filterCategory = 'All';

  Future<void> _openEditor({
    RecurringBill? existing,
    _PackagePreset? preset,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _PackageEditorDialog(existing: existing, preset: preset),
    );
  }

  IconData _iconForCategory(String category) {
    return switch (category) {
      'Mobile Package' => Icons.sim_card_outlined,
      'Internet & Wi-Fi' => Icons.wifi_rounded,
      'Streaming' => Icons.live_tv_rounded,
      'Utility' => Icons.bolt_rounded,
      _ => Icons.autorenew_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);
    final state = ledger.state;
    final symbol = state.currencySymbol;
    final items = _filterCategory == 'All'
        ? state.subscriptions
        : state.subscriptions
            .where((b) => b.category == _filterCategory)
            .toList();

    final sorted = [...items]
      ..sort((a, b) => a.nextDueDate.compareTo(b.nextDueDate));
    final monthlyCommit = state.monthlySubscriptionsTotal;
    final now = DateTime.now();
    final dueSoonCount = state.subscriptions
        .where((b) => b.nextDueDate.difference(now).inDays <= 3)
        .length;

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      appBar: AppBar(
        title: const Text('Packages & Subscriptions'),
        actions: [
          IconButton(
            tooltip: 'Add Package or Subscription',
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: SaldoTheme.smoothScrollPhysics,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: SaldoResponsiveFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: ShapeDecoration(
                color: SaldoColors.obsidian,
                shape: SaldoTheme.squircle(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Monthly recurring load',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: SaldoColors.whisper,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: SaldoColors.obsidianSurface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${state.subscriptions.length} active',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: SaldoColors.emerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatCompactCurrency(monthlyCommit, symbol: symbol),
                    style: SaldoTheme.numericStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.9,
                      color: SaldoColors.paper,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dueSoonCount > 0
                        ? '$dueSoonCount plan(s) due within 3 days · Normalized across Weekly & Monthly'
                        : 'Normalized across weekly carrier plans, internet & subscriptions',
                    style: const TextStyle(
                      fontSize: 12,
                      color: SaldoColors.whisper,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Quick add preset',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: SaldoColors.obsidian,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _kPresets.map((preset) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      avatar: Icon(
                        _iconForCategory(preset.category),
                        size: 16,
                        color: SaldoColors.obsidian,
                      ),
                      backgroundColor: SaldoColors.paper,
                      side: const BorderSide(color: SaldoColors.hairline),
                      label: Text(
                        preset.name,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: SaldoColors.obsidian,
                        ),
                      ),
                      onPressed: () => _openEditor(preset: preset),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 14),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: ['All', ...kPackageCategories].map((cat) {
                  final selected = _filterCategory == cat;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(cat),
                      selected: selected,
                      selectedColor: SaldoColors.obsidian,
                      backgroundColor: SaldoColors.paper,
                      side: BorderSide(
                        color: selected
                            ? SaldoColors.obsidian
                            : SaldoColors.hairline,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color:
                            selected ? SaldoColors.paper : SaldoColors.obsidian,
                      ),
                      onSelected: (_) => setState(() => _filterCategory = cat),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            if (sorted.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: ShapeDecoration(
                  color: SaldoColors.paper,
                  shape: SaldoTheme.squircle(
                    20,
                    const BorderSide(color: SaldoColors.hairline),
                  ),
                ),
                child: Column(
                  children: [
                    const Text(
                      'No packages or subscriptions here yet.',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: SaldoColors.obsidian,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Add weekly mobile bundles, internet, Netflix, or any recurring plan.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: SaldoColors.muted),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () => _openEditor(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SaldoColors.obsidian,
                        foregroundColor: SaldoColors.paper,
                        minimumSize: const Size(160, 44),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Package'),
                    ),
                  ],
                ),
              )
            else
              for (final bill in sorted) ...[
                _SubscriptionCard(
                  bill: bill,
                  symbol: symbol,
                  icon: _iconForCategory(bill.category),
                  onPayAndRenew: () {
                    ledger.payAndRenewRecurringBill(bill.id);
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      SnackBar(
                        content: Text(
                          'Logged ${bill.name} (${formatCompactCurrency(bill.amount, symbol: symbol)}) & renewed next cycle',
                        ),
                      ),
                    );
                  },
                  onEdit: () => _openEditor(existing: bill),
                  onDelete: () => ledger.deleteRecurringBill(bill.id),
                ),
                const SizedBox(height: 10),
              ],
            ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({
    required this.bill,
    required this.symbol,
    required this.icon,
    required this.onPayAndRenew,
    required this.onEdit,
    required this.onDelete,
  });

  final RecurringBill bill;
  final String symbol;
  final IconData icon;
  final VoidCallback onPayAndRenew;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final daysLeft = bill.nextDueDate.difference(DateTime.now()).inDays;
    final dueLabel = DateFormat('MMM d').format(bill.nextDueDate);
    final isUrgent = daysLeft <= 3;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: SaldoColors.paper,
        shape: SaldoTheme.squircle(
          20,
          const BorderSide(color: SaldoColors.hairline),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: SaldoColors.well,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: SaldoColors.obsidian),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bill.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: SaldoColors.obsidian,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${bill.category} · ${bill.cycle} · Due $dueLabel',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color:
                            isUrgent ? SaldoColors.coralInk : SaldoColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatCompactCurrency(bill.amount, symbol: symbol),
                    style: SaldoTheme.numericStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: SaldoColors.obsidian,
                    ),
                  ),
                  if (bill.cycle.toLowerCase() != 'monthly')
                    Text(
                      '~${formatCompactCurrency(bill.monthlyEquivalent, symbol: symbol)}/mo',
                      style: const TextStyle(
                        fontSize: 11,
                        color: SaldoColors.muted,
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onPayAndRenew,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: SaldoColors.emeraldInk,
                    backgroundColor: SaldoColors.emeraldSoft,
                    side: BorderSide(
                      color: SaldoColors.emerald.withValues(alpha: 0.35),
                    ),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
                  label: const Text(
                    'Pay & Renew',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Edit ${bill.name}',
                onPressed: onEdit,
                icon: const Icon(
                  Icons.edit_outlined,
                  size: 18,
                  color: SaldoColors.obsidian,
                ),
              ),
              IconButton(
                tooltip: 'Delete ${bill.name}',
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: SaldoColors.coralInk,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PackageEditorDialog extends StatefulWidget {
  const _PackageEditorDialog({this.existing, this.preset});

  final RecurringBill? existing;
  final _PackagePreset? preset;

  @override
  State<_PackageEditorDialog> createState() => _PackageEditorDialogState();
}

class _PackageEditorDialogState extends State<_PackageEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
  late String _category;
  late String _cycle;
  late DateTime _dueDate;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final preset = widget.preset;
    _nameController = TextEditingController(
      text: existing?.name ?? preset?.name ?? '',
    );
    final initialAmount = existing?.amount ?? preset?.suggestedAmount;
    _amountController = TextEditingController(
      text: initialAmount == null
          ? ''
          : (initialAmount == initialAmount.roundToDouble()
              ? initialAmount.round().toString()
              : initialAmount.toStringAsFixed(2)),
    );
    _category = existing?.category ?? preset?.category ?? kPackageCategories.first;
    _cycle = existing?.cycle ?? preset?.cycle ?? 'Monthly';
    _dueDate = existing?.nextDueDate ??
        DateTime.now().add(Duration(days: _cycle == 'Weekly' ? 7 : 30));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _pickDueDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (picked != null && mounted) {
      setState(() => _dueDate = picked);
    }
  }

  void _save(LedgerController ledger) {
    final name = _nameController.text.trim();
    final amount = double.tryParse(
      _amountController.text.trim().replaceAll(',', ''),
    );
    if (name.isEmpty) {
      setState(() => _error = 'Enter a package or subscription name.');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter an amount greater than 0.');
      return;
    }

    final existing = widget.existing;
    if (existing == null) {
      ledger.addRecurringBill(
        name: name,
        amount: amount,
        cycle: _cycle,
        nextDueDate: _dueDate,
        category: _category,
      );
    } else {
      ledger.updateRecurringBill(
        existing.copyWith(
          name: name,
          amount: amount,
          cycle: _cycle,
          nextDueDate: _dueDate,
          category: _category,
        ),
      );
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);

    return AlertDialog(
      backgroundColor: SaldoColors.paper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        widget.existing == null
            ? 'Add package or subscription'
            : 'Edit package',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Plan or service name',
                hintText: 'e.g. Jazz Weekly, Fiber Wi-Fi, Netflix',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount (${ledger.state.currencySymbol})',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 12),
            const Text(
              'Type',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: SaldoColors.muted,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: kPackageCategories.map((cat) {
                final selected = cat == _category;
                return ChoiceChip(
                  label: Text(cat),
                  selected: selected,
                  selectedColor: SaldoColors.obsidian,
                  backgroundColor: SaldoColors.stone,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: selected ? SaldoColors.paper : SaldoColors.obsidian,
                  ),
                  onSelected: (_) => setState(() => _category = cat),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            const Text(
              'Renewal cycle',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: SaldoColors.muted,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: kPackageCycles.map((cycle) {
                final selected = cycle == _cycle;
                return ChoiceChip(
                  label: Text(cycle),
                  selected: selected,
                  selectedColor: SaldoColors.obsidian,
                  backgroundColor: SaldoColors.stone,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: selected ? SaldoColors.paper : SaldoColors.obsidian,
                  ),
                  onSelected: (_) => setState(() => _cycle = cycle),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _pickDueDate,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                foregroundColor: SaldoColors.obsidian,
                side: const BorderSide(color: SaldoColors.hairline),
              ),
              icon: const Icon(Icons.calendar_today_outlined, size: 16),
              label: Text(
                'Next renewal: ${DateFormat('MMM d, y').format(_dueDate)}',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: SaldoColors.coralInk,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            foregroundColor: SaldoColors.muted,
          ),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => _save(ledger),
          style: ElevatedButton.styleFrom(
            backgroundColor: SaldoColors.obsidian,
            foregroundColor: SaldoColors.paper,
            minimumSize: const Size(76, 44),
          ),
          child: Text(widget.existing == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
