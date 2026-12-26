/// Fold × Saldo° Home feed with Spotlight bar, balance hero, wallets, and filters.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/ai_command_engine.dart';
import '../../data/ai_local_resolver.dart';
import '../../data/services/media_picker_service.dart';
import '../../domain/models.dart';
import '../../domain/search_engine.dart';
import '../../state/app_scope.dart';
import '../../state/people_controller.dart';
import '../../state/state_models.dart';
import '../command/command_sheet.dart';
import 'entry_sheets.dart';

enum _HomeRange { month, week, all }

/// Main Home tab displaying balance hero, wallets, people summary, and day-grouped feed.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onOpenPeople, this.onOpenSplit, this.aiEngine, this.mediaPicker});

  final VoidCallback? onOpenPeople, onOpenSplit;
  final AiCommandEngine? aiEngine;
  final MediaPickerService? mediaPicker;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  _HomeRange _range = _HomeRange.month;
  LedgerFilter _filter = const LedgerFilter();

  int _activeFilterCount() =>
      (_filter.kind != EntryKindFilter.all ? 1 : 0) + (_filter.walletId != null ? 1 : 0) +
      (_filter.category != null ? 1 : 0) + (_filter.startDate != null || _filter.endDate != null ? 1 : 0) +
      (_filter.minMinor != null || _filter.maxMinor != null ? 1 : 0);

  LedgerFilter _effectiveFilter(int monthStartDay, String weekStartDay) {
    if (_filter.startDate != null || _filter.endDate != null || _range == _HomeRange.all) return _filter;
    final now = DateTime.now();
    if (_range == _HomeRange.week) {
      final wk = SearchEngine.weekBounds(now, weekStartDay: weekStartDay);
      return _filter.copyWith(startDate: wk.start, endDate: wk.end);
    }
    final b = AiLocalResolver.cycleBounds(now, monthStartDay);
    return _filter.copyWith(startDate: b.thisStart, endDate: b.nextStart);
  }

  void _selectRange(_HomeRange next) => setState(() {
        _range = next;
        _filter = _filter.copyWith(clearStartDate: true, clearEndDate: true);
      });

  Future<void> _openFilter(LedgerViewState ledger) async {
    final next = await showFilterSheet(context, current: _filter, ledger: ledger);
    if (next != null && mounted) setState(() => _filter = next);
  }

  @override
  Widget build(BuildContext context) {
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([ledger, people]),
        builder: (ctx, _) {
          final st = ledger.state, ccy = st.currency;
          final res = SearchEngine.search(
            entries: mergedLedgerEntries(st, people.state), wallets: st.accounts,
            contacts: people.state.contacts, groups: people.state.groups,
            budgets: st.budgets, subscriptions: st.subscriptions,
            filter: _effectiveFilter(st.monthStartDay, st.weekStartDay),
            monthStartDay: st.monthStartDay, weekStartDay: st.weekStartDay,
          );
          final groups = _groupByDay(res.entries);
          final walletById = {for (final w in st.accounts) w.id: w.name};
          final contactById = {for (final c in people.state.contacts) c.id: c.name};
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                children: [
                  _buildTopBar(ctx), const SizedBox(height: 16),
                  _buildBalanceHero(st, res, ccy), const SizedBox(height: 14),
                  _buildWalletStrip(ctx, st), const SizedBox(height: 14),
                  _buildPeopleStrip(people, ccy), const SizedBox(height: 18),
                  _buildActivityHeader(st),
                  if (!_filter.isEmpty) _buildActiveFilterNote(st),
                  const SizedBox(height: 10),
                  if (groups.isEmpty)
                    SaldoCard(child: SaldoEmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: _filter.isEmpty ? 'No activity yet' : 'No matching activity',
                      subtitle: _filter.isEmpty ? 'Tap + below to record your first expense, income, or split.' : 'Try clearing a filter or switching timeframe.',
                      actionLabel: _filter.isEmpty ? null : 'Clear filters',
                      onAction: _filter.isEmpty ? null : () => setState(() => _filter = const LedgerFilter()),
                    ))
                  else
                    for (final g in groups) ...[_buildDayGroup(ctx, g, ccy, walletById, contactById), const SizedBox(height: 14)],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) => Row(children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.only(left: 14, right: 4),
            decoration: BoxDecoration(color: SaldoColors.surface, borderRadius: BorderRadius.circular(999), boxShadow: const [BoxShadow(color: SaldoColors.shadow, blurRadius: 16, offset: Offset(0, 4))]),
            child: Row(children: [
              Expanded(child: SaldoPressable(
                semanticLabel: 'Search or ask Saldo', excludeSemantics: true,
                onTap: () => showCommandSheet(context, engine: widget.aiEngine, mediaPicker: widget.mediaPicker),
                child: const Row(children: [
                  Icon(Icons.search_rounded, size: 19, color: SaldoColors.inkMuted), SizedBox(width: 8),
                  Expanded(child: Text('Search or ask Saldo...', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: SaldoColors.inkWhisper))),
                ]),
              )),
              SaldoPressable(
                semanticLabel: 'Scan receipt', excludeSemantics: true,
                onTap: () => showCommandSheet(context, startReceiptScan: true, engine: widget.aiEngine, mediaPicker: widget.mediaPicker),
                child: const Center(child: Icon(Icons.document_scanner_outlined, size: 19, color: SaldoColors.inkMuted)),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 10),
        saldoPill('Split', active: true, onTap: widget.onOpenSplit ?? () {}, icon: Icons.call_split_rounded),
      ]);

  Widget _buildBalanceHero(LedgerViewState st, SearchResults res, String ccy) => SaldoCard(
        padding: const EdgeInsets.all(22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Total available', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted))),
            if (st.isSyncing || st.pendingSyncCount > 0)
              Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: SaldoColors.amberSoft, borderRadius: BorderRadius.circular(999)), child: Text(st.isSyncing ? 'Syncing' : '${st.pendingSyncCount} pending', style: SaldoText.numeral(const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: SaldoColors.amber)))),
          ]),
          const SizedBox(height: 8),
          Text(Money.formatCompactMinor(st.summary.availableMinor, currency: ccy), style: SaldoText.numeral(const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -1.0, color: SaldoColors.ink))),
          const SizedBox(height: 16), const Divider(height: 1), const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _flowStat('In', '+${Money.formatCompactMinor(res.matchedIncomeMinor, currency: ccy)}', SaldoColors.emerald)),
            Container(width: 1, height: 28, color: SaldoColors.hairline),
            const SizedBox(width: 16),
            Expanded(child: _flowStat('Out', '-${Money.formatCompactMinor(res.matchedExpenseMinor, currency: ccy)}', SaldoColors.terracotta)),
          ]),
        ]),
      );

  Widget _flowStat(String label, String value, Color color) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: SaldoColors.inkMuted)),
        const SizedBox(height: 2),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: SaldoText.numeral(TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color))),
      ]);

  Widget _buildWalletStrip(BuildContext context, LedgerViewState st) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final w in st.accounts)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SaldoPressable(
                selected: _filter.walletId == w.id,
                onTap: () => setState(() => _filter = _filter.walletId == w.id ? _filter.copyWith(clearWallet: true) : _filter.copyWith(walletId: w.id)),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: _filter.walletId == w.id ? SaldoColors.emeraldSoft : SaldoColors.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: _filter.walletId == w.id ? SaldoColors.emerald : SaldoColors.hairline)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_walletIcon(w.subtype), size: 16, color: _filter.walletId == w.id ? SaldoColors.emerald : SaldoColors.inkMuted),
                    const SizedBox(width: 7),
                    Text(w.name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _filter.walletId == w.id ? SaldoColors.emerald : SaldoColors.ink)),
                    const SizedBox(width: 8),
                    Text(Money.formatCompactMinor(w.balanceMinor, currency: w.currency), style: SaldoText.numeral(const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: SaldoColors.inkMuted))),
                  ]),
                ),
              ),
            ),
          saldoPill('Wallet', active: false, onTap: () => showWalletFormSheet(context), icon: Icons.add_rounded),
        ]),
      );

  Widget _buildPeopleStrip(PeopleController people, String ccy) {
    final net = people.netPeopleBalanceMinor;
    final title = net > 0 ? 'Owed to you' : (net < 0 ? 'You owe' : 'All settled up');
    final color = net > 0 ? SaldoColors.emerald : (net < 0 ? SaldoColors.terracotta : SaldoColors.inkMuted);
    return SaldoCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), onTap: widget.onOpenPeople, semanticLabel: 'People balances',
      child: Row(children: [
        Container(width: 38, height: 38, decoration: const BoxDecoration(color: SaldoColors.surfaceMuted, shape: BoxShape.circle), child: const Icon(Icons.people_outline_rounded, size: 19, color: SaldoColors.ink)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
          Text('${people.state.contacts.length} people · ${people.state.groups.length} groups', style: SaldoText.numeral(const TextStyle(fontSize: 12, color: SaldoColors.inkMuted))),
        ])),
        Text(Money.formatCompactMinor(net.abs(), currency: ccy), style: SaldoText.numeral(TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color))),
        const SizedBox(width: 4), const Icon(Icons.chevron_right_rounded, size: 18, color: SaldoColors.inkWhisper),
      ]),
    );
  }

  Widget _buildActivityHeader(LedgerViewState st) {
    final count = _activeFilterCount();
    return Row(children: [
      Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        saldoPill('This Month', active: _range == _HomeRange.month && _filter.startDate == null, darkActive: true, onTap: () => _selectRange(_HomeRange.month)), const SizedBox(width: 6),
        saldoPill('This Week', active: _range == _HomeRange.week && _filter.startDate == null, darkActive: true, onTap: () => _selectRange(_HomeRange.week)), const SizedBox(width: 6),
        saldoPill('All', active: _range == _HomeRange.all && _filter.startDate == null, darkActive: true, onTap: () => _selectRange(_HomeRange.all)),
      ]))),
      const SizedBox(width: 8),
      SaldoPressable(
        semanticLabel: count > 0 ? 'Filter activity, $count active' : 'Filter activity', excludeSemantics: true, onTap: () => _openFilter(st),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: count > 0 ? SaldoColors.emeraldSoft : SaldoColors.surface, borderRadius: BorderRadius.circular(999), border: Border.all(color: count > 0 ? SaldoColors.emerald : SaldoColors.hairline)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.tune_rounded, size: 16, color: count > 0 ? SaldoColors.emerald : SaldoColors.ink),
            if (count > 0) ...[const SizedBox(width: 6), Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: const BoxDecoration(color: SaldoColors.emerald, shape: BoxShape.circle), child: Text('$count', style: SaldoText.numeral(const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: SaldoColors.surface))))],
          ]),
        ),
      ),
    ]);
  }

  Widget _buildActiveFilterNote(LedgerViewState st) {
    final tags = <String>[
      if (_filter.kind != EntryKindFilter.all) _filter.kind.name,
      if (_filter.walletId != null) st.accounts.where((w) => w.id == _filter.walletId).firstOrNull?.name ?? 'Wallet',
      if (_filter.category != null) _filter.category!,
      if (_filter.startDate != null || _filter.endDate != null) 'Date range',
      if (_filter.minMinor != null || _filter.maxMinor != null) 'Amount',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Expanded(child: Text('Filtered by: ${tags.join(' · ')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: SaldoColors.emerald))),
        SaldoPressable(onTap: () => setState(() => _filter = const LedgerFilter()), child: const Padding(padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Text('Clear', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)))),
      ]),
    );
  }

  Widget _buildDayGroup(BuildContext context, ({String label, int netMinor, List<JournalEntry> items}) g, String ccy, Map<String, String> wallets, Map<String, String> contacts) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
          child: Row(children: [
            Expanded(child: Text(g.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted))),
            Text(Money.formatCompactMinor(g.netMinor, currency: ccy, signed: true), style: SaldoText.numeral(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted))),
          ]),
        ),
        SaldoCard(padding: const EdgeInsets.symmetric(vertical: 4), radius: 20, child: Column(children: [
          for (var i = 0; i < g.items.length; i++) ...[if (i > 0) const Divider(indent: 60, endIndent: 16), _entryRow(context, g.items[i], ccy, wallets, contacts)],
        ])),
      ]);

  Widget _entryRow(BuildContext context, JournalEntry e, String fallbackCcy, Map<String, String> wallets, Map<String, String> contacts) {
    final kind = SearchEngine.classifyEntry(e), amt = SearchEngine.primaryAmountMinor(e);
    final ccy = e.postings.isNotEmpty ? e.postings.first.currency : fallbackCcy;
    final subParts = <String>[e.category];
    for (final p in e.postings) {
      if (wallets.containsKey(p.accountId)) { subParts.add(wallets[p.accountId]!); break; }
      if (p.accountClass == AccountClass.counterparty) {
        final name = contacts[p.counterpartyId ?? p.accountId.replaceFirst('person:', '')];
        if (name != null) { subParts.add(name); break; }
      }
    }
    final isInc = kind == EntryKindFilter.income, isExp = kind == EntryKindFilter.expense;
    return SaldoPressable(
      onTap: () => showEntryDetailSheet(context, entry: e),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(color: isInc ? SaldoColors.emeraldSoft : SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(12)), child: Icon(categoryIcon(e.category), size: 18, color: isInc ? SaldoColors.emerald : SaldoColors.ink)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.memo.isEmpty ? e.category : e.memo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
            Text(subParts.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: SaldoColors.inkMuted)),
          ])),
          const SizedBox(width: 10),
          Text('${isInc ? '+' : (isExp ? '-' : '')}${Money.formatCompactMinor(amt, currency: ccy)}', style: SaldoText.numeral(TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: isInc ? SaldoColors.emerald : (isExp ? SaldoColors.ink : SaldoColors.inkMuted)))),
        ]),
      ),
    );
  }

  static List<({String label, int netMinor, List<JournalEntry> items})> _groupByDay(List<JournalEntry> entries) {
    final now = DateTime.now(), today = DateTime(now.year, now.month, now.day), yesterday = DateTime(now.year, now.month, now.day - 1);
    final map = <DateTime, List<JournalEntry>>{};
    for (final e in entries) { final l = e.occurredAt.toLocal(); (map[DateTime(l.year, l.month, l.day)] ??= []).add(e); }
    final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final d in keys)
        (
          label: d == today ? 'Today' : (d == yesterday ? 'Yesterday' : DateFormat(d.year == now.year ? 'MMM d' : 'MMM d, y').format(d)),
          netMinor: map[d]!.fold(0, (sum, e) {
            if (SearchEngine.classifyEntry(e) == EntryKindFilter.income) return sum + SearchEngine.primaryAmountMinor(e);
            final exp = SearchEngine.expenseShareMinor(e);
            return exp > 0 ? sum - exp : sum;
          }),
          items: map[d]!,
        ),
    ];
  }

  static IconData _walletIcon(String subtype) => switch (subtype.toLowerCase()) { 'bank' => Icons.account_balance_outlined, 'card' => Icons.credit_card_outlined, _ => Icons.account_balance_wallet_outlined };
}
