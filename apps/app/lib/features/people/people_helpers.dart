/// Shared pure entry/balance helpers, badges, and undo sheet for People hub.
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/backend_gateway.dart';
import '../../domain/accounting_engine.dart';
import '../../domain/models.dart';
import '../../domain/split_engine.dart';
import '../../state/app_scope.dart';
import '../../state/state_models.dart';

/// Filters out voided entries, reversals, and reversed originals; sorted newest first.
List<JournalEntry> activePeopleEntries(
  Iterable<JournalEntry> entries, {
  Iterable<JournalEntry> ledgerEntries = const [],
}) {
  final list = entries.toList();
  final reversedIds = {for (final e in [...list, ...ledgerEntries]) if (e.isReversal && e.reversesEntryId != null) e.reversesEntryId!};
  final voidedIds = {for (final e in ledgerEntries) if (e.status == EntryStatus.voided) e.id};
  final indexed = <(int, JournalEntry)>[];
  for (var i = 0; i < list.length; i++) {
    final e = list[i];
    if (e.status == EntryStatus.voided || e.isReversal || reversedIds.contains(e.id) || voidedIds.contains(e.id)) continue;
    indexed.add((i, e));
  }
  indexed.sort((a, b) {
    final cmp = b.$2.occurredAt.compareTo(a.$2.occurredAt);
    return cmp != 0 ? cmp : b.$1.compareTo(a.$1);
  });
  return [for (final item in indexed) item.$2];
}

/// Computes signed net balance (`+` they owe you, `-` you owe them) for a live 1-on-1 tab.
int computeLiveTabBalance(Iterable<JournalEntry> activeEntries, {required String selfUid}) {
  var net = 0;
  for (final e in activeEntries) {
    final cpSum = e.postings.where((p) => p.accountClass == AccountClass.counterparty).fold(0, (s, p) => s + p.amountMinor);
    final byOther = e.createdByUid != null && e.createdByUid!.isNotEmpty && selfUid.isNotEmpty && e.createdByUid != selfUid;
    net += byOther ? -cpSum : cpSum;
  }
  return net;
}

/// Computes zero-sum net balances (`+` receives, `-` owes) for a live shared group.
Map<String, int> computeLiveGroupBalances(
  Iterable<JournalEntry> entries, {
  required String selfId,
  Iterable<JournalEntry> ledgerEntries = const [],
}) {
  final nets = <String, int>{};
  for (final entry in activePeopleEntries(entries, ledgerEntries: ledgerEntries)) {
    final isWalletBill = entry.postings.any((p) => p.accountClass != AccountClass.counterparty);
    final creator = (entry.createdByUid != null && entry.createdByUid!.isNotEmpty) ? entry.createdByUid! : selfId;
    for (final p in entry.postings) {
      if (p.accountClass != AccountClass.counterparty) continue;
      final id = p.counterpartyId ?? p.accountId.replaceFirst('person:', '');
      if (isWalletBill) {
        nets.update(id, (v) => v - p.amountMinor, ifAbsent: () => -p.amountMinor);
        nets.update(creator, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor);
      } else {
        nets.update(id, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor);
      }
    }
  }
  return {for (final e in nets.entries) if (e.value != 0) e.key: e.value};
}

/// Builds a balanced group bill entry for live shared groups matching local group math.
JournalEntry buildLiveGroupEntry({
  required String groupId, required String selfId, required String paidByMemberId,
  required int totalMinor, required String currency, required String category,
  required String memo, required List<String> participantIds, required SplitMode mode,
  Map<String, num> weightsOrValues = const {}, String? walletId, DateTime? occurredAt,
  String? createdByUid,
}) {
  final at = (occurredAt ?? DateTime.now()).toUtc();
  if (walletId != null && walletId.isNotEmpty && paidByMemberId == selfId) {
    return SplitEngine.buildGroupBill(
      id: newScopedId('gbill'), groupId: groupId, totalMinor: totalMinor, currency: currency,
      category: category, memo: memo, occurredAt: at, selfId: selfId, paidByMemberId: paidByMemberId,
      participantIds: participantIds, mode: mode, walletId: walletId,
      weightsOrValues: weightsOrValues, createdByUid: createdByUid,
    );
  }
  final shares = SplitEngine.allocate(totalMinor: totalMinor, participantIds: participantIds, mode: mode, weightsOrValues: weightsOrValues);
  final nets = <String, int>{paidByMemberId: totalMinor};
  for (final s in shares.entries) { nets.update(s.key, (v) => v - s.value, ifAbsent: () => -s.value); }
  final postings = [
    for (final e in nets.entries)
      if (e.value != 0)
        Posting(accountId: AccountingEngine.personAccountId(e.key), accountClass: AccountClass.counterparty, amountMinor: e.value, currency: currency.trim().toUpperCase(), counterpartyId: e.key),
  ];
  if (postings.length >= 2) AccountingEngine.assertBalanced(postings);
  return JournalEntry(id: newScopedId('gbill'), occurredAt: at, memo: memo, category: category, postings: postings, groupId: groupId, createdByUid: createdByUid);
}

/// Subtle Forest Emerald badge marking a live multi-user tab or group.
Widget liveBadge() => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: SaldoColors.emeraldSoft, borderRadius: BorderRadius.circular(999)),
      child: const Text('Live', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: SaldoColors.emerald)),
    );

/// Warm stone monogram avatar for a person or group.
Widget monogramAvatar(String name, {bool isGroup = false, Color? bg, Color? fg}) {
  final trimmed = name.trim();
  return ExcludeSemantics(
    child: Container(
      width: 42, height: 42, alignment: Alignment.center, padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: bg ?? SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(isGroup ? 14 : 999)),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: isGroup
            ? Icon(Icons.groups_outlined, size: 20, color: fg ?? SaldoColors.ink)
            : Text(trimmed.isEmpty ? '?' : trimmed[0].toUpperCase(), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg ?? SaldoColors.ink)),
      ),
    ),
  );
}

/// Opens a confirmation sheet to undo a 1-on-1 tab or group entry safely.
Future<void> showUndoPeopleEntrySheet(
  BuildContext context, {
  required JournalEntry entry, required String title, required String subtitle,
  required String confirmLabel, required String explanation, SharedRecord? liveRec,
}) => showSaldoSheet<void>(
      context: context, title: title,
      builder: (_) => _UndoPeopleEntryBody(entry: entry, subtitle: subtitle, confirmLabel: confirmLabel, explanation: explanation, liveRec: liveRec),
    );

class _UndoPeopleEntryBody extends StatefulWidget {
  const _UndoPeopleEntryBody({required this.entry, required this.subtitle, required this.confirmLabel, required this.explanation, this.liveRec});
  final JournalEntry entry;
  final String subtitle, confirmLabel, explanation;
  final SharedRecord? liveRec;
  @override
  State<_UndoPeopleEntryBody> createState() => _UndoPeopleEntryBodyState();
}

class _UndoPeopleEntryBodyState extends State<_UndoPeopleEntryBody> {
  bool _saving = false;
  String? _error;

  bool _isBlockedOtherCreator(String uid) {
    if (widget.liveRec == null) return false;
    final hasWallet = widget.entry.postings.any((p) => p.accountClass == AccountClass.asset || p.accountClass == AccountClass.liability);
    return hasWallet && widget.entry.createdByUid != null && widget.entry.createdByUid!.isNotEmpty && widget.entry.createdByUid != uid;
  }

  Future<void> _undo() async {
    if (_saving) return;
    final people = AppScope.peopleOf(context), ledger = AppScope.ledgerOf(context), auth = AppScope.authOf(context).state;
    if (_isBlockedOtherCreator(auth.uid)) return;
    setState(() { _saving = true; _error = null; });
    try {
      if (widget.liveRec != null) {
        final rev = AccountingEngine.buildReversal(id: newScopedId('rev'), original: widget.entry, occurredAt: DateTime.now().toUtc(), createdByUid: auth.uid);
        if (ledger.state.entries.any((e) => e.id == widget.entry.id)) {
          await ledger.commitEntry(rev, voidEntryId: widget.entry.id, rollupOccurredAtOverride: widget.entry.occurredAt);
        }
        await people.appendLiveSharedEntry(kind: widget.liveRec!.kind, targetId: widget.liveRec!.id, entry: rev);
      } else {
        await people.voidPeopleEntry(widget.entry.id);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = _isBlockedOtherCreator(AppScope.authOf(context).state.uid);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.entry.memo.isEmpty ? widget.entry.category : widget.entry.memo, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(widget.subtitle, style: SaldoText.numeral(const TextStyle(fontSize: 13.5, color: SaldoColors.inkMuted))),
        ]),
      ),
      const SizedBox(height: 12),
      Text(blocked ? 'Only the person who paid from their wallet can undo this entry.' : widget.explanation, style: TextStyle(fontSize: 13, color: blocked ? SaldoColors.terracotta : SaldoColors.inkMuted)),
      if (_error != null) ...[const SizedBox(height: 8), Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13)))],
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Keep'))),
        const SizedBox(width: 10),
        Expanded(child: FilledButton(style: FilledButton.styleFrom(backgroundColor: SaldoColors.terracotta), onPressed: (_saving || blocked) ? null : _undo, child: Text(_saving ? 'Undoing...' : widget.confirmLabel))),
      ]),
    ]);
  }
}
