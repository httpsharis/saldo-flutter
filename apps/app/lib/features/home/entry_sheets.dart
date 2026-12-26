/// Home filter, transaction inspection/edit, and wallet form bottom sheets.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/ai_local_resolver.dart';
import '../../domain/models.dart';
import '../../domain/search_engine.dart';
import '../../state/app_scope.dart';
import '../../state/state_models.dart';

const kExpenseCategories = ['Food', 'Transport', 'Bills', 'Shopping', 'Subscriptions', 'Health', 'Entertainment', 'General'];
const kIncomeCategories = ['Salary', 'Freelance', 'Business', 'Gift', 'Income'];

/// Clean Material icon for each category (zero emojis).
IconData categoryIcon(String category) => switch (category.trim().toLowerCase()) {
      'food' || 'groceries' || 'coffee' => Icons.restaurant_outlined,
      'transport' || 'fuel' || 'travel' => Icons.directions_car_outlined,
      'bills' || 'utilities' || 'rent' => Icons.receipt_long_outlined,
      'shopping' => Icons.shopping_bag_outlined,
      'subscriptions' || 'packages' => Icons.autorenew_rounded,
      'health' => Icons.favorite_outline_rounded,
      'entertainment' => Icons.movie_outlined,
      'salary' || 'freelance' || 'business' || 'income' => Icons.arrow_downward_rounded,
      'transfer' => Icons.swap_horiz_rounded, 'settlement' => Icons.handshake_outlined, 'person tab' => Icons.person_outline_rounded,
      _ => Icons.label_outline_rounded,
    };

/// Reusable tactile editorial pill with >=44px touch target via [SaldoPressable].
Widget saldoPill(String label, {required bool active, required VoidCallback? onTap, IconData? icon, IconData? trailingIcon, String? semanticLabel, bool darkActive = false}) {
  final bg = active ? (darkActive ? SaldoColors.ink : SaldoColors.emeraldSoft) : SaldoColors.surfaceMuted;
  final fg = active ? (darkActive ? SaldoColors.surface : SaldoColors.emerald) : SaldoColors.ink;
  return SaldoPressable(
    selected: active, onTap: onTap, semanticLabel: semanticLabel, excludeSemantics: semanticLabel != null,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999), border: Border.all(color: (active && !darkActive) ? SaldoColors.emerald : Colors.transparent)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: active ? fg : SaldoColors.inkMuted), const SizedBox(width: 5)],
        Text(label, style: TextStyle(fontSize: 12.5, fontWeight: active ? FontWeight.w600 : FontWeight.w500, color: fg)),
        if (trailingIcon != null) ...[const SizedBox(width: 5), Icon(trailingIcon, size: 14, color: active ? fg : SaldoColors.inkMuted)],
      ]),
    ),
  );
}

/// Deduplicated entries across ledger and people (ledger wins for void/reversal status).
List<JournalEntry> mergedLedgerEntries(LedgerViewState ledger, PeopleState people) =>
    {for (final e in people.tabEntries) e.id: e, for (final e in people.groupEntries) e.id: e, for (final e in ledger.entries) e.id: e}.values.toList();

Future<LedgerFilter?> showFilterSheet(BuildContext context, {required LedgerFilter current, required LedgerViewState ledger}) =>
    showSaldoSheet<LedgerFilter>(context: context, title: 'Filter activity', builder: (_) => _FilterSheetBody(current: current, ledger: ledger));

Future<void> showEntryDetailSheet(BuildContext context, {required JournalEntry entry}) =>
    showSaldoSheet<void>(context: context, title: 'Transaction details', builder: (_) => _EntryDetailBody(entry: entry));

Future<void> showWalletFormSheet(BuildContext context, {LedgerAccount? existing}) =>
    showSaldoSheet<void>(context: context, title: existing == null ? 'Add wallet' : 'Edit wallet', builder: (_) => _WalletFormBody(existing: existing));

String _kindLabel(EntryKindFilter k) => switch (k) {
      EntryKindFilter.all => 'All', EntryKindFilter.expense => 'Expense', EntryKindFilter.income => 'Income',
      EntryKindFilter.transfer => 'Transfer', EntryKindFilter.split => 'Split', EntryKindFilter.tab => 'Tab',
    };

class _FilterSheetBody extends StatefulWidget {
  const _FilterSheetBody({required this.current, required this.ledger});
  final LedgerFilter current;
  final LedgerViewState ledger;
  @override
  State<_FilterSheetBody> createState() => _FilterSheetBodyState();
}

class _FilterSheetBodyState extends State<_FilterSheetBody> {
  late LedgerFilter _draft = widget.current;
  late String _datePreset = _inferPreset(widget.current);
  late final _minCtrl = TextEditingController(text: _minorText(widget.current.minMinor));
  late final _maxCtrl = TextEditingController(text: _minorText(widget.current.maxMinor));

  String _minorText(int? m) => m == null ? '' : Money.formatEditable(m, currency: widget.ledger.currency);
  String _inferPreset(LedgerFilter f) {
    if (f.startDate == null && f.endDate == null) return 'All time';
    final now = DateTime.now(), b = AiLocalResolver.cycleBounds(now, widget.ledger.monthStartDay);
    if (f.startDate == b.thisStart && f.endDate == b.nextStart) return 'This month';
    if (f.startDate == b.lastStart && f.endDate == b.thisStart) return 'Last month';
    return 'This week';
  }

  @override
  void dispose() { _minCtrl.dispose(); _maxCtrl.dispose(); super.dispose(); }

  void _applyDatePreset(String label) {
    final now = DateTime.now(), b = AiLocalResolver.cycleBounds(now, widget.ledger.monthStartDay);
    final wk = SearchEngine.weekBounds(now, weekStartDay: widget.ledger.weekStartDay);
    setState(() {
      _datePreset = label;
      _draft = switch (label) {
        'This week' => _draft.copyWith(startDate: wk.start, endDate: wk.end),
        'This month' => _draft.copyWith(startDate: b.thisStart, endDate: b.nextStart),
        'Last month' => _draft.copyWith(startDate: b.lastStart, endDate: b.thisStart),
        _ => _draft.copyWith(clearStartDate: true, clearEndDate: true),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final ccy = widget.ledger.currency;
    final cats = <String>{...kExpenseCategories, ...kIncomeCategories, for (final e in widget.ledger.entries) if (e.category.isNotEmpty) e.category}.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _label('Type'),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final k in EntryKindFilter.values) saldoPill(_kindLabel(k), active: _draft.kind == k, onTap: () => setState(() => _draft = _draft.copyWith(kind: k)))]),
      if (widget.ledger.accounts.isNotEmpty) ...[
        const SizedBox(height: 12), _label('Wallet'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          saldoPill('All wallets', active: _draft.walletId == null, onTap: () => setState(() => _draft = _draft.copyWith(clearWallet: true))),
          for (final w in widget.ledger.accounts) saldoPill(w.name, active: _draft.walletId == w.id, onTap: () => setState(() => _draft = _draft.copyWith(walletId: w.id))),
        ]),
      ],
      const SizedBox(height: 12), _label('Category'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        saldoPill('All', active: _draft.category == null, onTap: () => setState(() => _draft = _draft.copyWith(clearCategory: true))),
        for (final c in cats) saldoPill(c, active: _draft.category == c, onTap: () => setState(() => _draft = _draft.copyWith(category: c))),
      ]),
      const SizedBox(height: 12), _label('Date range'),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final p in const ['All time', 'This week', 'This month', 'Last month']) saldoPill(p, active: _datePreset == p, onTap: () => _applyDatePreset(p))]),
      const SizedBox(height: 12), _label('Amount range ($ccy)'),
      Row(children: [Expanded(child: TextField(controller: _minCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Min amount', hintText: '0'))), const SizedBox(width: 12), Expanded(child: TextField(controller: _maxCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Max amount', hintText: '0')))]),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(const LedgerFilter()), child: const Text('Reset'))),
        const SizedBox(width: 12),
        Expanded(child: FilledButton(onPressed: () {
          final minM = _minCtrl.text.trim().isEmpty ? null : Money.parseToMinor(_minCtrl.text, currency: ccy);
          final maxM = _maxCtrl.text.trim().isEmpty ? null : Money.parseToMinor(_maxCtrl.text, currency: ccy);
          Navigator.of(context).pop(_draft.copyWith(minMinor: minM, clearMin: minM == null, maxMinor: maxM, clearMax: maxM == null));
        }, child: const Text('Apply'))),
      ]),
    ]);
  }
}

class _EntryDetailBody extends StatefulWidget {
  const _EntryDetailBody({required this.entry});
  final JournalEntry entry;
  @override
  State<_EntryDetailBody> createState() => _EntryDetailBodyState();
}

class _EntryDetailBodyState extends State<_EntryDetailBody> {
  bool _editing = false, _confirmDelete = false, _busy = false;
  late String _category = widget.entry.category;
  String? _error;
  late final TextEditingController _amtCtrl, _memoCtrl;

  @override
  void initState() {
    super.initState();
    final ccy = widget.entry.postings.isNotEmpty ? widget.entry.postings.first.currency : 'PKR';
    _amtCtrl = TextEditingController(text: Money.formatEditable(SearchEngine.primaryAmountMinor(widget.entry), currency: ccy));
    _memoCtrl = TextEditingController(text: widget.entry.memo);
  }

  @override
  void dispose() { _amtCtrl.dispose(); _memoCtrl.dispose(); super.dispose(); }

  Future<void> _saveEdit() async {
    if (_busy) return;
    final ledger = AppScope.ledgerOf(context), ccy = widget.entry.postings.isNotEmpty ? widget.entry.postings.first.currency : ledger.state.currency;
    final parsed = Money.parseToMinor(_amtCtrl.text, currency: ccy);
    if (parsed == null || parsed <= 0) { setState(() => _error = 'Enter a valid amount above zero.'); return; }
    final kind = SearchEngine.classifyEntry(widget.entry), wIds = {for (final w in ledger.state.accounts) w.id};
    final primaryId = ledger.state.accounts.where((w) => w.isPrimary).firstOrNull?.id ?? ledger.state.accounts.firstOrNull?.id ?? '';
    final wId = widget.entry.postings.where((p) => wIds.contains(p.accountId)).map((p) => p.accountId).firstOrNull ?? primaryId;
    final fromId = kind == EntryKindFilter.transfer ? (widget.entry.postings.where((p) => p.amountMinor < 0).firstOrNull?.accountId ?? primaryId) : '';
    final toId = kind == EntryKindFilter.transfer ? (widget.entry.postings.where((p) => p.amountMinor > 0).firstOrNull?.accountId ?? '') : '';
    if (kind == EntryKindFilter.transfer && (fromId.isEmpty || toId.isEmpty || fromId == toId)) { setState(() => _error = 'Choose two different wallets for this transfer.'); return; }
    if (kind != EntryKindFilter.transfer && wId.isEmpty) { setState(() => _error = 'Add a wallet first before saving.'); return; }
    setState(() { _busy = true; _error = null; });
    try {
      await ledger.voidEntry(widget.entry.id);
      if (kind == EntryKindFilter.income) { await ledger.addIncome(amountMinor: parsed, category: _category, memo: _memoCtrl.text.trim(), walletId: wId, currency: ccy, occurredAt: widget.entry.occurredAt); }
      else if (kind == EntryKindFilter.transfer) { await ledger.addTransfer(amountMinor: parsed, fromWalletId: fromId, toWalletId: toId, memo: _memoCtrl.text.trim(), currency: ccy, occurredAt: widget.entry.occurredAt); }
      else { await ledger.addExpense(amountMinor: parsed, category: _category, memo: _memoCtrl.text.trim(), walletId: wId, currency: ccy, occurredAt: widget.entry.occurredAt); }
      if (mounted) Navigator.of(context).pop();
    } catch (e) { if (mounted) setState(() { _busy = false; _error = e.toString(); }); }
  }

  Future<void> _deleteEntry() async {
    if (_busy) return;
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context), kind = SearchEngine.classifyEntry(widget.entry);
    final inPeople = kind == EntryKindFilter.split || kind == EntryKindFilter.tab || people.state.tabEntries.any((e) => e.id == widget.entry.id) || people.state.groupEntries.any((e) => e.id == widget.entry.id);
    setState(() { _busy = true; _error = null; });
    try {
      if (inPeople) { await people.voidPeopleEntry(widget.entry.id); } else { await ledger.voidEntry(widget.entry.id); }
      if (mounted) Navigator.of(context).pop();
    } catch (e) { if (mounted) setState(() { _busy = false; _error = e.toString(); }); }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context), e = widget.entry;
    final kind = SearchEngine.classifyEntry(e), amt = SearchEngine.primaryAmountMinor(e);
    final ccy = e.postings.isNotEmpty ? e.postings.first.currency : ledger.state.currency;
    final inLedger = ledger.state.entries.any((x) => x.id == e.id);
    final inPeople = people.state.tabEntries.any((x) => x.id == e.id) || people.state.groupEntries.any((x) => x.id == e.id);
    final editable = inLedger && (kind == EntryKindFilter.expense || kind == EntryKindFilter.income || kind == EntryKindFilter.transfer);
    final wMap = {for (final w in ledger.state.accounts) w.id: w.name}, cMap = {for (final c in people.state.contacts) c.id: c.name};
    final wallets = [for (final p in e.postings) if (wMap.containsKey(p.accountId)) '${wMap[p.accountId]} (${Money.formatCompactMinor(p.amountMinor, currency: p.currency, signed: true)})'];
    final folks = [for (final p in e.postings) if (p.accountClass == AccountClass.counterparty) cMap[p.counterpartyId ?? p.accountId.replaceFirst('person:', '')] ?? p.accountId.replaceFirst('person:', '')];
    final amtColor = kind == EntryKindFilter.income ? SaldoColors.emerald : (kind == EntryKindFilter.expense ? SaldoColors.terracotta : SaldoColors.ink);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(width: 44, height: 44, decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(14)), child: Icon(categoryIcon(e.category), color: SaldoColors.ink, size: 20)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.memo.isEmpty ? e.category : e.memo, style: Theme.of(context).textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(DateFormat('EEE, MMM d · h:mm a').format(e.occurredAt.toLocal()), style: Theme.of(context).textTheme.bodyMedium),
        ])),
        const SizedBox(width: 8),
        Text('${kind == EntryKindFilter.income ? '+' : (kind == EntryKindFilter.expense ? '-' : '')}${Money.formatCompactMinor(amt, currency: ccy)}', style: SaldoText.numeral(TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: amtColor))),
      ]),
      const SizedBox(height: 14),
      if (_error != null) Semantics(container: true, liveRegion: true, child: Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: SaldoColors.terracottaSoft, borderRadius: BorderRadius.circular(14)), child: Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13)))),
      if (_editing) ...[
        TextField(controller: _amtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Amount ($ccy)')),
        const SizedBox(height: 10), TextField(controller: _memoCtrl, decoration: const InputDecoration(labelText: 'Note')),
        if (kind != EntryKindFilter.transfer) ...[
          const SizedBox(height: 12), _label('Category'),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final c in (kind == EntryKindFilter.income ? kIncomeCategories : kExpenseCategories)) saldoPill(c, active: _category == c, onTap: () => setState(() => _category = c))]),
        ],
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: _busy ? null : () => setState(() => _editing = false), child: const Text('Cancel'))),
          const SizedBox(width: 12),
          Expanded(child: FilledButton(onPressed: _busy ? null : _saveEdit, child: const Text('Save changes'))),
        ]),
      ] else ...[
        Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(18)), child: Column(children: [
          _row('Type', _kindLabel(kind)), _row('Category', e.category),
          if (wallets.isNotEmpty) _row('Wallet', wallets.join(', ')),
          if (folks.isNotEmpty) _row('People', folks.toSet().join(', ')),
          if (e.memo.isNotEmpty) _row('Note', e.memo),
        ])),
        const SizedBox(height: 14),
        if (_confirmDelete)
          Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: SaldoColors.terracottaSoft, borderRadius: BorderRadius.circular(16)), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Remove this transaction? Your wallet balances will be restored.', style: TextStyle(color: SaldoColors.terracotta, fontWeight: FontWeight.w500)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: _busy ? null : () => setState(() => _confirmDelete = false), child: const Text('Keep'))),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: SaldoColors.terracotta), onPressed: _busy ? null : _deleteEntry, child: const Text('Delete'))),
            ]),
          ]))
        else if (inLedger || inPeople)
          Row(children: [
            if (editable) ...[Expanded(child: OutlinedButton(onPressed: () => setState(() => _editing = true), child: const Text('Edit'))), const SizedBox(width: 12)],
            Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: SaldoColors.terracotta), onPressed: () => setState(() => _confirmDelete = true), child: const Text('Delete'))),
          ])
      ],
    ]);
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(k, style: const TextStyle(color: SaldoColors.inkMuted, fontSize: 13)), const SizedBox(width: 12), Flexible(child: Text(v, textAlign: TextAlign.end, style: SaldoText.numeral(const TextStyle(color: SaldoColors.ink, fontSize: 14, fontWeight: FontWeight.w500))))]),
      );
}

class _WalletFormBody extends StatefulWidget {
  const _WalletFormBody({this.existing});
  final LedgerAccount? existing;
  @override
  State<_WalletFormBody> createState() => _WalletFormBodyState();
}

class _WalletFormBodyState extends State<_WalletFormBody> {
  late final _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
  final _balCtrl = TextEditingController();
  late String _subtype = widget.existing?.subtype ?? 'cash';
  late bool _isPrimary = widget.existing?.isPrimary ?? false;
  String? _error;
  bool _saving = false;

  @override
  void dispose() { _nameCtrl.dispose(); _balCtrl.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving) return;
    final ledger = AppScope.ledgerOf(context), name = _nameCtrl.text.trim();
    if (name.isEmpty) { setState(() => _error = 'Enter a wallet name.'); return; }
    final fresh = widget.existing == null ? null : (ledger.state.accounts.where((a) => a.id == widget.existing!.id).firstOrNull ?? widget.existing);
    final ccy = fresh?.currency ?? ledger.state.currency;
    var balMinor = fresh?.balanceMinor ?? 0;
    if (fresh == null && _balCtrl.text.trim().isNotEmpty) {
      final parsed = Money.parseToMinor(_balCtrl.text, currency: ccy);
      if (parsed == null || parsed < 0) { setState(() => _error = 'Enter a valid non-negative balance.'); return; }
      balMinor = parsed;
    }
    setState(() { _saving = true; _error = null; });
    try {
      final id = fresh?.id ?? newScopedId('wal'), makePrimary = _isPrimary || ledger.state.accounts.isEmpty;
      if (makePrimary) { for (final other in ledger.state.accounts.where((a) => a.isPrimary && a.id != id).toList()) { await ledger.upsertAccount(other.copyWith(isPrimary: false)); } }
      await ledger.upsertAccount(LedgerAccount(id: id, name: name, accountClass: _subtype == 'card' ? AccountClass.liability : AccountClass.asset, subtype: _subtype, currency: ccy, balanceMinor: balMinor, isPrimary: makePrimary));
      if (mounted) Navigator.of(context).pop();
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Wallet name', hintText: 'e.g. Cash, Bank, Card')),
        const SizedBox(height: 12), _label('Type'),
        SaldoSlidingTabs(labels: const ['Cash', 'Bank', 'Card'], selectedIndex: _subtype == 'bank' ? 1 : (_subtype == 'card' ? 2 : 0), onChanged: (i) => setState(() => _subtype = const ['cash', 'bank', 'card'][i])),
        if (widget.existing == null) ...[const SizedBox(height: 12), TextField(controller: _balCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Starting balance', hintText: '0'))],
        const SizedBox(height: 12), Align(alignment: Alignment.centerLeft, child: saldoPill('Primary wallet', active: _isPrimary, onTap: () => setState(() => _isPrimary = !_isPrimary), icon: Icons.star_outline_rounded)),
        if (_error != null) ...[const SizedBox(height: 8), Semantics(container: true, liveRegion: true, child: Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13)))],
        const SizedBox(height: 16), FilledButton(onPressed: _saving ? null : _save, child: Text(widget.existing == null ? 'Add wallet' : 'Save wallet')),
      ]);
}

Widget _label(String text) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)));
