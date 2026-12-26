import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/domain/accounting_engine.dart';
import 'package:saldo/domain/analytics_engine.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/domain/split_engine.dart';

void main() {
  group('AnalyticsEngine.cycleBoundsFor', () {
    test('handles standard day 1 and custom monthStartDay 15 cleanly', () {
      final standard = AnalyticsEngine.cycleBoundsFor(DateTime.utc(2026, 12, 20), 1);
      expect(standard.start, DateTime.utc(2026, 12, 1));
      expect(standard.end, DateTime.utc(2027, 1, 1));

      final beforeStart = AnalyticsEngine.cycleBoundsFor(DateTime.utc(2026, 12, 10), 15);
      expect(beforeStart.start, DateTime.utc(2026, 11, 15));
      expect(beforeStart.end, DateTime.utc(2026, 12, 15));

      final onStart = AnalyticsEngine.cycleBoundsFor(DateTime.utc(2026, 12, 15), 15);
      expect(onStart.start, DateTime.utc(2026, 12, 15));
      expect(onStart.end, DateTime.utc(2027, 1, 15));
    });

    test('clamps monthStartDay safely for Feb 28 (non-leap) and Feb 29 (leap)', () {
      final nonLeap = AnalyticsEngine.cycleBoundsFor(DateTime.utc(2026, 3, 10), 31);
      expect(nonLeap.start, DateTime.utc(2026, 2, 28));
      expect(nonLeap.end, DateTime.utc(2026, 3, 31));

      final nonLeapOnDay = AnalyticsEngine.cycleBoundsFor(DateTime.utc(2026, 2, 28), 31);
      expect(nonLeapOnDay.start, DateTime.utc(2026, 2, 28));
      expect(nonLeapOnDay.end, DateTime.utc(2026, 3, 31));

      final leap = AnalyticsEngine.cycleBoundsFor(DateTime.utc(2024, 2, 29), 30);
      expect(leap.start, DateTime.utc(2024, 2, 29));
      expect(leap.end, DateTime.utc(2024, 3, 30));

      final leapBefore = AnalyticsEngine.cycleBoundsFor(DateTime.utc(2024, 3, 10), 30);
      expect(leapBefore.start, DateTime.utc(2024, 2, 29));
      expect(leapBefore.end, DateTime.utc(2024, 3, 30));
    });
  });

  group('AnalyticsEngine.computeLastMonthRecap', () {
    test('computes exact totals, top 5 categories, deltas, and ignores transfers/voids/reversals while counting personal split share', () {
      final now = DateTime.utc(2026, 12, 20); // Last month = Nov 2026, Prior = Oct 2026.

      final voidedOrig = AccountingEngine.buildExpense(
        id: 'nov_void_orig', amountMinor: 900000, currency: 'PKR',
        category: 'Shopping', memo: 'Mistake', occurredAt: DateTime.utc(2026, 11, 4, 12), walletId: 'w1',
      );
      final voidedRev = AccountingEngine.buildReversal(
        id: 'nov_void_rev', original: voidedOrig, occurredAt: DateTime.utc(2026, 11, 4, 12, 5),
      );
      final markedVoid = AccountingEngine.buildExpense(
        id: 'nov_marked_void', amountMinor: 400000, currency: 'PKR',
        category: 'Travel', memo: 'Voided', occurredAt: DateTime.utc(2026, 11, 5), walletId: 'w1',
      ).copyWith(status: EntryStatus.voided);

      // Group bill Rs 3,000 split 3 ways (you paid): personal expense share is ONLY Rs 1,000!
      final splitYouPaid = SplitEngine.buildGroupBill(
        id: 'nov_split_you', groupId: 'g1', totalMinor: 300000, currency: 'PKR',
        category: 'Food', memo: 'Dinner', occurredAt: DateTime.utc(2026, 11, 8, 20),
        selfId: 'self', paidByMemberId: 'self', participantIds: const ['self', 'ali', 'sara'],
        mode: SplitMode.equal, walletId: 'w1',
      );
      // Group bill Rs 1,500 split 3 ways (Ali paid): personal expense share is Rs 500!
      final splitOtherPaid = SplitEngine.buildGroupBill(
        id: 'nov_split_other', groupId: 'g1', totalMinor: 150000, currency: 'PKR',
        category: 'Transport', memo: 'Cab', occurredAt: DateTime.utc(2026, 11, 9, 10),
        selfId: 'self', paidByMemberId: 'ali', participantIds: const ['self', 'ali', 'sara'],
        mode: SplitMode.equal,
      );

      final entries = <JournalEntry>[
        // Prior cycle (Oct 2026): Income 40,000, Expense 10,000.
        AccountingEngine.buildIncome(id: 'oct_inc', amountMinor: 4000000, currency: 'PKR', category: 'Salary', memo: 'Oct salary', occurredAt: DateTime.utc(2026, 10, 1, 9), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'oct_exp', amountMinor: 1000000, currency: 'PKR', category: 'Food', memo: 'Oct food', occurredAt: DateTime.utc(2026, 10, 10, 12), walletId: 'w1'),

        // Last completed cycle (Nov 2026):
        // Income: 50,000 (+25% vs Oct)
        AccountingEngine.buildIncome(id: 'nov_inc', amountMinor: 5000000, currency: 'PKR', category: 'Salary', memo: 'Nov salary', occurredAt: DateTime.utc(2026, 11, 1, 9), walletId: 'w1'),
        // Expenses across 6 categories (total = 8,000 -> -20% vs Oct):
        // Rent 3,500 | Food 1,500 (500 + 1,000 split) | Bills 1,200 | Transport 800 (300 + 500 split) | Health 600 | Misc 400
        AccountingEngine.buildExpense(id: 'nov_rent', amountMinor: 350000, currency: 'PKR', category: 'Rent', memo: 'Rent', occurredAt: DateTime.utc(2026, 11, 2, 10), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'nov_food', amountMinor: 50000, currency: 'PKR', category: 'Food', memo: 'Lunch', occurredAt: DateTime.utc(2026, 11, 2, 13), walletId: 'w1'),
        splitYouPaid,
        AccountingEngine.buildExpense(id: 'nov_bills', amountMinor: 120000, currency: 'PKR', category: 'Bills', memo: 'Power', occurredAt: DateTime.utc(2026, 11, 6, 10), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'nov_trans', amountMinor: 30000, currency: 'PKR', category: 'Transport', memo: 'Fuel', occurredAt: DateTime.utc(2026, 11, 7, 10), walletId: 'w1'),
        splitOtherPaid,
        AccountingEngine.buildExpense(id: 'nov_health', amountMinor: 60000, currency: 'PKR', category: 'Health', memo: 'Pharmacy', occurredAt: DateTime.utc(2026, 11, 12, 10), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'nov_misc', amountMinor: 40000, currency: 'PKR', category: 'Misc', memo: 'Keys', occurredAt: DateTime.utc(2026, 11, 15, 10), walletId: 'w1'),

        // Ignored entries in Nov:
        AccountingEngine.buildTransfer(id: 'nov_trf', amountMinor: 1000000, currency: 'PKR', fromWalletId: 'w1', toWalletId: 'w2', memo: 'ATM', occurredAt: DateTime.utc(2026, 11, 10)),
        AccountingEngine.buildSettlement(id: 'nov_set', counterpartyId: 'ali', amountMinor: 50000, currency: 'PKR', youPaidThem: true, walletId: 'w1', occurredAt: DateTime.utc(2026, 11, 11)),
        voidedOrig,
        voidedRev,
        markedVoid,

        // Current cycle (Dec 2026) — must NOT be included in last month recap!
        AccountingEngine.buildExpense(id: 'dec_exp', amountMinor: 700000, currency: 'PKR', category: 'Food', memo: 'Dec dinner', occurredAt: DateTime.utc(2026, 12, 5), walletId: 'w1'),
      ];

      final recap = AnalyticsEngine.computeLastMonthRecap(entries, now: now, monthStartDay: 1);

      expect(recap.periodLabel, 'Nov 2026');
      expect(recap.incomeMinor, 5000000);
      expect(recap.expenseMinor, 800000);
      expect(recap.netSavingsMinor, 4200000);
      expect(recap.entryCount, 9); // 1 income + 6 direct expenses + 2 split bills
      expect(recap.expenseDeltaPct, closeTo(-20.0, 0.001));
      expect(recap.incomeDeltaPct, closeTo(25.0, 0.001));
      expect(recap.savingsRatePct, closeTo(84.0, 0.001));

      // Top 5 categories sorted descending (Misc 400 trimmed out as 6th).
      expect(recap.topCategories, hasLength(5));
      expect(recap.topCategories.map((c) => c.category).toList(), ['Rent', 'Food', 'Bills', 'Transport', 'Health']);
      expect(recap.topCategories[0].amountMinor, 350000);
      expect(recap.topCategories[0].sharePct, closeTo(43.75, 0.01));
      expect(recap.topCategories[1].amountMinor, 150000); // 500 + 1,000 personal split share
      expect(recap.topCategories[3].amountMinor, 80000); // 300 + 500 personal split share

      // Daily series covers all 30 days of Nov 2026; Nov 2 (index 1) has Rent + Lunch = 400,000.
      expect(recap.dailySeriesMinor, hasLength(30));
      expect(recap.dailySeriesMinor[1], 400000);
      expect(recap.dailySeriesMinor[7], 100000); // Nov 8 split share
      expect(() => recap.dailySeriesMinor[0] = 1, throwsUnsupportedError);
    });

    test('handles custom monthStartDay 15 and null deltas when prior cycle is empty', () {
      final now = DateTime.utc(2026, 12, 20); // Current = Dec 15..Jan 15; Last = Nov 15..Dec 15
      final entries = [
        AccountingEngine.buildExpense(id: 'e1', amountMinor: 250000, currency: 'PKR', category: 'Food', memo: 'Groceries', occurredAt: DateTime.utc(2026, 11, 20), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'e2', amountMinor: 150000, currency: 'PKR', category: 'Bills', memo: 'Internet', occurredAt: DateTime.utc(2026, 12, 14, 23), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'e3', amountMinor: 999999, currency: 'PKR', category: 'Food', memo: 'Next cycle', occurredAt: DateTime.utc(2026, 12, 15, 0), walletId: 'w1'),
      ];

      final recap = AnalyticsEngine.computeLastMonthRecap(entries, now: now, monthStartDay: 15);
      expect(recap.periodLabel, 'Nov 15 – Dec 14');
      expect(recap.expenseMinor, 400000);
      expect(recap.incomeMinor, 0);
      expect(recap.expenseDeltaPct, isNull);
      expect(recap.incomeDeltaPct, isNull);
      expect(recap.savingsRatePct, isNull);
      expect(recap.dailySeriesMinor, hasLength(30));
    });
  });

  group('AnalyticsEngine.computeMonthlyTrend', () {
    test('returns 6 chronological cycles ending at current cycle', () {
      final now = DateTime.utc(2026, 12, 20);
      final entries = [
        AccountingEngine.buildIncome(id: 'jul_i', amountMinor: 100000, currency: 'PKR', category: 'Salary', memo: 'Jul', occurredAt: DateTime.utc(2026, 7, 10), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'sep_e', amountMinor: 45000, currency: 'PKR', category: 'Food', memo: 'Sep', occurredAt: DateTime.utc(2026, 9, 15), walletId: 'w1'),
        AccountingEngine.buildIncome(id: 'nov_i', amountMinor: 500000, currency: 'PKR', category: 'Salary', memo: 'Nov', occurredAt: DateTime.utc(2026, 11, 2), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'nov_e', amountMinor: 200000, currency: 'PKR', category: 'Food', memo: 'Nov', occurredAt: DateTime.utc(2026, 11, 20), walletId: 'w1'),
        AccountingEngine.buildExpense(id: 'dec_e', amountMinor: 120000, currency: 'PKR', category: 'Bills', memo: 'Dec', occurredAt: DateTime.utc(2026, 12, 5), walletId: 'w1'),
        AccountingEngine.buildTransfer(id: 'dec_t', amountMinor: 900000, currency: 'PKR', fromWalletId: 'w1', toWalletId: 'w2', memo: 'Transfer', occurredAt: DateTime.utc(2026, 12, 6)),
      ];

      final trend = AnalyticsEngine.computeMonthlyTrend(entries, now: now, monthStartDay: 1, months: 6);
      expect(trend.map((m) => m.label).toList(), ['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']);
      expect(trend[0], (label: 'Jul', incomeMinor: 100000, expenseMinor: 0));
      expect(trend[1], (label: 'Aug', incomeMinor: 0, expenseMinor: 0));
      expect(trend[2], (label: 'Sep', incomeMinor: 0, expenseMinor: 45000));
      expect(trend[4], (label: 'Nov', incomeMinor: 500000, expenseMinor: 200000));
      expect(trend[5], (label: 'Dec', incomeMinor: 0, expenseMinor: 120000));
    });
  });
}
