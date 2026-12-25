/// Budgets & Stats screen featuring monthly spend summary, 7-day dot-matrix
/// velocity chart, and editable category caps.
library;

import 'package:flutter/material.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';
import 'dot_matrix_chart.dart';

/// Displays monthly spend totals, 7-day dot-matrix activity, and editable
/// budget categories.
class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);
    final state = ledger.state;
    final weekly = state.weeklySpend;
    final avgDaily = weekly.isEmpty
        ? 0.0
        : weekly.fold<double>(0.0, (sum, v) => sum + v) / weekly.length;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        physics: SaldoTheme.smoothScrollPhysics,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 108),
        child: SaldoResponsiveFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _BudgetsTopBar(
                onAddCategory: () => _showBudgetDialog(
                  context,
                  ledger: ledger,
                  symbol: state.currencySymbol,
                ),
              ),
              const SizedBox(height: 14),
              _MonthlySummaryCard(state: state),
              const SizedBox(height: 12),
              _MonthlyWatchCard(state: state),
              const SizedBox(height: 12),
              _WeeklyActivityCard(
                weekly: weekly,
                avgDaily: avgDaily,
                symbol: state.currencySymbol,
              ),
              const SizedBox(height: 12),
              _CategoryBudgetsCard(
                budgets: state.budgets,
                symbol: state.currencySymbol,
                onTapCategory: (category) => _showBudgetDialog(
                  context,
                  ledger: ledger,
                  symbol: state.currencySymbol,
                  existing: category,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showBudgetDialog(
    BuildContext context, {
    required LedgerController ledger,
    required String symbol,
    BudgetCategory? existing,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => _BudgetEditorDialog(
        ledger: ledger,
        symbol: symbol,
        existing: existing,
      ),
    );
  }
}

class _BudgetEditorDialog extends StatefulWidget {
  const _BudgetEditorDialog({
    required this.ledger,
    required this.symbol,
    this.existing,
  });

  final LedgerController ledger;
  final String symbol;
  final BudgetCategory? existing;

  @override
  State<_BudgetEditorDialog> createState() => _BudgetEditorDialogState();
}

class _BudgetEditorDialogState extends State<_BudgetEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _limitController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _limitController = TextEditingController(
      text: existing != null
          ? (existing.limit % 1 == 0
              ? existing.limit.toInt().toString()
              : existing.limit.toStringAsFixed(2))
          : '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _limitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return Dialog(
      backgroundColor: SaldoColors.paper,
      shape: SaldoTheme.squircle(28, const BorderSide(color: SaldoColors.hairline)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              existing == null ? 'New Category' : 'Edit Budget',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Category name',
                hintText: 'e.g. Groceries',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _limitController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Monthly limit (${widget.symbol})',
                hintText: '0',
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(
                  _errorText!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: SaldoColors.coralInk,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              overflowSpacing: 8,
              children: [
                if (existing != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      foregroundColor: SaldoColors.coralInk,
                      shape: SaldoTheme.squircle(24),
                    ),
                    onPressed: () {
                      widget.ledger.deleteBudgetCategory(existing.id);
                      Navigator.of(context).pop();
                    },
                    child: const Text('Delete'),
                  ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    foregroundColor: SaldoColors.muted,
                    shape: SaldoTheme.squircle(24),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(76, 44),
                    backgroundColor: SaldoColors.obsidian,
                    foregroundColor: SaldoColors.paper,
                  ),
                  onPressed: () {
                    final name = _nameController.text.trim();
                    final parsed = double.tryParse(
                      _limitController.text.replaceAll(',', '').trim(),
                    );
                    if (name.isEmpty || parsed == null || parsed <= 0) {
                      setState(() {
                        _errorText = 'Enter a category name and limit above 0.';
                      });
                      return;
                    }
                    if (existing == null) {
                      widget.ledger.upsertBudgetCategory(
                        name: name,
                        limit: parsed,
                      );
                    } else {
                      widget.ledger.updateBudgetCategory(
                        id: existing.id,
                        name: name,
                        limit: parsed,
                      );
                    }
                    Navigator.of(context).pop();
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyWatchCard extends StatelessWidget {
  const _MonthlyWatchCard({required this.state});

  final LedgerState state;

  @override
  Widget build(BuildContext context) {
    final sorted = [...state.budgets]..sort((a, b) => b.spent.compareTo(a.spent));
    final top = sorted.isNotEmpty && sorted.first.spent > 0 ? sorted.first : null;
    final alertCat = state.budgets
        .where((b) => b.ratio >= 0.8)
        .fold<BudgetCategory?>(null, (best, c) => best == null || c.ratio > best.ratio ? c : best);

    final headline = alertCat != null
        ? (alertCat.isOverBudget
            ? 'Over ${alertCat.name} limit by ${formatCompactCurrency(alertCat.spent - alertCat.limit, symbol: state.currencySymbol)}'
            : '${alertCat.name} is at ${(alertCat.ratio * 100).round()}% of its limit')
        : (top != null
            ? 'Top spend: ${top.name} (${formatCompactCurrency(top.spent, symbol: state.currencySymbol)})'
            : 'Spending is clean and within every category cap.');

    final isWarn = alertCat != null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: ShapeDecoration(
        color: isWarn ? SaldoColors.goldSoft : SaldoColors.paper,
        shape: SaldoTheme.squircle(
          24,
          BorderSide(
            color: isWarn
                ? SaldoColors.gold.withValues(alpha: 0.45)
                : SaldoColors.hairline,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isWarn ? Icons.warning_amber_rounded : Icons.insights_rounded,
            size: 18,
            color: isWarn ? SaldoColors.goldInk : SaldoColors.emeraldInk,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Where it went',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: SaldoColors.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  headline,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: SaldoColors.obsidian,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BudgetsTopBar extends StatelessWidget {
  const _BudgetsTopBar({required this.onAddCategory});

  final VoidCallback onAddCategory;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            'Budgets',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: SaldoColors.obsidian,
                ),
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          button: true,
          label: 'Add budget category',
          child: ElevatedButton(
            onPressed: onAddCategory,
            style: ElevatedButton.styleFrom(
              backgroundColor: SaldoColors.obsidian,
              foregroundColor: SaldoColors.paper,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: const StadiumBorder(),
            ),
            child: const Text(
              '+ Category',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MonthlySummaryCard extends StatelessWidget {
  const _MonthlySummaryCard({required this.state});

  final LedgerState state;

  @override
  Widget build(BuildContext context) {
    final limitText = formatCompactCurrency(
      state.monthlyBudgetLimit,
      symbol: state.currencySymbol,
    );
    final safeText = formatCompactCurrency(
      state.dailyAllowance,
      symbol: state.currencySymbol,
    );
    final spentText = formatCompactCurrency(
      state.monthlySpent,
      symbol: state.currencySymbol,
    );
    final ratio = state.budgetUsedRatio;
    final barColor = ratio > 1.0
        ? SaldoColors.coral
        : (ratio >= 0.75 ? SaldoColors.gold : SaldoColors.emerald);

    return Semantics(
      excludeSemantics: true,
      label:
          'Monthly spend $spentText of $limitText, safe daily allowance $safeText per day',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: SaldoColors.paper,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: SaldoColors.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'This month',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: SaldoColors.muted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: SaldoColors.stone,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: SaldoColors.hairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: SaldoColors.emeraldInk,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Safe: $safeText/day',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: SaldoTheme.numericStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: SaldoColors.obsidian,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: DimmedAmountText(
                    amount: state.monthlySpent,
                    symbol: state.currencySymbol,
                    style: SaldoTheme.numericStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.7,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '/ $limitText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SaldoTheme.numericStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: SaldoColors.muted,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: SaldoColors.well,
                valueColor: AlwaysStoppedAnimation<Color>(barColor),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              state.monthlyBudgetLimit > state.totalBalance
                  ? 'Budgets exceed main balance (${formatCompactCurrency(state.totalBalance, symbol: state.currencySymbol)})'
                  : 'Connected to main balance (${formatCompactCurrency(state.totalBalance, symbol: state.currencySymbol)}) · ${formatCompactCurrency((state.totalBalance - state.monthlyBudgetLimit).clamp(0.0, double.infinity), symbol: state.currencySymbol)} unallocated',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: state.monthlyBudgetLimit > state.totalBalance
                    ? SaldoColors.coralInk
                    : SaldoColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeeklyActivityCard extends StatelessWidget {
  const _WeeklyActivityCard({
    required this.weekly,
    required this.avgDaily,
    required this.symbol,
  });

  final List<double> weekly;
  final double avgDaily;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final avgText = formatCompactCurrency(avgDaily, symbol: symbol);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: SaldoColors.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SaldoColors.hairline),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  '7-day activity',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: SaldoColors.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Avg $avgText/day',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SaldoTheme.numericStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: SaldoColors.obsidian,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DotMatrixChart(
            values: weekly,
            symbol: symbol,
          ),
        ],
      ),
    );
  }
}

class _CategoryBudgetsCard extends StatelessWidget {
  const _CategoryBudgetsCard({
    required this.budgets,
    required this.symbol,
    required this.onTapCategory,
  });

  final List<BudgetCategory> budgets;
  final String symbol;
  final ValueChanged<BudgetCategory> onTapCategory;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: SaldoColors.obsidian,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'CATEGORY BUDGETS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: SaldoColors.whisper,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${budgets.length} ${budgets.length == 1 ? 'cap' : 'caps'}',
                style: SaldoTheme.numericStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: SaldoColors.whisper,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (budgets.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No budget categories yet — tap + Category to add one.',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: SaldoColors.whisper,
                ),
              ),
            )
          else
            for (var i = 0; i < budgets.length; i++) ...[
              _EditableCategoryRow(
                category: budgets[i],
                symbol: symbol,
                onTap: () => onTapCategory(budgets[i]),
              ),
              if (i < budgets.length - 1) const SizedBox(height: 6),
            ],
        ],
      ),
    );
  }
}

class _EditableCategoryRow extends StatelessWidget {
  const _EditableCategoryRow({
    required this.category,
    required this.symbol,
    required this.onTap,
  });

  final BudgetCategory category;
  final String symbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ratio = category.ratio;
    final barColor = category.isOverBudget
        ? SaldoColors.coral
        : (ratio >= 0.75 ? SaldoColors.gold : SaldoColors.emerald);
    final spentText = formatCompactCurrency(category.spent, symbol: symbol);
    final limitText = formatCompactCurrency(category.limit, symbol: symbol);

    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          '${category.name}: $spentText of $limitText${category.isOverBudget ? ', over budget' : ''}. Tap to edit.',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          category.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: SaldoColors.paper,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '$spentText / $limitText',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: SaldoTheme.numericStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: category.isOverBudget
                                      ? SaldoColors.coral
                                      : SaldoColors.whisper,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: SaldoColors.whisper,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: ratio.clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: SaldoColors.obsidianSurface,
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
                    ),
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
