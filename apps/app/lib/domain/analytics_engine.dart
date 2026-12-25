/// Pure-Dart monthly and weekly cashflow analytics over ledger entries.
library;

import 'models.dart';

/// Aggregates true income and expense flows, ignoring transfers and reversals.
abstract final class AnalyticsEngine {
  /// Computes a [MonthlyRollup] over the half-open interval `[cycleStart, cycleEnd)`.
  static MonthlyRollup computeMonthlyRollup(
    Iterable<JournalEntry> entries,
    DateTime cycleStart,
    DateTime cycleEnd,
  ) {
    var incomeMinor = 0;
    var expenseMinor = 0;
    var entryCount = 0;
    final byCategory = <String, int>{};

    for (final entry in _activeEntries(entries)) {
      final at = cycleStart.isUtc ? entry.occurredAt.toUtc() : entry.occurredAt.toLocal();
      if (at.isBefore(cycleStart) || !at.isBefore(cycleEnd)) continue;

      final delta = _entryFlow(entry);
      if (!delta.counted) continue;
      incomeMinor += delta.incomeMinor;
      expenseMinor += delta.expenseMinor;
      entryCount += 1;
      for (final item in delta.byCategoryMinor.entries) {
        byCategory.update(item.key, (v) => v + item.value, ifAbsent: () => item.value);
      }
    }

    final monthKey =
        '${cycleStart.year.toString().padLeft(4, '0')}-${cycleStart.month.toString().padLeft(2, '0')}';
    return MonthlyRollup(
      monthKey: monthKey,
      incomeMinor: incomeMinor,
      expenseMinor: expenseMinor,
      byCategoryMinor: byCategory,
      entryCount: entryCount,
    );
  }

  /// Computes income, expense, category totals, and 7 daily expense buckets
  /// starting at [weekStart]'s calendar date.
  static ({
    int incomeMinor,
    int expenseMinor,
    Map<String, int> byCategoryMinor,
    List<int> dailyExpenseMinor,
  }) computeWeeklySummary(
    Iterable<JournalEntry> entries,
    DateTime weekStart,
  ) {
    final startUtcDate = DateTime.utc(weekStart.year, weekStart.month, weekStart.day);
    var incomeMinor = 0;
    var expenseMinor = 0;
    final byCategory = <String, int>{};
    final dailyExpense = List<int>.filled(7, 0);

    for (final entry in _activeEntries(entries)) {
      final at = weekStart.isUtc ? entry.occurredAt.toUtc() : entry.occurredAt.toLocal();
      final bucket = DateTime.utc(at.year, at.month, at.day).difference(startUtcDate).inDays;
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

  /// Filters out voided entries, reversal entries, and any entry they reverse.
  static Iterable<JournalEntry> _activeEntries(Iterable<JournalEntry> entries) {
    final list = entries is List<JournalEntry> ? entries : entries.toList();
    final reversedIds = {
      for (final entry in list)
        if (entry.isReversal) entry.reversesEntryId!,
    };
    return list.where(
      (entry) =>
          entry.status != EntryStatus.voided &&
          !entry.isReversal &&
          !reversedIds.contains(entry.id),
    );
  }

  static ({
    bool counted,
    int incomeMinor,
    int expenseMinor,
    Map<String, int> byCategoryMinor,
  }) _entryFlow(JournalEntry entry) {
    var incomeMinor = 0;
    var expenseMinor = 0;
    var counted = false;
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

    return (
      counted: counted,
      incomeMinor: incomeMinor,
      expenseMinor: expenseMinor,
      byCategoryMinor: byCategory,
    );
  }
}
