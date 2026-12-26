/// Data-grounded Always-Confirm AI Command Engine with deterministic dry-run previews.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/money.dart';
import '../domain/analytics_engine.dart';
import '../domain/models.dart';
import '../domain/search_engine.dart';
import '../state/ledger_controller.dart';
import '../state/people_controller.dart';
import '../state/state_models.dart';
import 'ai_local_resolver.dart';
import 'ai_models.dart';
import 'ai_preview_builder.dart';
import 'services/media_picker_service.dart';

export 'ai_models.dart';

/// Never exposes a Gemini key on Web builds; injected only on native builds or tests.
const String kGeminiApiKey = kIsWeb ? '' : String.fromEnvironment('GEMINI_API_KEY');

/// Orchestrates live Gemini JSON mode, deterministic local parsing, dry-run previews, and confirmed execution.
class AiCommandEngine {
  AiCommandEngine({http.Client? httpClient, String? apiKey})
      : _ownsHttpClient = httpClient == null,
        _httpClient = httpClient ?? http.Client(),
        _apiKey = (apiKey ?? kGeminiApiKey).trim();

  final bool _ownsHttpClient;
  final http.Client _httpClient;
  final String _apiKey;

  bool get hasLiveAi => _apiKey.isNotEmpty;

  /// Closes the internal HTTP client when owned by this engine instance.
  void dispose() { if (_ownsHttpClient) _httpClient.close(); }

  /// Builds a compact ID-grounded ledger snapshot for Gemini or debugging.
  static Map<String, Object?> buildLedgerContext(
    LedgerViewState ledger,
    PeopleState people, {
    DateTime? now,
  }) {
    final ref = (now ?? DateTime.now()).toUtc();
    final entries = AiLocalResolver.activeEntries(ledger, people);
    final bounds = AiLocalResolver.cycleBounds(ref, ledger.monthStartDay);
    final thisM = AnalyticsEngine.computeMonthlyRollup(entries, bounds.thisStart, bounds.nextStart);
    final lastM = AnalyticsEngine.computeMonthlyRollup(entries, bounds.lastStart, bounds.thisStart);
    final walletIds = {for (final w in ledger.accounts) w.id};

    int spentFor(String cat) => thisM.byCategoryMinor.entries
        .where((e) => e.key.trim().toLowerCase() == cat.trim().toLowerCase())
        .fold(0, (s, e) => s + e.value);

    return {
      'today': ref.toIso8601String().substring(0, 10),
      'currency': ledger.currency,
      'monthStartDay': ledger.monthStartDay,
      'wallets': [for (final w in ledger.accounts) {'id': w.id, 'name': w.name, 'class': w.accountClass.name, 'balanceMinor': w.balanceMinor, 'isPrimary': w.isPrimary}],
      'contacts': [for (final c in people.contacts) {'id': c.id, 'name': c.name, 'balanceMinor': c.balanceMinor}],
      'groups': [for (final g in people.groups) {'id': g.id, 'name': g.name, 'members': [for (final id in g.memberIds) {'id': id, 'name': g.memberNames[id] ?? id}]}],
      'budgets': [for (final b in ledger.budgets) {'id': b.id, 'category': b.category, 'limitMinor': b.limitMinor, 'spentMinor': spentFor(b.category)}],
      'packages': [for (final p in ledger.subscriptions) {'id': p.id, 'name': p.name, 'amountMinor': p.amountMinor, 'cycleDays': p.cycleDays, 'nextDueAt': p.nextDueAt.toUtc().toIso8601String().substring(0, 10)}],
      'recentEntries': [
        for (final e in entries.take(25))
          {
            'id': e.id, 'date': e.occurredAt.toUtc().toIso8601String().substring(0, 10),
            'memo': e.memo, 'category': e.category, 'kind': SearchEngine.classifyEntry(e).name,
            'amountMinor': SearchEngine.primaryAmountMinor(e),
            'walletId': e.postings.where((p) => walletIds.contains(p.accountId)).map((p) => p.accountId).firstOrNull,
            'groupId': e.groupId, 'sharedTabId': e.sharedTabId,
          },
      ],
      'summary': {
        'thisMonthIncomeMinor': thisM.incomeMinor, 'thisMonthExpenseMinor': thisM.expenseMinor,
        'lastMonthIncomeMinor': lastM.incomeMinor, 'lastMonthExpenseMinor': lastM.expenseMinor,
      },
    };
  }

  /// Runs deterministic dry-run math for [draft] without mutating any controller.
  static AiImpactPreview buildPreview(AiActionDraft draft, LedgerViewState ledger, PeopleState people) =>
      AiPreviewBuilder.build(draft, ledger, people);

  /// Live-recalculates exact shares & wallet impacts whenever the user edits a confirm-card pill.
  AiImpactPreview rebuildPreview(AiActionDraft draft, LedgerViewState ledger, PeopleState people) =>
      buildPreview(draft, ledger, people);

  /// Analyzes [prompt] (and optional [receipt]) into an [AiProposal] without mutating state.
  Future<AiProposal> analyze({
    required String prompt,
    required LedgerViewState ledger,
    required PeopleState people,
    PickedReceiptImage? receipt,
    List<AiTurn> history = const [],
    DateTime? now,
  }) async {
    final ref = (now ?? DateTime.now()).toUtc();
    if (hasLiveAi) {
      final live = await _callGemini(prompt: prompt, ledger: ledger, people: people, receipt: receipt, history: history, now: ref);
      if (live != null) return live;
    }
    return AiLocalResolver.analyze(
      prompt: prompt, ledger: ledger, people: people, receipt: receipt, now: ref, previewBuilder: buildPreview,
    );
  }

  /// Applies a user-confirmed [draft] to [ledger] / [people] and returns a 1-tap undo handle.
  Future<AiExecutionResult> executeConfirmed({
    required AiActionDraft draft,
    required LedgerController ledger,
    required PeopleController people,
  }) async {
    final ccy = draft.currency.isEmpty ? ledger.state.currency : draft.currency;
    final primaryId = ledger.state.accounts.where((w) => w.isPrimary).firstOrNull?.id ?? ledger.state.accounts.firstOrNull?.id ?? '';

    switch (draft.type) {
      case AiActionType.addExpense:
        final e = await ledger.addExpense(amountMinor: draft.amountMinor, category: draft.category, memo: draft.memo, walletId: draft.walletId ?? primaryId, currency: ccy, occurredAt: draft.occurredAt);
        return AiExecutionResult(summary: 'Added ${draft.memo} (${Money.formatCompactMinor(draft.amountMinor, currency: ccy)}).', entryId: e.id, undo: () async => await ledger.voidEntry(e.id));

      case AiActionType.addIncome:
        final e = await ledger.addIncome(amountMinor: draft.amountMinor, category: draft.category, memo: draft.memo, walletId: draft.walletId ?? primaryId, currency: ccy, occurredAt: draft.occurredAt);
        return AiExecutionResult(summary: 'Added income ${draft.memo}.', entryId: e.id, undo: () async => await ledger.voidEntry(e.id));

      case AiActionType.transfer:
        final e = await ledger.addTransfer(amountMinor: draft.amountMinor, fromWalletId: draft.walletId ?? primaryId, toWalletId: draft.toWalletId ?? '', memo: draft.memo, currency: ccy, occurredAt: draft.occurredAt);
        return AiExecutionResult(summary: 'Transferred ${Money.formatCompactMinor(draft.amountMinor, currency: ccy)}.', entryId: e.id, undo: () async => await ledger.voidEntry(e.id));

      case AiActionType.addTabCharge:
        final cp = await _ensureContact(people, draft.counterpartyId, draft.counterpartyName ?? 'Friend', ccy);
        final wId = draft.keepSeparate ? null : draft.walletId;
        final e = await people.recordTabCharge(counterpartyId: cp.id, amountMinor: draft.amountMinor, youPaid: draft.paidBySelf, memo: draft.memo, currency: ccy, walletId: wId, occurredAt: draft.occurredAt);
        return AiExecutionResult(summary: 'Updated tab with ${cp.name}.', entryId: e.id, undo: () async => await people.voidPeopleEntry(e.id));

      case AiActionType.settlePerson:
        final cp = await _ensureContact(people, draft.counterpartyId, draft.counterpartyName ?? 'Friend', ccy);
        final wId = draft.keepSeparate ? null : draft.walletId;
        final e = await people.recordSettlement(counterpartyId: cp.id, amountMinor: draft.amountMinor, youPaidThem: draft.paidBySelf, memo: draft.memo, currency: ccy, walletId: wId, occurredAt: draft.occurredAt);
        return AiExecutionResult(summary: 'Settled ${Money.formatCompactMinor(draft.amountMinor, currency: ccy)} with ${cp.name}.', entryId: e.id, undo: () async => await people.voidPeopleEntry(e.id));

      case AiActionType.addGroupBill:
        final remapped = <String, String>{'self': 'self'}, memberNames = <String, String>{'self': 'You'};
        for (final pid in draft.participantIds.where((id) => id != 'self')) {
          final cp = await _ensureContact(people, pid, draft.participantNames[pid] ?? pid, ccy);
          remapped[pid] = cp.id; memberNames[cp.id] = cp.name;
        }
        final finalIds = draft.participantIds.map((id) => remapped[id] ?? id).toList();
        final finalWeights = {for (final w in draft.splitWeights.entries) (remapped[w.key] ?? w.key): w.value};
        final wId = (draft.paidBySelf && !draft.keepSeparate) ? (draft.walletId ?? primaryId) : null;
        if (draft.paidBySelf && !draft.keepSeparate && (wId == null || wId.isEmpty)) {
          throw ArgumentError('Choose a wallet first.');
        }
        final groupId = draft.groupId ?? (await people.createLocalGroup(name: draft.groupName ?? 'Shared Split', memberIds: finalIds, memberNames: memberNames, currency: ccy)).id;
        final paidBy = draft.paidBySelf ? 'self' : (remapped[draft.paidById] ?? draft.paidById ?? finalIds.last);
        final e = await people.addGroupBill(
          groupId: groupId, selfId: 'self', paidByMemberId: paidBy, totalMinor: draft.amountMinor, currency: ccy,
          category: draft.category, memo: draft.memo, participantIds: finalIds, mode: draft.splitMode,
          weightsOrValues: finalWeights, walletId: wId, occurredAt: draft.occurredAt,
        );
        return AiExecutionResult(summary: 'Added split "${draft.memo}".', entryId: e.id, undo: () async => await people.voidPeopleEntry(e.id));

      case AiActionType.voidEntry:
        final targetId = draft.targetEntryId ?? '';
        final inPeople = people.state.tabEntries.any((e) => e.id == targetId) || people.state.groupEntries.any((e) => e.id == targetId);
        final orig = AiLocalResolver.activeEntries(ledger.state, people.state).where((e) => e.id == targetId).firstOrNull;
        if (orig == null) throw StateError('Entry not found.');
        if (inPeople) {
          await people.voidPeopleEntry(orig.id);
          return AiExecutionResult(summary: 'Removed "${orig.memo}".', entryId: orig.id);
        }
        await ledger.voidEntry(orig.id);
        return AiExecutionResult(
          summary: 'Removed "${orig.memo}".', entryId: orig.id,
          undo: () async => await ledger.commitEntry(_cloneForRestore(orig)),
        );

      case AiActionType.editEntry:
        final orig = AiLocalResolver.activeEntries(ledger.state, people.state).where((e) => e.id == draft.targetEntryId).firstOrNull;
        if (orig == null) throw StateError('Entry not found.');
        final kind = SearchEngine.classifyEntry(orig);
        if (kind == EntryKindFilter.split || kind == EntryKindFilter.tab) {
          throw StateError('Splits and person tabs cannot be edited directly—undo and add a new one instead.');
        }
        if (draft.amountMinor <= 0) throw ArgumentError('Amount must be greater than zero.');
        final wIds = {for (final w in ledger.state.accounts) w.id};
        final wId = draft.walletId ?? orig.postings.where((p) => wIds.contains(p.accountId)).map((p) => p.accountId).firstOrNull ?? primaryId;
        final fromId = kind == EntryKindFilter.transfer ? (draft.walletId ?? orig.postings.where((p) => p.amountMinor < 0).firstOrNull?.accountId ?? primaryId) : '';
        final toId = kind == EntryKindFilter.transfer ? (draft.toWalletId ?? orig.postings.where((p) => p.amountMinor > 0).firstOrNull?.accountId ?? '') : '';
        if (kind == EntryKindFilter.transfer) {
          if (fromId.trim().isEmpty || toId.trim().isEmpty) throw ArgumentError('Choose a wallet first.');
          if (fromId == toId) throw ArgumentError('Choose two different wallets to transfer between.');
        } else if (wId.trim().isEmpty) {
          throw ArgumentError('Choose a wallet first.');
        }
        await ledger.voidEntry(orig.id);
        final replacement = switch (kind) {
          EntryKindFilter.income => await ledger.addIncome(amountMinor: draft.amountMinor, category: draft.category, memo: draft.memo, walletId: wId, currency: ccy, occurredAt: draft.occurredAt),
          EntryKindFilter.transfer => await ledger.addTransfer(amountMinor: draft.amountMinor, fromWalletId: fromId, toWalletId: toId, memo: draft.memo, currency: ccy, occurredAt: draft.occurredAt),
          _ => await ledger.addExpense(amountMinor: draft.amountMinor, category: draft.category, memo: draft.memo, walletId: wId, currency: ccy, occurredAt: draft.occurredAt),
        };
        return AiExecutionResult(
          summary: 'Updated "${orig.memo}" to ${Money.formatCompactMinor(draft.amountMinor, currency: ccy)}.', entryId: replacement.id,
          undo: () async { await ledger.voidEntry(replacement.id); await ledger.commitEntry(_cloneForRestore(orig)); },
        );

      case AiActionType.upsertWallet:
        final acc = LedgerAccount(id: newScopedId('wal'), name: draft.memo, accountClass: draft.accountClass ?? AccountClass.asset, currency: ccy, balanceMinor: draft.amountMinor);
        await ledger.upsertAccount(acc);
        return AiExecutionResult(summary: 'Saved wallet ${acc.name}.');

      case AiActionType.upsertBudget:
        final existing = ledger.state.budgets.where((b) => b.category.toLowerCase() == draft.category.toLowerCase()).firstOrNull;
        final limit = draft.budgetLimitMinor ?? draft.amountMinor;
        await ledger.upsertBudget(BudgetLimit(id: existing?.id ?? newScopedId('bud'), category: draft.category, limitMinor: limit, currency: ccy));
        return AiExecutionResult(summary: 'Set ${draft.category} budget to ${Money.formatCompactMinor(limit, currency: ccy)}.');

      case AiActionType.upsertPackage:
        final existing = ledger.state.subscriptions.where((s) => s.name.toLowerCase() == draft.memo.toLowerCase()).firstOrNull;
        final days = draft.cycleDays ?? 30;
        await ledger.upsertSubscription(RecurringPlan(id: existing?.id ?? newScopedId('pkg'), name: draft.memo, amountMinor: draft.amountMinor, nextDueAt: draft.occurredAt.add(Duration(days: days)), currency: ccy, category: draft.category, cycleDays: days, walletId: draft.walletId));
        return AiExecutionResult(summary: 'Saved package ${draft.memo}.');
    }
  }

  Future<AiProposal?> _callGemini({
    required String prompt, required LedgerViewState ledger, required PeopleState people,
    required List<AiTurn> history, required DateTime now, PickedReceiptImage? receipt,
  }) async {
    final sys = 'You are Saldo AI. Respond ONLY with valid JSON: '
        '{"kind":"answer","message":"..."} OR {"kind":"clarify","question":"...","options":[{"label":"...","resolvedPrompt":"..."}]} OR '
        '{"kind":"confirm","message":"...","draft":{"type":"addExpense|addIncome|transfer|addTabCharge|addGroupBill|settlePerson|editEntry|voidEntry|upsertWallet|upsertBudget|upsertPackage","amountMinor":0,"currency":"${ledger.currency}","category":"General","memo":"","walletId":null,"toWalletId":null,"counterpartyId":null,"counterpartyName":null,"groupId":null,"groupName":null,"paidBySelf":true,"paidById":null,"participantIds":[],"participantNames":{},"splitMode":"equal|exact|percentage|shares","splitWeights":{},"keepSeparate":false,"targetEntryId":null,"budgetLimitMinor":null,"cycleDays":null,"accountClass":"asset|liability"}}. '
        'Use exact IDs from context. No emojis or accounting jargon. Context: ${jsonEncode(buildLedgerContext(ledger, people, now: now))}';
    final contents = <Map<String, Object?>>[
      for (final t in history.length > 6 ? history.sublist(history.length - 6) : history)
        {'role': t.isUser ? 'user' : 'model', 'parts': [{'text': t.text}]},
      {
        'role': 'user',
        'parts': [
          {'text': prompt.trim().isEmpty && receipt != null ? 'Extract receipt merchant, category, and totalMinor into a confirm draft.' : prompt},
          if (receipt != null) {'inline_data': {'mime_type': receipt.mimeType, 'data': base64Encode(receipt.bytes)}},
        ],
      },
    ];
    final body = jsonEncode({'system_instruction': {'parts': [{'text': sys}]}, 'contents': contents, 'generationConfig': {'temperature': 0.1, 'responseMimeType': 'application/json'}});

    for (final model in const ['gemini-2.5-flash', 'gemini-2.0-flash']) {
      try {
        final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$_apiKey');
        final resp = await _httpClient.post(uri, headers: const {'Content-Type': 'application/json'}, body: body).timeout(const Duration(seconds: 20));
        if (resp.statusCode < 200 || resp.statusCode >= 300) continue;
        final text = ((jsonDecode(resp.body) as Map)['candidates'] as List).first['content']['parts'].first['text'] as String?;
        final parsed = _parseGeminiJson(text, ledger, people, now);
        if (parsed != null) return parsed;
      } catch (_) { continue; }
    }
    return null;
  }

  AiProposal? _parseGeminiJson(String? raw, LedgerViewState ledger, PeopleState people, DateTime now) {
    if (raw == null || raw.trim().isEmpty) return null;
    final cleaned = raw.trim().replaceFirst(RegExp(r'^```(?:json)?\s*'), '').replaceFirst(RegExp(r'\s*```$'), '').trim();
    final obj = jsonDecode(cleaned);
    if (obj is! Map) return null;
    final kind = obj['kind']?.toString();
    if (kind == 'answer') {
      final msg = obj['message']?.toString().trim() ?? '';
      return msg.isEmpty ? null : AiAnswerProposal(message: msg, usedLiveGemini: true);
    }
    if (kind == 'clarify' && obj['options'] is List) {
      final opts = [for (final o in obj['options'] as List) if (o is Map && o['label'] != null && o['resolvedPrompt'] != null) AiClarifyOption(label: o['label'].toString(), resolvedPrompt: o['resolvedPrompt'].toString())];
      return opts.isEmpty ? null : AiClarifyProposal(question: obj['question']?.toString() ?? 'Please clarify:', options: opts, usedLiveGemini: true);
    }
    if (kind == 'confirm' && obj['draft'] is Map) {
      final d = Map<String, Object?>.from(obj['draft'] as Map);
      final type = AiActionType.values.where((t) => t.name == d['type']?.toString()).firstOrNull;
      if (type == null) return null;
      final rawClass = d['accountClass']?.toString().trim().toLowerCase();
      final accClass = rawClass == 'liability' ? AccountClass.liability : (rawClass == 'asset' ? AccountClass.asset : null);
      final draft = AiActionDraft(
        type: type, amountMinor: (d['amountMinor'] as num?)?.round() ?? 0,
        currency: d['currency']?.toString() ?? ledger.currency, category: d['category']?.toString() ?? 'General',
        memo: d['memo']?.toString() ?? '', occurredAt: DateTime.tryParse(d['occurredAt']?.toString() ?? '')?.toUtc() ?? now,
        walletId: d['walletId']?.toString(), toWalletId: d['toWalletId']?.toString(),
        counterpartyId: d['counterpartyId']?.toString(), counterpartyName: d['counterpartyName']?.toString(),
        groupId: d['groupId']?.toString(), groupName: d['groupName']?.toString(),
        paidBySelf: d['paidBySelf'] != false, paidById: d['paidById']?.toString(),
        participantIds: d['participantIds'] is List ? (d['participantIds'] as List).map((e) => e.toString()).toList() : const [],
        participantNames: d['participantNames'] is Map ? (d['participantNames'] as Map).map((k, v) => MapEntry(k.toString(), v.toString())) : const {},
        splitMode: SplitMode.values.where((m) => m.name == d['splitMode']?.toString()).firstOrNull ?? SplitMode.equal,
        splitWeights: d['splitWeights'] is Map ? (d['splitWeights'] as Map).map((k, v) => MapEntry(k.toString(), (v as num?) ?? 0)) : const {},
        keepSeparate: d['keepSeparate'] == true, targetEntryId: d['targetEntryId']?.toString(),
        budgetLimitMinor: (d['budgetLimitMinor'] as num?)?.round(), cycleDays: (d['cycleDays'] as num?)?.round(),
        accountClass: accClass,
      );
      final msg = obj['message']?.toString().trim();
      return AiConfirmProposal(message: (msg != null && msg.isNotEmpty) ? msg : 'Review before confirming.', draft: draft, preview: buildPreview(draft, ledger, people), usedLiveGemini: true);
    }
    return null;
  }

  static JournalEntry _cloneForRestore(JournalEntry o) =>
      JournalEntry(id: newScopedId('rest'), occurredAt: o.occurredAt, memo: o.memo, category: o.category, postings: o.postings, groupId: o.groupId, sharedTabId: o.sharedTabId);

  static Future<Counterparty> _ensureContact(PeopleController people, String? id, String name, String ccy) async {
    final trimmedId = id?.trim();
    if (trimmedId != null && trimmedId.isNotEmpty) {
      final byId = people.state.contacts.where((c) => c.id == trimmedId).firstOrNull;
      if (byId != null) return byId;
    }
    final norm = name.trim().toLowerCase();
    final byName = norm.isEmpty ? null : people.state.contacts.where((c) => c.name.trim().toLowerCase() == norm).firstOrNull;
    return byName ?? await people.addContact(name: name.trim().isEmpty ? 'Friend' : name.trim(), currency: ccy);
  }
}
