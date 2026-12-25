import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/domain/accounting_engine.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/domain/split_engine.dart';

void main() {
  final now = DateTime.utc(2026, 12, 26, 20, 0);

  group('SplitEngine', () {
    test('equal_split_100000_across_3_sums_to_exact_100000', () {
      final shares = SplitEngine.allocate(
        totalMinor: 100000,
        participantIds: const ['you', 'ali', 'sara'],
        mode: SplitMode.equal,
      );

      expect(shares, {'you': 33334, 'ali': 33333, 'sara': 33333});
      expect(shares.values.fold(0, (a, b) => a + b), 100000);

      final customReceiver = SplitEngine.allocate(
        totalMinor: 100000,
        participantIds: const ['you', 'ali', 'sara'],
        mode: SplitMode.equal,
        remainderReceiverId: 'sara',
      );
      expect(customReceiver, {'you': 33333, 'ali': 33333, 'sara': 33334});
    });

    test('percentage_split_hamilton_method_sums_to_exact_total', () {
      final split = SplitEngine.allocate(
        totalMinor: 100000,
        participantIds: const ['you', 'ali', 'sara'],
        mode: SplitMode.percentage,
        weightsOrValues: const {'you': 33.33, 'ali': 33.33, 'sara': 33.34},
      );
      expect(split, {'you': 33330, 'ali': 33330, 'sara': 33340});
      expect(split.values.fold(0, (a, b) => a + b), 100000);

      final hamilton = SplitEngine.allocate(
        totalMinor: 1000,
        participantIds: const ['a', 'b', 'c'],
        mode: SplitMode.percentage,
        weightsOrValues: const {'a': 33.33, 'b': 33.33, 'c': 33.34},
      );
      expect(hamilton.values.fold(0, (a, b) => a + b), 1000);
      expect(hamilton['c'], 334);

      expect(
        () => SplitEngine.allocate(
          totalMinor: 1000,
          participantIds: const ['a', 'b'],
          mode: SplitMode.percentage,
          weightsOrValues: const {'a': 50, 'b': 40},
        ),
        throwsArgumentError,
      );
    });

    test('exact_and_shares_modes_validate_and_allocate_deterministically', () {
      final exact = SplitEngine.allocate(
        totalMinor: 10000,
        participantIds: const ['a', 'b', 'c'],
        mode: SplitMode.exact,
        weightsOrValues: const {'a': 5000, 'b': 3000, 'c': 2000},
      );
      expect(exact, {'a': 5000, 'b': 3000, 'c': 2000});

      expect(
        () => SplitEngine.allocate(
          totalMinor: 10000,
          participantIds: const ['a', 'b'],
          mode: SplitMode.exact,
          weightsOrValues: const {'a': 5000, 'b': 4000},
        ),
        throwsArgumentError,
      );

      final shares = SplitEngine.allocate(
        totalMinor: 10001,
        participantIds: const ['a', 'b', 'c'],
        mode: SplitMode.shares,
        weightsOrValues: const {'a': 2, 'b': 1, 'c': 1},
      );
      expect(shares, {'a': 5001, 'b': 2500, 'c': 2500});
      expect(shares.values.fold(0, (a, b) => a + b), 10001);

      expect(
        () => SplitEngine.allocate(
          totalMinor: 100,
          participantIds: const ['a', 'b'],
          mode: SplitMode.shares,
          weightsOrValues: const {'a': 0, 'b': 0},
        ),
        throwsArgumentError,
      );
    });

    test('group_dinner_3000_only_counts_users_1000_share_as_expense', () {
      final youPaid = SplitEngine.buildGroupBill(
        id: 'g1',
        groupId: 'trip',
        totalMinor: 300000,
        currency: 'PKR',
        category: 'Food',
        memo: 'Group dinner',
        occurredAt: now,
        selfId: 'me',
        paidByMemberId: 'me',
        walletId: 'bank',
        participantIds: const ['me', 'ali', 'sara'],
        mode: SplitMode.equal,
      );

      expect(youPaid.postings.fold(0, (s, p) => s + p.amountMinor), 0);
      final balances = AccountingEngine.recomputeBalancesMinor([youPaid]);
      expect(balances['bank'], -300000);
      expect(balances[AccountingEngine.expenseAccountId('Food')], 100000);
      expect(balances[AccountingEngine.personAccountId('ali')], 100000);
      expect(balances[AccountingEngine.personAccountId('sara')], 100000);

      final aliPaid = SplitEngine.buildGroupBill(
        id: 'g2',
        groupId: 'trip',
        totalMinor: 300000,
        currency: 'PKR',
        category: 'Food',
        memo: 'Next dinner',
        occurredAt: now,
        selfId: 'me',
        paidByMemberId: 'ali',
        participantIds: const ['me', 'ali', 'sara'],
        mode: SplitMode.equal,
      );

      expect(aliPaid.postings.where((p) => p.accountClass == AccountClass.asset), isEmpty);
      final aliBalances = AccountingEngine.recomputeBalancesMinor([aliPaid]);
      expect(aliBalances[AccountingEngine.expenseAccountId('Food')], 100000);
      expect(aliBalances[AccountingEngine.personAccountId('ali')], -100000);

      final fxBill = SplitEngine.buildGroupBill(
        id: 'g_fx',
        groupId: 'tokyo',
        totalMinor: 1000, // ¥1,000
        currency: 'JPY',
        baseCurrency: 'PKR',
        fxRate: 1.85,
        category: 'Food',
        memo: 'Tokyo snacks',
        occurredAt: now,
        selfId: 'me',
        paidByMemberId: 'me',
        walletId: 'jpy_wallet',
        participantIds: const ['me', 'ali', 'sara'],
        mode: SplitMode.equal,
      );
      expect(fxBill.postings.fold(0, (s, p) => s + p.amountMinor), 0);
      expect(fxBill.postings.fold(0, (s, p) => s + p.baseAmountMinor), 0);
      expect(fxBill.postings.first.baseAmountMinor, -185000);
      expect(fxBill.postings.first.fxRate, 1.85);

      expect(
        () => SplitEngine.buildGroupBill(
          id: 'g_bad_fx',
          groupId: 'tokyo',
          totalMinor: 1000,
          currency: 'JPY',
          baseCurrency: 'PKR',
          category: 'Food',
          memo: 'Missing rate',
          occurredAt: now,
          selfId: 'me',
          paidByMemberId: 'ali',
          participantIds: const ['me', 'ali'],
          mode: SplitMode.equal,
        ),
        throwsArgumentError,
      );
    });

    test('debt_simplifier_reduces_chain_A_to_B_to_C_into_single_transfer', () {
      // A owes B 1000, B owes C 1000 => net: A=-1000, B=0, C=+1000
      final transfers = SplitEngine.simplifyDebts({'A': -1000, 'B': 0, 'C': 1000});
      expect(transfers, const [
        SettlementTransfer(fromId: 'A', toId: 'C', amountMinor: 1000),
      ]);

      final symmetric = SplitEngine.simplifyDebts({'A': -300, 'B': -400, 'C': 300, 'D': 400});
      expect(symmetric.length, 2);
      expect(symmetric.fold(0, (s, t) => s + t.amountMinor), 700);

      expect(() => SplitEngine.simplifyDebts({'A': -100, 'B': 50}), throwsArgumentError);
    });
  });
}
