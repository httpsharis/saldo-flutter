/// Full Splitwise bill composer supporting Equal, Exact, %, and Shares modes.
library;

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/backend_gateway.dart';
import '../../domain/models.dart';
import '../../domain/split_engine.dart';
import '../../state/app_scope.dart';
import '../home/entry_sheets.dart';
import 'people_helpers.dart';

const _kSplitCategories = ['Food', 'Transport', 'Bills', 'Shopping', 'Entertainment', 'General'];

/// Opens the full Split Composer modal bottom sheet.
Future<void> showSplitComposerSheet(BuildContext context, {String? initialGroupId, String? initialContactId}) =>
    showSaldoSheet<void>(context: context, title: 'Split a bill', builder: (_) => _SplitComposerBody(initialGroupId: initialGroupId, initialContactId: initialContactId));

class _SplitComposerBody extends StatefulWidget {
  const _SplitComposerBody({this.initialGroupId, this.initialContactId});
  final String? initialGroupId, initialContactId;
  @override
  State<_SplitComposerBody> createState() => _SplitComposerBodyState();
}

class _SplitComposerBodyState extends State<_SplitComposerBody> {
  final _amtCtrl = TextEditingController(), _memoCtrl = TextEditingController(), _newPersonCtrl = TextEditingController();
  final Map<String, TextEditingController> _exactCtrls = {}, _pctCtrls = {};
  final Map<String, int> _shares = {};
  final Set<String> _selectedContacts = {};
  String? _selectedGroupId, _payerId, _walletId, _error;
  String _category = 'Food';
  SplitMode _mode = SplitMode.equal;
  bool _deductWallet = false, _saving = false, _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _selectedGroupId = widget.initialGroupId;
    if (widget.initialContactId != null) _selectedContacts.add(widget.initialContactId!);
    final wallets = AppScope.ledgerOf(context).state.accounts;
    if (wallets.isNotEmpty) _walletId = wallets.where((w) => w.isPrimary).firstOrNull?.id ?? wallets.first.id;
  }

  @override
  void dispose() {
    _amtCtrl.dispose(); _memoCtrl.dispose(); _newPersonCtrl.dispose();
    for (final c in _exactCtrls.values) { c.dispose(); }
    for (final c in _pctCtrls.values) { c.dispose(); }
    super.dispose();
  }

  TextEditingController _exactCtrlFor(String id) => _exactCtrls.putIfAbsent(id, TextEditingController.new);
  TextEditingController _pctCtrlFor(String id) => _pctCtrls.putIfAbsent(id, TextEditingController.new);
  int _shareFor(String id) => _shares[id] ?? 1;

  ({List<String> ids, Map<String, String> names, String selfId, SharedRecord? liveGroup, String? newTypedName, String ccy}) _resolveTarget() {
    final people = AppScope.peopleOf(context).state, ledger = AppScope.ledgerOf(context).state, auth = AppScope.authOf(context).state;
    final liveGroup = _selectedGroupId == null ? null : people.sharedGroups.where((g) => g.id == _selectedGroupId).firstOrNull;
    final localGroup = _selectedGroupId == null ? null : people.groups.where((g) => g.id == _selectedGroupId).firstOrNull;
    final selfId = (liveGroup != null && auth.uid.isNotEmpty) ? auth.uid : 'self';
    final ccy = liveGroup?.currency ?? localGroup?.currency ?? ledger.currency;
    final ids = <String>[selfId], names = <String, String>{selfId: 'You'};
    String? newTypedName;

    if (liveGroup != null || localGroup != null) {
      ids..clear()..addAll(liveGroup?.memberUids ?? localGroup!.memberIds);
      if (!ids.contains(selfId)) ids.insert(0, selfId);
      names..addAll(liveGroup?.memberNames ?? localGroup!.memberNames)..[selfId] = 'You';
    } else {
      for (final cid in _selectedContacts) {
        final c = people.contacts.where((x) => x.id == cid).firstOrNull;
        if (c != null && !ids.contains(c.id)) { ids.add(c.id); names[c.id] = c.name; }
      }
      final typed = _newPersonCtrl.text.trim();
      if (typed.isNotEmpty) {
        final match = people.contacts.where((c) => c.name.toLowerCase() == typed.toLowerCase()).firstOrNull;
        if (match != null) { if (!ids.contains(match.id)) { ids.add(match.id); names[match.id] = match.name; } }
        else { ids.add('new:typed'); names['new:typed'] = typed; newTypedName = typed; }
      }
    }
    return (ids: ids, names: names, selfId: selfId, liveGroup: liveGroup, newTypedName: newTypedName, ccy: ccy);
  }

  ({Map<String, int>? shares, String? statusText, bool isValid}) _computePreview(int totalMinor, List<String> ids, String ccy) {
    if (ids.length < 2) return (shares: null, statusText: 'Select a group or at least one person.', isValid: false);
    if (totalMinor <= 0) return (shares: null, statusText: null, isValid: false);
    switch (_mode) {
      case SplitMode.equal:
        return (shares: SplitEngine.allocate(totalMinor: totalMinor, participantIds: ids, mode: SplitMode.equal), statusText: null, isValid: true);
      case SplitMode.exact:
        final values = <String, num>{};
        var sum = 0;
        for (final id in ids) {
          final raw = _exactCtrlFor(id).text.trim(), parsed = raw.isEmpty ? 0 : Money.parseToMinor(raw, currency: ccy);
          if (parsed == null || parsed < 0) return (shares: null, statusText: 'Enter valid non-negative amounts.', isValid: false);
          values[id] = parsed; sum += parsed;
        }
        final diff = totalMinor - sum;
        if (diff != 0) return (shares: null, statusText: diff > 0 ? 'Remaining: ${Money.formatCompactMinor(diff, currency: ccy)}' : 'Over by ${Money.formatCompactMinor(-diff, currency: ccy)}', isValid: false);
        return (shares: SplitEngine.allocate(totalMinor: totalMinor, participantIds: ids, mode: SplitMode.exact, weightsOrValues: values), statusText: 'Remaining: ${Money.formatCompactMinor(0, currency: ccy)}', isValid: true);
      case SplitMode.percentage:
        final values = <String, num>{};
        var sum = 0.0;
        for (final id in ids) {
          final raw = _pctCtrlFor(id).text.trim(), parsed = raw.isEmpty ? 0.0 : double.tryParse(raw);
          if (parsed == null || !parsed.isFinite || parsed < 0) return (shares: null, statusText: 'Enter valid percentages.', isValid: false);
          values[id] = parsed; sum += parsed;
        }
        final pctLabel = sum == sum.roundToDouble() ? '${sum.round()}%' : '${sum.toStringAsFixed(1)}%';
        if ((sum - 100.0).abs() > 0.0001) return (shares: null, statusText: 'Total: $pctLabel (must equal 100%)', isValid: false);
        return (shares: SplitEngine.allocate(totalMinor: totalMinor, participantIds: ids, mode: SplitMode.percentage, weightsOrValues: values), statusText: 'Total: 100%', isValid: true);
      case SplitMode.shares:
        final values = {for (final id in ids) id: _shareFor(id)}, sum = values.values.fold(0, (s, v) => s + v);
        if (sum <= 0) return (shares: null, statusText: 'Assign at least 1 share.', isValid: false);
        return (shares: SplitEngine.allocate(totalMinor: totalMinor, participantIds: ids, mode: SplitMode.shares, weightsOrValues: values), statusText: 'Total: ${sum}x', isValid: true);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final target = _resolveTarget(), totalMinor = Money.evaluateExpression(_amtCtrl.text, currency: target.ccy);
    if (totalMinor == null || totalMinor <= 0) { setState(() => _error = 'Enter a bill amount above zero.'); return; }
    if (target.ids.length < 2) { setState(() => _error = 'Pick a group or at least one person.'); return; }
    final payer = (_payerId != null && target.ids.contains(_payerId)) ? _payerId! : target.selfId;
    final preview = _computePreview(totalMinor, target.ids, target.ccy);
    if (!preview.isValid || preview.shares == null) { setState(() => _error = preview.statusText ?? 'Check split values before saving.'); return; }
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context), auth = AppScope.authOf(context).state;
    final useWallet = payer == target.selfId && _deductWallet;
    if (useWallet && (_walletId == null || _walletId!.isEmpty)) { setState(() => _error = 'Add a wallet first or keep outside wallets.'); return; }

    final selectedGroupId = _selectedGroupId, mode = _mode, category = _category;
    final memo = _memoCtrl.text.trim().isEmpty ? category : _memoCtrl.text.trim(), chosenWallet = useWallet ? _walletId : null;
    final ids = List<String>.from(target.ids), names = Map<String, String>.from(target.names);
    var resolvedPayer = payer;
    final weights = <String, num>{
      if (mode == SplitMode.exact) for (final id in ids) id: Money.parseToMinor(_exactCtrlFor(id).text.trim().isEmpty ? '0' : _exactCtrlFor(id).text, currency: target.ccy) ?? 0,
      if (mode == SplitMode.percentage) for (final id in ids) id: double.tryParse(_pctCtrlFor(id).text.trim()) ?? 0.0,
      if (mode == SplitMode.shares) for (final id in ids) id: _shareFor(id),
    };
    setState(() { _saving = true; _error = null; });
    try {
      if (target.newTypedName != null) {
        final cp = await people.addContact(name: target.newTypedName!, currency: target.ccy);
        final idx = ids.indexOf('new:typed');
        if (idx != -1) {
          ids[idx] = cp.id; names..remove('new:typed')..[cp.id] = cp.name;
          if (resolvedPayer == 'new:typed') resolvedPayer = cp.id;
          if (weights.containsKey('new:typed')) weights[cp.id] = weights.remove('new:typed')!;
        }
      }
      if (target.liveGroup != null) {
        final entry = buildLiveGroupEntry(groupId: target.liveGroup!.id, selfId: target.selfId, paidByMemberId: resolvedPayer, totalMinor: totalMinor, currency: target.ccy, category: category, memo: memo, participantIds: ids, mode: mode, weightsOrValues: weights, walletId: chosenWallet, createdByUid: auth.uid);
        if (chosenWallet != null) await ledger.commitEntry(entry);
        await people.appendLiveSharedEntry(kind: 'group', targetId: target.liveGroup!.id, entry: entry);
      } else {
        final groupId = selectedGroupId ?? (await people.createLocalGroup(name: memo, memberIds: ids, memberNames: names, currency: target.ccy)).id;
        await people.addGroupBill(groupId: groupId, selfId: target.selfId, paidByMemberId: resolvedPayer, totalMinor: totalMinor, currency: target.ccy, category: category, memo: memo, participantIds: ids, mode: mode, weightsOrValues: weights, walletId: chosenWallet);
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
    final people = AppScope.peopleOf(context).state, wallets = AppScope.ledgerOf(context).state.accounts, target = _resolveTarget();
    final totalMinor = Money.evaluateExpression(_amtCtrl.text, currency: target.ccy) ?? 0;
    final payer = (_payerId != null && target.ids.contains(_payerId)) ? _payerId! : target.selfId;
    final preview = _computePreview(totalMinor, target.ids, target.ccy);
    return AbsorbPointer(
      absorbing: _saving,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _fieldLabel('Group or people'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final g in people.sharedGroups) saldoPill('${g.name} · Live', active: _selectedGroupId == g.id, onTap: () => setState(() => _selectedGroupId = _selectedGroupId == g.id ? null : g.id)),
        for (final g in people.groups) saldoPill(g.name, active: _selectedGroupId == g.id, onTap: () => setState(() => _selectedGroupId = _selectedGroupId == g.id ? null : g.id)),
        for (final c in people.contacts)
          saldoPill(c.name, active: _selectedGroupId == null && _selectedContacts.contains(c.id), onTap: () => setState(() { _selectedGroupId = null; _selectedContacts.contains(c.id) ? _selectedContacts.remove(c.id) : _selectedContacts.add(c.id); })),
      ]),
      if (_selectedGroupId == null) ...[const SizedBox(height: 10), TextField(controller: _newPersonCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Or type a new person name', isDense: true))],
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: TextField(controller: _amtCtrl, onChanged: (_) => setState(() => _error = null), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Total (${target.ccy})', hintText: 'e.g. 1200'))),
        const SizedBox(width: 10),
        Expanded(child: TextField(controller: _memoCtrl, decoration: const InputDecoration(labelText: 'Note', hintText: 'Dinner, taxi'))),
      ]),
      const SizedBox(height: 12),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final c in _kSplitCategories) Padding(padding: const EdgeInsets.only(right: 6), child: saldoPill(c, active: _category == c, onTap: () => setState(() => _category = c)))])),
      const SizedBox(height: 12),
      _fieldLabel('Paid by'),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final id in target.ids) KeyedSubtree(key: ValueKey('payer_$id'), child: saldoPill(target.names[id] ?? id, active: payer == id, onTap: () => setState(() => _payerId = id)))]),
      if (payer == target.selfId) ...[
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          saldoPill('Keep outside wallets', active: !_deductWallet, onTap: () => setState(() => _deductWallet = false)),
          saldoPill('Deduct from wallet', active: _deductWallet, onTap: () => setState(() => _deductWallet = true)),
        ]),
        if (_deductWallet) ...[
          const SizedBox(height: 8),
          if (wallets.isEmpty) const Text('No wallets added yet. Keep outside wallets or add a wallet from Home.', style: TextStyle(fontSize: 12.5, color: SaldoColors.terracotta))
          else Wrap(spacing: 8, runSpacing: 8, children: [for (final w in wallets) saldoPill(w.name, active: _walletId == w.id, onTap: () => setState(() => _walletId = w.id))]),
        ],
      ],
      const SizedBox(height: 14),
      SaldoSlidingTabs(labels: const ['Equal', 'Exact', '%', 'Shares'], selectedIndex: _mode.index, onChanged: (i) => setState(() { _mode = SplitMode.values[i]; _error = null; })),
      const SizedBox(height: 12),
      if (_mode != SplitMode.equal) ...[
        for (final id in target.ids) _buildModeInputRow(id, target.names[id] ?? id, target.ccy, preview.shares?[id]),
        if (preview.statusText != null) Padding(padding: const EdgeInsets.only(top: 4, bottom: 8), child: Semantics(liveRegion: true, child: Text(preview.statusText!, style: SaldoText.numeral(TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: preview.isValid ? SaldoColors.emerald : SaldoColors.terracotta))))),
      ],
      if (preview.shares != null) _buildPreviewBox(target.ids, target.names, preview.shares!, target.ccy),
      if (_error != null) ...[const SizedBox(height: 10), Semantics(liveRegion: true, child: Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13)))],
      const SizedBox(height: 16),
      FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving split...' : 'Save split')),
      ]),
    );
  }

  Widget _buildModeInputRow(String id, String name, String ccy, int? computedMinor) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
          const SizedBox(width: 8),
          if (_mode == SplitMode.exact)
            SizedBox(width: 120, child: Semantics(label: '$name exact amount ($ccy)', child: TextField(key: ValueKey('exact_$id'), controller: _exactCtrlFor(id), onChanged: (_) => setState(() => _error = null), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(hintText: '0', suffixText: Money.symbolFor(ccy), isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)))))
          else if (_mode == SplitMode.percentage)
            SizedBox(width: 100, child: Semantics(label: '$name percentage', child: TextField(key: ValueKey('pct_$id'), controller: _pctCtrlFor(id), onChanged: (_) => setState(() => _error = null), keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: '0', suffixText: '%', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)))))
          else
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (computedMinor != null) Padding(padding: const EdgeInsets.only(right: 8), child: Text(Money.formatCompactMinor(computedMinor, currency: ccy), style: SaldoText.numeral(const TextStyle(fontSize: 12.5, color: SaldoColors.inkMuted)))),
              _stepperBtn(Icons.remove_rounded, 'Decrease share for $name', () => setState(() { _shares[id] = (_shareFor(id) - 1).clamp(0, 99); _error = null; })),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('${_shareFor(id)}x', style: SaldoText.numeral(const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: SaldoColors.ink)))),
              _stepperBtn(Icons.add_rounded, 'Increase share for $name', () => setState(() { _shares[id] = (_shareFor(id) + 1).clamp(0, 99); _error = null; })),
            ]),
        ]),
      );

  Widget _stepperBtn(IconData icon, String label, VoidCallback onTap) => SaldoPressable(
        onTap: onTap, semanticLabel: label, excludeSemantics: true,
        child: Container(width: 36, height: 36, decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(10)), child: Icon(icon, size: 16, color: SaldoColors.ink)),
      );

  Widget _buildPreviewBox(List<String> ids, Map<String, String> names, Map<String, int> shares, String ccy) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Per-person breakdown', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
          const SizedBox(height: 8),
          for (final id in ids)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Flexible(child: Text(names[id] ?? id, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: SaldoColors.ink))),
                const SizedBox(width: 10),
                Text(Money.formatCompactMinor(shares[id] ?? 0, currency: ccy), style: SaldoText.numeral(const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: SaldoColors.emerald))),
              ]),
            ),
        ]),
      );

  Widget _fieldLabel(String text) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)));
}
