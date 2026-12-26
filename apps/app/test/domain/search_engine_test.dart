import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/domain/accounting_engine.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/domain/search_engine.dart';
import 'package:saldo/domain/split_engine.dart';

void main() {
  final now = DateTime.utc(2026, 3, 15, 12, 0);

  final wallets = [
    const LedgerAccount(
      id: 'w_cash',
      name: 'Cash Pocket',
      accountClass: AccountClass.asset,
      subtype: 'cash',
      balanceMinor: 500000,
      isPrimary: true,
    ),
    const LedgerAccount(
      id: 'w_meezan',
      name: 'Meezan Bank',
      accountClass: AccountClass.asset,
      subtype: 'bank',
      balanceMinor: 2500000,
    ),
  ];

  final contacts = [
    const Counterparty(id: 'c_ali', name: 'Ali Khan', balanceMinor: 150000, note: 'Office friend'),
    const Counterparty(id: 'c_sara', name: 'Sara Ahmed', balanceMinor: -60000),
  ];

  final groups = [
    SharedGroup(
      id: 'g_hunza',
      name: 'Hunza Trip',
      memberIds: const ['self', 'c_ali', 'c_sara'],
      memberNames: const {'self': 'You', 'c_ali': 'Ali Khan', 'c_sara': 'Sara Ahmed'},
    ),
  ];

  final budgets = [
    const BudgetLimit(id: 'b_food', category: 'Food', limitMinor: 1500000),
    const BudgetLimit(id: 'b_trans', category: 'Transport', limitMinor: 800000),
  ];

  final subscriptions = [
    RecurringPlan(
      id: 's_netflix',
      name: 'Netflix',
      amountMinor: 110000,
      nextDueAt: DateTime.utc(2026, 4, 1),
      category: 'Subscriptions',
    ),
  ];

  final expTodayCoffee = AccountingEngine.buildExpense(
    id: 'e_coffee',
    amountMinor: 45000,
    currency: 'PKR',
    category: 'Food',
    memo: 'Morning coffee',
    walletId: 'w_cash',
    occurredAt: DateTime.utc(2026, 3, 15, 9, 0),
  );

  final expFebGroceries = AccountingEngine.buildExpense(
    id: 'e_feb_groc',
    amountMinor: 185000,
    currency: 'PKR',
    category: 'Food',
    memo: 'Imtiaz groceries',
    walletId: 'w_meezan',
    occurredAt: DateTime.utc(2026, 2, 18, 16, 0),
  );

  final expFebUber = AccountingEngine.buildExpense(
    id: 'e_feb_uber',
    amountMinor: 65000,
    currency: 'PKR',
    category: 'Transport',
    memo: 'Airport uber',
    walletId: 'w_cash',
    occurredAt: DateTime.utc(2026, 2, 10, 11, 0),
  );

  final incSalary = AccountingEngine.buildIncome(
    id: 'e_salary',
    amountMinor: 5000000,
    currency: 'PKR',
    category: 'Salary',
    memo: 'March salary',
    walletId: 'w_meezan',
    occurredAt: DateTime.utc(2026, 3, 1, 8, 0),
  );

  final trfBankToCash = AccountingEngine.buildTransfer(
    id: 'e_trf',
    amountMinor: 500000,
    currency: 'PKR',
    fromWalletId: 'w_meezan',
    toWalletId: 'w_cash',
    memo: 'ATM withdrawal',
    occurredAt: DateTime.utc(2026, 3, 5, 14, 0),
  );

  final tabAliLunch = AccountingEngine.buildDirectTabCharge(
    id: 'e_tab',
    counterpartyId: 'c_ali',
    amountMinor: 60000,
    youPaid: false,
    countAsExpense: false,
    memo: 'Ali covered biryani',
    sharedTabId: 'c_ali',
    occurredAt: DateTime.utc(2026, 3, 12, 13, 0),
  );

  final splitDinner = SplitEngine.buildGroupBill(
    id: 'e_split',
    groupId: 'g_hunza',
    totalMinor: 300000,
    currency: 'PKR',
    category: 'Food',
    memo: 'Hunza dinner',
    occurredAt: DateTime.utc(2026, 3, 14, 20, 0),
    selfId: 'self',
    paidByMemberId: 'self',
    participantIds: const ['self', 'c_ali', 'c_sara'],
    mode: SplitMode.equal,
    walletId: 'w_meezan',
  );

  final voidedExpense = AccountingEngine.buildExpense(
    id: 'e_voided',
    amountMinor: 99000,
    currency: 'PKR',
    category: 'Food',
    memo: 'Voided burger',
    walletId: 'w_cash',
    occurredAt: DateTime.utc(2026, 3, 14, 15, 0),
  ).copyWith(status: EntryStatus.voided);

  final reversedOriginal = AccountingEngine.buildExpense(
    id: 'e_rev_orig',
    amountMinor: 75000,
    currency: 'PKR',
    category: 'Food',
    memo: 'Mistake pizza',
    walletId: 'w_cash',
    occurredAt: DateTime.utc(2026, 3, 13, 18, 0),
  );
  final reversalEntry = AccountingEngine.buildReversal(
    id: 'e_rev',
    original: reversedOriginal,
    occurredAt: DateTime.utc(2026, 3, 13, 19, 0),
  );

  final allEntries = [
    expTodayCoffee,
    expFebGroceries,
    expFebUber,
    incSalary,
    trfBankToCash,
    tabAliLunch,
    splitDinner,
    voidedExpense,
    reversedOriginal,
    reversalEntry,
  ];

  SearchResults runSearch(LedgerFilter filter) => SearchEngine.search(
        entries: allEntries,
        wallets: wallets,
        contacts: contacts,
        groups: groups,
        budgets: budgets,
        subscriptions: subscriptions,
        filter: filter,
        now: now,
      );

  group('SearchEngine.classifyEntry and primaryAmountMinor', () {
    test('classifies every entry kind accurately', () {
      expect(SearchEngine.classifyEntry(expTodayCoffee), EntryKindFilter.expense);
      expect(SearchEngine.classifyEntry(incSalary), EntryKindFilter.income);
      expect(SearchEngine.classifyEntry(trfBankToCash), EntryKindFilter.transfer);
      expect(SearchEngine.classifyEntry(tabAliLunch), EntryKindFilter.tab);
      expect(SearchEngine.classifyEntry(splitDinner), EntryKindFilter.split);
    });

    test('computes primary positive magnitude for each entry kind', () {
      expect(SearchEngine.primaryAmountMinor(expTodayCoffee), 45000);
      expect(SearchEngine.primaryAmountMinor(incSalary), 5000000);
      expect(SearchEngine.primaryAmountMinor(trfBankToCash), 500000);
      expect(SearchEngine.primaryAmountMinor(tabAliLunch), 60000);
      expect(SearchEngine.primaryAmountMinor(splitDinner), 300000);
    });
  });

  group('SearchEngine.parseDateQuery', () {
    test('parses relative dates and strips phrase from residualQuery', () {
      final today = SearchEngine.parseDateQuery('coffee today', now: now);
      expect(today, isNotNull);
      expect(today!.start, DateTime.utc(2026, 3, 15));
      expect(today.end, DateTime.utc(2026, 3, 16));
      expect(today.residualQuery, 'coffee');

      final lastMonth = SearchEngine.parseDateQuery('food last month', now: now);
      expect(lastMonth, isNotNull);
      expect(lastMonth!.start, DateTime.utc(2026, 2, 1));
      expect(lastMonth.end, DateTime.utc(2026, 3, 1));
      expect(lastMonth.label, 'February 2026');
      expect(lastMonth.residualQuery, 'food');
    });

    test('parses explicit month names with and without year', () {
      final feb = SearchEngine.parseDateQuery('February', now: now);
      expect(feb, isNotNull);
      expect(feb!.start, DateTime.utc(2026, 2, 1));
      expect(feb.end, DateTime.utc(2026, 3, 1));
      expect(feb.residualQuery, '');

      final janYear = SearchEngine.parseDateQuery('rent in jan 2025', now: now);
      expect(janYear, isNotNull);
      expect(janYear!.start, DateTime.utc(2025, 1, 1));
      expect(janYear.end, DateTime.utc(2025, 2, 1));
      expect(janYear.residualQuery, 'rent');
    });
  });

  group('SearchEngine.search', () {
    test('excludes voided, reversed, and reversal entries and sorts newest first', () {
      final res = runSearch(const LedgerFilter());
      final ids = res.entries.map((e) => e.id).toList();
      expect(ids, isNot(contains('e_voided')));
      expect(ids, isNot(contains('e_rev_orig')));
      expect(ids, isNot(contains('e_rev')));
      expect(ids.first, 'e_coffee');
      expect(ids.last, 'e_feb_uber');
    });

    test('searches across all entity types: entries, wallets, contacts, groups, budgets, subscriptions', () {
      expect(runSearch(const LedgerFilter(query: 'meezan')).wallets.map((w) => w.id), ['w_meezan']);
      expect(runSearch(const LedgerFilter(query: 'ali')).contacts.map((c) => c.id), ['c_ali']);
      expect(runSearch(const LedgerFilter(query: 'hunza')).groups.map((g) => g.id), ['g_hunza']);
      expect(runSearch(const LedgerFilter(query: 'food')).budgets.map((b) => b.id), ['b_food']);
      expect(runSearch(const LedgerFilter(query: 'netflix')).subscriptions.map((s) => s.id), ['s_netflix']);
    });

    test('combines natural date query with keyword and computes matched totals', () {
      final res = runSearch(const LedgerFilter(query: 'food last month'));
      expect(res.activeMonthLabel, 'February 2026');
      expect(res.entries.map((e) => e.id), ['e_feb_groc']);
      expect(res.matchedExpenseMinor, 185000);
      expect(res.matchedIncomeMinor, 0);
      expect(res.budgets.map((b) => b.id), ['b_food']);
    });

    test('supports inline amount operators and structured LedgerFilter combinations', () {
      final gt1000 = runSearch(const LedgerFilter(query: '> 1000', kind: EntryKindFilter.expense));
      expect(gt1000.entries.map((e) => e.id), ['e_feb_groc']);

      final minMax = runSearch(const LedgerFilter(
        walletId: 'w_cash',
        category: 'Food',
        minMinor: 40000,
        maxMinor: 50000,
      ));
      expect(minMax.entries.map((e) => e.id), ['e_coffee']);

      final lt700 = runSearch(const LedgerFilter(query: 'feb < 700'));
      expect(lt700.entries.map((e) => e.id), ['e_feb_uber']);
    });

    test('LedgerFilter.isEmpty and copyWith work cleanly', () {
      const empty = LedgerFilter();
      expect(empty.isEmpty, isTrue);
      final populated = empty.copyWith(query: 'tea', walletId: 'w_cash', kind: EntryKindFilter.expense);
      expect(populated.isEmpty, isFalse);
      final cleared = populated.copyWith(query: '', clearWallet: true, kind: EntryKindFilter.all);
      expect(cleared.isEmpty, isTrue);
    });

    test('expenseShareMinor extracts personal expense share including splits and ignores transfers/tabs', () {
      expect(SearchEngine.expenseShareMinor(expTodayCoffee), 45000);
      expect(SearchEngine.expenseShareMinor(splitDinner), 100000);
      expect(SearchEngine.expenseShareMinor(incSalary), 0);
      expect(SearchEngine.expenseShareMinor(trfBankToCash), 0);
      expect(SearchEngine.expenseShareMinor(tabAliLunch), 0);
    });

    test('parseDateQuery respects monthStartDay and weekStartDay (Sunday vs Monday)', () {
      // 2026-03-15 is a Sunday.
      final monWeek = SearchEngine.parseDateQuery('this week', now: now, weekStartDay: 'Monday');
      expect(monWeek!.start, DateTime.utc(2026, 3, 9));
      expect(monWeek.end, DateTime.utc(2026, 3, 16));

      final sunWeek = SearchEngine.parseDateQuery('this week', now: now, weekStartDay: 'Sunday');
      expect(sunWeek!.start, DateTime.utc(2026, 3, 15));
      expect(sunWeek.end, DateTime.utc(2026, 3, 22));

      // With monthStartDay = 20, March 15 is inside the Feb 20 -> Mar 20 cycle.
      final cycleThis = SearchEngine.parseDateQuery('this month', now: now, monthStartDay: 20);
      expect(cycleThis!.start, DateTime.utc(2026, 2, 20));
      expect(cycleThis.end, DateTime.utc(2026, 3, 20));

      final cycleLast = SearchEngine.parseDateQuery('last month', now: now, monthStartDay: 20);
      expect(cycleLast!.start, DateTime.utc(2026, 1, 20));
      expect(cycleLast.end, DateTime.utc(2026, 2, 20));
    });

    test('AccountingEngine guards empty walletId on buildIncome and buildTransfer', () {
      expect(
        () => AccountingEngine.buildIncome(
          id: 'inc_bad',
          amountMinor: 1000,
          currency: 'PKR',
          category: 'Salary',
          memo: 'Pay',
          occurredAt: now,
          walletId: '   ',
        ),
        throwsArgumentError,
      );
      expect(
        () => AccountingEngine.buildTransfer(
          id: 'trf_bad',
          amountMinor: 1000,
          currency: 'PKR',
          fromWalletId: '',
          toWalletId: 'w_cash',
          memo: 'Move',
          occurredAt: now,
        ),
        throwsArgumentError,
      );
      expect(
        () => AccountingEngine.buildTransfer(
          id: 'trf_bad2',
          amountMinor: 1000,
          currency: 'PKR',
          fromWalletId: 'w_cash',
          toWalletId: ' ',
          memo: 'Move',
          occurredAt: now,
        ),
        throwsArgumentError,
      );
    });
  });
}
