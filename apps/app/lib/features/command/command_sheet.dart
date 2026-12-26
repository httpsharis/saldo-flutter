/// Unified Spotlight Search + Always-Confirm AI Command bottom sheet.
library;

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/ai_command_engine.dart';
import '../../data/services/media_picker_service.dart';
import '../../domain/models.dart';
import '../../domain/search_engine.dart';
import '../../domain/split_engine.dart';
import '../../state/app_scope.dart';
import '../../state/state_models.dart';
import '../home/entry_sheets.dart';

/// Opens the Unified Spotlight Search + Always-Confirm AI sheet.
Future<void> showCommandSheet(
  BuildContext context, {
  bool startReceiptScan = false,
  AiCommandEngine? engine,
  MediaPickerService? mediaPicker,
}) => showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: Colors.transparent, barrierColor: const Color(0x52111312),
      builder: (_) => _CommandSheetBody(startReceiptScan: startReceiptScan, engine: engine, mediaPicker: mediaPicker),
    );

class _CommandSheetBody extends StatefulWidget {
  const _CommandSheetBody({required this.startReceiptScan, this.engine, this.mediaPicker});
  final bool startReceiptScan;
  final AiCommandEngine? engine;
  final MediaPickerService? mediaPicker;
  @override
  State<_CommandSheetBody> createState() => _CommandSheetBodyState();
}

class _CommandSheetBodyState extends State<_CommandSheetBody> {
  final _ctrl = TextEditingController();
  late final bool _ownsEngine = widget.engine == null;
  late final AiCommandEngine _engine = widget.engine ?? AiCommandEngine();
  late final MediaPickerService _picker = widget.mediaPicker ?? MediaPickerService();

  bool _analyzing = false, _confirming = false, _confirmed = false, _undone = false, _showScanChoices = false;
  int _reqGen = 0;
  PickedReceiptImage? _receipt;
  AiProposal? _proposal;
  AiActionDraft? _draft;
  AiImpactPreview? _preview;
  AiExecutionResult? _result;
  String? _error;
  final List<AiTurn> _history = [];

  @override
  void initState() { super.initState(); _showScanChoices = widget.startReceiptScan; }
  @override
  void dispose() { _ctrl.dispose(); if (_ownsEngine) _engine.dispose(); super.dispose(); }

  void _onQueryChanged(String _) { if (_confirming) return; _reqGen++; setState(() { _analyzing = false; _error = null; _proposal = null; _draft = null; _preview = null; _confirmed = false; _undone = false; _result = null; }); }

  Future<void> _pickReceipt(bool fromCamera) async {
    if (_confirming) return;
    final gen = ++_reqGen;
    setState(() { _showScanChoices = false; _error = null; });
    final picked = fromCamera ? await _picker.captureReceiptPhoto() : await _picker.pickReceiptFromGallery();
    if (!mounted || gen != _reqGen) return;
    if (picked == null) { setState(() => _error = 'No receipt photo selected.'); return; }
    setState(() => _receipt = picked);
    await _runAi(receiptOverride: picked);
  }

  Future<void> _runAi({String? promptOverride, PickedReceiptImage? receiptOverride}) async {
    if (_confirming) return;
    final prompt = (promptOverride ?? _ctrl.text).trim(), receipt = receiptOverride ?? _receipt;
    if (prompt.isEmpty && receipt == null) return;
    if (promptOverride != null) _ctrl.text = promptOverride;
    final gen = ++_reqGen, ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context);
    setState(() { _analyzing = true; _error = null; _confirmed = false; _undone = false; _result = null; _showScanChoices = false; });
    try {
      final prop = await _engine.analyze(prompt: prompt, ledger: ledger.state, people: people.state, receipt: receipt, history: _history);
      if (!mounted || gen != _reqGen) return;
      final now = DateTime.now(), reply = switch (prop) { AiAnswerProposal(:final message) => message, AiClarifyProposal(:final question) => question, AiConfirmProposal(:final message) => message };
      _history..add(AiTurn(isUser: true, text: prompt.isEmpty ? '[Receipt attached]' : prompt, timestamp: now))..add(AiTurn(isUser: false, text: reply, timestamp: now, proposal: prop));
      setState(() { _analyzing = false; _proposal = prop; _draft = prop is AiConfirmProposal ? prop.draft : null; _preview = prop is AiConfirmProposal ? prop.preview : null; });
    } catch (e) { if (mounted && gen == _reqGen) setState(() { _analyzing = false; _error = e.toString(); }); }
  }

  void _updateDraft(AiActionDraft next) {
    if (_confirming) return;
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context);
    setState(() { _draft = next; _preview = _engine.rebuildPreview(next, ledger.state, people.state); });
  }

  Future<void> _confirm() async {
    if (_draft == null || _confirming) return;
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context);
    setState(() { _confirming = true; _error = null; });
    try {
      final res = await _engine.executeConfirmed(draft: _draft!, ledger: ledger, people: people);
      if (mounted) setState(() { _confirming = false; _confirmed = true; _result = res; _receipt = null; });
    } catch (e) { if (mounted) setState(() { _confirming = false; _error = e.toString(); }); }
  }

  Future<void> _undo() async {
    final undoFn = _result?.undo;
    if (undoFn == null || _undone || _confirming) return;
    setState(() => _confirming = true);
    try { await undoFn(); if (mounted) setState(() { _confirming = false; _undone = true; }); }
    catch (e) { if (mounted) setState(() { _confirming = false; _error = e.toString(); }); }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 640, maxHeight: MediaQuery.sizeOf(context).height * 0.9),
          child: Container(
            decoration: const BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
            child: SafeArea(
              top: false,
              child: ListenableBuilder(
                listenable: Listenable.merge([ledger, people]),
                builder: (ctx, _) {
                  final q = _ctrl.text.trim();
                  final search = q.isEmpty ? null : SearchEngine.search(
                    entries: mergedLedgerEntries(ledger.state, people.state), wallets: ledger.state.accounts,
                    contacts: people.state.contacts, groups: people.state.groups,
                    budgets: ledger.state.budgets, subscriptions: ledger.state.subscriptions,
                    filter: LedgerFilter(query: q), monthStartDay: ledger.state.monthStartDay, weekStartDay: ledger.state.weekStartDay,
                  );
                  return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const SizedBox(height: 10),
                    Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: SaldoColors.hairline, borderRadius: BorderRadius.circular(999)))),
                    Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: _buildInputBar()),
                    if (_showScanChoices)
                      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Row(children: [
                        Expanded(child: OutlinedButton.icon(onPressed: _confirming ? null : () => _pickReceipt(true), icon: const Icon(Icons.photo_camera_outlined, size: 18), label: const Text('Camera'))),
                        const SizedBox(width: 10),
                        Expanded(child: OutlinedButton.icon(onPressed: _confirming ? null : () => _pickReceipt(false), icon: const Icon(Icons.photo_library_outlined, size: 18), label: const Text('Gallery'))),
                      ])),
                    if (_receipt != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Align(alignment: Alignment.centerLeft, child: saldoPill(_receipt!.name, active: true, onTap: _confirming ? null : () => setState(() { _reqGen++; _receipt = null; }), icon: Icons.receipt_outlined, trailingIcon: Icons.close_rounded, semanticLabel: 'Remove attached receipt ${_receipt!.name}'))),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (_error != null) _banner(_error!, SaldoColors.terracottaSoft, SaldoColors.terracotta),
                          if (_analyzing) const SaldoCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SaldoSkeleton(width: 130, height: 14), SizedBox(height: 12), SaldoSkeleton(height: 18), SizedBox(height: 10), SaldoSkeleton(width: 200, height: 14)])),
                          if (!_analyzing && _proposal != null) _buildProposal(ledger.state, people.state),
                          if (search != null) ...[const SizedBox(height: 12), _buildSearchResults(ctx, search, ledger.state.currency)],
                          if (q.isEmpty && _proposal == null && !_analyzing)
                            Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 8, runSpacing: 8, children: [
                              for (final s in const ['Spent 500 on coffee', 'Split 3000 dinner with Ali', 'Who owes me', 'Last month']) saldoPill(s, active: false, onTap: () => _runAi(promptOverride: s)),
                            ])),
                        ]),
                      ),
                    ),
                  ]);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInputBar() => Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
        decoration: BoxDecoration(color: SaldoColors.surface, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: SaldoColors.shadow, blurRadius: 16, offset: Offset(0, 4))]),
        child: Row(children: [
          const Icon(Icons.search_rounded, color: SaldoColors.inkMuted, size: 20), const SizedBox(width: 8),
          Expanded(child: TextField(
            controller: _ctrl, enabled: !_confirming, textInputAction: TextInputAction.send, onChanged: _onQueryChanged, onSubmitted: (_) => _runAi(),
            decoration: const InputDecoration(hintText: 'Search anything or ask Saldo...', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 12)),
          )),
          SaldoPressable(semanticLabel: 'Scan receipt', excludeSemantics: true, onTap: _confirming ? null : () => setState(() => _showScanChoices = !_showScanChoices), child: const Center(child: Icon(Icons.document_scanner_outlined, color: SaldoColors.inkMuted, size: 20))),
          const SizedBox(width: 4),
          SaldoPressable(semanticLabel: 'Ask Saldo', excludeSemantics: true, onTap: (_analyzing || _confirming) ? null : () => _runAi(), child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), decoration: BoxDecoration(color: SaldoColors.emerald, borderRadius: BorderRadius.circular(14)), child: const Text('Ask', style: TextStyle(color: SaldoColors.surface, fontSize: 13, fontWeight: FontWeight.w600)))),
        ]),
      );

  Widget _buildProposal(LedgerViewState ledger, PeopleState people) => Semantics(
        container: true, liveRegion: true,
        child: switch (_proposal!) {
          AiAnswerProposal(:final message) => SaldoCard(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [Icon(Icons.auto_awesome_outlined, size: 16, color: SaldoColors.emerald), SizedBox(width: 6), Text('Saldo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: SaldoColors.emerald))]),
            const SizedBox(height: 8), Text(message, style: const TextStyle(fontSize: 15, height: 1.45, color: SaldoColors.ink)),
          ])),
          AiClarifyProposal(:final question, :final options) => SaldoCard(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(question, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final o in options) saldoPill(o.label, active: true, onTap: () => _runAi(promptOverride: o.resolvedPrompt))]),
          ])),
          AiConfirmProposal() => _buildConfirmCard(ledger, people),
        },
      );

  Widget _buildConfirmCard(LedgerViewState ledger, PeopleState people) {
    final draft = _draft!, preview = _preview!;
    final badge = _undone ? ('Undone', SaldoColors.surfaceMuted, SaldoColors.inkMuted) : (_confirmed ? ('Saved', SaldoColors.emeraldSoft, SaldoColors.emerald) : ('Confirm first', SaldoColors.amberSoft, SaldoColors.amber));
    return SaldoCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(preview.headline, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: SaldoColors.ink)),
            const SizedBox(height: 2), Text(preview.summary, style: SaldoText.numeral(const TextStyle(fontSize: 13, color: SaldoColors.inkMuted))),
          ])),
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: badge.$2, borderRadius: BorderRadius.circular(999)), child: Text(badge.$1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: badge.$3))),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: SaldoColors.canvas, borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            for (final l in preview.lines)
              Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Flexible(child: Text(l.label, style: const TextStyle(fontSize: 13, color: SaldoColors.inkMuted))),
                const SizedBox(width: 10),
                Text(l.value, style: SaldoText.numeral(TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: l.isPositive ? SaldoColors.emerald : (l.isNegative ? SaldoColors.terracotta : SaldoColors.ink)))),
              ])),
          ]),
        ),
        if (preview.warning != null) ...[const SizedBox(height: 10), _banner(preview.warning!, SaldoColors.terracottaSoft, SaldoColors.terracotta)],
        if (!_confirmed) ...[
          const SizedBox(height: 12), Wrap(spacing: 8, runSpacing: 8, children: _editablePills(draft, ledger, people)), const SizedBox(height: 14),
          Row(children: [
            TextButton(onPressed: _confirming ? null : () => setState(() { _proposal = null; _draft = null; _preview = null; }), child: const Text('Cancel')),
            const SizedBox(width: 10),
            Expanded(child: FilledButton(onPressed: (_confirming || preview.warning != null) ? null : _confirm, child: const Text('Confirm'))),
          ]),
        ] else ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text(_undone ? 'Undone · Balances restored.' : (_result?.summary ?? 'Saved.'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: SaldoColors.ink))),
            if (!_undone && _result?.undo != null) saldoPill('Undo', active: false, onTap: (_undone || _confirming) ? null : _undo),
          ]),
        ],
      ]),
    );
  }

  List<Widget> _editablePills(AiActionDraft d, LedgerViewState ledger, PeopleState people) {
    final pills = <Widget>[];
    final canWallet = const {AiActionType.addExpense, AiActionType.addIncome, AiActionType.addTabCharge, AiActionType.addGroupBill, AiActionType.settlePerson, AiActionType.editEntry, AiActionType.upsertPackage}.contains(d.type);
    final canOutside = const {AiActionType.addTabCharge, AiActionType.addGroupBill, AiActionType.settlePerson}.contains(d.type);
    if (canWallet && (ledger.accounts.isNotEmpty || canOutside)) {
      final wName = d.keepSeparate ? 'Outside wallets' : (ledger.accounts.where((w) => w.id == d.walletId).firstOrNull?.name ?? ledger.accounts.firstOrNull?.name ?? 'Wallet');
      pills.add(saldoPill(wName, active: false, icon: Icons.account_balance_wallet_outlined, semanticLabel: 'Wallet: $wName, activate to change', onTap: _confirming ? null : () {
        if (ledger.accounts.isEmpty) { if (canOutside) _updateDraft(d.copyWith(keepSeparate: true, clearWallet: true)); return; }
        if (d.keepSeparate) { _updateDraft(d.copyWith(keepSeparate: false, walletId: ledger.accounts.first.id)); return; }
        final idx = ledger.accounts.indexWhere((w) => w.id == d.walletId), cur = idx < 0 ? 0 : idx;
        if (cur + 1 < ledger.accounts.length) { _updateDraft(d.copyWith(keepSeparate: false, walletId: ledger.accounts[cur + 1].id)); }
        else if (canOutside) { _updateDraft(d.copyWith(keepSeparate: true, clearWallet: true)); }
        else { _updateDraft(d.copyWith(keepSeparate: false, walletId: ledger.accounts.first.id)); }
      }));
    }
    if (canOutside) {
      final otherId = d.type == AiActionType.addGroupBill ? ((d.paidById != null && d.paidById != 'self') ? d.paidById : d.participantIds.where((id) => id != 'self').firstOrNull) : d.counterpartyId;
      final otherName = d.type == AiActionType.addGroupBill ? (d.participantNames[otherId] ?? 'Friend') : (d.counterpartyName ?? people.contacts.where((c) => c.id == d.counterpartyId).firstOrNull?.name ?? 'Friend');
      final payerLabel = d.paidBySelf ? 'You paid' : '$otherName paid';
      pills.add(saldoPill(payerLabel, active: false, icon: Icons.swap_horiz_rounded, semanticLabel: 'Payer: $payerLabel, activate to change', onTap: _confirming ? null : () {
        final nextSelf = !d.paidBySelf;
        _updateDraft(d.copyWith(paidBySelf: nextSelf, paidById: nextSelf ? 'self' : otherId, keepSeparate: !nextSelf ? true : d.keepSeparate));
      }));
    }
    if (d.type == AiActionType.addGroupBill) {
      const names = {SplitMode.equal: 'Equal', SplitMode.exact: 'Exact', SplitMode.percentage: '%', SplitMode.shares: 'Shares'};
      pills.add(saldoPill('Split: ${names[d.splitMode]}', active: false, icon: Icons.call_split_rounded, semanticLabel: 'Split mode: ${names[d.splitMode]}, activate to change', onTap: _confirming ? null : () {
        final next = SplitMode.values[(SplitMode.values.indexOf(d.splitMode) + 1) % SplitMode.values.length];
        final ids = d.participantIds.isEmpty ? const ['self'] : d.participantIds;
        final weights = switch (next) {
          SplitMode.equal => const <String, num>{},
          SplitMode.exact => SplitEngine.allocate(totalMinor: d.amountMinor, participantIds: ids, mode: SplitMode.equal).map((k, v) => MapEntry<String, num>(k, v)),
          SplitMode.percentage => SplitEngine.allocate(totalMinor: 10000, participantIds: ids, mode: SplitMode.equal).map((k, v) => MapEntry<String, num>(k, v / 100)),
          SplitMode.shares => {for (final id in ids) id: 1},
        };
        _updateDraft(d.copyWith(splitMode: next, splitWeights: weights));
      }));
    }
    if (const {AiActionType.addExpense, AiActionType.addIncome, AiActionType.addGroupBill, AiActionType.editEntry, AiActionType.upsertBudget, AiActionType.upsertPackage}.contains(d.type)) {
      final list = d.type == AiActionType.addIncome ? kIncomeCategories : kExpenseCategories;
      pills.add(saldoPill(d.category, active: false, icon: categoryIcon(d.category), semanticLabel: 'Category: ${d.category}, activate to change', onTap: _confirming ? null : () => _updateDraft(d.copyWith(category: list[(list.indexOf(d.category) + 1) % list.length]))));
    }
    return pills;
  }

  Widget _buildSearchResults(BuildContext context, SearchResults r, String ccy) {
    if (r.isEmpty) return const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Text('No local matches. Tap Ask to run this with Saldo AI.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: SaldoColors.inkMuted)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (r.activeMonthLabel != null) Container(margin: const EdgeInsets.only(right: 8), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: SaldoColors.emeraldSoft, borderRadius: BorderRadius.circular(999)), child: Text(r.activeMonthLabel!, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: SaldoColors.emerald))),
        Expanded(child: Text('${r.entries.length} transactions', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted))),
        if (r.matchedExpenseMinor > 0) Text('Out ${Money.formatCompactMinor(r.matchedExpenseMinor, currency: ccy)}', style: SaldoText.numeral(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.terracotta))),
      ]),
      if (r.entries.isNotEmpty) ...[
        const SizedBox(height: 8),
        SaldoCard(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
          for (final e in r.entries.take(10))
            SaldoPressable(
              onTap: () => showEntryDetailSheet(context, entry: e),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: Row(children: [
                Icon(categoryIcon(e.category), size: 18, color: SaldoColors.inkMuted), const SizedBox(width: 10),
                Expanded(child: Text(e.memo.isEmpty ? e.category : e.memo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: SaldoColors.ink))),
                Text(Money.formatCompactMinor(SearchEngine.primaryAmountMinor(e), currency: ccy), style: SaldoText.numeral(const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
              ])),
            ),
        ])),
      ],
      if (r.contacts.isNotEmpty || r.wallets.isNotEmpty || r.groups.isNotEmpty || r.budgets.isNotEmpty || r.subscriptions.isNotEmpty) ...[
        const SizedBox(height: 10),
        SaldoCard(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final w in r.wallets) _miniRow(Icons.account_balance_wallet_outlined, w.name, Money.formatCompactMinor(w.balanceMinor, currency: w.currency)),
          for (final c in r.contacts) _miniRow(Icons.person_outline_rounded, c.name, c.balanceMinor == 0 ? 'Settled' : (c.balanceMinor > 0 ? 'Owes ${Money.formatCompactMinor(c.balanceMinor, currency: c.currency)}' : 'You owe ${Money.formatCompactMinor(-c.balanceMinor, currency: c.currency)}')),
          for (final g in r.groups) _miniRow(Icons.groups_outlined, g.name, '${g.memberIds.length} people'),
          for (final b in r.budgets) _miniRow(Icons.pie_chart_outline_rounded, '${b.category} budget', Money.formatCompactMinor(b.limitMinor, currency: b.currency)),
          for (final s in r.subscriptions) _miniRow(Icons.autorenew_rounded, s.name, Money.formatCompactMinor(s.amountMinor, currency: s.currency)),
        ])),
      ],
    ]);
  }

  Widget _miniRow(IconData icon, String left, String right) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [Icon(icon, size: 16, color: SaldoColors.inkMuted), const SizedBox(width: 8), Expanded(child: Text(left, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: SaldoColors.ink))), Text(right, style: SaldoText.numeral(const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)))]),
      );

  Widget _banner(String text, Color bg, Color fg) => Semantics(
        container: true, liveRegion: true,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg)),
        ),
      );
}
