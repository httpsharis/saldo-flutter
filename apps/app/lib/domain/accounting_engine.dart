/// Pure-Dart double-entry transaction builders and balance recomputation.
///
/// Sign convention: Assets and Expenses increase positively (`+`); Income,
/// Liabilities, and Equity increase negatively (`-`); Counterparty balances are
/// positive when a person owes you and negative when you owe them.
library;

import 'models.dart';

/// Enforces zero-sum balance invariants across all ledger builders.
abstract final class AccountingEngine {
  static const String externalEquityAccountId = 'equity:external';
  static const String openingEquityAccountId = 'equity:opening';

  static String personAccountId(String id) => id.startsWith('person:') ? id : 'person:$id';
  static String expenseAccountId(String category) => 'expense:${_normCat(category)}';
  static String incomeAccountId(String category) => 'income:${_normCat(category)}';

  /// Throws if [postings] has fewer than two lines or does not sum to zero.
  static void assertBalanced(List<Posting> postings) {
    if (postings.length < 2) {
      throw ArgumentError('Entry must include at least two balanced lines.');
    }
    final baseSum = postings.fold(0, (sum, p) => sum + p.baseAmountMinor);
    if (baseSum != 0) {
      throw StateError('Transaction amounts must balance to zero (off by $baseSum).');
    }
    final firstCurrency = postings.first.currency;
    if (postings.every((p) => p.currency == firstCurrency)) {
      final rawSum = postings.fold(0, (sum, p) => sum + p.amountMinor);
      if (rawSum != 0) {
        throw StateError('Transaction amounts must balance to zero (off by $rawSum).');
      }
    }
  }

  /// Builds an expense funded by either a wallet/card or another person.
  static JournalEntry buildExpense({
    required String id, required int amountMinor, required String currency,
    required String category, required String memo, required DateTime occurredAt,
    String? walletId, String? paidByCounterpartyId,
    AccountClass fundingClass = AccountClass.asset,
    String? groupId, String? sharedTabId, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    final hasWallet = walletId != null && walletId.isNotEmpty;
    final hasPerson = paidByCounterpartyId != null && paidByCounterpartyId.isNotEmpty;
    if (hasWallet == hasPerson) {
      throw ArgumentError(
        hasWallet
            ? 'Choose either a wallet or a person who paid, not both.'
            : 'Choose a wallet or a person who paid.',
      );
    }
    final funding = hasPerson
        ? Posting(
            accountId: personAccountId(paidByCounterpartyId), accountClass: AccountClass.counterparty,
            amountMinor: -amountMinor, currency: currency, counterpartyId: paidByCounterpartyId,
          )
        : Posting(
            accountId: walletId!, accountClass: _requireFundingClass(fundingClass),
            amountMinor: -amountMinor, currency: currency,
          );
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: category,
      groupId: groupId, sharedTabId: sharedTabId, createdByUid: createdByUid,
      postings: [
        Posting(accountId: expenseAccountId(category), accountClass: AccountClass.expense, amountMinor: amountMinor, currency: currency),
        funding,
      ],
    );
  }

  /// Builds an income entry deposited into [walletId].
  static JournalEntry buildIncome({
    required String id, required int amountMinor, required String currency,
    required String category, required String memo, required DateTime occurredAt,
    required String walletId, AccountClass targetClass = AccountClass.asset, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: category, createdByUid: createdByUid,
      postings: [
        Posting(accountId: walletId, accountClass: _requireFundingClass(targetClass), amountMinor: amountMinor, currency: currency),
        Posting(accountId: incomeAccountId(category), accountClass: AccountClass.income, amountMinor: -amountMinor, currency: currency),
      ],
    );
  }

  /// Builds a wallet-to-wallet transfer with zero income or expense impact.
  static JournalEntry buildTransfer({
    required String id, required int amountMinor, required String currency,
    required String fromWalletId, required String toWalletId, required String memo,
    required DateTime occurredAt, AccountClass fromClass = AccountClass.asset,
    AccountClass toClass = AccountClass.asset, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    if (fromWalletId == toWalletId) {
      throw ArgumentError('Choose two different wallets to transfer between.');
    }
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: 'Transfer', createdByUid: createdByUid,
      postings: [
        Posting(accountId: fromWalletId, accountClass: _requireFundingClass(fromClass), amountMinor: -amountMinor, currency: currency),
        Posting(accountId: toWalletId, accountClass: _requireFundingClass(toClass), amountMinor: amountMinor, currency: currency),
      ],
    );
  }

  /// Builds a direct 1-on-1 person tab charge (loan, IOU, or expense covered).
  static JournalEntry buildDirectTabCharge({
    required String id, required String counterpartyId, required int amountMinor,
    required bool youPaid, required bool countAsExpense, required DateTime occurredAt,
    String currency = 'PKR', String memo = '', String? walletId,
    AccountClass walletClass = AccountClass.asset, String? category,
    String? sharedTabId, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    if (youPaid && countAsExpense) {
      throw ArgumentError('Use a regular expense when you paid for your own share.');
    }
    final resolvedCategory = (category != null && category.trim().isNotEmpty)
        ? category.trim()
        : (countAsExpense ? 'General' : 'Person Tab');
    final sign = youPaid ? 1 : -1;
    final offset = countAsExpense
        ? Posting(accountId: expenseAccountId(resolvedCategory), accountClass: AccountClass.expense, amountMinor: amountMinor, currency: currency)
        : _offsetOrExternal(walletId, walletClass, -sign * amountMinor, currency);
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: resolvedCategory,
      sharedTabId: sharedTabId, createdByUid: createdByUid,
      postings: [
        Posting(accountId: personAccountId(counterpartyId), accountClass: AccountClass.counterparty, amountMinor: sign * amountMinor, currency: currency, counterpartyId: counterpartyId),
        offset,
      ],
    );
  }

  /// Settles a person balance from a wallet or outside wallets (equity).
  static JournalEntry buildSettlement({
    required String id, required String counterpartyId, required int amountMinor,
    required bool youPaidThem, required DateTime occurredAt,
    String currency = 'PKR', String memo = '', String? walletId,
    AccountClass walletClass = AccountClass.asset,
    String? groupId, String? sharedTabId, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    final sign = youPaidThem ? 1 : -1;
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: 'Settlement',
      groupId: groupId, sharedTabId: sharedTabId, createdByUid: createdByUid,
      postings: [
        Posting(accountId: personAccountId(counterpartyId), accountClass: AccountClass.counterparty, amountMinor: sign * amountMinor, currency: currency, counterpartyId: counterpartyId),
        _offsetOrExternal(walletId, walletClass, -sign * amountMinor, currency),
      ],
    );
  }

  /// Appends an exact compensating reversal entry without deleting [original].
  static JournalEntry buildReversal({
    required String id, required JournalEntry original, required DateTime occurredAt,
    String? memo, String? createdByUid,
  }) {
    if (original.status == EntryStatus.voided) {
      throw StateError('This entry has already been undone.');
    }
    return _entry(
      id: id, occurredAt: occurredAt,
      memo: memo ?? (original.memo.isEmpty ? 'Undo entry' : 'Undo: ${original.memo}'),
      category: original.category, groupId: original.groupId, sharedTabId: original.sharedTabId,
      reversesEntryId: original.id, createdByUid: createdByUid ?? original.createdByUid,
      postings: original.postings.map((p) => p.negated()).toList(),
    );
  }

  /// Sums all append-only postings per `accountId` in native minor units.
  ///
  /// Both original and reversal entries are summed so reversals cancel exactly.
  static Map<String, int> recomputeBalancesMinor(Iterable<JournalEntry> entries) {
    final balances = <String, int>{};
    for (final entry in entries) {
      for (final p in entry.postings) {
        balances.update(p.accountId, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor);
      }
    }
    return balances;
  }

  /// Computes wallet cash, person receivables/payables, and net worth summary.
  static ({int availableMinor, int receivablesMinor, int payablesMinor, int netWorthMinor}) computeSummary({
    required Iterable<LedgerAccount> accounts,
    Iterable<Counterparty> counterparties = const [],
  }) {
    var available = 0, receivables = 0, payables = 0;
    for (final a in accounts) {
      if (!a.includeInTotal) continue;
      if (a.accountClass == AccountClass.asset) {
        available += a.balanceMinor;
      } else if (a.accountClass == AccountClass.liability) {
        a.balanceMinor < 0 ? payables += -a.balanceMinor : receivables += a.balanceMinor;
      }
    }
    for (final p in counterparties) {
      if (p.balanceMinor > 0) {
        receivables += p.balanceMinor;
      } else if (p.balanceMinor < 0) {
        payables += -p.balanceMinor;
      }
    }
    return (
      availableMinor: available, receivablesMinor: receivables,
      payablesMinor: payables, netWorthMinor: available + receivables - payables,
    );
  }

  static JournalEntry _entry({
    required String id, required DateTime occurredAt, required String memo,
    required String category, required List<Posting> postings,
    String? groupId, String? sharedTabId, String? reversesEntryId, String? createdByUid,
  }) {
    assertBalanced(postings);
    return JournalEntry(
      id: id, occurredAt: occurredAt, memo: memo, category: category, postings: postings,
      groupId: groupId, sharedTabId: sharedTabId, reversesEntryId: reversesEntryId,
      createdByUid: createdByUid,
    );
  }

  static Posting _offsetOrExternal(String? walletId, AccountClass walletClass, int amountMinor, String currency) =>
      (walletId != null && walletId.isNotEmpty)
          ? Posting(accountId: walletId, accountClass: _requireFundingClass(walletClass), amountMinor: amountMinor, currency: currency)
          : Posting(accountId: externalEquityAccountId, accountClass: AccountClass.equity, amountMinor: amountMinor, currency: currency);

  static void _requirePositive(int amountMinor) {
    if (amountMinor <= 0) throw ArgumentError('Amount must be greater than zero.');
  }

  static AccountClass _requireFundingClass(AccountClass c) =>
      (c == AccountClass.asset || c == AccountClass.liability)
          ? c
          : throw ArgumentError('Wallet must be a cash/bank account or card/loan.');

  static String _normCat(String category) {
    final trimmed = category.trim().toLowerCase();
    return trimmed.isEmpty ? 'general' : trimmed;
  }
}
