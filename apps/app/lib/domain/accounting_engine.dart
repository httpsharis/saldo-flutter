/// Pure-Dart double-entry transaction builders and balance recomputation.
///
/// Sign convention: Assets and Expenses increase positively (`+`); Income,
/// Liabilities, and Equity increase negatively (`-`); Counterparty balances are
/// positive when a person owes you and negative when you owe them.
library;

import '../core/money.dart';
import 'models.dart';

/// Enforces zero-sum balance and currency invariants across all builders.
abstract final class AccountingEngine {
  static String personAccountId(String id) => id.startsWith('person:') ? id : 'person:$id';
  static String expenseAccountId(String category, {String currency = 'PKR'}) =>
      'expense:${_normCat(category)}:${_normCcy(currency)}';
  static String incomeAccountId(String category, {String currency = 'PKR'}) =>
      'income:${_normCat(category)}:${_normCcy(currency)}';
  static String externalEquityAccountId([String currency = 'PKR']) =>
      'equity:external:${_normCcy(currency)}';
  static String openingEquityAccountId([String currency = 'PKR']) =>
      'equity:opening:${_normCcy(currency)}';

  /// Resolves canonical uppercase currency, `fxRate`, and converted base amount.
  static ({String currency, int baseAmountMinor, double fxRate}) resolveBase(
    int amountMinor,
    String currency, {
    String? baseCurrency,
    double? fxRate,
  }) {
    final ccy = _normCcy(currency);
    final base = baseCurrency?.trim().toUpperCase();
    if (base == null || base.isEmpty || base == ccy) {
      return (currency: ccy, baseAmountMinor: amountMinor, fxRate: 1.0);
    }
    if (fxRate == null || !fxRate.isFinite || fxRate <= 0) {
      throw ArgumentError('Provide a positive exchange rate from $ccy to $base.');
    }
    final converted = Money.convertMinor(amountMinor, fromCurrency: ccy, toCurrency: base, fxRate: fxRate);
    return (currency: ccy, baseAmountMinor: converted, fxRate: fxRate);
  }

  /// Throws if [postings] has fewer than two lines or does not sum to zero.
  static void assertBalanced(List<Posting> postings) {
    if (postings.length < 2) {
      throw ArgumentError('Entry must include at least two balanced lines.');
    }
    final baseSum = postings.fold(0, (sum, p) => sum + p.baseAmountMinor);
    if (baseSum != 0) {
      throw StateError('Transaction amounts must balance to zero (off by $baseSum).');
    }
    final firstCurrency = _normCcy(postings.first.currency);
    if (postings.every((p) => _normCcy(p.currency) == firstCurrency)) {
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
    String? baseCurrency, double? fxRate,
    String? groupId, String? sharedTabId, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    final hasWallet = walletId != null && walletId.trim().isNotEmpty;
    final hasPerson = paidByCounterpartyId != null && paidByCounterpartyId.trim().isNotEmpty;
    if (hasWallet == hasPerson) {
      throw ArgumentError(
        hasWallet
            ? 'Choose either a wallet or a person who paid, not both.'
            : 'Choose a wallet or a person who paid.',
      );
    }
    final conv = resolveBase(amountMinor, currency, baseCurrency: baseCurrency, fxRate: fxRate);
    final funding = hasPerson
        ? _leg(personAccountId(paidByCounterpartyId), AccountClass.counterparty, -amountMinor, conv, negBase: true, counterpartyId: paidByCounterpartyId)
        : _leg(walletId!, _requireFundingClass(fundingClass), -amountMinor, conv, negBase: true);
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: category,
      groupId: groupId, sharedTabId: sharedTabId, createdByUid: createdByUid,
      postings: [
        _leg(expenseAccountId(category, currency: conv.currency), AccountClass.expense, amountMinor, conv),
        funding,
      ],
    );
  }

  /// Builds an income entry deposited into [walletId].
  static JournalEntry buildIncome({
    required String id, required int amountMinor, required String currency,
    required String category, required String memo, required DateTime occurredAt,
    required String walletId, AccountClass targetClass = AccountClass.asset,
    String? baseCurrency, double? fxRate, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    if (walletId.trim().isEmpty) throw ArgumentError('Choose a wallet first.');
    final conv = resolveBase(amountMinor, currency, baseCurrency: baseCurrency, fxRate: fxRate);
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: category, createdByUid: createdByUid,
      postings: [
        _leg(walletId, _requireFundingClass(targetClass), amountMinor, conv),
        _leg(incomeAccountId(category, currency: conv.currency), AccountClass.income, -amountMinor, conv, negBase: true),
      ],
    );
  }

  /// Builds a wallet-to-wallet transfer with zero income or expense impact.
  static JournalEntry buildTransfer({
    required String id, required int amountMinor, required String currency,
    required String fromWalletId, required String toWalletId, required String memo,
    required DateTime occurredAt, AccountClass fromClass = AccountClass.asset,
    AccountClass toClass = AccountClass.asset,
    String? baseCurrency, double? fxRate, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    if (fromWalletId.trim().isEmpty || toWalletId.trim().isEmpty) throw ArgumentError('Choose a wallet first.');
    if (fromWalletId == toWalletId) {
      throw ArgumentError('Choose two different wallets to transfer between.');
    }
    final conv = resolveBase(amountMinor, currency, baseCurrency: baseCurrency, fxRate: fxRate);
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: 'Transfer', createdByUid: createdByUid,
      postings: [
        _leg(fromWalletId, _requireFundingClass(fromClass), -amountMinor, conv, negBase: true),
        _leg(toWalletId, _requireFundingClass(toClass), amountMinor, conv),
      ],
    );
  }

  /// Builds a direct 1-on-1 person tab charge (loan, IOU, or expense covered).
  static JournalEntry buildDirectTabCharge({
    required String id, required String counterpartyId, required int amountMinor,
    required bool youPaid, required bool countAsExpense, required DateTime occurredAt,
    String currency = 'PKR', String memo = '', String? walletId,
    AccountClass walletClass = AccountClass.asset, String? category,
    String? baseCurrency, double? fxRate, String? sharedTabId, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    if (youPaid && countAsExpense) {
      throw ArgumentError('Use a regular expense when you paid for your own share.');
    }
    final conv = resolveBase(amountMinor, currency, baseCurrency: baseCurrency, fxRate: fxRate);
    final resolvedCategory = (category != null && category.trim().isNotEmpty)
        ? category.trim()
        : (countAsExpense ? 'General' : 'Person Tab');
    final sign = youPaid ? 1 : -1;
    final offset = countAsExpense
        ? _leg(expenseAccountId(resolvedCategory, currency: conv.currency), AccountClass.expense, amountMinor, conv)
        : _offsetOrExternal(walletId, walletClass, -sign * amountMinor, conv, negBase: sign > 0);
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: resolvedCategory,
      sharedTabId: sharedTabId, createdByUid: createdByUid,
      postings: [
        _leg(personAccountId(counterpartyId), AccountClass.counterparty, sign * amountMinor, conv, negBase: sign < 0, counterpartyId: counterpartyId),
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
    String? baseCurrency, double? fxRate,
    String? groupId, String? sharedTabId, String? createdByUid,
  }) {
    _requirePositive(amountMinor);
    final conv = resolveBase(amountMinor, currency, baseCurrency: baseCurrency, fxRate: fxRate);
    final sign = youPaidThem ? 1 : -1;
    return _entry(
      id: id, occurredAt: occurredAt, memo: memo, category: 'Settlement',
      groupId: groupId, sharedTabId: sharedTabId, createdByUid: createdByUid,
      postings: [
        _leg(personAccountId(counterpartyId), AccountClass.counterparty, sign * amountMinor, conv, negBase: sign < 0, counterpartyId: counterpartyId),
        _offsetOrExternal(walletId, walletClass, -sign * amountMinor, conv, negBase: sign > 0),
      ],
    );
  }

  /// Appends an exact compensating reversal entry without deleting [original].
  static JournalEntry buildReversal({
    required String id, required JournalEntry original, required DateTime occurredAt,
    String? memo, String? createdByUid,
  }) {
    if (original.isReversal) {
      throw ArgumentError('Cannot reverse an entry that is already a reversal.');
    }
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

  /// Sums all append-only postings per `accountId`, rejecting mixed currencies.
  static Map<String, int> recomputeBalancesMinor(Iterable<JournalEntry> entries) {
    final balances = <String, int>{};
    final currencies = <String, String>{};
    for (final entry in entries) {
      for (final p in entry.postings) {
        final ccy = _normCcy(p.currency);
        final prev = currencies[p.accountId];
        if (prev != null && prev != ccy) {
          throw StateError('Account ${p.accountId} mixes currencies ($prev and $ccy).');
        }
        currencies[p.accountId] = ccy;
        balances.update(p.accountId, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor);
      }
    }
    return balances;
  }

  /// Sums all append-only postings keyed by `(accountId, uppercase currency)`.
  static Map<(String accountId, String currency), int> recomputeBalancesByCurrency(
    Iterable<JournalEntry> entries,
  ) {
    final balances = <(String, String), int>{};
    for (final entry in entries) {
      for (final p in entry.postings) {
        final key = (p.accountId, _normCcy(p.currency));
        balances.update(key, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor);
      }
    }
    return balances;
  }

  /// Computes wallet cash, receivables/payables, and net worth in one currency.
  static ({int availableMinor, int receivablesMinor, int payablesMinor, int netWorthMinor}) computeSummary({
    required Iterable<LedgerAccount> accounts,
    Iterable<Counterparty> counterparties = const [],
    String? baseCurrency,
    Map<String, double> fxRatesToBase = const {},
  }) {
    final included = accounts
        .where((a) => a.includeInTotal && (a.accountClass == AccountClass.asset || a.accountClass == AccountClass.liability))
        .toList();
    final seenCurrencies = {
      for (final a in included) _normCcy(a.currency),
      for (final p in counterparties) _normCcy(p.currency),
    };
    final target = baseCurrency?.trim().toUpperCase();
    if (seenCurrencies.length > 1 && (target == null || target.isEmpty)) {
      throw ArgumentError('Specify a base currency when summarizing multiple currencies.');
    }
    final upperRates = {for (final e in fxRatesToBase.entries) _normCcy(e.key): e.value};
    int toBase(int amount, String currency) {
      final ccy = _normCcy(currency);
      if (target == null || target.isEmpty || ccy == target) return amount;
      final rate = upperRates[ccy];
      if (rate == null || !rate.isFinite || rate <= 0) {
        throw ArgumentError('Missing valid exchange rate from $ccy to $target.');
      }
      return Money.convertMinor(amount, fromCurrency: ccy, toCurrency: target, fxRate: rate);
    }

    var available = 0, receivables = 0, payables = 0;
    for (final a in included) {
      final amt = toBase(a.balanceMinor, a.currency);
      if (a.accountClass == AccountClass.asset) {
        available += amt;
      } else {
        amt < 0 ? payables += -amt : receivables += amt;
      }
    }
    for (final p in counterparties) {
      final amt = toBase(p.balanceMinor, p.currency);
      if (amt > 0) {
        receivables += amt;
      } else if (amt < 0) {
        payables += -amt;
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

  static Posting _leg(
    String accountId, AccountClass accountClass, int amountMinor,
    ({String currency, int baseAmountMinor, double fxRate}) conv, {
    bool negBase = false, String? counterpartyId,
  }) => Posting(
        accountId: accountId, accountClass: accountClass, amountMinor: amountMinor,
        currency: conv.currency, baseAmountMinor: negBase ? -conv.baseAmountMinor : conv.baseAmountMinor,
        fxRate: conv.fxRate, counterpartyId: counterpartyId,
      );

  static Posting _offsetOrExternal(
    String? walletId, AccountClass walletClass, int amountMinor,
    ({String currency, int baseAmountMinor, double fxRate}) conv, {required bool negBase,
  }) => (walletId != null && walletId.isNotEmpty)
          ? _leg(walletId, _requireFundingClass(walletClass), amountMinor, conv, negBase: negBase)
          : _leg(externalEquityAccountId(conv.currency), AccountClass.equity, amountMinor, conv, negBase: negBase);

  static void _requirePositive(int amountMinor) {
    if (amountMinor <= 0) throw ArgumentError('Amount must be greater than zero.');
  }

  static AccountClass _requireFundingClass(AccountClass c) =>
      (c == AccountClass.asset || c == AccountClass.liability)
          ? c
          : throw ArgumentError('Wallet must be a cash/bank account or card/loan.');

  static String _normCcy(String currency) => currency.trim().toUpperCase();
  static String _normCat(String category) {
    final trimmed = category.trim().toLowerCase();
    return trimmed.isEmpty ? 'general' : trimmed;
  }
}
