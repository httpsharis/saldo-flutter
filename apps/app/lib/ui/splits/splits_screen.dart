/// Dedicated Splits screen for casual IOUs, shared bills, and one-tap
/// settlement.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';
import 'split_composer.dart';

enum _SplitFilter { all, owedToYou, youOwe }

/// Displays net split balance, groups, detailed open split cards,
/// and collapsible settled history.
class SplitsScreen extends StatefulWidget {
  const SplitsScreen({super.key});

  @override
  State<SplitsScreen> createState() => _SplitsScreenState();
}

class _SplitsScreenState extends State<SplitsScreen> {
  _SplitFilter _filter = _SplitFilter.all;

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);
    final state = ledger.state;
    final allOpen =
        state.obligations.where((o) => !o.settled).toList(growable: false);
    final openSplits = allOpen.where((o) {
      return switch (_filter) {
        _SplitFilter.all => true,
        _SplitFilter.owedToYou => o.owesYou,
        _SplitFilter.youOwe => !o.owesYou,
      };
    }).toList(growable: false);
    final settledSplits =
        state.obligations.where((o) => o.settled).toList(growable: false);

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        physics: SaldoTheme.smoothScrollPhysics,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 108),
        child: SaldoResponsiveFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SplitsTopBar(
                onAddSplit: () => showSplitBillSheet(context),
              ),
              const SizedBox(height: 14),
              _SplitsSummaryCard(state: state),
              if (state.splitGroups.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: state.splitGroups.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final group = state.splitGroups[index];
                      return ActionChip(
                        avatar: const Icon(
                          Icons.groups_2_outlined,
                          size: 16,
                          color: SaldoColors.emeraldInk,
                        ),
                        backgroundColor: SaldoColors.paper,
                        side: const BorderSide(color: SaldoColors.hairline),
                        label: Text(
                          '${group.name} (${group.members.length})',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: SaldoColors.obsidian,
                          ),
                        ),
                        onPressed: () =>
                            showSplitBillSheet(context, initialGroup: group),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _SplitFilterChip(
                    label: 'All (${allOpen.length})',
                    selected: _filter == _SplitFilter.all,
                    onTap: () => setState(() => _filter = _SplitFilter.all),
                  ),
                  _SplitFilterChip(
                    label: 'Owed to you',
                    selected: _filter == _SplitFilter.owedToYou,
                    onTap: () => setState(() => _filter = _SplitFilter.owedToYou),
                  ),
                  _SplitFilterChip(
                    label: 'You owe',
                    selected: _filter == _SplitFilter.youOwe,
                    onTap: () => setState(() => _filter = _SplitFilter.youOwe),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (openSplits.isEmpty)
                const _EmptySplitsCard()
              else
                for (var i = 0; i < openSplits.length; i++) ...[
                  _OpenSplitCard(
                    obligation: openSplits[i],
                    symbol: state.currencySymbol,
                    onTap: () => _showSplitDialog(
                      context,
                      ledger: ledger,
                      symbol: state.currencySymbol,
                      existing: openSplits[i],
                    ),
                    onCustomPay: () => _showCustomSettlementSheet(
                      context,
                      obligation: openSplits[i],
                    ),
                    onSettle: () => ledger.settleObligation(
                      openSplits[i].id,
                      recordInWallet: openSplits[i].syncedToWallet,
                    ),
                  ),
                  if (i < openSplits.length - 1) const SizedBox(height: 10),
                ],
              if (settledSplits.isNotEmpty) ...[
                const SizedBox(height: 14),
                _SettledSplitsSection(
                  settledSplits: settledSplits,
                  symbol: state.currencySymbol,
                  onTapSplit: (split) => _showSplitDialog(
                    context,
                    ledger: ledger,
                    symbol: state.currencySymbol,
                    existing: split,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSplitDialog(
    BuildContext context, {
    required LedgerController ledger,
    required String symbol,
    SplitObligation? existing,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => _SplitEditorDialog(
        ledger: ledger,
        symbol: symbol,
        existing: existing,
        onRecordCustomSettlement: existing != null && !existing.settled
            ? () {
                Navigator.of(context).pop();
                _showCustomSettlementSheet(context, obligation: existing);
              }
            : null,
      ),
    );
  }

  Future<void> _showCustomSettlementSheet(
    BuildContext context, {
    required SplitObligation obligation,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: SaldoColors.stone,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => _CustomSettlementSheet(obligation: obligation),
    );
  }
}

class _SplitEditorDialog extends StatefulWidget {
  const _SplitEditorDialog({
    required this.ledger,
    required this.symbol,
    this.existing,
    this.onRecordCustomSettlement,
  });

  final LedgerController ledger;
  final String symbol;
  final SplitObligation? existing;
  final VoidCallback? onRecordCustomSettlement;

  @override
  State<_SplitEditorDialog> createState() => _SplitEditorDialogState();
}

class _SplitEditorDialogState extends State<_SplitEditorDialog> {
  late final TextEditingController _personController;
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late bool _owesYou;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _personController = TextEditingController(text: existing?.personName ?? '');
    _amountController = TextEditingController(
      text: existing != null
          ? (existing.amount % 1 == 0
              ? existing.amount.toInt().toString()
              : existing.amount.toStringAsFixed(2))
          : '',
    );
    _noteController = TextEditingController(text: existing?.note ?? '');
    _owesYou = existing?.owesYou ?? true;
  }

  @override
  void dispose() {
    _personController.dispose();
    _amountController.dispose();
    _noteController.dispose();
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    existing == null ? 'New Split' : 'Edit Split',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (widget.onRecordCustomSettlement != null)
                  TextButton.icon(
                    onPressed: widget.onRecordCustomSettlement,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      foregroundColor: SaldoColors.emeraldInk,
                      backgroundColor: SaldoColors.emeraldSoft,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.payments_outlined, size: 16),
                    label: const Text(
                      'Custom settle',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: SaldoColors.well,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  _DirectionPill(
                    label: 'Owes you',
                    selected: _owesYou,
                    onTap: () => setState(() => _owesYou = true),
                  ),
                  _DirectionPill(
                    label: 'You owe',
                    selected: !_owesYou,
                    onTap: () => setState(() => _owesYou = false),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _personController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Person',
                hintText: 'e.g. Hamza',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Amount (${widget.symbol})',
                hintText: '0',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note',
                hintText: 'e.g. Dinner split',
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
                      widget.ledger.deleteObligation(existing.id);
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
                    final person = _personController.text.trim();
                    final parsed = double.tryParse(
                      _amountController.text.replaceAll(',', '').trim(),
                    );
                    if (person.isEmpty || parsed == null || parsed <= 0) {
                      setState(() {
                        _errorText = 'Enter a person name and amount above 0.';
                      });
                      return;
                    }
                    if (existing == null) {
                      widget.ledger.addObligation(
                        personName: person,
                        note: _noteController.text.trim(),
                        amount: parsed,
                        owesYou: _owesYou,
                      );
                    } else {
                      widget.ledger.updateObligation(
                        id: existing.id,
                        personName: person,
                        note: _noteController.text.trim(),
                        amount: parsed,
                        owesYou: _owesYou,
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

class _SplitsTopBar extends StatelessWidget {
  const _SplitsTopBar({required this.onAddSplit});

  final VoidCallback onAddSplit;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            'Splits',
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
          label: 'Add split',
          child: ElevatedButton(
            onPressed: onAddSplit,
            style: ElevatedButton.styleFrom(
              backgroundColor: SaldoColors.obsidian,
              foregroundColor: SaldoColors.paper,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: const StadiumBorder(),
            ),
            child: const Text(
              '+ Split',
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

class _SplitsSummaryCard extends StatelessWidget {
  const _SplitsSummaryCard({required this.state});

  final LedgerState state;

  static const int _totalDots = 16;

  @override
  Widget build(BuildContext context) {
    final total = state.owedToYou + state.youOwe;
    var goldDots = 0;
    if (total > 0) {
      goldDots =
          ((state.owedToYou / total) * _totalDots).round().clamp(0, _totalDots);
      if (state.owedToYou > 0 && goldDots == 0) {
        goldDots = 1;
      } else if (state.youOwe > 0 && goldDots == _totalDots) {
        goldDots = _totalDots - 1;
      }
    }

    final owedText = formatCompactCurrency(
      state.owedToYou,
      symbol: state.currencySymbol,
    );
    final oweText = formatCompactCurrency(
      state.youOwe,
      symbol: state.currencySymbol,
    );
    final netText = formatCompactCurrency(
      state.netOwed,
      symbol: state.currencySymbol,
      signed: true,
    );
    final heading = state.netOwed == 0 ? 'Everyone settles up' : 'Net balance';

    return Semantics(
      excludeSemantics: true,
      label: '$heading $netText. Owed to you: $owedText. You owe: $oweText.',
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: SaldoColors.obsidian,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              heading,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: SaldoColors.gold,
              ),
            ),
            const SizedBox(height: 6),
            DimmedAmountText(
              amount: state.netOwed,
              symbol: state.currencySymbol,
              signed: true,
              wholeColor: SaldoColors.paper,
              decimalColor: SaldoColors.whisper,
              style: SaldoTheme.numericStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < _totalDots; i++)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: total <= 0
                          ? SaldoColors.obsidianSurface
                          : (i < goldDots
                              ? SaldoColors.gold
                              : SaldoColors.coral),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Owed to you: $owedText · You owe: $oweText',
              style: SaldoTheme.numericStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: SaldoColors.whisper,
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySplitsCard extends StatelessWidget {
  const _EmptySplitsCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: SaldoColors.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SaldoColors.hairline),
      ),
      child: const Text(
        'No open splits — tap + Split when you share a bill',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: SaldoColors.muted,
        ),
      ),
    );
  }
}

class _OpenSplitCard extends StatelessWidget {
  const _OpenSplitCard({
    required this.obligation,
    required this.symbol,
    required this.onTap,
    required this.onCustomPay,
    required this.onSettle,
  });

  final SplitObligation obligation;
  final String symbol;
  final VoidCallback onTap;
  final VoidCallback onCustomPay;
  final VoidCallback onSettle;

  @override
  Widget build(BuildContext context) {
    final barColor = obligation.owesYou ? SaldoColors.gold : SaldoColors.coral;
    final pillFill =
        obligation.owesYou ? SaldoColors.goldSoft : SaldoColors.coralSoft;
    final inkColor =
        obligation.owesYou ? SaldoColors.goldInk : SaldoColors.coralInk;
    final amountText = formatCompactCurrency(
      obligation.signedAmount,
      symbol: symbol,
      signed: true,
    );

    return Container(
      decoration: BoxDecoration(
        color: SaldoColors.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SaldoColors.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              excludeSemantics: true,
              label:
                  '${obligation.personName}, ${obligation.note}, $amountText. Tap to edit.',
              child: InkWell(
                onTap: onTap,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(20),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 60),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 36,
                          decoration: BoxDecoration(
                            color: barColor,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      obligation.personName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: SaldoColors.obsidian,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: pillFill,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      amountText,
                                      style: SaldoTheme.numericStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: inkColor,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${obligation.note} · Paid by ${obligation.paidBy}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: SaldoColors.muted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (obligation.groupName != null &&
                                      obligation.groupName!.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: SaldoColors.stone,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        obligation.groupName!,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: SaldoColors.muted,
                                        ),
                                      ),
                                    ),
                                  if (obligation.paidAmount > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: SaldoColors.goldSoft,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        'Paid ${formatCompactCurrency(obligation.paidAmount, symbol: symbol)}',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: SaldoColors.goldInk,
                                        ),
                                      ),
                                    ),
                                  if (obligation.totalBillAmount != null)
                                    Text(
                                      'Total ${formatCompactCurrency(obligation.totalBillAmount!, symbol: symbol)} (${obligation.participantCount} ways)',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: SaldoColors.muted,
                                      ),
                                    ),
                                  if (obligation.createdAt != null)
                                    Text(
                                      DateFormat('MMM d').format(obligation.createdAt!),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: SaldoColors.muted,
                                      ),
                                    ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: obligation.syncedToWallet
                                          ? SaldoColors.emeraldSoft
                                          : SaldoColors.well,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      obligation.syncedToWallet
                                          ? 'In wallet'
                                          : 'Splits only',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: obligation.syncedToWallet
                                            ? SaldoColors.emeraldInk
                                            : SaldoColors.muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Semantics(
                  button: true,
                  label: 'Settle ${obligation.personName} $amountText',
                  child: TextButton(
                    onPressed: onSettle,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(62, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      backgroundColor: SaldoColors.well,
                      foregroundColor: SaldoColors.obsidian,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Settle',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Semantics(
                  button: true,
                  label: 'Custom settle ${obligation.personName}',
                  child: TextButton(
                    onPressed: onCustomPay,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(62, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      foregroundColor: SaldoColors.emeraldInk,
                      backgroundColor: SaldoColors.emeraldSoft,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Pay part',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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

class _SplitFilterChip extends StatelessWidget {
  const _SplitFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? SaldoColors.obsidian : SaldoColors.paper,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? SaldoColors.obsidian : SaldoColors.hairline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? SaldoColors.paper : SaldoColors.muted,
          ),
        ),
      ),
    );
  }
}

class _SettledSplitsSection extends StatefulWidget {
  const _SettledSplitsSection({
    required this.settledSplits,
    required this.symbol,
    required this.onTapSplit,
  });

  final List<SplitObligation> settledSplits;
  final String symbol;
  final ValueChanged<SplitObligation> onTapSplit;

  @override
  State<_SettledSplitsSection> createState() => _SettledSplitsSectionState();
}

class _SettledSplitsSectionState extends State<_SettledSplitsSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: SaldoColors.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SaldoColors.hairline),
      ),
      child: Column(
        children: [
          Semantics(
            button: true,
            label:
                'Settled splits, ${widget.settledSplits.length}. ${_expanded ? 'Collapse' : 'Expand'}.',
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: BorderRadius.circular(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Settled (${widget.settledSplits.length})',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: SaldoColors.muted,
                        ),
                      ),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: SaldoColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_expanded) ...[
            const Divider(color: SaldoColors.hairline, height: 1),
            for (var i = 0; i < widget.settledSplits.length; i++) ...[
              _SettledSplitRow(
                obligation: widget.settledSplits[i],
                symbol: widget.symbol,
                onTap: () => widget.onTapSplit(widget.settledSplits[i]),
              ),
              if (i < widget.settledSplits.length - 1)
                const Divider(
                  color: SaldoColors.hairline,
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _SettledSplitRow extends StatelessWidget {
  const _SettledSplitRow({
    required this.obligation,
    required this.symbol,
    required this.onTap,
  });

  final SplitObligation obligation;
  final String symbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final amountText = formatCompactCurrency(
      obligation.signedAmount,
      symbol: symbol,
      signed: true,
    );

    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          'Settled: ${obligation.personName}, ${obligation.note}, $amountText. Tap to edit or delete.',
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        obligation.personName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: SaldoColors.muted,
                        ),
                      ),
                      Text(
                        obligation.note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: SaldoColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  amountText,
                  style: SaldoTheme.numericStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: SaldoColors.muted,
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

class _DirectionPill extends StatelessWidget {
  const _DirectionPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected ? SaldoColors.obsidian : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected ? SaldoColors.paper : SaldoColors.muted,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomSettlementSheet extends StatefulWidget {
  const _CustomSettlementSheet({required this.obligation});

  final SplitObligation obligation;

  @override
  State<_CustomSettlementSheet> createState() => _CustomSettlementSheetState();
}

class _CustomSettlementSheetState extends State<_CustomSettlementSheet> {
  late final TextEditingController _amountController;
  DateTime _selectedDate = DateTime.now();
  bool _recordInWallet = true;
  String? _selectedAccountId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final remaining = widget.obligation.amount;
    _amountController = TextEditingController(
      text: remaining == remaining.roundToDouble()
          ? remaining.round().toString()
          : remaining.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _setAmount(double val) {
    final formatted = val == val.roundToDouble()
        ? val.round().toString()
        : val.toStringAsFixed(2);
    setState(() {
      _amountController.text = formatted;
      _error = null;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  void _submit(LedgerController ledger) {
    final parsed =
        double.tryParse(_amountController.text.trim().replaceAll(',', ''));
    if (parsed == null || parsed <= 0) {
      setState(() => _error = 'Enter a valid amount above 0.');
      return;
    }
    ledger.settleObligation(
      widget.obligation.id,
      customAmount: parsed,
      recordInWallet: _recordInWallet,
      accountId: _selectedAccountId,
      timestamp: _selectedDate,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);
    final state = ledger.state;
    final symbol = state.currencySymbol;
    final obligation = widget.obligation;
    final accounts = state.accounts;
    final activeAcc = accounts.firstWhere(
      (a) => a.id == _selectedAccountId,
      orElse: () => accounts.first,
    );

    final parsed =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ??
            0.0;
    final capped = parsed.clamp(0.0, obligation.amount);
    final leftAfter = ((obligation.amount - capped) * 100).round() / 100.0;
    final isFull = leftAfter <= 0.009 && capped > 0;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        physics: SaldoTheme.smoothScrollPhysics,
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.paddingOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: SaldoColors.hairline,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Custom Settlement',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 2),
            Text(
              obligation.owesYou
                  ? '${obligation.personName} owes ${formatCompactCurrency(obligation.amount, symbol: symbol)} (${obligation.note})'
                  : 'You owe ${obligation.personName} ${formatCompactCurrency(obligation.amount, symbol: symbol)} (${obligation.note})',
              style: const TextStyle(fontSize: 13, color: SaldoColors.muted),
            ),
            const SizedBox(height: 12),
            Container(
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
                  TextField(
                    controller: _amountController,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() => _error = null),
                    style: SaldoTheme.numericStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                    decoration: InputDecoration(
                      prefixText: '$symbol ',
                      labelText: 'Settlement amount paid',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('25%'),
                        onPressed: () => _setAmount(obligation.amount * 0.25),
                      ),
                      ActionChip(
                        label: const Text('50%'),
                        onPressed: () => _setAmount(obligation.amount * 0.5),
                      ),
                      ActionChip(
                        label: Text(
                          'Full (${formatCompactCurrency(obligation.amount, symbol: symbol)})',
                        ),
                        onPressed: () => _setAmount(obligation.amount),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isFull
                          ? SaldoColors.emeraldSoft
                          : SaldoColors.goldSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      parsed <= 0
                          ? 'Enter how much was settled.'
                          : isFull
                              ? 'Marks this split fully settled.'
                              : '${formatCompactCurrency(leftAfter, symbol: symbol)} will stay open after this payment.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color:
                            isFull ? SaldoColors.emeraldInk : SaldoColors.goldInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: ShapeDecoration(
                color: SaldoColors.paper,
                shape: SaldoTheme.squircle(
                  18,
                  const BorderSide(color: SaldoColors.hairline),
                ),
              ),
              child: Column(
                children: [
                  InkWell(
                    onTap: _pickDate,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today_outlined, size: 17),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Settlement date',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            DateFormat('MMM d, y').format(_selectedDate),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: SaldoColors.emeraldInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Record in my wallet',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              _recordInWallet
                                  ? 'Adds settlement to ${activeAcc.name}'
                                  : 'Updates Splits balance only',
                              style: const TextStyle(
                                fontSize: 11,
                                color: SaldoColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _recordInWallet,
                        activeTrackColor: SaldoColors.emerald,
                        onChanged: (v) => setState(() => _recordInWallet = v),
                      ),
                    ],
                  ),
                  if (_recordInWallet && accounts.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: accounts.map((acc) {
                          final selected = acc.id == activeAcc.id;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(acc.name),
                              selected: selected,
                              selectedColor: SaldoColors.obsidian,
                              backgroundColor: SaldoColors.stone,
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? SaldoColors.paper
                                    : SaldoColors.obsidian,
                              ),
                              onSelected: (_) =>
                                  setState(() => _selectedAccountId = acc.id),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ],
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
                    fontWeight: FontWeight.w700,
                    color: SaldoColors.coralInk,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: () => _submit(ledger),
              style: ElevatedButton.styleFrom(
                backgroundColor: SaldoColors.emerald,
                foregroundColor: SaldoColors.obsidian,
                minimumSize: const Size(double.infinity, 48),
                shape: const StadiumBorder(),
                elevation: 0,
              ),
              child: const Text(
                'Save Settlement',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
