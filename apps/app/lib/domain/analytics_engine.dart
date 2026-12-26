/// Pure-Dart monthly, weekly, and last-month recap analytics over ledger entries.
library;

import 'models.dart';

/// Immutable summary of the last completed billing cycle with prior-cycle deltas.
class LastMonthRecap {
  LastMonthRecap({
    required this.periodLabel,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.netSavingsMinor,
    required this.entryCount,
    required List<({String category, int amountMinor, double sharePct})> topCategories,
    this.expenseDeltaPct,
    this.incomeDeltaPct,
    this.savingsRatePct,
    required List<int> dailySeriesMinor,
  })  : topCategories = List.unmodifiable(topCategories),
        dailySeriesMinor = List.unmodifiable(dailySeriesMinor);

  final String periodLabel;
  final int incomeMinor, expenseMinor, netSavingsMinor, entryCount;
  final List<({String category, int amountMinor, double sharePct})> topCategories;
  final double? expenseDeltaPct, incomeDeltaPct, savingsRatePct;
  final List<int> dailySeriesMinor;
}

/// Aggregates true income and expense flows, ignoring transfers and reversals.
abstract final class AnalyticsEngine {
  static const List<String> _shortMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// DST-safe half-open billing cycle bounds `[start, end)` containing [reference].
  /// Clamps [monthStartDay] safely for short months such as Feb 28/29.
  static ({DateTime start, DateTime end}) cycleBoundsFor(DateTime reference, int monthStartDay) {
    final anchor = _cycleAnchor(reference.year, reference.month, monthStartDay, reference.isUtc);
    if (reference.day >= anchor.day) {
      return (start: anchor, end: _cycleAnchor(reference.year, reference.month + 1, monthStartDay, reference.isUtc));
    }
    return (start: _cycleAnchor(reference.year, reference.month - 1, monthStartDay, reference.isUtc), end: anchor);
  }

  /// Computes a [MonthlyRollup] over the half-open interval `[cycleStart, cycleEnd)`.
  static MonthlyRollup computeMonthlyRollup(Iterable<JournalEntry> entries, DateTime cycleStart, DateTime cycleEnd) {
    final agg = _aggregateWindow(_activeEntries(entries), cycleStart, cycleEnd);
    final monthKey = '${cycleStart.year.toString().padLeft(4, '0')}-${cycleStart.month.toString().padLeft(2, '0')}';
    return MonthlyRollup(
      monthKey: monthKey,
      incomeMinor: agg.incomeMinor,
      expenseMinor: agg.expenseMinor,
      byCategoryMinor: agg.byCategoryMinor,
      entryCount: agg.entryCount,
    );
  }

  /// Computes income, expense, category totals, and 7 daily expense buckets
  /// starting at [weekStart]'s calendar date.
  static ({
    int incomeMinor,
    int expenseMinor,
    Map<String, int> byCategoryMinor,
    List<int> dailyExpenseMinor,
  }) computeWeeklySummary(Iterable<JournalEntry> entries, DateTime weekStart) {
    final startUtc = DateTime.utc(weekStart.year, weekStart.month, weekStart.day);
    var incomeMinor = 0, expenseMinor = 0;
    final byCategory = <String, int>{};
    final dailyExpense = List<int>.filled(7, 0);

    for (final entry in _activeEntries(entries)) {
      final at = weekStart.isUtc ? entry.occurredAt.toUtc() : entry.occurredAt.toLocal();
      final bucket = DateTime.utc(at.year, at.month, at.day).difference(startUtc).inDays;
      if (bucket < 0 || bucket >= 7) continue;
      final delta = _entryFlow(entry);
      if (!delta.counted) continue;
      incomeMinor += delta.incomeMinor;
      expenseMinor += delta.expenseMinor;
      dailyExpense[bucket] += delta.expenseMinor;
      for (final item in delta.byCategoryMinor.entries) {
        byCategory.update(item.key, (v) => v + item.value, ifAbsent: () => item.value);
      }
    }

    return (
      incomeMinor: incomeMinor,
      expenseMinor: expenseMinor,
      byCategoryMinor: byCategory,
      dailyExpenseMinor: List<int>.unmodifiable(dailyExpense),
    );
  }

  /// Computes last completed billing cycle recap and % deltas vs the cycle before it.
  static LastMonthRecap computeLastMonthRecap(
    Iterable<JournalEntry> entries, {
    DateTime? now,
    int monthStartDay = 1,
  }) {
    final ref = now ?? DateTime.now();
    final current = cycleBoundsFor(ref, monthStartDay);
    final lastStart = _cycleAnchor(current.start.year, current.start.month - 1, monthStartDay, ref.isUtc);
    final lastEnd = current.start;
    final priorStart = _cycleAnchor(current.start.year, current.start.month - 2, monthStartDay, ref.isUtc);

    final active = _activeEntries(entries).toList();
    final last = _aggregateWindow(active, lastStart, lastEnd, includeDaily: true);
    final prior = _aggregateWindow(active, priorStart, lastStart);
    final netSavings = last.incomeMinor - last.expenseMinor;

    final sortedCats = last.byCategoryMinor.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    final topCats = [
      for (final e in sortedCats.take(5))
        (
          category: e.key,
          amountMinor: e.value,
          sharePct: last.expenseMinor > 0 ? (e.value * 100.0 / last.expenseMinor) : 0.0,
        ),
    ];

    return LastMonthRecap(
      periodLabel: _periodLabel(lastStart, lastEnd, monthStartDay),
      incomeMinor: last.incomeMinor,
      expenseMinor: last.expenseMinor,
      netSavingsMinor: netSavings,
      entryCount: last.entryCount,
      topCategories: topCats,
      expenseDeltaPct: prior.expenseMinor > 0 ? (last.expenseMinor - prior.expenseMinor) * 100.0 / prior.expenseMinor : null,
      incomeDeltaPct: prior.incomeMinor > 0 ? (last.incomeMinor - prior.incomeMinor) * 100.0 / prior.incomeMinor : null,
      savingsRatePct: last.incomeMinor > 0 ? (netSavings * 100.0 / last.incomeMinor) : null,
      dailySeriesMinor: last.dailyExpenseMinor,
    );
  }

  /// Returns the last [months] billing cycles chronologically (oldest first, current last).
  static List<({String label, int incomeMinor, int expenseMinor})> computeMonthlyTrend(
    Iterable<JournalEntry> entries, {
    DateTime? now,
    int monthStartDay = 1,
    int months = 6,
  }) {
    if (months <= 0) return const [];
    final ref = now ?? DateTime.now();
    final current = cycleBoundsFor(ref, monthStartDay);
    final active = _activeEntries(entries).toList();
    return List.unmodifiable([
      for (var back = months - 1; back >= 0; back--)
        () {
          final start = _cycleAnchor(current.start.year, current.start.month - back, monthStartDay, ref.isUtc);
          final end = _cycleAnchor(current.start.year, current.start.month - back + 1, monthStartDay, ref.isUtc);
          final agg = _aggregateWindow(active, start, end);
          return (label: _shortMonths[start.month - 1], incomeMinor: agg.incomeMinor, expenseMinor: agg.expenseMinor);
        }(),
    ]);
  }

  static DateTime _cycleAnchor(int year, int month, int monthStartDay, bool isUtc) {
    final norm = DateTime.utc(year, month, 1);
    final maxDay = DateTime.utc(norm.year, norm.month + 1, 0).day;
    final day = monthStartDay.clamp(1, 31).clamp(1, maxDay);
    return isUtc ? DateTime.utc(norm.year, norm.month, day) : DateTime(norm.year, norm.month, day);
  }

  static String _periodLabel(DateTime start, DateTime end, int monthStartDay) {
    if (monthStartDay.clamp(1, 31) == 1) return '${_shortMonths[start.month - 1]} ${start.year}';
    final endInc = DateTime.utc(end.year, end.month, end.day - 1);
    return '${_shortMonths[start.month - 1]} ${start.day} – ${_shortMonths[endInc.month - 1]} ${endInc.day}';
  }

  static ({
    int incomeMinor,
    int expenseMinor,
    int entryCount,
    Map<String, int> byCategoryMinor,
    List<int> dailyExpenseMinor,
  }) _aggregateWindow(Iterable<JournalEntry> activeEntries, DateTime start, DateTime end, {bool includeDaily = false}) {
    final startUtc = DateTime.utc(start.year, start.month, start.day);
    final totalDays = includeDaily ? DateTime.utc(end.year, end.month, end.day).difference(startUtc).inDays.clamp(0, 366) : 0;
    final daily = includeDaily ? List<int>.filled(totalDays, 0) : const <int>[];
    var incomeMinor = 0, expenseMinor = 0, entryCount = 0;
    final byCategory = <String, int>{};

    for (final entry in activeEntries) {
      final at = start.isUtc ? entry.occurredAt.toUtc() : entry.occurredAt.toLocal();
      if (at.isBefore(start) || !at.isBefore(end)) continue;
      final delta = _entryFlow(entry);
      if (!delta.counted) continue;
      incomeMinor += delta.incomeMinor;
      expenseMinor += delta.expenseMinor;
      entryCount += 1;
      if (includeDaily && totalDays > 0) {
        final bucket = DateTime.utc(at.year, at.month, at.day).difference(startUtc).inDays;
        if (bucket >= 0 && bucket < totalDays) daily[bucket] += delta.expenseMinor;
      }
      for (final item in delta.byCategoryMinor.entries) {
        byCategory.update(item.key, (v) => v + item.value, ifAbsent: () => item.value);
      }
    }

    return (
      incomeMinor: incomeMinor,
      expenseMinor: expenseMinor,
      entryCount: entryCount,
      byCategoryMinor: byCategory,
      dailyExpenseMinor: daily,
    );
  }

  /// Filters out voided entries, reversal entries, and any entry they reverse.
  static Iterable<JournalEntry> _activeEntries(Iterable<JournalEntry> entries) {
    final list = entries is List<JournalEntry> ? entries : entries.toList();
    final reversedIds = {for (final e in list) if (e.isReversal) e.reversesEntryId!};
    return list.where((e) => e.status != EntryStatus.voided && !e.isReversal && !reversedIds.contains(e.id));
  }

  static ({bool counted, int incomeMinor, int expenseMinor, Map<String, int> byCategoryMinor}) _entryFlow(JournalEntry entry) {
    var incomeMinor = 0, expenseMinor = 0, counted = false;
    final byCategory = <String, int>{};
    for (final posting in entry.postings) {
      if (posting.accountClass == AccountClass.expense) {
        counted = true;
        expenseMinor += posting.baseAmountMinor;
        final label = entry.category.trim().isNotEmpty ? entry.category.trim() : posting.accountId;
        byCategory.update(label, (v) => v + posting.baseAmountMinor, ifAbsent: () => posting.baseAmountMinor);
      } else if (posting.accountClass == AccountClass.income) {
        counted = true;
        incomeMinor += -posting.baseAmountMinor;
      }
    }
    return (counted: counted, incomeMinor: incomeMinor, expenseMinor: expenseMinor, byCategoryMinor: byCategory);
  }
}
