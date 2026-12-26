/// Fold × Saldo° Profile & Analytics hub with Net Worth, Charts, and Last Month Recap.
library;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/local_store.dart';
import '../../data/services/notification_service.dart';
import '../../domain/accounting_engine.dart';
import '../../domain/analytics_engine.dart';
import '../../domain/models.dart';
import '../../domain/search_engine.dart';
import '../../state/app_scope.dart';
import '../../state/auth_controller.dart';
import '../../state/ledger_controller.dart';
import '../../state/state_models.dart';
import '../home/entry_sheets.dart';
import 'analytics_charts.dart';
import 'settings_screen.dart';

/// Profile tab combining identity/sync header, net worth, interactive analytics, and recap.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.notificationService, this.httpClient, this.localStore, this.nowOverride});

  final NotificationService? notificationService;
  final http.Client? httpClient;
  final LocalStore? localStore;
  final DateTime? nowOverride;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _rangeTab = 0; // 0 = Weekly, 1 = Monthly, 2 = Custom
  DateTimeRange? _customRange;

  DateTime get _now => widget.nowOverride ?? DateTime.now();

  DateTimeRange _resolvedCustomRange(DateTime now) {
    if (_customRange != null) return _customRange!;
    final end = DateTime(now.year, now.month, now.day);
    return DateTimeRange(start: DateTime(end.year, end.month, end.day - 29), end: end);
  }

  Future<void> _pickCustomRange() async {
    final now = _now;
    final picked = await showDateRangePicker(
      context: context, firstDate: DateTime(2020), lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _resolvedCustomRange(now),
      builder: (_, child) => Theme(data: SaldoV3Theme.light(), child: child ?? const SizedBox.shrink()),
    );
    if (picked != null && mounted) setState(() => _customRange = picked);
  }

  void _openSettings() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(notificationService: widget.notificationService, httpClient: widget.httpClient, localStore: widget.localStore),
      ));

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.authOf(context), ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([auth, ledger, people]),
        builder: (ctx, _) {
          final st = ledger.state, ccy = st.currency, now = _now;
          final entries = mergedLedgerEntries(st, people.state);
          final summary = _safeSummary(st, people.state);
          final recap = AnalyticsEngine.computeLastMonthRecap(entries, now: now, monthStartDay: st.monthStartDay);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                children: [
                  _buildIdentityCard(ctx, auth, ledger), const SizedBox(height: 14),
                  _buildNetWorthCard(summary, ccy), const SizedBox(height: 14),
                  _buildAnalyticsCard(st, entries, now, ccy), const SizedBox(height: 14),
                  _buildRecapCard(recap, ccy),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildIdentityCard(BuildContext context, AuthController auth, LedgerController ledger) {
    final a = auth.state, l = ledger.state;
    final name = a.displayName.trim().isEmpty ? 'Guest' : a.displayName.trim();
    final syncDot = l.isSyncing || l.pendingSyncCount > 0 ? SaldoColors.amber : SaldoColors.emerald;
    final syncLabel = l.isSyncing ? 'Syncing' : (l.pendingSyncCount > 0 ? '${l.pendingSyncCount} pending' : 'Synced');

    return SaldoCard(
      padding: const EdgeInsets.all(18),
      child: Row(children: [
        ExcludeSemantics(
          child: Container(
            width: 48, height: 48, alignment: Alignment.center, padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(color: SaldoColors.emeraldSoft, shape: BoxShape.circle),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(_monogram(name, a.email), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: SaldoColors.emerald))),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (a.isGuest)
              _badge('Offline Guest', bg: SaldoColors.surfaceMuted, fg: SaldoColors.inkMuted)
            else
              Text(a.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: SaldoColors.inkMuted)),
            SaldoPressable(
              excludeSemantics: true, semanticLabel: 'Sync status: $syncLabel. Sync now', onTap: ledger.flushPendingSync,
              child: Center(
                widthFactor: 1,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(999), border: Border.all(color: SaldoColors.hairline)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: syncDot, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(syncLabel, style: SaldoText.numeral(const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
                  ]),
                ),
              ),
            ),
          ]),
        ])),
        const SizedBox(width: 8),
        SaldoPressable(
          semanticLabel: 'Settings', excludeSemantics: true, onTap: _openSettings,
          child: Container(
            width: 44, height: 44,
            decoration: const BoxDecoration(color: SaldoColors.surfaceMuted, shape: BoxShape.circle),
            child: const Icon(Icons.settings_outlined, size: 20, color: SaldoColors.ink),
          ),
        ),
      ]),
    );
  }

  Widget _buildNetWorthCard(({int availableMinor, int receivablesMinor, int payablesMinor, int netWorthMinor, bool hasOtherCurrencies}) s, String ccy) => SaldoCard(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Net worth', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
          const SizedBox(height: 6),
          Text(Money.formatCompactMinor(s.netWorthMinor, currency: ccy), style: SaldoText.numeral(const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.9, color: SaldoColors.ink))),
          if (s.hasOtherCurrencies) ...[
            const SizedBox(height: 4),
            Text('Showing $ccy balances only', style: const TextStyle(fontSize: 12, color: SaldoColors.inkMuted)),
          ],
          const SizedBox(height: 16), const Divider(height: 1), const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _miniStat('Wallets', Money.formatCompactMinor(s.availableMinor, currency: ccy), SaldoColors.ink)),
            const SizedBox(width: 8),
            Expanded(child: _miniStat('Owed to you', Money.formatCompactMinor(s.receivablesMinor, currency: ccy), s.receivablesMinor > 0 ? SaldoColors.emerald : SaldoColors.inkMuted)),
            const SizedBox(width: 8),
            Expanded(child: _miniStat('You owe', Money.formatCompactMinor(s.payablesMinor, currency: ccy), s.payablesMinor > 0 ? SaldoColors.terracotta : SaldoColors.inkMuted)),
          ]),
        ]),
      );

  Widget _buildAnalyticsCard(LedgerViewState st, List<JournalEntry> entries, DateTime now, String ccy) {
    final wkBounds = SearchEngine.weekBounds(now, weekStartDay: st.weekStartDay);
    final weekly = AnalyticsEngine.computeWeeklySummary(entries, wkBounds.start);
    final monthlyBounds = AnalyticsEngine.cycleBoundsFor(now, st.monthStartDay);
    final currentRollup = AnalyticsEngine.computeMonthlyRollup(entries, monthlyBounds.start, monthlyBounds.end);
    final monthlyTrend = AnalyticsEngine.computeMonthlyTrend(entries, now: now, monthStartDay: st.monthStartDay, months: 6);

    final custom = _resolvedCustomRange(now);
    final customStart = DateTime(custom.start.year, custom.start.month, custom.start.day);
    final customEndExcl = DateTime(custom.end.year, custom.end.month, custom.end.day + 1);
    final customRollup = AnalyticsEngine.computeMonthlyRollup(entries, customStart, customEndExcl);

    final wkEndInc = DateTime(wkBounds.end.year, wkBounds.end.month, wkBounds.end.day - 1);
    final rangeCaption = _rangeTab == 0
        ? '${DateFormat('MMM d').format(wkBounds.start)} – ${DateFormat('MMM d').format(wkEndInc)}'
        : (_rangeTab == 1 ? '6-month trend' : '${DateFormat('MMM d').format(custom.start)} – ${DateFormat('MMM d').format(custom.end)}');
    final inMinor = _rangeTab == 0 ? weekly.incomeMinor : (_rangeTab == 1 ? currentRollup.incomeMinor : customRollup.incomeMinor);
    final outMinor = _rangeTab == 0 ? weekly.expenseMinor : (_rangeTab == 1 ? currentRollup.expenseMinor : customRollup.expenseMinor);
    final categories = _rangeTab == 0 ? weekly.byCategoryMinor : (_rangeTab == 1 ? currentRollup.byCategoryMinor : customRollup.byCategoryMinor);
    final netMinor = inMinor - outMinor;

    return SaldoCard(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('Analytics', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SaldoColors.ink))),
          Text(rangeCaption, style: SaldoText.numeral(const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: SaldoColors.inkMuted))),
        ]),
        const SizedBox(height: 12),
        SaldoSlidingTabs(labels: const ['Weekly', 'Monthly', 'Custom'], selectedIndex: _rangeTab, onChanged: (i) => setState(() => _rangeTab = i)),
        if (_rangeTab == 2) ...[
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: saldoPill(rangeCaption, active: true, icon: Icons.date_range_outlined, onTap: _pickCustomRange)),
        ],
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: _miniStat('In', '+${Money.formatCompactMinor(inMinor, currency: ccy)}', SaldoColors.emerald)),
          const SizedBox(width: 8),
          Expanded(child: _miniStat('Out', '-${Money.formatCompactMinor(outMinor, currency: ccy)}', SaldoColors.terracotta)),
          const SizedBox(width: 8),
          Expanded(child: _miniStat('Net', Money.formatCompactMinor(netMinor, currency: ccy, signed: true), netMinor >= 0 ? SaldoColors.ink : SaldoColors.terracotta)),
        ]),
        const SizedBox(height: 16),
        if (_rangeTab == 0)
          WeeklyBarChart(dailyExpenseMinor: weekly.dailyExpenseMinor, currency: ccy, weekStartDay: st.weekStartDay)
        else
          MonthlyCashflowChart(months: _rangeTab == 1 ? monthlyTrend : _rangeMonths(entries, customStart, customEndExcl), currency: ccy),
        const SizedBox(height: 16), const Divider(height: 1), const SizedBox(height: 14),
        const Text('Top categories', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
        const SizedBox(height: 10),
        CategoryBreakdownBars(byCategoryMinor: categories, currency: ccy),
      ]),
    );
  }

  Widget _buildRecapCard(LastMonthRecap recap, String ccy) {
    final delta = recap.expenseDeltaPct, spentLess = delta != null && delta <= 0;
    final topMap = {for (final c in recap.topCategories) c.category: c.amountMinor};
    return SaldoCard(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('Last month recap', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SaldoColors.ink))),
          _badge(recap.periodLabel, bg: SaldoColors.surfaceMuted, fg: SaldoColors.ink),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (delta != null)
            _badge('${delta > 0 ? '+' : ''}${delta.round()}% vs prior', bg: spentLess ? SaldoColors.emeraldSoft : SaldoColors.terracottaSoft, fg: spentLess ? SaldoColors.emerald : SaldoColors.terracotta),
          if (recap.savingsRatePct != null) _badge('${recap.savingsRatePct!.round()}% saved', bg: SaldoColors.surfaceMuted, fg: SaldoColors.ink),
          Text('${recap.entryCount} ${recap.entryCount == 1 ? 'entry' : 'entries'}', style: SaldoText.numeral(const TextStyle(fontSize: 12, color: SaldoColors.inkMuted))),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _miniStat('Total spent', Money.formatCompactMinor(recap.expenseMinor, currency: ccy), SaldoColors.terracotta)),
          const SizedBox(width: 8),
          Expanded(child: _miniStat('Income', Money.formatCompactMinor(recap.incomeMinor, currency: ccy), SaldoColors.emerald)),
          const SizedBox(width: 8),
          Expanded(child: _miniStat('Net saved', Money.formatCompactMinor(recap.netSavingsMinor, currency: ccy, signed: true), recap.netSavingsMinor >= 0 ? SaldoColors.emerald : SaldoColors.terracotta)),
        ]),
        const SizedBox(height: 14), const Divider(height: 1), const SizedBox(height: 12),
        CategoryBreakdownBars(byCategoryMinor: topMap, currency: ccy, maxItems: 5, emptyMessage: 'No spending recorded last month'),
      ]),
    );
  }

  Widget _badge(String text, {required Color bg, required Color fg}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: SaldoText.numeral(TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg))),
      );

  Widget _miniStat(String label, String value, Color color) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: SaldoColors.inkMuted)),
        const SizedBox(height: 3),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: SaldoText.numeral(TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: color))),
      ]);

  static ({int availableMinor, int receivablesMinor, int payablesMinor, int netWorthMinor, bool hasOtherCurrencies}) _safeSummary(LedgerViewState st, PeopleState people) {
    final ccy = st.currency.trim().toUpperCase();
    final hasOther = st.accounts.any((a) => a.currency.trim().toUpperCase() != ccy) || people.contacts.any((c) => c.currency.trim().toUpperCase() != ccy);
    final s = AccountingEngine.computeSummary(
      accounts: hasOther ? st.accounts.where((a) => a.currency.trim().toUpperCase() == ccy) : st.accounts,
      counterparties: hasOther ? people.contacts.where((c) => c.currency.trim().toUpperCase() == ccy) : people.contacts,
      baseCurrency: ccy,
    );
    return (availableMinor: s.availableMinor, receivablesMinor: s.receivablesMinor, payablesMinor: s.payablesMinor, netWorthMinor: s.netWorthMinor, hasOtherCurrencies: hasOther);
  }

  static List<({String label, int incomeMinor, int expenseMinor})> _rangeMonths(List<JournalEntry> entries, DateTime start, DateTime endExcl) {
    if (!start.isBefore(endExcl)) return const [];
    const names = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final endInc = DateTime(endExcl.year, endExcl.month, endExcl.day - 1);
    final totalMonths = (endInc.year - start.year) * 12 + (endInc.month - start.month) + 1;
    final out = <({String label, int incomeMinor, int expenseMinor})>[];
    if (totalMonths <= 12) {
      final multiYear = start.year != endInc.year;
      for (var c = DateTime(start.year, start.month, 1); c.isBefore(endExcl); c = DateTime(c.year, c.month + 1, 1)) {
        final next = DateTime(c.year, c.month + 1, 1);
        final r = AnalyticsEngine.computeMonthlyRollup(entries, c.isBefore(start) ? start : c, next.isAfter(endExcl) ? endExcl : next);
        final yr = (c.year % 100).toString().padLeft(2, '0');
        out.add((label: multiYear ? '${names[c.month - 1]} $yr' : names[c.month - 1], incomeMinor: r.incomeMinor, expenseMinor: r.expenseMinor));
      }
    } else if (totalMonths <= 36) {
      final startQ = ((start.month - 1) ~/ 3) * 3 + 1;
      for (var c = DateTime(start.year, startQ, 1); c.isBefore(endExcl); c = DateTime(c.year, c.month + 3, 1)) {
        final next = DateTime(c.year, c.month + 3, 1);
        final r = AnalyticsEngine.computeMonthlyRollup(entries, c.isBefore(start) ? start : c, next.isAfter(endExcl) ? endExcl : next);
        final q = ((c.month - 1) ~/ 3) + 1, yr = (c.year % 100).toString().padLeft(2, '0');
        out.add((label: 'Q$q $yr', incomeMinor: r.incomeMinor, expenseMinor: r.expenseMinor));
      }
    } else {
      for (var y = start.year; DateTime(y, 1, 1).isBefore(endExcl); y++) {
        final c = DateTime(y, 1, 1), next = DateTime(y + 1, 1, 1);
        final r = AnalyticsEngine.computeMonthlyRollup(entries, c.isBefore(start) ? start : c, next.isAfter(endExcl) ? endExcl : next);
        out.add((label: '$y', incomeMinor: r.incomeMinor, expenseMinor: r.expenseMinor));
      }
    }
    return out;
  }

  static String _monogram(String name, String email) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    if (parts.isNotEmpty) return parts[0][0].toUpperCase();
    return email.trim().isNotEmpty ? email.trim()[0].toUpperCase() : 'G';
  }
}
