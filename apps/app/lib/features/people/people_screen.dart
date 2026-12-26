/// Dedicated People hub: 1-on-1 person tabs (Khata) and Splitwise groups.
library;

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/backend_gateway.dart';
import '../../domain/models.dart';
import '../../domain/split_engine.dart';
import '../../state/app_scope.dart';
import '../../state/people_controller.dart';
import '../home/entry_sheets.dart';
import 'group_detail_screen.dart';
import 'people_helpers.dart';
import 'people_sheets.dart';
import 'person_tab_screen.dart';
import 'split_composer_sheet.dart';

/// Main People tab showing summary strip, 1-on-1 Tabs, and Splitwise Groups.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key});
  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  int _tabIndex = 0;

  void _openPerson(BuildContext ctx, {String? contactId, String? sharedTabId}) =>
      Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => PersonTabScreen(contactId: contactId, sharedTabId: sharedTabId)));

  void _openGroup(BuildContext ctx, {String? groupId, String? sharedGroupId}) =>
      Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => GroupDetailScreen(groupId: groupId, sharedGroupId: sharedGroupId)));

  @override
  Widget build(BuildContext context) {
    final people = AppScope.peopleOf(context), ledger = AppScope.ledgerOf(context), auth = AppScope.authOf(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([people, ledger, auth]),
        builder: (ctx, _) {
          final ccy = ledger.state.currency, selfUid = auth.state.uid;
          final summary = _computeSummary(people, ledger.state.entries, selfUid, ccy);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                children: [
                  _buildHeader(ctx),
                  const SizedBox(height: 16),
                  _buildSummaryStrip(summary, ccy),
                  const SizedBox(height: 16),
                  SaldoSlidingTabs(labels: const ['1-on-1 Tabs', 'Groups'], selectedIndex: _tabIndex, onChanged: (i) => setState(() => _tabIndex = i)),
                  const SizedBox(height: 16),
                  if (_tabIndex == 0)
                    _buildOneOnOneSection(ctx, people, ledger.state.entries, selfUid)
                  else
                    _buildGroupsSection(ctx, people, ledger.state.entries, selfUid),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  ({int owedToYou, int youOwe, int net, bool hasOtherCurrencies}) _computeSummary(PeopleController people, List<JournalEntry> ledgerEntries, String selfUid, String baseCurrency) {
    final ccy = baseCurrency.trim().toUpperCase();
    var owedToYou = 0, youOwe = 0, hasOther = false;
    for (final c in people.state.contacts) {
      if (c.currency.trim().toUpperCase() != ccy) { hasOther = true; continue; }
      if (c.balanceMinor > 0) { owedToYou += c.balanceMinor; } else if (c.balanceMinor < 0) { youOwe += -c.balanceMinor; }
    }
    for (final rec in people.state.sharedTabs) {
      if (rec.currency.trim().toUpperCase() != ccy) { hasOther = true; continue; }
      final bal = computeLiveTabBalance(activePeopleEntries(people.state.sharedEntriesByKey['tab:${rec.id}'] ?? const [], ledgerEntries: ledgerEntries), selfUid: selfUid);
      if (bal > 0) { owedToYou += bal; } else if (bal < 0) { youOwe += -bal; }
    }
    return (owedToYou: owedToYou, youOwe: youOwe, net: owedToYou - youOwe, hasOtherCurrencies: hasOther);
  }

  Widget _buildHeader(BuildContext context) => Wrap(
        alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8,
        children: [
          Text('People', style: Theme.of(context).textTheme.headlineMedium),
          Wrap(spacing: 8, runSpacing: 8, children: [
            saldoPill('Join code', active: false, icon: Icons.vpn_key_outlined, onTap: () => showJoinInviteSheet(context)),
            saldoPill('+ Split', active: true, onTap: () => showSplitComposerSheet(context)),
          ]),
        ],
      );

  Widget _buildSummaryStrip(({int owedToYou, int youOwe, int net, bool hasOtherCurrencies}) s, String ccy) {
    final netColor = s.net > 0 ? SaldoColors.emerald : (s.net < 0 ? SaldoColors.terracotta : SaldoColors.ink);
    return SaldoCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _metricCell('Owed to you', Money.formatCompactMinor(s.owedToYou, currency: ccy), SaldoColors.emerald)),
          Container(width: 1, height: 34, color: SaldoColors.hairline),
          Expanded(child: _metricCell('You owe', Money.formatCompactMinor(s.youOwe, currency: ccy), SaldoColors.terracotta, padLeft: 12)),
          Container(width: 1, height: 34, color: SaldoColors.hairline),
          Expanded(child: _metricCell('Net', Money.formatCompactMinor(s.net, currency: ccy, signed: s.net != 0), netColor, padLeft: 12)),
        ]),
        if (s.hasOtherCurrencies) ...[
          const SizedBox(height: 10),
          const Text('Other currencies shown in list', style: TextStyle(fontSize: 11.5, color: SaldoColors.inkMuted)),
        ],
      ]),
    );
  }

  Widget _metricCell(String label, String value, Color color, {double padLeft = 0}) => Padding(
        padding: EdgeInsets.only(left: padLeft, right: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: SaldoColors.inkMuted)),
          const SizedBox(height: 5),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: SaldoText.numeral(TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: color)))),
        ]),
      );

  Widget _buildOneOnOneSection(BuildContext context, PeopleController people, List<JournalEntry> ledgerEntries, String selfUid) {
    final contacts = people.state.contacts, liveTabs = people.state.sharedTabs;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('Running tabs', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
        const SizedBox(width: 8),
        saldoPill('+ Add person', active: false, onTap: () => showAddPersonSheet(context)),
      ]),
      const SizedBox(height: 10),
      if (contacts.isEmpty && liveTabs.isEmpty)
        SaldoCard(child: SaldoEmptyState(
          icon: Icons.person_add_alt_1_outlined, title: 'No running tabs yet',
          subtitle: 'Track who owes whom 1-on-1 without cluttering your main wallets.',
          actionLabel: 'Add person', onAction: () => showAddPersonSheet(context),
        ))
      else ...[
        for (final rec in liveTabs) ...[_buildLiveTabTile(context, rec, people.state.sharedEntriesByKey['tab:${rec.id}'] ?? const [], ledgerEntries, selfUid), const SizedBox(height: 10)],
        for (final c in contacts) ...[_buildContactTile(context, c), const SizedBox(height: 10)],
      ],
    ]);
  }

  Widget _buildContactTile(BuildContext context, Counterparty c) {
    final bal = c.balanceMinor, status = bal > 0 ? 'Owes you' : (bal < 0 ? 'You owe' : 'Settled');
    final color = bal > 0 ? SaldoColors.emerald : (bal < 0 ? SaldoColors.terracotta : SaldoColors.inkMuted);
    return SaldoCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), radius: 20,
      onTap: () => _openPerson(context, contactId: c.id), semanticLabel: 'Open ${c.name} tab',
      child: Row(children: [
        monogramAvatar(c.name, bg: bal > 0 ? SaldoColors.emeraldSoft : (bal < 0 ? SaldoColors.terracottaSoft : SaldoColors.surfaceMuted), fg: color),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
          const SizedBox(height: 2),
          Text(c.note.isNotEmpty ? c.note : status, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: SaldoColors.inkMuted)),
        ])),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(bal == 0 ? 'Settled' : Money.formatCompactMinor(bal.abs(), currency: c.currency), style: SaldoText.numeral(TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color))),
          if (bal != 0) Text(status, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: color)),
        ]),
      ]),
    );
  }

  Widget _buildLiveTabTile(BuildContext context, SharedRecord rec, List<JournalEntry> raw, List<JournalEntry> ledgerEntries, String selfUid) {
    final active = activePeopleEntries(raw, ledgerEntries: ledgerEntries);
    final bal = computeLiveTabBalance(active, selfUid: selfUid), status = bal > 0 ? 'Owes you' : (bal < 0 ? 'You owe' : 'Settled');
    final color = bal > 0 ? SaldoColors.emerald : (bal < 0 ? SaldoColors.terracotta : SaldoColors.inkMuted);
    return SaldoCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), radius: 20,
      onTap: () => _openPerson(context, sharedTabId: rec.id), semanticLabel: 'Open live tab ${rec.name}',
      child: Row(children: [
        monogramAvatar(rec.name, bg: SaldoColors.emeraldSoft, fg: SaldoColors.emerald),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(rec.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
            const SizedBox(width: 8), liveBadge(),
          ]),
          const SizedBox(height: 2),
          Text('${rec.memberUids.length} ${rec.memberUids.length == 1 ? 'member' : 'members'} · ${active.length} ${active.length == 1 ? 'entry' : 'entries'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: SaldoColors.inkMuted)),
        ])),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(bal == 0 ? 'Settled' : Money.formatCompactMinor(bal.abs(), currency: rec.currency), style: SaldoText.numeral(TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color))),
          if (bal != 0) Text(status, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: color)),
        ]),
      ]),
    );
  }

  Widget _buildGroupsSection(BuildContext context, PeopleController people, List<JournalEntry> ledgerEntries, String selfUid) {
    final localGroups = people.state.groups, liveGroups = people.state.sharedGroups;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('Split groups', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
        const SizedBox(width: 8),
        saldoPill('+ New group', active: false, onTap: () => showNewGroupSheet(context)),
      ]),
      const SizedBox(height: 10),
      if (localGroups.isEmpty && liveGroups.isEmpty)
        SaldoCard(child: SaldoEmptyState(
          icon: Icons.groups_outlined, title: 'No groups yet',
          subtitle: 'Split trips, apartment bills, and group dinners with automatic debt simplification.',
          actionLabel: 'New group', onAction: () => showNewGroupSheet(context),
        ))
      else ...[
        for (final rec in liveGroups) ...[
          _buildGroupCard(context, name: rec.name, memberCount: rec.memberUids.length, isLive: true, transfers: _liveTransfers(people.state.sharedEntriesByKey['group:${rec.id}'] ?? const [], ledgerEntries, selfUid), currency: rec.currency, onTap: () => _openGroup(context, sharedGroupId: rec.id)),
          const SizedBox(height: 10),
        ],
        for (final g in localGroups) ...[
          _buildGroupCard(context, name: g.name, memberCount: g.memberIds.length, isLive: g.isSharedLive, transfers: people.simplifiedDebtsForGroup(g.id), currency: g.currency, onTap: () => _openGroup(context, groupId: g.id)),
          const SizedBox(height: 10),
        ],
      ],
    ]);
  }

  List<SettlementTransfer> _liveTransfers(List<JournalEntry> raw, List<JournalEntry> ledgerEntries, String selfUid) {
    final nets = computeLiveGroupBalances(raw, selfId: selfUid.isEmpty ? 'self' : selfUid, ledgerEntries: ledgerEntries);
    return nets.isEmpty ? const [] : SplitEngine.simplifyDebts(nets);
  }

  Widget _buildGroupCard(BuildContext context, {required String name, required int memberCount, required bool isLive, required List<SettlementTransfer> transfers, required String currency, required VoidCallback onTap}) {
    final totalOpen = transfers.fold(0, (s, t) => s + t.amountMinor);
    final summary = transfers.isEmpty ? 'All settled' : '${transfers.length} ${transfers.length == 1 ? 'transfer' : 'transfers'} · ${Money.formatCompactMinor(totalOpen, currency: currency)}';
    return SaldoCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), radius: 20, onTap: onTap, semanticLabel: 'Open group $name',
      child: Row(children: [
        monogramAvatar(name, isGroup: true, bg: isLive ? SaldoColors.emeraldSoft : SaldoColors.surfaceMuted, fg: isLive ? SaldoColors.emerald : SaldoColors.ink),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
            if (isLive) ...[const SizedBox(width: 8), liveBadge()],
          ]),
          const SizedBox(height: 3),
          Text('$memberCount ${memberCount == 1 ? 'person' : 'people'} · $summary', maxLines: 1, overflow: TextOverflow.ellipsis, style: SaldoText.numeral(const TextStyle(fontSize: 12.5, color: SaldoColors.inkMuted))),
        ])),
        const SizedBox(width: 8),
        const Icon(Icons.chevron_right_rounded, color: SaldoColors.inkWhisper, size: 20),
      ]),
    );
  }
}
