/// Pure-Dart full-database search, natural date parsing, and structured filtering.
library;

import '../core/money.dart';
import 'models.dart';

/// User-facing transaction filter category.
enum EntryKindFilter { all, expense, income, transfer, split, tab }

/// Structured query and facet filter for the ledger and related entities.
class LedgerFilter {
  const LedgerFilter({
    this.query = '', this.walletId, this.category, this.kind = EntryKindFilter.all,
    this.startDate, this.endDate, this.minMinor, this.maxMinor,
  });

  final String query;
  final String? walletId, category;
  final EntryKindFilter kind;
  final DateTime? startDate, endDate;
  final int? minMinor, maxMinor;

  bool get isEmpty =>
      query.trim().isEmpty && walletId == null && category == null &&
      kind == EntryKindFilter.all && startDate == null && endDate == null &&
      minMinor == null && maxMinor == null;

  LedgerFilter copyWith({
    String? query, String? walletId, bool clearWallet = false,
    String? category, bool clearCategory = false, EntryKindFilter? kind,
    DateTime? startDate, bool clearStartDate = false, DateTime? endDate, bool clearEndDate = false,
    int? minMinor, bool clearMin = false, int? maxMinor, bool clearMax = false,
  }) => LedgerFilter(
        query: query ?? this.query,
        walletId: clearWallet ? null : (walletId ?? this.walletId),
        category: clearCategory ? null : (category ?? this.category),
        kind: kind ?? this.kind,
        startDate: clearStartDate ? null : (startDate ?? this.startDate),
        endDate: clearEndDate ? null : (endDate ?? this.endDate),
        minMinor: clearMin ? null : (minMinor ?? this.minMinor),
        maxMinor: clearMax ? null : (maxMinor ?? this.maxMinor),
      );
}

/// Instant search hits across entries, wallets, contacts, groups, budgets, and plans.
class SearchResults {
  const SearchResults({
    required this.entries, required this.wallets, required this.contacts,
    required this.groups, required this.budgets, required this.subscriptions,
    required this.matchedExpenseMinor, required this.matchedIncomeMinor,
    this.activeMonthLabel,
  });

  final List<JournalEntry> entries;
  final List<LedgerAccount> wallets;
  final List<Counterparty> contacts;
  final List<SharedGroup> groups;
  final List<BudgetLimit> budgets;
  final List<RecurringPlan> subscriptions;
  final int matchedExpenseMinor, matchedIncomeMinor;
  final String? activeMonthLabel;

  bool get isEmpty => entries.isEmpty && wallets.isEmpty && contacts.isEmpty && groups.isEmpty && budgets.isEmpty && subscriptions.isEmpty;
}

/// Pure-Dart in-memory search engine with natural date and amount operators.
abstract final class SearchEngine {
  static const List<String> _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const Map<String, int> _monthMap = {
    'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3, 'apr': 4, 'april': 4,
    'may': 5, 'jun': 6, 'june': 6, 'jul': 7, 'july': 7, 'aug': 8, 'august': 8,
    'sep': 9, 'sept': 9, 'september': 9, 'oct': 10, 'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
  };
  static final RegExp _relativeRe = RegExp(r'\b(?:(?:in|for|from)\s+)?(today|yesterday|this\s+week|last\s+week|this\s+month|last\s+month)\b', caseSensitive: false);
  static final RegExp _monthRe = RegExp(r'\b(?:(?:in|for|from)\s+)?(january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sept|sep|october|oct|november|nov|december|dec)(?:\s+(20\d{2}))?\b', caseSensitive: false);
  static final RegExp _amtOpRe = RegExp(r'(>=|<=|>|<)\s*([\d,]+(?:\.\d+)?)');

  /// Classifies [e] into its user-facing transaction type.
  static EntryKindFilter classifyEntry(JournalEntry e) {
    if (e.groupId != null && e.groupId!.isNotEmpty) return EntryKindFilter.split;
    if (e.sharedTabId != null && e.sharedTabId!.isNotEmpty) return EntryKindFilter.tab;
    if (e.postings.any((p) => p.accountClass == AccountClass.expense)) return EntryKindFilter.expense;
    if (e.postings.any((p) => p.accountClass == AccountClass.income)) return EntryKindFilter.income;
    return EntryKindFilter.transfer;
  }

  /// Returns the user-facing positive magnitude of [e] in minor units.
  static int primaryAmountMinor(JournalEntry e) {
    if (e.groupId != null && e.groupId!.isNotEmpty) {
      final walletOut = e.postings
          .where((p) => (p.accountClass == AccountClass.asset || p.accountClass == AccountClass.liability) && p.amountMinor < 0)
          .fold(0, (s, p) => s - p.amountMinor);
      if (walletOut > 0) return walletOut;
    }
    final exp = e.postings.where((p) => p.accountClass == AccountClass.expense).fold(0, (s, p) => s + p.amountMinor.abs());
    if (exp > 0) return exp;
    final inc = e.postings.where((p) => p.accountClass == AccountClass.income).fold(0, (s, p) => s + p.amountMinor.abs());
    if (inc > 0) return inc;
    final pos = e.postings.where((p) => p.amountMinor > 0).fold(0, (s, p) => s + p.amountMinor);
    return pos > 0 ? pos : e.postings.fold(0, (m, p) => p.amountMinor.abs() > m ? p.amountMinor.abs() : m);
  }

  /// Returns the sum of personal expense legs in [e] (base minor units).
  static int expenseShareMinor(JournalEntry e) => e.postings
      .where((p) => p.accountClass == AccountClass.expense)
      .fold(0, (s, p) => s + p.baseAmountMinor);

  /// Half-open calendar week bounds `[start, end)` respecting [weekStartDay] without DST drift.
  static ({DateTime start, DateTime end}) weekBounds(DateTime ref, {String weekStartDay = 'Monday'}) {
    DateTime day(int y, int m, int d) => ref.isUtc ? DateTime.utc(y, m, d) : DateTime(y, m, d);
    final isSunday = weekStartDay.trim().toLowerCase() == 'sunday';
    final offset = isSunday ? (ref.weekday % 7) : (ref.weekday - 1);
    final start = day(ref.year, ref.month, ref.day - offset);
    return (start: start, end: day(start.year, start.month, start.day + 7));
  }

  /// Extracts a natural date window `[start, end)` and strips it from [raw].
  static ({DateTime start, DateTime end, String label, String residualQuery})? parseDateQuery(
    String raw, {DateTime? now, int monthStartDay = 1, String weekStartDay = 'Monday',
  }) {
    final ref = now ?? DateTime.now();
    DateTime day(int y, int m, int d) => ref.isUtc ? DateTime.utc(y, m, d) : DateTime(y, m, d);
    String strip(RegExpMatch m) =>
        '${raw.substring(0, m.start)} ${raw.substring(m.end)}'.replaceAll(RegExp(r'\s+'), ' ').trim();

    final rel = _relativeRe.firstMatch(raw);
    if (rel != null) {
      final phrase = rel.group(1)!.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final today = day(ref.year, ref.month, ref.day);
      final wk = weekBounds(ref, weekStartDay: weekStartDay);
      final cycleDay = monthStartDay.clamp(1, 28);
      final thisM = ref.day >= cycleDay ? day(ref.year, ref.month, cycleDay) : day(ref.year, ref.month - 1, cycleDay);
      final nextM = day(thisM.year, thisM.month + 1, cycleDay);
      final prevM = day(thisM.year, thisM.month - 1, cycleDay);
      return switch (phrase) {
        'today' => (start: today, end: day(ref.year, ref.month, ref.day + 1), label: 'Today', residualQuery: strip(rel)),
        'yesterday' => (start: day(ref.year, ref.month, ref.day - 1), end: today, label: 'Yesterday', residualQuery: strip(rel)),
        'this week' => (start: wk.start, end: wk.end, label: 'This week', residualQuery: strip(rel)),
        'last week' => (start: day(wk.start.year, wk.start.month, wk.start.day - 7), end: wk.start, label: 'Last week', residualQuery: strip(rel)),
        'this month' => (start: thisM, end: nextM, label: '${_months[thisM.month - 1]} ${thisM.year}', residualQuery: strip(rel)),
        _ => (start: prevM, end: thisM, label: '${_months[prevM.month - 1]} ${prevM.year}', residualQuery: strip(rel)),
      };
    }

    final mon = _monthRe.firstMatch(raw);
    if (mon == null) return null;
    final month = _monthMap[mon.group(1)!.toLowerCase()]!;
    final year = (mon.group(2) == null ? null : int.tryParse(mon.group(2)!)) ?? (month <= ref.month ? ref.year : ref.year - 1);
    return (start: day(year, month, 1), end: day(year, month + 1, 1), label: '${_months[month - 1]} $year', residualQuery: strip(mon));
  }

  /// Searches across active entries and all companion ledger entities.
  static SearchResults search({
    required List<JournalEntry> entries, required List<LedgerAccount> wallets,
    required List<Counterparty> contacts, required List<SharedGroup> groups,
    required List<BudgetLimit> budgets, required List<RecurringPlan> subscriptions,
    required LedgerFilter filter, DateTime? now, int monthStartDay = 1, String weekStartDay = 'Monday',
  }) {
    final ccy = wallets.isNotEmpty ? wallets.first.currency : 'PKR';
    var residual = filter.query.trim();
    DateTime? effStart = filter.startDate, effEnd = filter.endDate;
    String? monthLabel;
    var endExclusive = false;

    if (effStart == null && effEnd == null && residual.isNotEmpty) {
      final parsed = parseDateQuery(residual, now: now, monthStartDay: monthStartDay, weekStartDay: weekStartDay);
      if (parsed != null) {
        effStart = parsed.start; effEnd = parsed.end; monthLabel = parsed.label;
        residual = parsed.residualQuery; endExclusive = true;
      }
    } else if (effEnd != null && effEnd.hour == 0 && effEnd.minute == 0 && effEnd.second == 0 && effEnd.millisecond == 0) {
      if (effStart != null && effStart == effEnd) {
        effEnd = effEnd.isUtc ? DateTime.utc(effEnd.year, effEnd.month, effEnd.day + 1) : DateTime(effEnd.year, effEnd.month, effEnd.day + 1);
      }
      endExclusive = true;
    }

    int? opMin, opMax;
    var minStrict = false, maxStrict = false;
    final cleanedQuery = residual.replaceAllMapped(_amtOpRe, (m) {
      final parsed = Money.parseToMinor(m.group(2)!, currency: ccy);
      if (parsed != null) {
        switch (m.group(1)!) {
          case '>': opMin = parsed; minStrict = true;
          case '>=': opMin = parsed; minStrict = false;
          case '<': opMax = parsed; maxStrict = true;
          case '<=': opMax = parsed; maxStrict = false;
        }
      }
      return ' ';
    });
    final tokens = cleanedQuery.toLowerCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

    final reversedIds = {for (final e in entries) if (e.isReversal) e.reversesEntryId!};
    final walletById = {for (final w in wallets) w.id: w};
    final contactById = {for (final c in contacts) c.id: c};
    final groupById = {for (final g in groups) g.id: g};
    final catFilter = filter.category?.trim().toLowerCase();

    final matchedEntries = <JournalEntry>[];
    var expTotal = 0, incTotal = 0;

    for (final e in entries) {
      if (e.status == EntryStatus.voided || e.isReversal || reversedIds.contains(e.id)) continue;
      if (filter.kind != EntryKindFilter.all && classifyEntry(e) != filter.kind) continue;
      if (filter.walletId != null && !e.postings.any((p) => p.accountId == filter.walletId)) continue;
      if (catFilter != null && catFilter.isNotEmpty && e.category.trim().toLowerCase() != catFilter) continue;

      if (effStart != null || effEnd != null) {
        final at = (effStart ?? effEnd)!.isUtc ? e.occurredAt.toUtc() : e.occurredAt.toLocal();
        if (effStart != null && at.isBefore(effStart)) continue;
        if (effEnd != null && (endExclusive ? !at.isBefore(effEnd) : at.isAfter(effEnd))) continue;
      }

      final amt = primaryAmountMinor(e);
      if (filter.minMinor != null && amt < filter.minMinor!) continue;
      if (filter.maxMinor != null && amt > filter.maxMinor!) continue;
      if (opMin != null && (minStrict ? amt <= opMin! : amt < opMin!)) continue;
      if (opMax != null && (maxStrict ? amt >= opMax! : amt > opMax!)) continue;
      if (tokens.isNotEmpty && !_matchesTokens(_entryHaystack(e, amt, ccy, walletById, contactById, groupById), tokens)) continue;

      matchedEntries.add(e);
      for (final p in e.postings) {
        if (p.accountClass == AccountClass.expense) expTotal += p.baseAmountMinor;
        if (p.accountClass == AccountClass.income) incTotal += -p.baseAmountMinor;
      }
    }
    matchedEntries.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

    return SearchResults(
      entries: List.unmodifiable(matchedEntries),
      wallets: tokens.isEmpty ? const [] : List.unmodifiable(wallets.where((w) => _matchesTokens('${w.name} ${w.subtype} ${w.currency}', tokens))),
      contacts: tokens.isEmpty ? const [] : List.unmodifiable(contacts.where((c) => _matchesTokens('${c.name} ${c.note} ${c.currency}', tokens))),
      groups: tokens.isEmpty ? const [] : List.unmodifiable(groups.where((g) => _matchesTokens('${g.name} ${g.memberNames.values.join(' ')} ${g.currency}', tokens))),
      budgets: tokens.isEmpty ? const [] : List.unmodifiable(budgets.where((b) => _matchesTokens('${b.category} ${b.period} ${b.currency}', tokens))),
      subscriptions: tokens.isEmpty ? const [] : List.unmodifiable(subscriptions.where((s) => _matchesTokens('${s.name} ${s.category} ${s.currency}', tokens))),
      matchedExpenseMinor: expTotal, matchedIncomeMinor: incTotal, activeMonthLabel: monthLabel,
    );
  }

  static bool _matchesTokens(String haystack, List<String> tokens) {
    final lower = haystack.toLowerCase();
    return tokens.every(lower.contains);
  }

  static String _entryHaystack(
    JournalEntry e, int amt, String fallbackCcy,
    Map<String, LedgerAccount> wallets, Map<String, Counterparty> contacts, Map<String, SharedGroup> groups,
  ) {
    final ccy = e.postings.isNotEmpty ? e.postings.first.currency : fallbackCcy;
    final at = e.occurredAt.toUtc();
    final parts = <String>[
      e.memo, e.category, classifyEntry(e).name,
      Money.formatCompactMinor(amt, currency: ccy), (amt ~/ Money.minorScale(ccy)).toString(),
      '${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}',
      _months[at.month - 1],
    ];
    for (final p in e.postings) {
      final w = wallets[p.accountId];
      if (w != null) parts.add(w.name);
      final cp = contacts[p.counterpartyId ?? p.accountId.replaceFirst('person:', '')];
      if (cp != null) parts.add(cp.name);
    }
    final g = e.groupId == null ? null : groups[e.groupId];
    if (g != null) parts..add(g.name)..addAll(g.memberNames.values);
    return parts.join(' ');
  }
}
