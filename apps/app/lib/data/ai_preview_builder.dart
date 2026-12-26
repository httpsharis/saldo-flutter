/// Deterministic dry-run preview builder for Always-Confirm AI action drafts.
library;

import '../core/money.dart';
import '../domain/accounting_engine.dart';
import '../domain/models.dart';
import '../domain/search_engine.dart';
import '../domain/split_engine.dart';
import '../state/state_models.dart';
import 'ai_local_resolver.dart';
import 'ai_models.dart';

/// Computes exact, plain-English dry-run impact lines without mutating state.
abstract final class AiPreviewBuilder {
  static AiImpactPreview build(AiActionDraft draft, LedgerViewState ledger, PeopleState people) {
    final ccy = draft.currency.isEmpty ? ledger.currency : draft.currency;
    String fmt(int m) => Money.formatCompactMinor(m, currency: ccy);
    LedgerAccount? wallet(String? id) => id == null ? null : ledger.accounts.where((w) => w.id == id).firstOrNull;
    Counterparty? contact(String? id) => id == null ? null : people.contacts.where((c) => c.id == id).firstOrNull;
    final primary = ledger.accounts.where((w) => w.isPrimary).firstOrNull ?? ledger.accounts.firstOrNull;

    String? check(void Function() fn) {
      try { fn(); return null; } on ArgumentError catch (e) { return e.message?.toString() ?? e.toString(); } on StateError catch (e) { return e.message; }
    }

    switch (draft.type) {
      case AiActionType.addExpense:
        final w = wallet(draft.walletId) ?? primary;
        final warn = w == null
            ? 'Add a wallet first before recording this.'
            : check(() => AccountingEngine.buildExpense(
                id: 'p', amountMinor: draft.amountMinor, currency: ccy, category: draft.category,
                memo: draft.memo, occurredAt: draft.occurredAt, walletId: w.id, fundingClass: w.accountClass,
              ));
        return AiImpactPreview(
          headline: 'Add ${draft.category} expense', summary: '${fmt(draft.amountMinor)} from ${w?.name ?? 'wallet'}',
          touchesWallet: w != null, warning: warn,
          lines: [
            AiImpactLine(label: 'Amount', value: '-${fmt(draft.amountMinor)}', isNegative: true),
            AiImpactLine(label: 'Category', value: draft.category),
            if (w != null) AiImpactLine(label: w.name, value: '${fmt(w.balanceMinor)} -> ${fmt(w.balanceMinor - draft.amountMinor)}', isNegative: true),
            if (draft.memo.isNotEmpty) AiImpactLine(label: 'Note', value: draft.memo),
          ],
        );

      case AiActionType.addIncome:
        final w = wallet(draft.walletId) ?? primary;
        final warn = w == null
            ? 'Add a wallet first before recording this.'
            : check(() => AccountingEngine.buildIncome(
                id: 'p', amountMinor: draft.amountMinor, currency: ccy, category: draft.category,
                memo: draft.memo, occurredAt: draft.occurredAt, walletId: w.id, targetClass: w.accountClass,
              ));
        return AiImpactPreview(
          headline: 'Add ${draft.category} income', summary: '+${fmt(draft.amountMinor)} into ${w?.name ?? 'wallet'}',
          touchesWallet: w != null, warning: warn,
          lines: [
            AiImpactLine(label: 'Amount', value: '+${fmt(draft.amountMinor)}', isPositive: true),
            AiImpactLine(label: 'Category', value: draft.category),
            if (w != null) AiImpactLine(label: w.name, value: '${fmt(w.balanceMinor)} -> ${fmt(w.balanceMinor + draft.amountMinor)}', isPositive: true),
          ],
        );

      case AiActionType.transfer:
        final fromW = wallet(draft.walletId), toW = wallet(draft.toWalletId);
        final warn = ledger.accounts.isEmpty
            ? 'Add a wallet first before recording this.'
            : check(() => AccountingEngine.buildTransfer(
                id: 'p', amountMinor: draft.amountMinor, currency: ccy, fromWalletId: fromW?.id ?? '',
                toWalletId: toW?.id ?? '', memo: draft.memo, occurredAt: draft.occurredAt,
                fromClass: fromW?.accountClass ?? AccountClass.asset, toClass: toW?.accountClass ?? AccountClass.asset,
              ));
        return AiImpactPreview(
          headline: 'Transfer between wallets', summary: '${fmt(draft.amountMinor)} from ${fromW?.name ?? '?'} to ${toW?.name ?? '?'}',
          touchesWallet: true, warning: warn,
          lines: [
            AiImpactLine(label: 'Amount', value: fmt(draft.amountMinor)),
            if (fromW != null) AiImpactLine(label: fromW.name, value: '-${fmt(draft.amountMinor)}', isNegative: true),
            if (toW != null) AiImpactLine(label: toW.name, value: '+${fmt(draft.amountMinor)}', isPositive: true),
          ],
        );

      case AiActionType.addTabCharge:
        final existing = contact(draft.counterpartyId);
        final name = existing?.name ?? draft.counterpartyName ?? 'Person';
        final w = draft.keepSeparate ? null : wallet(draft.walletId);
        final warn = check(() => AccountingEngine.buildDirectTabCharge(
          id: 'p', counterpartyId: existing?.id ?? 'new', amountMinor: draft.amountMinor,
          youPaid: draft.paidBySelf, countAsExpense: false, occurredAt: draft.occurredAt,
          currency: ccy, memo: draft.memo, walletId: w?.id, walletClass: w?.accountClass ?? AccountClass.asset,
        ));
        final next = (existing?.balanceMinor ?? 0) + (draft.paidBySelf ? draft.amountMinor : -draft.amountMinor);
        return AiImpactPreview(
          headline: 'Update tab with $name', summary: '${draft.paidBySelf ? 'You paid' : '$name paid'} ${fmt(draft.amountMinor)}',
          touchesWallet: w != null, warning: warn,
          lines: [
            AiImpactLine(label: 'Amount', value: fmt(draft.amountMinor)),
            AiImpactLine(label: 'New balance', value: _balText(name, next, fmt), isPositive: next > 0, isNegative: next < 0),
            AiImpactLine(label: 'Wallets', value: w != null ? '${w.name} ${draft.paidBySelf ? '-' : '+'}${fmt(draft.amountMinor)}' : 'Untouched', isNegative: w != null && draft.paidBySelf, isPositive: w != null && !draft.paidBySelf),
            if (existing == null) AiImpactLine(label: 'Contact', value: 'Will add $name'),
          ],
        );

      case AiActionType.addGroupBill:
        final ids = draft.participantIds.isEmpty ? const ['self'] : draft.participantIds;
        final w = (draft.paidBySelf && !draft.keepSeparate) ? (wallet(draft.walletId) ?? primary) : null;
        final payerId = draft.paidBySelf ? 'self' : (draft.paidById ?? ids.last);
        final payerName = draft.paidBySelf ? 'You' : (draft.participantNames[payerId] ?? contact(payerId)?.name ?? payerId);
        Map<String, int> shares = const {};
        final warn = check(() {
          shares = SplitEngine.allocate(totalMinor: draft.amountMinor, participantIds: ids, mode: draft.splitMode, weightsOrValues: draft.splitWeights);
          if (draft.paidBySelf && !draft.keepSeparate && w == null) {
            throw ArgumentError('Add a wallet first before recording this.');
          }
          if (w != null) {
            SplitEngine.buildGroupBill(
              id: 'p', groupId: draft.groupId ?? 'new', totalMinor: draft.amountMinor, currency: ccy,
              category: draft.category, memo: draft.memo, occurredAt: draft.occurredAt, selfId: 'self',
              paidByMemberId: 'self', participantIds: ids, mode: draft.splitMode, walletId: w.id,
              fundingClass: w.accountClass, weightsOrValues: draft.splitWeights,
            );
          }
        });
        final myShare = shares['self'] ?? 0;
        return AiImpactPreview(
          headline: 'Split ${draft.memo.isEmpty ? 'bill' : draft.memo}', summary: '${fmt(draft.amountMinor)} across ${ids.length} people',
          touchesWallet: w != null, warning: warn,
          lines: [
            AiImpactLine(label: 'Total', value: fmt(draft.amountMinor)),
            AiImpactLine(label: 'Paid by', value: payerName),
            if (myShare > 0) AiImpactLine(label: 'Your share (${draft.category})', value: fmt(myShare)),
            if (draft.paidBySelf)
              for (final pid in ids.where((id) => id != 'self'))
                AiImpactLine(label: '${draft.participantNames[pid] ?? contact(pid)?.name ?? pid} owes you', value: fmt(shares[pid] ?? 0), isPositive: true)
            else if (myShare > 0)
              AiImpactLine(label: 'You owe $payerName', value: fmt(myShare), isNegative: true),
            AiImpactLine(label: w != null ? w.name : 'Wallets', value: w != null ? '-${fmt(draft.amountMinor)}' : 'Untouched', isNegative: w != null),
          ],
        );

      case AiActionType.settlePerson:
        final existing = contact(draft.counterpartyId);
        final name = existing?.name ?? draft.counterpartyName ?? 'Person';
        final w = draft.keepSeparate ? null : wallet(draft.walletId);
        final warn = check(() => AccountingEngine.buildSettlement(
          id: 'p', counterpartyId: existing?.id ?? 'new', amountMinor: draft.amountMinor,
          youPaidThem: draft.paidBySelf, occurredAt: draft.occurredAt, currency: ccy,
          memo: draft.memo, walletId: w?.id, walletClass: w?.accountClass ?? AccountClass.asset,
        ));
        final next = (existing?.balanceMinor ?? 0) + (draft.paidBySelf ? draft.amountMinor : -draft.amountMinor);
        return AiImpactPreview(
          headline: 'Settle with $name',
          summary: draft.paidBySelf ? 'You paid $name ${fmt(draft.amountMinor)}' : '$name paid you ${fmt(draft.amountMinor)}',
          touchesWallet: w != null, warning: warn,
          lines: [
            AiImpactLine(label: 'Amount', value: fmt(draft.amountMinor)),
            AiImpactLine(label: 'Remaining balance', value: _balText(name, next, fmt), isPositive: next > 0, isNegative: next < 0),
            AiImpactLine(label: 'Wallets', value: w != null ? '${w.name} ${draft.paidBySelf ? '-' : '+'}${fmt(draft.amountMinor)}' : 'Settled outside wallets', isNegative: w != null && draft.paidBySelf, isPositive: w != null && !draft.paidBySelf),
          ],
        );

      case AiActionType.voidEntry:
        final orig = AiLocalResolver.activeEntries(ledger, people).where((e) => e.id == draft.targetEntryId).firstOrNull;
        final warn = orig == null ? 'Could not find that transaction.' : check(() => AccountingEngine.buildReversal(id: 'p', original: orig, occurredAt: DateTime.now().toUtc()));
        final touches = orig?.postings.any((p) => p.accountClass == AccountClass.asset || p.accountClass == AccountClass.liability) ?? false;
        return AiImpactPreview(
          headline: 'Remove transaction',
          summary: orig == null ? 'Missing transaction' : 'Undo "${orig.memo}" (${fmt(SearchEngine.primaryAmountMinor(orig))})',
          touchesWallet: touches, warning: warn,
          lines: [
            if (orig != null) AiImpactLine(label: 'Transaction', value: orig.memo),
            if (orig != null) AiImpactLine(label: 'Amount', value: fmt(SearchEngine.primaryAmountMinor(orig))),
            AiImpactLine(label: 'Wallets', value: touches ? 'Balance restored' : 'Untouched', isPositive: touches),
          ],
        );

      case AiActionType.editEntry:
        final orig = AiLocalResolver.activeEntries(ledger, people).where((e) => e.id == draft.targetEntryId).firstOrNull;
        final origKind = orig == null ? null : SearchEngine.classifyEntry(orig);
        final origAmt = orig == null ? 0 : SearchEngine.primaryAmountMinor(orig);
        final warn = orig == null
            ? 'Could not find that transaction.'
            : (origKind == EntryKindFilter.split || origKind == EntryKindFilter.tab)
                ? 'Splits and person tabs cannot be edited directly—undo and add a new one instead.'
                : (draft.amountMinor <= 0 ? 'Amount must be greater than zero.' : null);
        return AiImpactPreview(
          headline: 'Update transaction', summary: 'Change "${orig?.memo ?? draft.memo}" from ${fmt(origAmt)} to ${fmt(draft.amountMinor)}',
          touchesWallet: true, warning: warn,
          lines: [
            AiImpactLine(label: 'Previous', value: fmt(origAmt)),
            AiImpactLine(label: 'Updated', value: fmt(draft.amountMinor), isNegative: draft.amountMinor > origAmt, isPositive: draft.amountMinor < origAmt),
            AiImpactLine(label: 'Category', value: draft.category),
          ],
        );

      case AiActionType.upsertWallet:
        return AiImpactPreview(
          headline: 'Save wallet', summary: '${draft.memo} (${fmt(draft.amountMinor)})', touchesWallet: true,
          lines: [AiImpactLine(label: 'Wallet', value: draft.memo), AiImpactLine(label: 'Starting balance', value: fmt(draft.amountMinor))],
        );

      case AiActionType.upsertBudget:
        final limit = draft.budgetLimitMinor ?? draft.amountMinor;
        return AiImpactPreview(
          headline: 'Set ${draft.category} budget', summary: '${fmt(limit)} per month', touchesWallet: false,
          lines: [AiImpactLine(label: 'Category', value: draft.category), AiImpactLine(label: 'Monthly limit', value: fmt(limit)), const AiImpactLine(label: 'Wallets', value: 'Untouched')],
        );

      case AiActionType.upsertPackage:
        final days = draft.cycleDays ?? 30;
        return AiImpactPreview(
          headline: 'Add recurring package', summary: '${draft.memo} · ${fmt(draft.amountMinor)} every $days days', touchesWallet: false,
          lines: [AiImpactLine(label: 'Package', value: draft.memo), AiImpactLine(label: 'Amount', value: fmt(draft.amountMinor)), AiImpactLine(label: 'Cycle', value: 'Every $days days'), const AiImpactLine(label: 'Wallets', value: 'Untouched')],
        );
    }
  }

  static String _balText(String name, int bal, String Function(int) fmt) =>
      bal == 0 ? 'Settled up with $name' : (bal > 0 ? '$name owes you ${fmt(bal)}' : 'You owe $name ${fmt(-bal)}');
}
