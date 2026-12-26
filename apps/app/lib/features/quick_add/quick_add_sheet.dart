/// Fast Fold-style Quick Add sheet with inline arithmetic keypad and 5 modes.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import '../../state/app_scope.dart';
import '../home/entry_sheets.dart';

/// Entry modes supported by the Quick Add sheet.
enum QuickAddMode { expense, income, transfer, tab, split }

/// Opens the Quick Add modal bottom sheet in [initialMode].
Future<void> showQuickAddSheet(BuildContext context, {QuickAddMode initialMode = QuickAddMode.expense}) =>
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: Colors.transparent, barrierColor: const Color(0x52111312),
      builder: (_) => _QuickAddBody(initialMode: initialMode),
    );

class _QuickAddBody extends StatefulWidget {
  const _QuickAddBody({required this.initialMode});
  final QuickAddMode initialMode;
  @override
  State<_QuickAddBody> createState() => _QuickAddBodyState();
}

class _QuickAddBodyState extends State<_QuickAddBody> {
  final _noteCtrl = TextEditingController(), _personCtrl = TextEditingController();
  late QuickAddMode _mode = widget.initialMode;
  String _expr = '', _category = 'Food';
  String? _walletId, _toWalletId, _selectedContactId, _selectedGroupId, _error;
  final Set<String> _splitContactIds = {};
  bool _iPaid = true, _keepOutside = false, _saving = false, _initialized = false;
  DateTime _date = DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final accounts = AppScope.ledgerOf(context).state.accounts;
    if (accounts.isNotEmpty) {
      _walletId = accounts.where((w) => w.isPrimary).firstOrNull?.id ?? accounts.first.id;
      if (accounts.length > 1) _toWalletId = accounts.firstWhere((w) => w.id != _walletId, orElse: () => accounts.last).id;
    }
    final contacts = AppScope.peopleOf(context).state.contacts;
    if (contacts.isNotEmpty) { _selectedContactId = contacts.first.id; _splitContactIds.add(contacts.first.id); }
    if (_mode == QuickAddMode.income) _category = 'Salary';
  }

  @override
  void dispose() { _noteCtrl.dispose(); _personCtrl.dispose(); super.dispose(); }

  void _setMode(QuickAddMode next) => setState(() {
        _mode = next; _error = null;
        if (next == QuickAddMode.income && !kIncomeCategories.contains(_category)) _category = 'Salary';
        if (next == QuickAddMode.expense && !kExpenseCategories.contains(_category)) _category = 'Food';
        if (next == QuickAddMode.tab) _keepOutside = !_iPaid;
      });

  void _tapKey(String k, String ccy) => setState(() {
        _error = null;
        if (k == 'C') { _expr = ''; return; }
        if (k == '⌫') { if (_expr.isNotEmpty) _expr = _expr.substring(0, _expr.length - 1); return; }
        if (k == '=') {
          final v = Money.evaluateExpression(_expr, currency: ccy);
          if (v != null && v >= 0) {
            final s = Money.minorScale(ccy);
            _expr = v % s == 0 ? (v ~/ s).toString() : (v / s).toStringAsFixed(Money.minorUnits(ccy));
          }
          return;
        }
        if ('+-'.contains(k)) {
          if (_expr.isEmpty) return;
          if ('+-'.contains(_expr[_expr.length - 1])) _expr = _expr.substring(0, _expr.length - 1);
        }
        _expr += k;
      });

  Future<void> _pickDate() async {
    final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 365)));
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context), ccy = ledger.state.currency;
    final amountMinor = Money.evaluateExpression(_expr, currency: ccy);
    if (amountMinor == null || amountMinor <= 0) { setState(() => _error = 'Enter an amount above zero.'); return; }
    final memo = _noteCtrl.text.trim();
    final primaryId = ledger.state.accounts.where((w) => w.isPrimary).firstOrNull?.id ?? ledger.state.accounts.firstOrNull?.id ?? '';
    final wId = _walletId ?? primaryId;

    setState(() { _saving = true; _error = null; });
    try {
      switch (_mode) {
        case QuickAddMode.expense:
          await ledger.addExpense(amountMinor: amountMinor, category: _category, memo: memo.isEmpty ? _category : memo, walletId: wId, currency: ccy, occurredAt: _date);
        case QuickAddMode.income:
          await ledger.addIncome(amountMinor: amountMinor, category: _category, memo: memo.isEmpty ? _category : memo, walletId: wId, currency: ccy, occurredAt: _date);
        case QuickAddMode.transfer:
          if (_toWalletId == null || _toWalletId == wId) { setState(() { _saving = false; _error = 'Select two different wallets.'; }); return; }
          await ledger.addTransfer(amountMinor: amountMinor, fromWalletId: wId, toWalletId: _toWalletId!, memo: memo.isEmpty ? 'Wallet transfer' : memo, currency: ccy, occurredAt: _date);
        case QuickAddMode.tab:
          var cpId = _selectedContactId;
          final typed = _personCtrl.text.trim();
          if (typed.isNotEmpty) {
            final match = people.state.contacts.where((c) => c.name.toLowerCase() == typed.toLowerCase()).firstOrNull;
            cpId = (match ?? await people.addContact(name: typed, currency: ccy)).id;
          }
          if (cpId == null) { setState(() { _saving = false; _error = 'Pick or enter a person.'; }); return; }
          await people.recordTabCharge(counterpartyId: cpId, amountMinor: amountMinor, youPaid: _iPaid, memo: memo.isEmpty ? 'Shared tab' : memo, currency: ccy, walletId: _keepOutside ? null : wId, occurredAt: _date);
        case QuickAddMode.split:
          final ids = <String>['self'], names = <String, String>{'self': 'You'};
          var groupId = _selectedGroupId;
          if (groupId != null) {
            final g = people.state.groups.where((x) => x.id == groupId).firstOrNull;
            if (g != null) { ids..clear()..addAll(g.memberIds); names.addAll(g.memberNames); }
          } else {
            for (final cid in _splitContactIds) {
              final c = people.state.contacts.where((x) => x.id == cid).firstOrNull;
              if (c != null) { ids.add(c.id); names[c.id] = c.name; }
            }
            final typed = _personCtrl.text.trim();
            if (typed.isNotEmpty) {
              final cp = people.state.contacts.where((c) => c.name.toLowerCase() == typed.toLowerCase()).firstOrNull ?? await people.addContact(name: typed, currency: ccy);
              if (!ids.contains(cp.id)) { ids.add(cp.id); names[cp.id] = cp.name; }
            }
          }
          if (ids.length < 2) { setState(() { _saving = false; _error = 'Pick a group or at least one person.'; }); return; }
          groupId ??= (await people.createLocalGroup(name: memo.isEmpty ? 'Quick split' : memo, memberIds: ids, memberNames: names, currency: ccy)).id;
          final payerId = _iPaid ? 'self' : ids.firstWhere((id) => id != 'self', orElse: () => 'self');
          await people.addGroupBill(
            groupId: groupId, selfId: 'self', paidByMemberId: payerId, totalMinor: amountMinor, currency: ccy,
            category: _category, memo: memo.isEmpty ? 'Shared bill' : memo, participantIds: ids,
            mode: SplitMode.equal, walletId: (_iPaid && !_keepOutside) ? wId : null, occurredAt: _date,
          );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = e.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context);
    final ccy = ledger.state.currency, evalMinor = Money.evaluateExpression(_expr, currency: ccy);
    final hasExpr = RegExp(r'[+\-]').hasMatch(_expr.isEmpty ? '' : _expr.substring(1));
    final maxH = MediaQuery.sizeOf(context).height * 0.92;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 520, maxHeight: maxH),
          child: Container(
            decoration: const BoxDecoration(color: SaldoColors.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
            child: SafeArea(
              top: false,
              child: Focus(
                onKeyEvent: (_, ev) {
                  if (ev is! KeyDownEvent || FocusManager.instance.primaryFocus?.context?.widget is EditableText) return KeyEventResult.ignored;
                  final ch = ev.character;
                  if (ch != null && RegExp(r'^[0-9.+\-=]$').hasMatch(ch)) { _tapKey(ch, ccy); return KeyEventResult.handled; }
                  if (ev.logicalKey == LogicalKeyboardKey.backspace) { _tapKey('⌫', ccy); return KeyEventResult.handled; }
                  return KeyEventResult.ignored;
                },
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const SizedBox(height: 10),
                  Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: SaldoColors.hairline, borderRadius: BorderRadius.circular(999)))),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
                          for (final m in QuickAddMode.values) Padding(padding: const EdgeInsets.only(right: 6), child: saldoPill(_modeLabel(m), active: _mode == m, onTap: () => _setMode(m))),
                        ])),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(18)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(_expr.isEmpty ? '${Money.symbolFor(ccy)} 0' : '${Money.symbolFor(ccy)} $_expr', maxLines: 1, overflow: TextOverflow.ellipsis, style: SaldoText.numeral(const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.8, color: SaldoColors.ink))),
                            if (hasExpr && evalMinor != null) Text('= ${Money.formatCompactMinor(evalMinor, currency: ccy)}', style: SaldoText.numeral(const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.emerald))),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        ..._buildModeFields(ledger.state.accounts, people.state.contacts, people.state.groups, ccy, evalMinor),
                        if (_error != null) ...[const SizedBox(height: 6), Text(_error!, style: const TextStyle(color: SaldoColors.terracotta, fontSize: 13))],
                        const SizedBox(height: 8), _buildKeypad(ccy),
                      ]),
                    ),
                  ),
                  Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving...' : 'Save ${_modeLabel(_mode).toLowerCase()}'))),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildModeFields(List<LedgerAccount> wallets, List<Counterparty> contacts, List<SharedGroup> groups, String ccy, int? evalMinor) {
    final now = DateTime.now(), isToday = _date.year == now.year && _date.month == now.month && _date.day == now.day;
    final widgets = <Widget>[];
    if (_mode == QuickAddMode.expense || _mode == QuickAddMode.income) {
      final cats = _mode == QuickAddMode.income ? kIncomeCategories : kExpenseCategories;
      widgets.add(SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final c in cats) Padding(padding: const EdgeInsets.only(right: 6), child: saldoPill(c, active: _category == c, onTap: () => setState(() => _category = c))),
      ])));
      widgets.add(const SizedBox(height: 8));
      widgets.add(_walletRow('Wallet', wallets, _walletId, (id) => setState(() => _walletId = id)));
    } else if (_mode == QuickAddMode.transfer) {
      widgets.add(_walletRow('From', wallets, _walletId, (id) => setState(() => _walletId = id)));
      widgets.add(const SizedBox(height: 8));
      widgets.add(_walletRow('To', wallets, _toWalletId, (id) => setState(() => _toWalletId = id)));
    } else if (_mode == QuickAddMode.tab) {
      widgets.add(SaldoSlidingTabs(labels: const ['I paid', 'They paid'], selectedIndex: _iPaid ? 0 : 1, onChanged: (i) => setState(() { _iPaid = i == 0; if (!_iPaid) _keepOutside = true; })));
      widgets.add(const SizedBox(height: 8));
      if (contacts.isNotEmpty) {
        widgets.add(SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (final c in contacts) Padding(padding: const EdgeInsets.only(right: 6), child: saldoPill(c.name, active: _selectedContactId == c.id, onTap: () => setState(() { _selectedContactId = c.id; _personCtrl.clear(); }))),
        ])));
        widgets.add(const SizedBox(height: 8));
      }
      widgets.add(TextField(controller: _personCtrl, decoration: const InputDecoration(hintText: 'Or type a new person name', isDense: true)));
      widgets.add(const SizedBox(height: 8));
      widgets.add(_outsideToggle(wallets));
    } else {
      widgets.add(SaldoSlidingTabs(labels: const ['I paid', 'Other paid'], selectedIndex: _iPaid ? 0 : 1, onChanged: (i) => setState(() { _iPaid = i == 0; if (!_iPaid) _keepOutside = true; })));
      widgets.add(const SizedBox(height: 8));
      widgets.add(SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final g in groups) Padding(padding: const EdgeInsets.only(right: 6), child: saldoPill(g.name, active: _selectedGroupId == g.id, onTap: () => setState(() => _selectedGroupId = _selectedGroupId == g.id ? null : g.id))),
        for (final c in contacts) Padding(padding: const EdgeInsets.only(right: 6), child: saldoPill(c.name, active: _selectedGroupId == null && _splitContactIds.contains(c.id), onTap: () => setState(() { _selectedGroupId = null; _splitContactIds.contains(c.id) ? _splitContactIds.remove(c.id) : _splitContactIds.add(c.id); }))),
      ])));
      widgets.add(const SizedBox(height: 8));
      widgets.add(TextField(controller: _personCtrl, decoration: const InputDecoration(hintText: 'Add person name (optional)', isDense: true)));
      widgets.add(const SizedBox(height: 6));
      final count = _selectedGroupId != null ? (groups.where((g) => g.id == _selectedGroupId).firstOrNull?.memberIds.length ?? 2) : (1 + _splitContactIds.length + (_personCtrl.text.trim().isNotEmpty ? 1 : 0));
      if (evalMinor != null && evalMinor > 0 && count > 1) {
        widgets.add(Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('Equal split ($count people): ~${Money.formatCompactMinor(evalMinor ~/ count, currency: ccy)} each', style: SaldoText.numeral(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.emerald)))));
      }
      widgets.add(_outsideToggle(wallets));
    }
    widgets.add(const SizedBox(height: 6));
    widgets.add(Row(children: [
      Expanded(child: TextField(controller: _noteCtrl, decoration: const InputDecoration(hintText: 'Add a note (optional)', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10)))),
      const SizedBox(width: 8),
      saldoPill(isToday ? 'Today' : DateFormat('MMM d').format(_date), active: false, onTap: _pickDate, icon: Icons.calendar_today_outlined),
    ]));
    return widgets;
  }

  Widget _outsideToggle(List<LedgerAccount> wallets) => Wrap(spacing: 8, runSpacing: 6, children: [
        saldoPill('Keep outside wallets', active: _keepOutside, onTap: () => setState(() => _keepOutside = !_keepOutside)),
        if (!_keepOutside) for (final w in wallets) saldoPill(w.name, active: _walletId == w.id, onTap: () => setState(() => _walletId = w.id)),
      ]);

  Widget _walletRow(String label, List<LedgerAccount> wallets, String? selected, ValueChanged<String> onPick) => Row(children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
        const SizedBox(width: 8),
        Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (final w in wallets) Padding(padding: const EdgeInsets.only(right: 6), child: saldoPill(w.name, active: selected == w.id, onTap: () => onPick(w.id))),
        ]))),
      ]);

  Widget _buildKeypad(String ccy) {
    const rows = [['7', '8', '9', '+'], ['4', '5', '6', '-'], ['1', '2', '3', '⌫'], ['.', '0', '=', 'C']];
    return Column(children: [
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            for (var i = 0; i < r.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: SaldoPressable(
                semanticLabel: r[i] == '⌫' ? 'Backspace' : (r[i] == '=' ? 'Evaluate' : (r[i] == 'C' ? 'Clear' : r[i])),
                excludeSemantics: true,
                onTap: () => _tapKey(r[i], ccy),
                child: Container(
                  height: 44, alignment: Alignment.center,
                  decoration: BoxDecoration(color: '+-=⌫C'.contains(r[i]) ? SaldoColors.surfaceMuted : SaldoColors.canvas, borderRadius: BorderRadius.circular(14)),
                  child: r[i] == '⌫' ? const Icon(Icons.backspace_outlined, size: 18, color: SaldoColors.ink) : Text(r[i], style: SaldoText.numeral(TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: r[i] == '=' ? SaldoColors.emerald : SaldoColors.ink))),
                ),
              )),
            ],
          ]),
        ),
    ]);
  }

  static String _modeLabel(QuickAddMode m) => switch (m) {
        QuickAddMode.expense => 'Expense', QuickAddMode.income => 'Income', QuickAddMode.transfer => 'Transfer',
        QuickAddMode.tab => 'Tab', QuickAddMode.split => 'Split',
      };
}
