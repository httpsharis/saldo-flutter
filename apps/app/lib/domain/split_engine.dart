/// Exact minor-unit bill splitting and minimum-transfer debt simplification.
library;

import 'accounting_engine.dart';
import 'models.dart';

/// Allocates group bills without rounding drift and simplifies net debts.
abstract final class SplitEngine {
  /// Splits [totalMinor] across [participantIds] so outputs sum exactly.
  static Map<String, int> allocate({
    required int totalMinor, required List<String> participantIds, required SplitMode mode,
    Map<String, num> weightsOrValues = const {}, String? remainderReceiverId,
  }) {
    if (totalMinor < 0) throw ArgumentError('Amount must be zero or greater.');
    if (participantIds.isEmpty) throw ArgumentError('Split needs at least one person.');
    if (participantIds.toSet().length != participantIds.length) {
      throw ArgumentError('Each person can only appear once in a split.');
    }
    if (remainderReceiverId != null && !participantIds.contains(remainderReceiverId)) {
      throw ArgumentError('Remainder receiver must be part of the split.');
    }
    return switch (mode) {
      SplitMode.equal => _allocateEqual(totalMinor, participantIds, remainderReceiverId),
      SplitMode.exact => _allocateExact(totalMinor, participantIds, weightsOrValues),
      SplitMode.percentage => _allocateWeighted(totalMinor, participantIds, weightsOrValues, remainderReceiverId, expectPercentTotal: true),
      SplitMode.shares => _allocateWeighted(totalMinor, participantIds, weightsOrValues, remainderReceiverId, expectPercentTotal: false),
    };
  }

  /// Builds a balanced group bill entry counting only [selfId]'s share as spend.
  static JournalEntry buildGroupBill({
    required String id, required String groupId, required int totalMinor,
    required String currency, required String category, required String memo,
    required DateTime occurredAt, required String selfId, required String paidByMemberId,
    required List<String> participantIds, required SplitMode mode,
    String? walletId, AccountClass fundingClass = AccountClass.asset,
    String? baseCurrency, double? fxRate,
    Map<String, num> weightsOrValues = const {}, String? remainderReceiverId,
    String? sharedTabId, String? createdByUid,
  }) {
    if (totalMinor <= 0) throw ArgumentError('Amount must be greater than zero.');
    if (fundingClass != AccountClass.asset && fundingClass != AccountClass.liability) {
      throw ArgumentError('Wallet must be a cash/bank account or card/loan.');
    }
    final conv = AccountingEngine.resolveBase(totalMinor, currency, baseCurrency: baseCurrency, fxRate: fxRate);
    final shares = allocate(
      totalMinor: totalMinor, participantIds: participantIds, mode: mode,
      weightsOrValues: weightsOrValues, remainderReceiverId: remainderReceiverId,
    );
    final myShare = shares[selfId] ?? 0;
    final postings = <Posting>[];

    if (paidByMemberId == selfId) {
      if (walletId == null || walletId.isEmpty) {
        throw ArgumentError('Choose the wallet used to pay this bill.');
      }
      final baseShares = conv.fxRate == 1.0 && conv.baseAmountMinor == totalMinor
          ? shares
          : allocate(
              totalMinor: conv.baseAmountMinor, participantIds: participantIds, mode: SplitMode.shares,
              weightsOrValues: {for (final e in shares.entries) e.key: e.value},
              remainderReceiverId: remainderReceiverId ?? (participantIds.contains(selfId) ? selfId : null),
            );
      postings.add(Posting(
        accountId: walletId, accountClass: fundingClass, amountMinor: -totalMinor,
        currency: conv.currency, baseAmountMinor: -conv.baseAmountMinor, fxRate: conv.fxRate,
      ));
      if (myShare > 0) {
        postings.add(Posting(
          accountId: AccountingEngine.expenseAccountId(category, currency: conv.currency),
          accountClass: AccountClass.expense, amountMinor: myShare, currency: conv.currency,
          baseAmountMinor: baseShares[selfId] ?? 0, fxRate: conv.fxRate,
        ));
      }
      for (final pid in participantIds) {
        final share = pid == selfId ? 0 : (shares[pid] ?? 0);
        if (share > 0) {
          postings.add(Posting(
            accountId: AccountingEngine.personAccountId(pid), accountClass: AccountClass.counterparty,
            amountMinor: share, currency: conv.currency, baseAmountMinor: baseShares[pid] ?? 0,
            fxRate: conv.fxRate, counterpartyId: pid,
          ));
        }
      }
    } else {
      if (myShare <= 0) throw ArgumentError('Bill must include you as payer or participant.');
      final myConv = AccountingEngine.resolveBase(myShare, currency, baseCurrency: baseCurrency, fxRate: fxRate);
      postings.addAll([
        Posting(
          accountId: AccountingEngine.expenseAccountId(category, currency: myConv.currency),
          accountClass: AccountClass.expense, amountMinor: myShare, currency: myConv.currency,
          baseAmountMinor: myConv.baseAmountMinor, fxRate: myConv.fxRate,
        ),
        Posting(
          accountId: AccountingEngine.personAccountId(paidByMemberId), accountClass: AccountClass.counterparty,
          amountMinor: -myShare, currency: myConv.currency, baseAmountMinor: -myConv.baseAmountMinor,
          fxRate: myConv.fxRate, counterpartyId: paidByMemberId,
        ),
      ]);
    }

    AccountingEngine.assertBalanced(postings);
    return JournalEntry(
      id: id, occurredAt: occurredAt, memo: memo, category: category, postings: postings,
      groupId: groupId, sharedTabId: sharedTabId, createdByUid: createdByUid,
    );
  }

  /// Reduces zero-sum member balances (`+` receives, `-` owes) into minimal transfers.
  static List<SettlementTransfer> simplifyDebts(Map<String, int> netBalancesMinor) {
    if (netBalancesMinor.values.fold(0, (s, v) => s + v) != 0) {
      throw ArgumentError('Group balances must net to zero before simplifying.');
    }
    final debtors = {for (final e in netBalancesMinor.entries) if (e.value < 0) e.key: -e.value};
    final creditors = {for (final e in netBalancesMinor.entries) if (e.value > 0) e.key: e.value};
    final transfers = <SettlementTransfer>[];

    // Match exact opposite pairs first so symmetric groups stay optimal.
    final sortedDebtors = debtors.keys.toList()..sort((a, b) => _cmpAmtId(debtors[a]!, a, debtors[b]!, b));
    for (final debtor in sortedDebtors) {
      final owed = debtors[debtor];
      if (owed == null) continue;
      final matches = creditors.entries.where((c) => c.value == owed).map((c) => c.key).toList()..sort();
      if (matches.isEmpty) continue;
      transfers.add(SettlementTransfer(fromId: debtor, toId: matches.first, amountMinor: owed));
      debtors.remove(debtor);
      creditors.remove(matches.first);
    }

    while (debtors.isNotEmpty && creditors.isNotEmpty) {
      final d = debtors.entries.reduce((a, b) => _cmpAmtId(a.value, a.key, b.value, b.key) <= 0 ? a : b);
      final c = creditors.entries.reduce((a, b) => _cmpAmtId(a.value, a.key, b.value, b.key) <= 0 ? a : b);
      final amount = d.value < c.value ? d.value : c.value;
      transfers.add(SettlementTransfer(fromId: d.key, toId: c.key, amountMinor: amount));
      d.value == amount ? debtors.remove(d.key) : debtors[d.key] = d.value - amount;
      c.value == amount ? creditors.remove(c.key) : creditors[c.key] = c.value - amount;
    }
    return transfers;
  }

  static Map<String, int> _allocateEqual(int totalMinor, List<String> ids, String? receiverId) {
    final base = totalMinor ~/ ids.length;
    final rem = totalMinor % ids.length;
    final order = [?receiverId, for (final id in ids) if (id != receiverId) id];
    final bonus = order.take(rem).toSet();
    return {for (final id in ids) id: base + (bonus.contains(id) ? 1 : 0)};
  }

  static Map<String, int> _allocateExact(int totalMinor, List<String> ids, Map<String, num> values) {
    final result = <String, int>{};
    var sum = 0;
    for (final id in ids) {
      final raw = values[id] ?? 0;
      if (!raw.isFinite || raw < 0 || raw != raw.roundToDouble()) {
        throw ArgumentError('Each split amount must be a whole non-negative number.');
      }
      result[id] = raw.toInt();
      sum += result[id]!;
    }
    if (sum != totalMinor) throw ArgumentError('Split amounts must add up to the full bill total.');
    return result;
  }

  static Map<String, int> _allocateWeighted(
    int totalMinor, List<String> ids, Map<String, num> weights, String? receiverId, {
    required bool expectPercentTotal,
  }) {
    final parsed = ids.map((id) => _toDecimal(weights[id] ?? 0)).toList();
    final maxScale = parsed.fold(0, (m, d) => d.scale > m ? d.scale : m);
    final scaled = parsed.map((d) => d.mantissa * _pow10(maxScale - d.scale)).toList();
    final totalWeight = scaled.fold(BigInt.zero, (s, w) => s + w);

    if (expectPercentTotal) {
      final expected = BigInt.from(100) * _pow10(maxScale);
      if ((totalWeight - expected).abs() * BigInt.from(1000000) > expected) {
        throw ArgumentError('Percentages must add up to 100%.');
      }
    } else if (totalWeight <= BigInt.zero) {
      throw ArgumentError('Shares must add up to more than zero.');
    }

    final totalBig = BigInt.from(totalMinor);
    final floors = <int>[];
    final remainders = <BigInt>[];
    var floorSum = 0;
    for (final w in scaled) {
      final numVal = totalBig * w;
      final floor = (numVal ~/ totalWeight).toInt();
      floors.add(floor);
      remainders.add(numVal % totalWeight);
      floorSum += floor;
    }

    final order = List<int>.generate(ids.length, (i) => i)
      ..sort((a, b) {
        final cmp = remainders[b].compareTo(remainders[a]);
        if (cmp != 0) return cmp;
        final aRec = ids[a] == receiverId, bRec = ids[b] == receiverId;
        return aRec != bRec ? (aRec ? -1 : 1) : a.compareTo(b);
      });
    for (var i = 0; i < totalMinor - floorSum; i++) {
      floors[order[i]] += 1;
    }
    return {for (var i = 0; i < ids.length; i++) ids[i]: floors[i]};
  }

  static ({BigInt mantissa, int scale}) _toDecimal(num value) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError('Split weights must be non-negative finite numbers.');
    }
    if (value == 0) return (mantissa: BigInt.zero, scale: 0);
    final parts = value.toString().toLowerCase().split('e');
    final exp = parts.length > 1 ? int.parse(parts[1]) : 0;
    final dot = parts[0].indexOf('.');
    final fracLen = dot == -1 ? 0 : parts[0].length - dot - 1;
    final scale = fracLen - exp;
    final mantissa = BigInt.parse(parts[0].replaceAll('.', ''));
    return scale >= 0 ? (mantissa: mantissa, scale: scale) : (mantissa: mantissa * _pow10(-scale), scale: 0);
  }

  static BigInt _pow10(int exp) => BigInt.from(10).pow(exp);
  static int _cmpAmtId(int amtA, String idA, int amtB, String idB) {
    final cmp = amtB.compareTo(amtA);
    return cmp != 0 ? cmp : idA.compareTo(idB);
  }
}
