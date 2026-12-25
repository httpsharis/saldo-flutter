import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/domain/accounting_engine.dart';
import 'package:saldo/domain/analytics_engine.dart';
import 'package:saldo/domain/models.dart';

void main() {
  group('AnalyticsEngine', () {
    test('monthly_rollup_ignores_transfers_and_settlements_and_voided_reversals', () {
      final cycleStart = DateTime.utc(2026, 12, 1);
      final cycleEnd = DateTime.utc(2027, 1, 1);

      final salary = AccountingEngine.buildIncome(
        id: 'i1',
        amountMinor: 5000000,
        currency: 'PKR',
        category: 'Salary',
        memo: 'Salary',
        occurredAt: DateTime.utc(2026, 12, 1, 9),
        walletId: 'bank',
      );
      final groceries = AccountingEngine.buildExpense(
        id: 'e1',
        amountMinor: 80000,
        currency: 'PKR',
        category: 'Groceries',
        memo: 'Groceries',
        occurredAt: DateTime.utc(2026, 12, 5, 18),
        walletId: 'cash',
      );
      final transfer = AccountingEngine.buildTransfer(
        id: 't1',
        amountMinor: 1000000,
        currency: 'PKR',
        fromWalletId: 'bank',
        toWalletId: 'cash',
        memo: 'ATM withdrawal',
        occurredAt: DateTime.utc(2026, 12, 6, 12),
      );
      final settlement = AccountingEngine.buildSettlement(
        id: 's1',
        counterpartyId: 'ali',
        amountMinor: 60000,
        currency: 'PKR',
        youPaidThem: true,
        walletId: 'bank',
        occurredAt: DateTime.utc(2026, 12, 7, 12),
      );
      final voidedOriginal = AccountingEngine.buildExpense(
        id: 'e_void',
        amountMinor: 250000,
        currency: 'PKR',
        category: 'Shopping',
        memo: 'Mistake',
        occurredAt: DateTime.utc(2026, 12, 8, 12),
        walletId: 'cash',
      );
      final reversal = AccountingEngine.buildReversal(
        id: 'e_rev',
        original: voidedOriginal,
        occurredAt: DateTime.utc(2026, 12, 8, 12, 5),
      );
      final directVoid = AccountingEngine.buildExpense(
        id: 'e_direct_void',
        amountMinor: 99000,
        currency: 'PKR',
        category: 'Food',
        memo: 'Voided alone',
        occurredAt: DateTime.utc(2026, 12, 9, 12),
        walletId: 'cash',
      ).copyWith(status: EntryStatus.voided);
      final outsideCycle = AccountingEngine.buildExpense(
        id: 'e_prev',
        amountMinor: 40000,
        currency: 'PKR',
        category: 'Food',
        memo: 'Last month',
        occurredAt: DateTime.utc(2026, 11, 30, 23, 59),
        walletId: 'cash',
      );

      final rollup = AnalyticsEngine.computeMonthlyRollup(
        [salary, groceries, transfer, settlement, voidedOriginal, reversal, directVoid, outsideCycle],
        cycleStart,
        cycleEnd,
      );

      expect(rollup.monthKey, '2026-12');
      expect(rollup.incomeMinor, 5000000);
      expect(rollup.expenseMinor, 80000);
      expect(rollup.netFlowMinor, 4920000);
      expect(rollup.byCategoryMinor, {'Groceries': 80000});
      expect(rollup.entryCount, 2);
    });

    test('weekly_summary_returns_7_daily_buckets_and_category_totals', () {
      final weekStart = DateTime.utc(2026, 12, 21); // Monday
      final entries = [
        AccountingEngine.buildExpense(
          id: 'd0',
          amountMinor: 50000,
          currency: 'PKR',
          category: 'Food',
          memo: 'Mon lunch',
          occurredAt: DateTime.utc(2026, 12, 21, 13),
          walletId: 'cash',
        ),
        AccountingEngine.buildExpense(
          id: 'd2a',
          amountMinor: 30000,
          currency: 'PKR',
          category: 'Food',
          memo: 'Wed coffee',
          occurredAt: DateTime.utc(2026, 12, 23, 9),
          walletId: 'cash',
        ),
        AccountingEngine.buildExpense(
          id: 'd2b',
          amountMinor: 120000,
          currency: 'PKR',
          category: 'Transport',
          memo: 'Wed fuel',
          occurredAt: DateTime.utc(2026, 12, 23, 18),
          walletId: 'bank',
        ),
        AccountingEngine.buildIncome(
          id: 'd4i',
          amountMinor: 200000,
          currency: 'PKR',
          category: 'Freelance',
          memo: 'Small gig',
          occurredAt: DateTime.utc(2026, 12, 25, 16),
          walletId: 'bank',
        ),
        AccountingEngine.buildTransfer(
          id: 'd5t',
          amountMinor: 75000,
          currency: 'PKR',
          fromWalletId: 'bank',
          toWalletId: 'cash',
          memo: 'Transfer',
          occurredAt: DateTime.utc(2026, 12, 26, 11),
        ),
        AccountingEngine.buildExpense(
          id: 'd6',
          amountMinor: 40000,
          currency: 'PKR',
          category: 'Groceries',
          memo: 'Sun milk',
          occurredAt: DateTime.utc(2026, 12, 27, 20),
          walletId: 'cash',
        ),
        AccountingEngine.buildExpense(
          id: 'd7',
          amountMinor: 99999,
          currency: 'PKR',
          category: 'Food',
          memo: 'Next Monday',
          occurredAt: DateTime.utc(2026, 12, 28, 0),
          walletId: 'cash',
        ),
      ];

      final summary = AnalyticsEngine.computeWeeklySummary(entries, weekStart);

      expect(summary.dailyExpenseMinor, [50000, 0, 150000, 0, 0, 0, 40000]);
      expect(summary.dailyExpenseMinor, hasLength(7));
      expect(summary.expenseMinor, 240000);
      expect(summary.incomeMinor, 200000);
      expect(summary.byCategoryMinor, {
        'Food': 80000,
        'Transport': 120000,
        'Groceries': 40000,
      });
    });
  });
}
