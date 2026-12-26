/// Dedicated Splitwise Group detail screen with balances, simplified debts, and bills.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/backend_gateway.dart';
import '../../domain/models.dart';
import '../../domain/split_engine.dart';
import '../../state/app_scope.dart';
import '../home/entry_sheets.dart';
import 'people_helpers.dart';
import 'people_sheets.dart';
import 'split_composer_sheet.dart';

/// Displays group member balances, "Who pays whom" transfers with 1-tap Settle, and bills.
class GroupDetailScreen extends StatelessWidget {
  const GroupDetailScreen({super.key, this.groupId, this.sharedGroupId}) : assert(groupId != null || sharedGroupId != null);

  final String? groupId, sharedGroupId;

  @override
  Widget build(BuildContext context) {
    final people = AppScope.peopleOf(context), ledger = AppScope.ledgerOf(context), auth = AppScope.authOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([people, ledger, auth]),
      builder: (ctx, _) {
        final liveRec = sharedGroupId == null ? null : people.state.sharedGroups.where((r) => r.id == sharedGroupId).firstOrNull;
        final localGroup = groupId == null ? null : people.state.groups.where((g) => g.id == groupId).firstOrNull;
        final isLive = liveRec != null, id = liveRec?.id ?? localGroup?.id ?? groupId ?? sharedGroupId ?? '';
        final name = liveRec?.name ?? localGroup?.name ?? 'Group', ccy = liveRec?.currency ?? localGroup?.currency ?? ledger.state.currency;
        final selfId = isLive && auth.state.uid.isNotEmpty ? auth.state.uid : 'self';
        final memberIds = isLive ? liveRec.memberUids : (localGroup?.memberIds ?? const <String>[]);
        final memberNames = <String, String>{if (isLive) ...liveRec.memberNames else ...?localGroup?.memberNames, selfId: 'You'};
        String nameOf(String mid) => mid == selfId ? 'You' : (memberNames[mid] ?? people.state.contacts.where((c) => c.id == mid).firstOrNull?.name ?? mid);

        final rawEntries = isLive ? (people.state.sharedEntriesByKey['group:${liveRec.id}'] ?? const <JournalEntry>[]) : people.state.groupEntries.where((e) => e.groupId == id).toList();
        final activeBills = activePeopleEntries(rawEntries, ledgerEntries: ledger.state.entries);
        final nets = isLive ? computeLiveGroupBalances(rawEntries, selfId: selfId, ledgerEntries: ledger.state.entries) : people.groupNetBalancesMinor(id, selfId: selfId);
        final transfers = isLive ? (nets.isEmpty ? const <SettlementTransfer>[] : SplitEngine.simplifyDebts(nets)) : people.simplifiedDebtsForGroup(id, selfId: selfId);
        final orderedMembers = <String>{...memberIds, ...nets.keys}.toList();

        return Scaffold(
          backgroundColor: SaldoColors.canvas,
          appBar: AppBar(
            title: Row(children: [
              Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (isLive) ...[const SizedBox(width: 8), liveBadge()],
            ]),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Center(child: saldoPill(
                  'Invite', active: false, icon: Icons.link_rounded,
                  onTap: () => showInviteShareSheet(ctx, kind: 'group', targetId: id, displayName: name, needsCloudRecord: !isLive && !(localGroup?.isSharedLive ?? false), currency: ccy),
                )),
              ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
                children: [
                  _buildTopBar(ctx, id: id, members: orderedMembers, nameOf: nameOf),
                  const SizedBox(height: 14),
                  _buildBalancesCard(orderedMembers, nets, nameOf, ccy),
                  const SizedBox(height: 14),
                  _buildSimplifiedDebtsCard(ctx, groupId: id, selfId: selfId, ccy: ccy, transfers: transfers, nameOf: nameOf, liveRec: liveRec),
                  const SizedBox(height: 20),
                  Text('Group bills', style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  if (activeBills.isEmpty)
                    SaldoCard(child: SaldoEmptyState(
                      icon: Icons.receipt_long_outlined, title: 'No group bills yet',
                      subtitle: 'Add a shared bill to split evenly, by exact amounts, percentages, or shares.',
                      actionLabel: 'Add bill', onAction: () => showSplitComposerSheet(ctx, initialGroupId: id),
                    ))
                  else
                    for (final bill in activeBills) ...[_buildBillTile(ctx, bill: bill, ccy: ccy, nameOf: nameOf, selfId: selfId, liveRec: liveRec), const SizedBox(height: 10)],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(BuildContext context, {required String id, required List<String> members, required String Function(String) nameOf}) => Wrap(
        alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8,
        children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final mid in members)
              Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(999)), child: Text(nameOf(mid), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted))),
          ]),
          saldoPill('+ Add bill', active: true, onTap: () => showSplitComposerSheet(context, initialGroupId: id)),
        ],
      );

  Widget _buildBalancesCard(List<String> members, Map<String, int> nets, String Function(String) nameOf, String ccy) {
    final maxAbs = nets.values.fold(0, (m, v) => v.abs() > m ? v.abs() : m);
    return SaldoCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Member balances', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
        const SizedBox(height: 12),
        if (members.isEmpty) const Text('Add members to track balances.', style: TextStyle(fontSize: 13, color: SaldoColors.inkMuted))
        else for (var i = 0; i < members.length; i++) ...[if (i > 0) const SizedBox(height: 10), _balanceBarRow(nameOf(members[i]), nets[members[i]] ?? 0, maxAbs, ccy)],
      ]),
    );
  }

  Widget _balanceBarRow(String label, int net, int maxAbs, String ccy) {
    final color = net > 0 ? SaldoColors.emerald : (net < 0 ? SaldoColors.terracotta : SaldoColors.inkMuted);
    final soft = net > 0 ? SaldoColors.emeraldSoft : (net < 0 ? SaldoColors.terracottaSoft : SaldoColors.surfaceMuted);
    final ratio = maxAbs <= 0 ? 0.0 : (net.abs() / maxAbs).clamp(0.06, 1.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
        const SizedBox(width: 8),
        Text(net == 0 ? 'Settled' : Money.formatCompactMinor(net, currency: ccy, signed: true), style: SaldoText.numeral(TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color))),
      ]),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(height: 7, color: soft, alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: net == 0 ? 0 : ratio, child: Container(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999))))),
      ),
    ]);
  }

  Widget _buildSimplifiedDebtsCard(BuildContext context, {required String groupId, required String selfId, required String ccy, required List<SettlementTransfer> transfers, required String Function(String) nameOf, SharedRecord? liveRec}) => SaldoCard(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Who pays whom', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
          const SizedBox(height: 10),
          if (transfers.isEmpty)
            const Row(children: [
              Icon(Icons.check_circle_outline_rounded, size: 18, color: SaldoColors.emerald), SizedBox(width: 8),
              Expanded(child: Text('Everyone is settled up.', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: SaldoColors.ink))),
            ])
          else
            for (var i = 0; i < transfers.length; i++) ...[
              if (i > 0) const Divider(height: 18),
              _transferRow(context, groupId: groupId, selfId: selfId, ccy: ccy, t: transfers[i], nameOf: nameOf, liveRec: liveRec),
            ],
        ]),
      );

  Widget _transferRow(BuildContext context, {required String groupId, required String selfId, required String ccy, required SettlementTransfer t, required String Function(String) nameOf, SharedRecord? liveRec}) {
    final summary = '${nameOf(t.fromId)} pays ${nameOf(t.toId)} · ${Money.formatCompactMinor(t.amountMinor, currency: ccy)}';
    return Row(children: [
      Expanded(child: Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: SaldoText.numeral(const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink)))),
      const SizedBox(width: 10),
      saldoPill('Settle', active: true, onTap: () => showSaldoSheet<void>(context: context, title: 'Confirm settlement', builder: (_) => _GroupSettleSheet(groupId: groupId, selfId: selfId, currency: ccy, transfer: t, summary: summary, liveRec: liveRec))),
    ]);
  }

  Widget _buildBillTile(BuildContext context, {required JournalEntry bill, required String ccy, required String Function(String) nameOf, required String selfId, SharedRecord? liveRec}) {
    final billCcy = bill.postings.isNotEmpty ? bill.postings.first.currency : ccy, isSettle = bill.category.toLowerCase() == 'settlement';
    final amt = _billAmountInfo(bill, isSettle: isSettle);
    final payerId = _inferPayerId(bill, selfId, isLive: liveRec != null);
    final meta = '${nameOf(payerId)} paid · ${bill.category} · ${DateFormat('MMM d').format(bill.occurredAt.toLocal())}';
    final amtStr = Money.formatCompactMinor(amt.amountMinor, currency: billCcy);
    return SaldoCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), radius: 20,
      onTap: () => showUndoPeopleEntrySheet(
        context, entry: bill, title: 'Undo group bill', subtitle: '$meta · ${amt.isNetSplit ? "Net split " : ""}$amtStr',
        confirmLabel: 'Undo bill', explanation: 'Undoing removes this bill from group balances and restores any linked wallet.', liveRec: liveRec,
      ),
      child: Row(children: [
        Container(width: 38, height: 38, decoration: BoxDecoration(color: isSettle ? SaldoColors.emeraldSoft : SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(12)), child: Icon(categoryIcon(bill.category), size: 18, color: isSettle ? SaldoColors.emerald : SaldoColors.ink)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(bill.memo.isEmpty ? bill.category : bill.memo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
          const SizedBox(height: 2),
          Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: SaldoColors.inkMuted)),
        ])),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(amtStr, style: SaldoText.numeral(const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: SaldoColors.ink))),
          if (amt.isNetSplit) const Text('Net split', style: TextStyle(fontSize: 11, color: SaldoColors.inkMuted)),
        ]),
      ]),
    );
  }

  ({int amountMinor, bool isNetSplit}) _billAmountInfo(JournalEntry bill, {required bool isSettle}) {
    final walletOut = bill.postings.where((p) => (p.accountClass == AccountClass.asset || p.accountClass == AccountClass.liability) && p.amountMinor < 0).fold(0, (s, p) => s - p.amountMinor);
    if (walletOut > 0) return (amountMinor: walletOut, isNetSplit: false);
    final posSum = bill.postings.where((p) => p.amountMinor > 0).fold(0, (s, p) => s + p.amountMinor);
    return (amountMinor: posSum, isNetSplit: !isSettle && bill.postings.length >= 2);
  }

  String _inferPayerId(JournalEntry bill, String selfId, {required bool isLive}) {
    if (bill.postings.any((p) => p.accountClass == AccountClass.asset || p.accountClass == AccountClass.liability)) {
      return (isLive && bill.createdByUid != null && bill.createdByUid!.isNotEmpty) ? bill.createdByUid! : selfId;
    }
    final top = bill.postings.where((p) => p.accountClass == AccountClass.counterparty && p.amountMinor > 0).firstOrNull;
    return top?.counterpartyId ?? top?.accountId.replaceFirst('person:', '') ?? selfId;
  }
}

class _GroupSettleSheet extends StatefulWidget {
  const _GroupSettleSheet({required this.groupId, required this.selfId, required this.currency, required this.transfer, required this.summary, this.liveRec});
  final String groupId, selfId, currency, summary;
  final SettlementTransfer transfer;
  final SharedRecord? liveRec;
  @override
  State<_GroupSettleSheet> createState() => _GroupSettleSheetState();
}

class _GroupSettleSheetState extends State<_GroupSettleSheet> {
  bool _useWallet = false, _saving = false, _init = false;
  String? _walletId, _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final wallets = AppScope.ledgerOf(context).state.accounts;
    if (wallets.isNotEmpty) _walletId = wallets.where((w) => w.isPrimary).firstOrNull?.id ?? wallets.first.id;
  }

  Future<void> _confirm() async {
    if (_saving) return;
    final people = AppScope.peopleOf(context), ledger = AppScope.ledgerOf(context), auth = AppScope.authOf(context).state;
    final canWallet = widget.transfer.fromId == widget.selfId, chosenWallet = (canWallet && _useWallet) ? _walletId : null;
    if (canWallet && _useWallet && (chosenWallet == null || chosenWallet.isEmpty)) { setState(() => _error = 'Choose a wallet or keep outside wallets.'); return; }
    setState(() { _saving = true; _error = null; });
    try {
      if (widget.liveRec != null) {
        final entry = buildLiveGroupEntry(groupId: widget.groupId, selfId: widget.selfId, paidByMemberId: widget.transfer.fromId, totalMinor: widget.transfer.amountMinor, currency: widget.currency, category: 'Settlement', memo: 'Settle up', participantIds: [widget.transfer.toId], mode: SplitMode.equal, walletId: chosenWallet, createdByUid: auth.uid);
        if (chosenWallet != null) await ledger.commitEntry(entry);
        await people.appendLiveSharedEntry(kind: 'group', targetId: widget.liveRec!.id, entry: entry);
      } else {
        await people.addGroupBill(groupId: widget.groupId, selfId: widget.selfId, paidByMemberId: widget.transfer.fromId, totalMinor: widget.transfer.amountMinor, currency: widget.currency, category: 'Settlement', memo: 'Settle up', participantIds: [widget.transfer.toId], mode: SplitMode.equal, walletId: chosenWallet);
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
    final wallets = AppScope.ledgerOf(context).state.accounts, isSelfPaying = widget.transfer.fromId == widget.selfId;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(16)), child: Text(widget.summary, style: SaldoText.numeral(const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SaldoColors.ink)))),
      const SizedBox(height: 12),
      if (isSelfPaying) ...[
        Wrap(spacing: 8, runSpacing: 8, children: [
          saldoPill('Outside wallets', active: !_useWallet, onTap: () => setState(() => _useWallet = false)),
          saldoPill('Deduct from wallet', active: _useWallet, onTap: () => setState(() => _useWallet = true)),
        ]),
        if (_useWallet) ...[
          const SizedBox(height: 10),
          if (wallets.isEmpty) const Text('No wallets added yet. Keep outside wallets or add a wallet from Home.', style: TextStyle(fontSize: 12.5, color: SaldoColors.terracotta))
          else Wrap(spacing: 8, runSpacing: 8, children: [for (final w in wallets) saldoPill(w.name, active: _walletId == w.id, onTap: () => setState(() => _walletId = w.id))]),
        ],
      ] else
        const Text('Recorded in this group without changing your personal wallets.', style: TextStyle(fontSize: 13, color: SaldoColors.inkMuted)),
      if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13))],
      const SizedBox(height: 16),
      FilledButton(onPressed: _saving ? null : _confirm, child: Text(_saving ? 'Settling...' : 'Confirm settle')),
    ]);
  }
}
