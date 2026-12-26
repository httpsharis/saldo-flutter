/// Modal sheets for joining invites, adding people, creating groups, and live sharing.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../state/app_scope.dart';
import '../home/entry_sheets.dart';

/// Opens the Join Invite Code modal sheet.
Future<void> showJoinInviteSheet(BuildContext context) =>
    showSaldoSheet<void>(context: context, title: 'Join with invite code', builder: (_) => const _JoinInviteBody());

/// Opens the Add Person modal sheet (local tab or live shared tab when signed in).
Future<void> showAddPersonSheet(BuildContext context) =>
    showSaldoSheet<void>(context: context, title: 'Add person', builder: (_) => const _AddPersonBody());

/// Opens the New Group modal sheet (pick contacts or type names; optional Share live).
Future<void> showNewGroupSheet(BuildContext context) =>
    showSaldoSheet<void>(context: context, title: 'New group', builder: (_) => const _NewGroupBody());

/// Opens the Invite Share sheet to generate and copy a live invite code.
Future<void> showInviteShareSheet(
  BuildContext context, {
  required String kind, required String targetId, required String displayName,
  bool needsCloudRecord = false, String currency = 'PKR',
}) => showSaldoSheet<void>(
      context: context, title: 'Share live',
      builder: (_) => _InviteShareBody(kind: kind, targetId: targetId, displayName: displayName, needsCloudRecord: needsCloudRecord, currency: currency),
    );

class _JoinInviteBody extends StatefulWidget {
  const _JoinInviteBody();
  @override
  State<_JoinInviteBody> createState() => _JoinInviteBodyState();
}

class _JoinInviteBodyState extends State<_JoinInviteBody> {
  final _codeCtrl = TextEditingController();
  bool _saving = false;
  String? _error, _success;

  @override
  void dispose() { _codeCtrl.dispose(); super.dispose(); }

  Future<void> _join() async {
    if (_saving) return;
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) { setState(() => _error = 'Enter an invite code first.'); return; }
    setState(() { _saving = true; _error = null; _success = null; });
    try {
      final rec = await AppScope.peopleOf(context).acceptInvite(code);
      if (mounted) setState(() => _success = 'Joined "${rec.name}" live.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.authOf(context).state;
    if (auth.isGuest || !auth.signedIn) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(16)),
          child: const Text('You are in offline Guest mode. Sign in to your cloud account from Profile to join live tabs or groups with an invite code.', style: TextStyle(fontSize: 14, color: SaldoColors.inkMuted, height: 1.45)),
        ),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Got it')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: _codeCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Invite code', hintText: 'e.g. JOIN9X')),
      if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13))],
      if (_success != null) ...[
        const SizedBox(height: 10),
        Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: SaldoColors.emeraldSoft, borderRadius: BorderRadius.circular(14)), child: Text(_success!, style: const TextStyle(color: SaldoColors.emerald, fontWeight: FontWeight.w600, fontSize: 13))),
      ],
      const SizedBox(height: 16),
      FilledButton(onPressed: _saving ? null : (_success != null ? () => Navigator.of(context).pop() : _join), child: Text(_saving ? 'Joining...' : (_success != null ? 'Done' : 'Join live'))),
    ]);
  }
}

class _AddPersonBody extends StatefulWidget {
  const _AddPersonBody();
  @override
  State<_AddPersonBody> createState() => _AddPersonBodyState();
}

class _AddPersonBodyState extends State<_AddPersonBody> {
  final _nameCtrl = TextEditingController(), _noteCtrl = TextEditingController();
  bool _shareLive = false, _saving = false;
  String? _error;

  @override
  void dispose() { _nameCtrl.dispose(); _noteCtrl.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) { setState(() => _error = 'Enter a person name.'); return; }
    final people = AppScope.peopleOf(context), ccy = AppScope.ledgerOf(context).state.currency;
    setState(() { _saving = true; _error = null; });
    try {
      if (_shareLive) { await people.createLiveSharedTab(name: name, currency: ccy); }
      else { await people.addContact(name: name, currency: ccy, note: _noteCtrl.text.trim()); }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCloud = !AppScope.authOf(context).state.isGuest && AppScope.authOf(context).state.signedIn;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: _nameCtrl, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Ali')),
      if (!_shareLive) ...[const SizedBox(height: 12), TextField(controller: _noteCtrl, decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. Roommate'))],
      if (canCloud) ...[const SizedBox(height: 12), Align(alignment: Alignment.centerLeft, child: saldoPill('Share live across devices', active: _shareLive, icon: Icons.sync_rounded, onTap: () => setState(() => _shareLive = !_shareLive)))],
      if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13))],
      const SizedBox(height: 16),
      FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving...' : (_shareLive ? 'Create live tab' : 'Add person'))),
    ]);
  }
}

class _NewGroupBody extends StatefulWidget {
  const _NewGroupBody();
  @override
  State<_NewGroupBody> createState() => _NewGroupBodyState();
}

class _NewGroupBodyState extends State<_NewGroupBody> {
  final _nameCtrl = TextEditingController(), _extraCtrl = TextEditingController();
  final Set<String> _pickedIds = {};
  bool _shareLive = false, _saving = false;
  String? _error;

  @override
  void dispose() { _nameCtrl.dispose(); _extraCtrl.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) { setState(() => _error = 'Enter a group name.'); return; }
    final people = AppScope.peopleOf(context), ccy = AppScope.ledgerOf(context).state.currency;
    final ids = <String>['self'], names = <String, String>{'self': 'You'};
    for (final cid in _pickedIds) {
      final c = people.state.contacts.where((x) => x.id == cid).firstOrNull;
      if (c != null) { ids.add(c.id); names[c.id] = c.name; }
    }
    final extras = _extraCtrl.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (!_shareLive && ids.length + extras.length < 2) { setState(() => _error = 'Pick at least one person or enter member names.'); return; }
    setState(() { _saving = true; _error = null; });
    try {
      if (_shareLive) {
        await people.createLiveSharedGroup(name: name, currency: ccy);
      } else {
        for (final rawName in extras) {
          final match = people.state.contacts.where((c) => c.name.toLowerCase() == rawName.toLowerCase()).firstOrNull;
          final cp = match ?? await people.addContact(name: rawName, currency: ccy);
          if (!ids.contains(cp.id)) { ids.add(cp.id); names[cp.id] = cp.name; }
        }
        await people.createLocalGroup(name: name, memberIds: ids, memberNames: names, currency: ccy);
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
    final contacts = AppScope.peopleOf(context).state.contacts;
    final canCloud = !AppScope.authOf(context).state.isGuest && AppScope.authOf(context).state.signedIn;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: _nameCtrl, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Group name', hintText: 'e.g. Hunza Trip, Apartment')),
      if (!_shareLive) ...[
        if (contacts.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('Members (You included)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in contacts) saldoPill(c.name, active: _pickedIds.contains(c.id), onTap: () => setState(() => _pickedIds.contains(c.id) ? _pickedIds.remove(c.id) : _pickedIds.add(c.id))),
          ]),
        ],
        const SizedBox(height: 12),
        TextField(controller: _extraCtrl, decoration: const InputDecoration(labelText: 'Add names (comma-separated)', hintText: 'e.g. Bilal, Zara')),
      ],
      if (canCloud) ...[const SizedBox(height: 12), Align(alignment: Alignment.centerLeft, child: saldoPill('Share live', active: _shareLive, icon: Icons.sync_rounded, onTap: () => setState(() => _shareLive = !_shareLive)))],
      if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13))],
      const SizedBox(height: 16),
      FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Creating...' : (_shareLive ? 'Create live group' : 'Create group'))),
    ]);
  }
}

class _InviteShareBody extends StatefulWidget {
  const _InviteShareBody({required this.kind, required this.targetId, required this.displayName, required this.needsCloudRecord, required this.currency});
  final String kind, targetId, displayName, currency;
  final bool needsCloudRecord;
  @override
  State<_InviteShareBody> createState() => _InviteShareBodyState();
}

class _InviteShareBodyState extends State<_InviteShareBody> {
  bool _saving = false, _copied = false;
  String? _code, _error;

  Future<void> _generate() async {
    if (_saving) return;
    final people = AppScope.peopleOf(context);
    setState(() { _saving = true; _error = null; _copied = false; });
    try {
      var target = widget.targetId;
      if (widget.needsCloudRecord) {
        final rec = widget.kind == 'group'
            ? await people.createLiveSharedGroup(name: widget.displayName, currency: widget.currency)
            : await people.createLiveSharedTab(name: widget.displayName, currency: widget.currency);
        target = rec.id;
      }
      final inv = await people.createInvite(kind: widget.kind, targetId: target);
      if (mounted) setState(() => _code = inv.code);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copy() async {
    if (_code == null) return;
    await Clipboard.setData(ClipboardData(text: _code!));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.authOf(context).state;
    if (auth.isGuest || !auth.signedIn) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(16)),
          child: const Text('Live sharing requires a cloud account. Your entries stay safely saved offline on this device until you sign in from Profile.', style: TextStyle(fontSize: 14, color: SaldoColors.inkMuted, height: 1.45)),
        ),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Create a single-use invite code for "${widget.displayName}". Anyone with this code can join and sync entries live.', style: Theme.of(context).textTheme.bodyMedium),
      const SizedBox(height: 14),
      if (_code != null) ...[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            const Text('Invite code', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
            const SizedBox(height: 6),
            SelectableText(_code!, style: SaldoText.numeral(const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: 2.0, color: SaldoColors.ink))),
          ]),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _copy, icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 18), label: Text(_copied ? 'Code copied' : 'Copy code')),
      ] else ...[
        if (_error != null) ...[Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13)), const SizedBox(height: 12)],
        FilledButton(onPressed: _saving ? null : _generate, child: Text(_saving ? 'Creating invite...' : 'Create invite code')),
      ],
    ]);
  }
}
