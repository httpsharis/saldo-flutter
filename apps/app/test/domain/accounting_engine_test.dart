import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/core/money.dart';
import 'package:saldo/domain/accounting_engine.dart';
import 'package:saldo/domain/models.dart';

void main() {
  final now = DateTime.utc(2026, 12, 26, 10, 30);

  group('Money', () {
    test('reports minor scale and parses exact integer units without float drift', () {
      expect(Money.minorScale('PKR'), 100);
      expect(Money.minorScale('USD'), 100);
      expect(Money.minorScale('EUR'), 100);
      expect(Money.minorScale('GBP'), 100);
      expect(Money.minorScale('AED'), 100);
      expect(Money.minorScale('SAR'), 100);
      expect(Money.minorScale('INR'), 100);
      expect(Money.minorScale('CAD'), 100);
      expect(Money.minorScale('AUD'), 100);
      expect(Money.minorScale('JPY'), 1);

      expect(Money.parseToMinor('19.99', currency: 'USD'), 1999);
      expect(Money.parseToMinor('Rs 1,250.50', currency: 'PKR'), 125050);
      expect(Money.parseToMinor('1250.50', currency: 'PKR'), 125050);
      expect(Money.parseToMinor('1,00,000.50', currency: 'PKR'), 10000050);
      expect(Money.parseToMinor('12,34,56,789', currency: 'PKR'), 12345678900);
      expect(Money.parseToMinor('-42.5', currency: 'PKR'), -4250);
      expect(Money.parseToMinor('12.345', currency: 'PKR'), 1235);
      expect(Money.parseToMinor('1,500', currency: 'JPY'), 1500);
      expect(Money.parseToMinor('12.6', currency: 'JPY'), 13);
      expect(Money.parseToMinor('abc', currency: 'PKR'), isNull);
      expect(Money.parseToMinor('12.3.4', currency: 'PKR'), isNull);
      expect(Money.parseToMinor('1,2', currency: 'PKR'), isNull);
      expect(Money.parseToMinor('1,,000', currency: 'PKR'), isNull);
      expect(Money.parseToMinor(',100', currency: 'PKR'), isNull);
      expect(Money.parseToMinor('100,', currency: 'PKR'), isNull);
      expect(Money.parseToMinor('1234,567', currency: 'PKR'), isNull);
      expect(Money.parseToMinor('', currency: 'PKR'), isNull);

      expect(Money.convertMinor(1000, fromCurrency: 'JPY', toCurrency: 'USD', fxRate: 0.0067), 670);
      expect(Money.convertMinor(1050, fromCurrency: 'USD', toCurrency: 'JPY', fxRate: 150.0), 1575);
      expect(Money.convertMinor(1000, fromCurrency: 'USD', toCurrency: 'usd', fxRate: 0), 1000);
      expect(
        () => Money.convertMinor(100, fromCurrency: 'USD', toCurrency: 'PKR', fxRate: 0),
        throwsArgumentError,
      );
    });

    test('formats minor units and compact minor units cleanly', () {
      expect(Money.formatMinor(100000, currency: 'PKR'), 'Rs 1,000.00');
      expect(Money.formatMinor(-60050, currency: 'PKR'), '-Rs 600.50');
      expect(Money.formatMinor(60000, currency: 'PKR', signed: true), '+Rs 600.00');
      expect(Money.formatMinor(1500, currency: 'JPY'), '¥ 1,500');
      expect(Money.formatCompactMinor(100000, currency: 'PKR'), 'Rs 1,000');
      expect(Money.formatCompactMinor(100050, currency: 'PKR'), 'Rs 1,000.50');
      expect(Money.formatCompactMinor(1500, currency: 'JPY'), '¥ 1,500');
    });
  });

  group('AccountingEngine', () {
    test('expense_from_wallet_balances_to_zero', () {
      final entry = AccountingEngine.buildExpense(
        id: 'e1',
        amountMinor: 80000,
        currency: 'PKR',
        category: 'Groceries',
        memo: 'Weekly market',
        occurredAt: now,
        walletId: 'cash',
      );

      expect(entry.postings.fold(0, (s, p) => s + p.amountMinor), 0);
      final balances = AccountingEngine.recomputeBalancesMinor([entry]);
      expect(balances['cash'], -80000);
      expect(balances[AccountingEngine.expenseAccountId('Groceries')], 80000);
      expect(() => AccountingEngine.assertBalanced([entry.postings.first]), throwsArgumentError);
    });

    test('ali_paid_lunch_keeps_cash_wallet_untouched_and_tracks_payable_and_expense', () {
      final entry = AccountingEngine.buildExpense(
        id: 'e2',
        amountMinor: 60000,
        currency: 'PKR',
        category: 'Food',
        memo: 'Lunch paid by Ali',
        occurredAt: now,
        paidByCounterpartyId: 'ali',
      );

      expect(entry.postings.where((p) => p.accountClass == AccountClass.asset), isEmpty);
      expect(entry.postings.fold(0, (s, p) => s + p.amountMinor), 0);

      final balances = AccountingEngine.recomputeBalancesMinor([entry]);
      expect(balances['cash'], isNull);
      expect(balances[AccountingEngine.personAccountId('ali')], -60000);
      expect(balances[AccountingEngine.expenseAccountId('Food')], 60000);
    });

    test('settling_ali_from_bank_does_not_double_count_expense', () {
      final lunch = AccountingEngine.buildExpense(
        id: 'e_lunch',
        amountMinor: 60000,
        currency: 'PKR',
        category: 'Food',
        memo: 'Ali paid lunch',
        occurredAt: now,
        paidByCounterpartyId: 'ali',
      );
      final settle = AccountingEngine.buildSettlement(
        id: 'e_settle',
        counterpartyId: 'ali',
        amountMinor: 60000,
        currency: 'PKR',
        youPaidThem: true,
        walletId: 'bank',
        occurredAt: now.add(const Duration(hours: 2)),
      );

      expect(settle.postings.where((p) => p.accountClass == AccountClass.expense), isEmpty);
      final balances = AccountingEngine.recomputeBalancesMinor([lunch, settle]);
      expect(balances[AccountingEngine.personAccountId('ali')], 0);
      expect(balances['bank'], -60000);
      expect(balances[AccountingEngine.expenseAccountId('Food')], 60000);
    });

    test('settling_ali_outside_wallets_posts_to_equity_and_leaves_wallets_untouched', () {
      final lunch = AccountingEngine.buildDirectTabCharge(
        id: 'e_tab',
        counterpartyId: 'ali',
        amountMinor: 60000,
        currency: 'PKR',
        youPaid: false,
        countAsExpense: true,
        category: 'Food',
        occurredAt: now,
      );
      final settle = AccountingEngine.buildSettlement(
        id: 'e_ext',
        counterpartyId: 'ali',
        amountMinor: 60000,
        currency: 'PKR',
        youPaidThem: true,
        occurredAt: now.add(const Duration(days: 1)),
      );

      expect(settle.postings.where((p) => p.accountClass == AccountClass.asset), isEmpty);
      expect(settle.postings.where((p) => p.accountClass == AccountClass.equity), hasLength(1));

      final balances = AccountingEngine.recomputeBalancesMinor([lunch, settle]);
      expect(balances[AccountingEngine.personAccountId('ali')], 0);
      expect(balances[AccountingEngine.externalEquityAccountId('PKR')], -60000);
      expect(balances[AccountingEngine.expenseAccountId('Food')], 60000);
    });

    test('reversal_entry_cancels_original_balance_impact_exactly', () {
      final original = AccountingEngine.buildExpense(
        id: 'e_orig',
        amountMinor: 125075,
        currency: 'PKR',
        category: 'Transport',
        memo: 'Ride',
        occurredAt: now,
        walletId: 'cash',
      );
      final reversal = AccountingEngine.buildReversal(
        id: 'e_rev',
        original: original,
        occurredAt: now.add(const Duration(minutes: 10)),
      );

      expect(reversal.reversesEntryId, 'e_orig');
      expect(reversal.postings.fold(0, (s, p) => s + p.amountMinor), 0);

      final balances = AccountingEngine.recomputeBalancesMinor([original, reversal]);
      expect(balances['cash'], 0);
      expect(balances[AccountingEngine.expenseAccountId('Transport')], 0);

      final voided = original.copyWith(status: EntryStatus.voided);
      expect(
        () => AccountingEngine.buildReversal(id: 'e_rev2', original: voided, occurredAt: now),
        throwsStateError,
      );
      expect(
        () => AccountingEngine.buildReversal(id: 'e_rev_of_rev', original: reversal, occurredAt: now),
        throwsArgumentError,
      );
    });

    test('preserves_currency_separation_and_converts_foreign_currency_postings', () {
      final usdFood = AccountingEngine.buildExpense(
        id: 'usd1',
        amountMinor: 1000, // $10.00
        currency: 'usd',
        category: 'Food',
        memo: 'Airport coffee',
        occurredAt: now,
        walletId: 'usd_wallet',
        baseCurrency: 'PKR',
        fxRate: 280.0,
      );
      final jpyFood = AccountingEngine.buildExpense(
        id: 'jpy1',
        amountMinor: 1500, // ¥1,500
        currency: 'jpy',
        category: 'Food',
        memo: 'Ramen',
        occurredAt: now,
        walletId: 'jpy_wallet',
        baseCurrency: 'PKR',
        fxRate: 1.85,
      );

      expect(usdFood.postings.first.currency, 'USD');
      expect(usdFood.postings.first.baseAmountMinor, 280000);
      expect(usdFood.postings.first.fxRate, 280.0);
      expect(usdFood.postings.fold(0, (s, p) => s + p.baseAmountMinor), 0);
      expect(jpyFood.postings.first.baseAmountMinor, 277500);

      final balances = AccountingEngine.recomputeBalancesMinor([usdFood, jpyFood]);
      expect(balances[AccountingEngine.expenseAccountId('Food', currency: 'USD')], 1000);
      expect(balances[AccountingEngine.expenseAccountId('Food', currency: 'JPY')], 1500);

      expect(
        () => AccountingEngine.buildExpense(
          id: 'bad_fx',
          amountMinor: 100,
          currency: 'USD',
          category: 'Food',
          memo: 'No rate',
          occurredAt: now,
          walletId: 'usd_wallet',
          baseCurrency: 'PKR',
        ),
        throwsArgumentError,
      );

      // Case-insensitive currency comparison in assertBalanced.
      expect(
        () => AccountingEngine.assertBalanced([
          Posting(accountId: 'a', accountClass: AccountClass.expense, amountMinor: 100, currency: 'usd', baseAmountMinor: 100),
          Posting(accountId: 'b', accountClass: AccountClass.asset, amountMinor: -99, currency: 'USD', baseAmountMinor: -100),
        ]),
        throwsStateError,
      );

      // Same accountId with mixed currencies throws in recomputeBalancesMinor,
      // while recomputeBalancesByCurrency keeps both distinct.
      final mixedOnSameWallet = AccountingEngine.buildExpense(
        id: 'mix1',
        amountMinor: 500,
        currency: 'JPY',
        category: 'Food',
        memo: 'Mixed wallet',
        occurredAt: now,
        walletId: 'usd_wallet',
      );
      expect(
        () => AccountingEngine.recomputeBalancesMinor([usdFood, mixedOnSameWallet]),
        throwsStateError,
      );
      final byCurrency = AccountingEngine.recomputeBalancesByCurrency([usdFood, mixedOnSameWallet]);
      expect(byCurrency[('usd_wallet', 'USD')], -1000);
      expect(byCurrency[('usd_wallet', 'JPY')], -500);
    });

    test('compute_summary_requires_and_applies_fx_rates_for_multiple_currencies', () {
      const accounts = [
        LedgerAccount(
          id: 'usd_card',
          name: 'USD Cash',
          accountClass: AccountClass.asset,
          currency: 'USD',
          balanceMinor: 1000, // $10.00
        ),
        LedgerAccount(
          id: 'jpy_cash',
          name: 'JPY Cash',
          accountClass: AccountClass.asset,
          currency: 'JPY',
          balanceMinor: 1000, // ¥1,000
        ),
      ];

      expect(() => AccountingEngine.computeSummary(accounts: accounts), throwsArgumentError);
      expect(
        () => AccountingEngine.computeSummary(
          accounts: accounts,
          baseCurrency: 'PKR',
          fxRatesToBase: const {'USD': 280.0},
        ),
        throwsArgumentError,
      );

      final summary = AccountingEngine.computeSummary(
        accounts: accounts,
        baseCurrency: 'PKR',
        fxRatesToBase: const {'USD': 280.0, 'JPY': 1.85},
      );
      expect(summary.availableMinor, 465000); // Rs 2,800 + Rs 1,850
      expect(summary.netWorthMinor, 465000);
    });

    test('recompute_balances_matches_net_worth_formula', () {
      final entries = [
        AccountingEngine.buildIncome(
          id: 'i1',
          amountMinor: 5000000,
          currency: 'PKR',
          category: 'Salary',
          memo: 'December salary',
          occurredAt: now,
          walletId: 'bank',
        ),
        AccountingEngine.buildTransfer(
          id: 't1',
          amountMinor: 1000000,
          currency: 'PKR',
          fromWalletId: 'bank',
          toWalletId: 'cash',
          memo: 'ATM',
          occurredAt: now,
        ),
        AccountingEngine.buildExpense(
          id: 'e1',
          amountMinor: 80000,
          currency: 'PKR',
          category: 'Groceries',
          memo: 'Market',
          occurredAt: now,
          walletId: 'cash',
        ),
        AccountingEngine.buildExpense(
          id: 'e2',
          amountMinor: 60000,
          currency: 'PKR',
          category: 'Food',
          memo: 'Ali lunch',
          occurredAt: now,
          paidByCounterpartyId: 'ali',
        ),
        AccountingEngine.buildDirectTabCharge(
          id: 'd1',
          counterpartyId: 'sara',
          amountMinor: 150000,
          currency: 'PKR',
          youPaid: true,
          countAsExpense: false,
          walletId: 'cash',
          occurredAt: now,
        ),
      ];

      final balances = AccountingEngine.recomputeBalancesMinor(entries);
      final accounts = [
        LedgerAccount(
          id: 'bank',
          name: 'Bank',
          accountClass: AccountClass.asset,
          subtype: 'bank',
          currency: 'PKR',
          balanceMinor: balances['bank']!,
        ),
        LedgerAccount(
          id: 'cash',
          name: 'Cash',
          accountClass: AccountClass.asset,
          subtype: 'cash',
          currency: 'PKR',
          balanceMinor: balances['cash']!,
        ),
        const LedgerAccount(
          id: 'excluded_vault',
          name: 'Excluded',
          accountClass: AccountClass.asset,
          subtype: 'vault',
          currency: 'PKR',
          balanceMinor: 99999,
          includeInTotal: false,
        ),
      ];
      final people = [
        Counterparty(
          id: 'ali',
          name: 'Ali',
          currency: 'PKR',
          balanceMinor: balances[AccountingEngine.personAccountId('ali')]!,
        ),
        Counterparty(
          id: 'sara',
          name: 'Sara',
          currency: 'PKR',
          balanceMinor: balances[AccountingEngine.personAccountId('sara')]!,
        ),
      ];

      final summary = AccountingEngine.computeSummary(
        accounts: accounts,
        counterparties: people,
      );

      expect(summary.availableMinor, 4770000);
      expect(summary.receivablesMinor, 150000);
      expect(summary.payablesMinor, 60000);
      expect(summary.netWorthMinor, 4860000);
      expect(
        summary.netWorthMinor,
        summary.availableMinor + summary.receivablesMinor - summary.payablesMinor,
      );
      // Income (5000000) - Expenses (80000 + 60000) == net worth (4860000)
      final totalIncome = -balances[AccountingEngine.incomeAccountId('Salary')]!;
      final totalExpense =
          balances[AccountingEngine.expenseAccountId('Groceries')]! +
          balances[AccountingEngine.expenseAccountId('Food')]!;
      expect(summary.netWorthMinor, totalIncome - totalExpense);
    });
  });
}
