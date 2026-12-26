/// Immutable proposal, draft, preview, and conversation models for Saldo AI.
library;

import '../domain/models.dart';

/// Every mutation kind supported by the Always-Confirm AI Command Engine.
enum AiActionType {
  addExpense, addIncome, transfer, addTabCharge, addGroupBill,
  settlePerson, editEntry, voidEntry, upsertWallet, upsertBudget, upsertPackage,
}

/// Tappable option rendered inside a clarifying question bubble.
class AiClarifyOption {
  const AiClarifyOption({required this.label, required this.resolvedPrompt});

  final String label, resolvedPrompt;
}

/// One plain-English line of a deterministic dry-run impact preview.
class AiImpactLine {
  const AiImpactLine({
    required this.label, required this.value,
    this.isPositive = false, this.isNegative = false, bool? isNeutral,
  }) : isNeutral = isNeutral ?? (!isPositive && !isNegative);

  final String label, value;
  final bool isPositive, isNegative, isNeutral;
}

/// Exact dry-run breakdown displayed on the Always-Confirm preview card.
class AiImpactPreview {
  const AiImpactPreview({
    required this.headline, required this.summary, required this.lines,
    required this.touchesWallet, this.warning,
  });

  final String headline, summary;
  final List<AiImpactLine> lines;
  final bool touchesWallet;
  final String? warning;
}

/// Editable draft mutation produced by AI or local parser before user confirmation.
class AiActionDraft {
  AiActionDraft({
    required this.type, required this.amountMinor, required this.currency, required this.occurredAt,
    this.category = 'General', this.memo = '', this.walletId, this.toWalletId,
    this.counterpartyId, this.counterpartyName, this.groupId, this.groupName,
    this.paidBySelf = true, this.paidById,
    List<String> participantIds = const [], Map<String, String> participantNames = const {},
    this.splitMode = SplitMode.equal, Map<String, num> splitWeights = const {},
    this.keepSeparate = false, this.targetEntryId,
    this.budgetLimitMinor, this.cycleDays, this.accountClass,
  })  : participantIds = List.unmodifiable(participantIds),
        participantNames = Map.unmodifiable(participantNames),
        splitWeights = Map.unmodifiable(splitWeights);

  final AiActionType type;
  final int amountMinor;
  final String currency, category, memo;
  final DateTime occurredAt;
  final String? walletId, toWalletId, counterpartyId, counterpartyName;
  final String? groupId, groupName, paidById, targetEntryId;
  final bool paidBySelf, keepSeparate;
  final List<String> participantIds;
  final Map<String, String> participantNames;
  final SplitMode splitMode;
  final Map<String, num> splitWeights;
  final int? budgetLimitMinor, cycleDays;
  final AccountClass? accountClass;

  AiActionDraft copyWith({
    AiActionType? type, int? amountMinor, String? currency, String? category, String? memo,
    DateTime? occurredAt, String? walletId, bool clearWallet = false,
    String? toWalletId, bool clearToWallet = false,
    String? counterpartyId, bool clearCounterparty = false, String? counterpartyName,
    String? groupId, bool clearGroup = false, String? groupName,
    bool? paidBySelf, String? paidById, bool clearPaidBy = false,
    List<String>? participantIds, Map<String, String>? participantNames,
    SplitMode? splitMode, Map<String, num>? splitWeights, bool? keepSeparate,
    String? targetEntryId, bool clearTargetEntry = false,
    int? budgetLimitMinor, int? cycleDays, AccountClass? accountClass,
  }) => AiActionDraft(
        type: type ?? this.type, amountMinor: amountMinor ?? this.amountMinor,
        currency: currency ?? this.currency, category: category ?? this.category,
        memo: memo ?? this.memo, occurredAt: occurredAt ?? this.occurredAt,
        walletId: clearWallet ? null : (walletId ?? this.walletId),
        toWalletId: clearToWallet ? null : (toWalletId ?? this.toWalletId),
        counterpartyId: clearCounterparty ? null : (counterpartyId ?? this.counterpartyId),
        counterpartyName: counterpartyName ?? this.counterpartyName,
        groupId: clearGroup ? null : (groupId ?? this.groupId),
        groupName: groupName ?? this.groupName,
        paidBySelf: paidBySelf ?? this.paidBySelf,
        paidById: clearPaidBy ? null : (paidById ?? this.paidById),
        participantIds: participantIds ?? this.participantIds,
        participantNames: participantNames ?? this.participantNames,
        splitMode: splitMode ?? this.splitMode, splitWeights: splitWeights ?? this.splitWeights,
        keepSeparate: keepSeparate ?? this.keepSeparate,
        targetEntryId: clearTargetEntry ? null : (targetEntryId ?? this.targetEntryId),
        budgetLimitMinor: budgetLimitMinor ?? this.budgetLimitMinor,
        cycleDays: cycleDays ?? this.cycleDays, accountClass: accountClass ?? this.accountClass,
      );
}

/// Sealed result returned by `AiCommandEngine.analyze`.
sealed class AiProposal {
  const AiProposal({this.usedLiveGemini = false});
  final bool usedLiveGemini;
}

/// Read-only factual answer computed from live ledger data.
final class AiAnswerProposal extends AiProposal {
  const AiAnswerProposal({required this.message, super.usedLiveGemini});
  final String message;
}

/// Disambiguation prompt with tappable quick-choice options.
final class AiClarifyProposal extends AiProposal {
  const AiClarifyProposal({required this.question, required this.options, super.usedLiveGemini});
  final String question;
  final List<AiClarifyOption> options;
}

/// Editable mutation proposal waiting for explicit user confirmation.
final class AiConfirmProposal extends AiProposal {
  const AiConfirmProposal({
    required this.message, required this.draft, required this.preview, super.usedLiveGemini,
  });
  final String message;
  final AiActionDraft draft;
  final AiImpactPreview preview;
}

/// Receipt returned after confirming an [AiActionDraft], with 1-tap undo.
class AiExecutionResult {
  const AiExecutionResult({required this.summary, this.entryId, this.undo});
  final String summary;
  final String? entryId;
  final Future<void> Function()? undo;
}

/// One message turn in the command sheet transcript.
class AiTurn {
  const AiTurn({
    required this.isUser, required this.text, required this.timestamp,
    this.proposal, this.confirmed = false, this.undone = false,
  });

  final bool isUser, confirmed, undone;
  final String text;
  final DateTime timestamp;
  final AiProposal? proposal;

  AiTurn copyWith({String? text, AiProposal? proposal, bool? confirmed, bool? undone}) => AiTurn(
        isUser: isUser, text: text ?? this.text, timestamp: timestamp,
        proposal: proposal ?? this.proposal, confirmed: confirmed ?? this.confirmed, undone: undone ?? this.undone,
      );
}
