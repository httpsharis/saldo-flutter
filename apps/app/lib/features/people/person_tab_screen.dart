/// Dedicated 1-on-1 person tab (Khata) screen supporting local and live tabs.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/backend_gateway.dart';
import '../../domain/accounting_engine.dart';
import '../../domain/models.dart';
import '../../state/app_scope.dart';
import '../../state/state_models.dart';
import '../home/entry_sheets.dart';
import 'people_helpers.dart';
import 'people_sheets.dart';

enum _TabActionKind { iPaid, theyPaid, settle }

/// Displays a single person's running balance, 3 quick actions, and timeline.
class PersonTabScreen extends StatelessWidget {
  const PersonTabScreen({super.key, this.contactId, this.sharedTabId}) : assert(contactId != null || sharedTabId != null);

  final String? contactId, sharedTabId;

  @override
  Widget build(BuildContext context) {
    final people = AppScope.peopleOf(context), ledger = AppScope.ledgerOf(context), auth = AppScope.authOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([people, ledger, auth]),
      builder: (ctx, _) {
        final liveRec = sharedTabId == null ? null : people.state.sharedTabs.where((r) => r.id == sharedTabId).firstOrNull;
        final contact = contactId == null ? null : people.state.contacts.where((c) => c.id == contactId).firstOrNull;
        final isLive = liveRec != null, name = liveRec?.name ?? contact?.name ?? 'Person tab';
        final ccy = liveRec?.currency ?? contact?.currency ?? ledger.state.currency, selfUid = auth.state.uid;
        final rawEntries = isLive
            ? (people.state.sharedEntriesByKey['tab:${liveRec.id}'] ?? const <JournalEntry>[])
            : people.state.tabEntries.where((e) => e.sharedTabId == contactId).toList();
        final active = activePeopleEntries(rawEntries, ledgerEntries: ledger.state.entries);
        final balance = isLive ? computeLiveTabBalance(active, selfUid: selfUid) : (contact?.balanceMinor ?? 0);
        final walletById = {for (final w in ledger.state.accounts) w.id: w.name};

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
                  'Share Live', active: false, icon: Icons.link_rounded,
                  onTap: () => showInviteShareSheet(
                    ctx, kind: 'tab', targetId: liveRec?.id ?? contact?.sharedTabId ?? contact?.id ?? '',
                    displayName: name, needsCloudRecord: !isLive && (contact?.sharedTabId == null || contact!.sharedTabId!.isEmpty), currency: ccy,
                  ),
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
                  _buildHeroCard(name, balance, ccy),
                  const SizedBox(height: 14),
                  _buildQuickActions(ctx, name: name, ccy: ccy, balance: balance, liveRec: liveRec, contact: contact),
                  const SizedBox(height: 20),
                  Text('Running timeline', style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  if (active.isEmpty)
                    SaldoCard(child: SaldoEmptyState(icon: Icons.swap_vert_rounded, title: 'No entries yet', subtitle: 'Use I paid or They paid above to keep a clean running tab with $name.'))
                  else
                    for (final entry in active) ...[_buildTimelineTile(ctx, entry: entry, personName: name, ccy: ccy, isLive: isLive, liveRec: liveRec, selfUid: selfUid, walletById: walletById), const SizedBox(height: 10)],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeroCard(String name, int balance, String ccy) {
    final headline = balance > 0 ? '$name owes you' : (balance < 0 ? 'You owe $name' : 'All settled');
    final color = balance > 0 ? SaldoColors.emerald : (balance < 0 ? SaldoColors.terracotta : SaldoColors.inkMuted);
    return SaldoCard(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(headline, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
        const SizedBox(height: 8),
        Text(Money.formatCompactMinor(balance.abs(), currency: ccy), style: SaldoText.numeral(TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -1.0, color: balance == 0 ? SaldoColors.ink : color))),
        const SizedBox(height: 6),
        const Text('Kept separate from your personal wallets unless you choose a wallet.', style: TextStyle(fontSize: 12.5, color: SaldoColors.inkMuted)),
      ]),
    );
  }

  Widget _buildQuickActions(BuildContext context, {required String name, required String ccy, required int balance, SharedRecord? liveRec, Counterparty? contact}) {
    void open(_TabActionKind kind) => showSaldoSheet<void>(
          context: context,
          title: switch (kind) { _TabActionKind.iPaid => 'I paid', _TabActionKind.theyPaid => '$name paid', _TabActionKind.settle => 'Settle up' },
          builder: (_) => _TabActionSheet(kind: kind, personName: name, currency: ccy, currentBalanceMinor: balance, contact: contact, liveRec: liveRec),
        );
    return Row(children: [
      Expanded(child: _actionBtn('I paid', Icons.north_east_rounded, SaldoColors.emeraldSoft, SaldoColors.emerald, () => open(_TabActionKind.iPaid))),
      const SizedBox(width: 8),
      Expanded(child: _actionBtn('They paid', Icons.south_west_rounded, SaldoColors.terracottaSoft, SaldoColors.terracotta, () => open(_TabActionKind.theyPaid))),
      const SizedBox(width: 8),
      Expanded(child: _actionBtn('Settle up', Icons.handshake_outlined, SaldoColors.surface, SaldoColors.ink, () => open(_TabActionKind.settle))),
    ]);
  }

  Widget _actionBtn(String label, IconData icon, Color bg, Color fg, VoidCallback onTap) => SaldoPressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: SaldoColors.shadow, blurRadius: 12, offset: Offset(0, 4))]),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
            ]),
          ),
        ),
      );

  Widget _buildTimelineTile(BuildContext context, {required JournalEntry entry, required String personName, required String ccy, required bool isLive, SharedRecord? liveRec, required String selfUid, required Map<String, String> walletById}) {
    final rawDelta = entry.postings.where((p) => p.accountClass == AccountClass.counterparty).fold(0, (s, p) => s + p.amountMinor);
    final byOther = isLive && entry.createdByUid != null && entry.createdByUid!.isNotEmpty && selfUid.isNotEmpty && entry.createdByUid != selfUid;
    final delta = byOther ? -rawDelta : rawDelta;
    final isSettle = entry.category.toLowerCase() == 'settlement';
    final sideLabel = isSettle ? (delta >= 0 ? 'You settled' : '$personName settled') : (delta >= 0 ? 'You paid' : '$personName paid');
    final wallets = [for (final p in entry.postings) if (walletById.containsKey(p.accountId)) walletById[p.accountId]!];
    final walletTag = wallets.isEmpty ? 'Outside wallets' : 'Wallet: ${wallets.join(', ')}';
    final color = delta >= 0 ? SaldoColors.emerald : SaldoColors.terracotta;
    final entryCcy = entry.postings.isNotEmpty ? entry.postings.first.currency : ccy;

    return SaldoCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), radius: 20,
      onTap: () => showUndoPeopleEntrySheet(
        context, entry: entry, title: 'Undo entry',
        subtitle: '$sideLabel · ${Money.formatCompactMinor(delta.abs(), currency: entryCcy)}',
        confirmLabel: 'Undo entry', explanation: 'Undoing restores this person\'s balance and any linked wallet balance.', liveRec: liveRec,
      ),
      child: Row(children: [
        Container(
          width: 38, height: 38,
          decoration: BoxDecoration(color: delta >= 0 ? SaldoColors.emeraldSoft : SaldoColors.terracottaSoft, borderRadius: BorderRadius.circular(12)),
          child: Icon(isSettle ? Icons.handshake_outlined : (delta >= 0 ? Icons.north_east_rounded : Icons.south_west_rounded), size: 18, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(entry.memo.isEmpty ? sideLabel : entry.memo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
          const SizedBox(height: 2),
          Text('$sideLabel · ${DateFormat('MMM d').format(entry.occurredAt.toLocal())} · $walletTag', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: SaldoColors.inkMuted)),
        ])),
        const SizedBox(width: 10),
        Text(Money.formatCompactMinor(delta, currency: entryCcy, signed: true), style: SaldoText.numeral(TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color))),
      ]),
    );
  }
}

class _TabActionSheet extends StatefulWidget {
  const _TabActionSheet({required this.kind, required this.personName, required this.currency, required this.currentBalanceMinor, this.contact, this.liveRec});
  final _TabActionKind kind;
  final String personName, currency;
  final int currentBalanceMinor;
  final Counterparty? contact;
  final SharedRecord? liveRec;
  @override
  State<_TabActionSheet> createState() => _TabActionSheetState();
}

class _TabActionSheetState extends State<_TabActionSheet> {
  late final TextEditingController _amtCtrl = TextEditingController(
    text: (widget.kind == _TabActionKind.settle && widget.currentBalanceMinor != 0) ? Money.formatEditable(widget.currentBalanceMinor.abs(), currency: widget.currency) : '',
  );
  final _noteCtrl = TextEditingController();
  late bool _youPaidThem = widget.currentBalanceMinor <= 0;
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

  @override
  void dispose() { _amtCtrl.dispose(); _noteCtrl.dispose(); super.dispose(); }

  Future<void> _submit() async {
    if (_saving) return;
    final amt = Money.parseToMinor(_amtCtrl.text, currency: widget.currency) ?? Money.evaluateExpression(_amtCtrl.text, currency: widget.currency);
    if (amt == null || amt <= 0) { setState(() => _error = 'Enter an amount above zero.'); return; }
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context), auth = AppScope.authOf(context).state;
    final allowWallet = widget.kind != _TabActionKind.theyPaid && _useWallet;
    if (allowWallet && (_walletId == null || _walletId!.isEmpty)) { setState(() => _error = 'Add a wallet first or keep this outside wallets.'); return; }
    final chosenWallet = allowWallet ? _walletId : null, memo = _noteCtrl.text.trim();
    final fallbackMemo = widget.kind == _TabActionKind.settle ? 'Settle up' : (widget.kind == _TabActionKind.iPaid ? 'I paid' : '${widget.personName} paid');
    setState(() { _saving = true; _error = null; });
    try {
      if (widget.liveRec != null) {
        final rec = widget.liveRec!, otherId = rec.memberUids.where((u) => u != auth.uid).firstOrNull ?? rec.id;
        final entry = widget.kind == _TabActionKind.settle
            ? AccountingEngine.buildSettlement(id: newScopedId('set'), counterpartyId: otherId, amountMinor: amt, youPaidThem: _youPaidThem, occurredAt: DateTime.now().toUtc(), currency: widget.currency, memo: memo.isEmpty ? fallbackMemo : memo, walletId: chosenWallet, sharedTabId: rec.id, createdByUid: auth.uid)
            : AccountingEngine.buildDirectTabCharge(id: newScopedId('tab'), counterpartyId: otherId, amountMinor: amt, youPaid: widget.kind == _TabActionKind.iPaid, countAsExpense: false, occurredAt: DateTime.now().toUtc(), currency: widget.currency, memo: memo.isEmpty ? fallbackMemo : memo, walletId: chosenWallet, sharedTabId: rec.id, createdByUid: auth.uid);
        if (chosenWallet != null) await ledger.commitEntry(entry);
        await people.appendLiveSharedEntry(kind: 'tab', targetId: rec.id, entry: entry);
      } else if (widget.contact != null) {
        if (widget.kind == _TabActionKind.settle) {
          await people.recordSettlement(counterpartyId: widget.contact!.id, amountMinor: amt, youPaidThem: _youPaidThem, memo: memo.isEmpty ? fallbackMemo : memo, currency: widget.currency, walletId: chosenWallet);
        } else {
          await people.recordTabCharge(counterpartyId: widget.contact!.id, amountMinor: amt, youPaid: widget.kind == _TabActionKind.iPaid, memo: memo.isEmpty ? fallbackMemo : memo, currency: widget.currency, walletId: chosenWallet);
        }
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
    final wallets = AppScope.ledgerOf(context).state.accounts;
    final walletLabel = widget.kind == _TabActionKind.settle ? (_youPaidThem ? 'From wallet' : 'Into wallet') : 'Deduct from wallet';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.kind == _TabActionKind.settle) ...[
        SaldoSlidingTabs(labels: ['I paid ${widget.personName}', '${widget.personName} paid me'], selectedIndex: _youPaidThem ? 0 : 1, onChanged: (i) => setState(() => _youPaidThem = i == 0)),
        const SizedBox(height: 12),
      ],
      TextField(controller: _amtCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Amount (${widget.currency})', hintText: '0')),
      const SizedBox(height: 10),
      TextField(controller: _noteCtrl, decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. Dinner, groceries, ride')),
      const SizedBox(height: 12),
      if (widget.kind == _TabActionKind.theyPaid)
        Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(14)), child: const Text('Recorded outside your personal wallets so your cash and bank totals stay untouched.', style: TextStyle(fontSize: 12.5, color: SaldoColors.inkMuted)))
      else ...[
        Wrap(spacing: 8, runSpacing: 8, children: [
          saldoPill('Outside wallets', active: !_useWallet, onTap: () => setState(() => _useWallet = false)),
          saldoPill(walletLabel, active: _useWallet, onTap: () => setState(() => _useWallet = true)),
        ]),
        if (_useWallet) ...[
          const SizedBox(height: 10),
          if (wallets.isEmpty) const Text('No wallets added yet. Keep outside wallets or add a wallet from Home.', style: TextStyle(fontSize: 12.5, color: SaldoColors.terracotta))
          else Wrap(spacing: 8, runSpacing: 8, children: [for (final w in wallets) saldoPill(w.name, active: _walletId == w.id, onTap: () => setState(() => _walletId = w.id))]),
        ],
      ],
      if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13))],
      const SizedBox(height: 16),
      FilledButton(onPressed: _saving ? null : _submit, child: Text(_saving ? 'Saving...' : 'Save')),
    ]);
  }
}
