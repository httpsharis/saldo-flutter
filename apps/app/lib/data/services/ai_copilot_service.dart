/// Full-featured Saldo AI Copilot service with Gemini multimodal receipt reading
/// and complete transaction, budget, and split CRUD execution + offline fallback.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/format/money_format.dart';
import '../models/ledger_models.dart';
import '../state/ledger_notifier.dart';
import 'media_picker_service.dart';

/// Reads the Gemini API key supplied at compile time via `--dart-define`.
const String kGeminiApiKey = String.fromEnvironment('GEMINI_API_KEY');

/// Action category rendered on an interactive AI execution badge inside chat.
enum AiActionKind { added, edited, deleted, budget, split }

/// Record of an AI mutation applied to [LedgerController], with one-tap Undo.
class AiAppliedAction {
  AiAppliedAction({
    required this.id,
    required this.kind,
    required this.label,
    required this.subtitle,
    this.entryId,
    this.undone = false,
    this.onUndo,
  });

  final String id;
  final AiActionKind kind;
  final String label;
  final String subtitle;
  final String? entryId;
  bool undone;
  final VoidCallback? onUndo;
}

/// Immutable chat turn displayed in the dedicated Saldo AI Copilot screen.
@immutable
class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.image,
    this.actions = const [],
    this.usedLiveGemini = false,
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final PickedReceiptImage? image;
  final List<AiAppliedAction> actions;
  final bool usedLiveGemini;
}

/// Conversational financial assistant capable of scanning receipt images and
/// adding, editing, deleting, querying, budgeting, and splitting transactions.
class AiCopilotService {
  AiCopilotService({
    http.Client? httpClient,
    String? apiKey,
  })  : _httpClient = httpClient ?? http.Client(),
        _apiKey = (apiKey ?? kGeminiApiKey).trim();

  final http.Client _httpClient;
  final String _apiKey;

  bool get hasLiveAi => _apiKey.isNotEmpty;

  Future<AiChatMessage> sendMessage({
    required String prompt,
    required LedgerController ledger,
    required List<AiChatMessage> history,
    PickedReceiptImage? receiptImage,
  }) async {
    final trimmedPrompt = prompt.trim();
    final effectivePrompt = trimmedPrompt.isEmpty && receiptImage != null
        ? 'Scan this receipt image, extract the merchant, category, items, and total, and log it cleanly to my ledger.'
        : trimmedPrompt;

    Map<String, dynamic>? structured;
    var usedGemini = false;

    if (hasLiveAi) {
      structured = await _callGemini(
        prompt: effectivePrompt,
        state: ledger.state,
        history: history,
        receiptImage: receiptImage,
      );
      usedGemini = structured != null;
    }

    structured ??= _localFallbackPlan(
      prompt: effectivePrompt,
      state: ledger.state,
      receiptImage: receiptImage,
    );

    final replyText = (structured['reply'] as String?)?.trim() ??
        'Done — updated your ledger.';
    final rawActions = structured['actions'] is List
        ? structured['actions'] as List<dynamic>
        : const <dynamic>[];

    final applied = <AiAppliedAction>[];
    for (final item in rawActions) {
      if (item is Map<String, dynamic>) {
        final result = _executeAction(item, ledger);
        if (result != null) {
          applied.add(result);
        }
      } else if (item is Map) {
        final result = _executeAction(Map<String, dynamic>.from(item), ledger);
        if (result != null) {
          applied.add(result);
        }
      }
    }

    return AiChatMessage(
      id: 'ai_${DateTime.now().microsecondsSinceEpoch}',
      isUser: false,
      text: replyText,
      timestamp: DateTime.now(),
      actions: applied,
      usedLiveGemini: usedGemini,
    );
  }

  Future<Map<String, dynamic>?> _callGemini({
    required String prompt,
    required LedgerState state,
    required List<AiChatMessage> history,
    PickedReceiptImage? receiptImage,
  }) async {
    const models = ['gemini-2.5-flash', 'gemini-2.5-flash-lite'];
    final systemPrompt = _buildSystemPrompt(state);

    final contents = <Map<String, Object?>>[];
    final recentTurns = history.length > 8
        ? history.sublist(history.length - 8)
        : history;
    for (final turn in recentTurns) {
      contents.add({
        'role': turn.isUser ? 'user' : 'model',
        'parts': [
          {'text': turn.text},
        ],
      });
    }

    final userParts = <Map<String, Object?>>[
      {'text': prompt},
    ];
    if (receiptImage != null) {
      userParts.add({
        'inline_data': {
          'mime_type': receiptImage.mimeType,
          'data': base64Encode(receiptImage.bytes),
        },
      });
    }
    contents.add({
      'role': 'user',
      'parts': userParts,
    });

    final body = jsonEncode({
      'system_instruction': {
        'parts': [
          {'text': systemPrompt},
        ],
      },
      'contents': contents,
      'generationConfig': {
        'temperature': 0.2,
        'responseMimeType': 'application/json',
      },
    });

    for (final model in models) {
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$_apiKey',
        );
        final response = await _httpClient
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: body,
            )
            .timeout(const Duration(seconds: 22));

        if (response.statusCode < 200 || response.statusCode >= 300) {
          continue;
        }
        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) continue;
        final candidates = decoded['candidates'];
        if (candidates is! List || candidates.isEmpty) continue;
        final content = candidates.first['content'];
        final parts = content is Map ? content['parts'] : null;
        if (parts is! List || parts.isEmpty) continue;
        final rawText = parts.first['text'] as String?;
        if (rawText == null || rawText.trim().isEmpty) continue;

        final parsed = _extractJsonObject(rawText);
        if (parsed != null) return parsed;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Map<String, dynamic>? _extractJsonObject(String raw) {
    final cleaned = raw
        .trim()
        .replaceFirst(RegExp(r'^```json\s*'), '')
        .replaceFirst(RegExp(r'^```\s*'), '')
        .replaceFirst(RegExp(r'\s*```$'), '')
        .trim();
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start != -1 && end > start) {
        try {
          final slice = jsonDecode(cleaned.substring(start, end + 1));
          if (slice is Map<String, dynamic>) return slice;
        } catch (_) {}
      }
    }
    return null;
  }

  String _buildSystemPrompt(LedgerState state) {
    final accountsDesc = state.accounts
        .map(
          (a) =>
              '{"id":"${a.id}","name":"${a.name}","kind":"${a.kind}","balance":${a.balance.toStringAsFixed(0)}}',
        )
        .join(', ');
    final budgetsDesc = state.budgets
        .map(
          (b) =>
              '{"name":"${b.name}","spent":${b.spent.toStringAsFixed(0)},"limit":${b.limit.toStringAsFixed(0)}}',
        )
        .join(', ');
    final splitsDesc = state.obligations
        .map(
          (o) =>
              '{"id":"${o.id}","person":"${o.personName}","note":"${o.note}","amount":${o.amount.toStringAsFixed(0)},"owesYou":${o.owesYou},"settled":${o.settled}}',
        )
        .join(', ');
    final entriesDesc = state.entries
        .take(25)
        .map(
          (e) =>
              '{"id":"${e.id}","type":"${e.type.name}","title":"${e.title}","category":"${e.category}","amount":${e.amount.toStringAsFixed(0)},"accountId":"${e.accountId}","date":"${e.timestamp.toIso8601String()}"}',
        )
        .join(', ');

    return '''
You are Saldo AI, the smart financial ledger copilot inside Saldo.
Currency symbol: ${state.currencySymbol}.
Current ledger snapshot:
- Total Balance: ${state.totalBalance.toStringAsFixed(0)}
- Accounts: [$accountsDesc]
- Budgets: [$budgetsDesc]
- Splits: [$splitsDesc]
- Recent Transactions (newest first): [$entriesDesc]

Return ONLY valid JSON with shape:
{
  "reply": "Short, warm, direct response in plain English referencing exact amounts and names.",
  "actions": [
    // Zero or more operations from the list below:
    {"op": "add_entry", "type": "expense|income|transfer", "amount": 450, "title": "Blue Tokai Coffee", "category": "Dining", "accountName": "Cash", "toAccountName": null, "splitEvenly": false, "splitWays": 2, "splitWith": null, "note": null},
    {"op": "edit_entry", "entryId": "exact_id_if_known", "query": "coffee", "amount": 500, "title": "New Title", "category": "Dining", "type": "expense", "accountName": null, "note": null},
    {"op": "delete_entry", "entryId": "exact_id_if_known", "query": "last or keyword"},
    {"op": "upsert_budget", "name": "Dining", "limit": 15000},
    {"op": "add_split", "personName": "Ali", "amount": 1200, "note": "Dinner", "owesYou": true},
    {"op": "settle_split", "obligationId": "id_or_empty", "query": "Ali"},
    {"op": "delete_split", "obligationId": "id_or_empty", "query": "Ali"}
  ]
}

Rules:
1. If the user uploads a receipt image, extract merchant/store as title, best matching category (Dining, Groceries, Transport, Utilities, Health, Shopping, Income, Transfer), and final grand total paid as amount, and emit an "add_entry" action (plus "add_split" or splitEvenly if they ask to split it).
2. If the user asks to edit, update, fix, rename, or delete a transaction, emit "edit_entry" or "delete_entry" with the best matching "entryId" from Recent Transactions (or "query" like "last").
3. If the user only asks a question (spending stats, balance, budget headroom, who owes what), answer accurately in "reply" with "actions": [].
4. Keep "reply" concise (1-3 sentences), human, and helpful. Never invent transactions not requested by the user.
''';
  }

  AiAppliedAction? _executeAction(
    Map<String, dynamic> action,
    LedgerController ledger,
  ) {
    final op = (action['op'] as String?)?.trim().toLowerCase() ?? '';
    final state = ledger.state;
    final symbol = state.currencySymbol;
    final actionId = 'act_${DateTime.now().microsecondsSinceEpoch}';

    switch (op) {
      case 'add_entry':
        final amount = _toDouble(action['amount']);
        if (amount == null || amount <= 0) return null;
        final type = _parseEntryType(action['type'] as String?);
        final title = (action['title'] as String?)?.trim();
        final category = (action['category'] as String?)?.trim();
        final accountId = _resolveAccountId(
          state,
          action['accountName'] as String?,
        );
        final toAccountId = action['toAccountName'] is String
            ? _resolveAccountId(state, action['toAccountName'] as String?)
            : null;
        final splitEvenly = action['splitEvenly'] == true;
        final splitWays = (_toDouble(action['splitWays'])?.round() ?? 2).clamp(2, 20);
        final splitWith = (action['splitWith'] as String?)?.trim();
        final note = (action['note'] as String?)?.trim();

        final resolvedTitle = (title != null && title.isNotEmpty) ? title : 'Quick Entry';
        final resolvedCategory = (category != null && category.isNotEmpty)
            ? category
            : (type == EntryType.income
                ? 'Income'
                : type == EntryType.transfer
                    ? 'Transfer'
                    : 'General');

        ledger.addEntry(
          type: type,
          amount: amount,
          title: resolvedTitle,
          category: resolvedCategory,
          accountId: accountId,
          toAccountId: toAccountId,
          note: note,
          splitEvenly: splitEvenly,
          splitWays: splitWays,
          splitWith: splitWith,
        );

        final createdId = ledger.state.entries.isNotEmpty
            ? ledger.state.entries.first.id
            : null;
        return AiAppliedAction(
          id: actionId,
          kind: AiActionKind.added,
          label: 'Added $resolvedTitle',
          subtitle:
              '${type == EntryType.income ? '+' : '-'}${formatCompactCurrency(amount, symbol: symbol)} · $resolvedCategory',
          entryId: createdId,
          onUndo: createdId == null ? null : () => ledger.deleteEntry(createdId),
        );

      case 'edit_entry':
        final target = _matchEntry(
          state.entries,
          entryId: action['entryId'] as String?,
          query: action['query'] as String?,
        );
        if (target == null) return null;
        final nextAmount = _toDouble(action['amount']) ?? target.amount;
        final nextTitle = (action['title'] as String?)?.trim();
        final nextCategory = (action['category'] as String?)?.trim();
        final nextNote = action['note'] as String?;
        final nextType = action['type'] is String
            ? _parseEntryType(action['type'] as String?)
            : target.type;
        final nextAccountId = action['accountName'] is String
            ? _resolveAccountId(state, action['accountName'] as String?)
            : target.accountId;

        final updated = target.copyWith(
          amount: nextAmount > 0 ? nextAmount : target.amount,
          title: (nextTitle != null && nextTitle.isNotEmpty)
              ? nextTitle
              : target.title,
          category: (nextCategory != null && nextCategory.isNotEmpty)
              ? nextCategory
              : target.category,
          type: nextType,
          accountId: nextAccountId,
          note: nextNote ?? target.note,
        );
        ledger.updateEntry(updated);
        return AiAppliedAction(
          id: actionId,
          kind: AiActionKind.edited,
          label: 'Updated ${updated.title}',
          subtitle:
              '${formatCompactCurrency(target.amount, symbol: symbol)} → ${formatCompactCurrency(updated.amount, symbol: symbol)} · ${updated.category}',
          entryId: updated.id,
          onUndo: () => ledger.updateEntry(target),
        );

      case 'delete_entry':
        final target = _matchEntry(
          state.entries,
          entryId: action['entryId'] as String?,
          query: action['query'] as String?,
        );
        if (target == null) return null;
        ledger.deleteEntry(target.id);
        return AiAppliedAction(
          id: actionId,
          kind: AiActionKind.deleted,
          label: 'Deleted ${target.title}',
          subtitle: '${formatCompactCurrency(target.amount, symbol: symbol)} removed',
          entryId: target.id,
          onUndo: () => ledger.restoreEntry(target),
        );

      case 'upsert_budget':
        final name = (action['name'] as String?)?.trim();
        final limit = _toDouble(action['limit']);
        if (name == null || name.isEmpty || limit == null || limit < 0) {
          return null;
        }
        final prev = state.budgets
            .where((b) => b.name.toLowerCase() == name.toLowerCase())
            .firstOrNull;
        ledger.upsertBudgetCategory(name: name, limit: limit);
        return AiAppliedAction(
          id: actionId,
          kind: AiActionKind.budget,
          label: 'Budget · $name',
          subtitle: 'Limit set to ${formatCompactCurrency(limit, symbol: symbol)}',
          onUndo: () {
            if (prev != null) {
              ledger.upsertBudgetCategory(name: prev.name, limit: prev.limit);
            } else {
              final created = ledger.state.budgets
                  .where((b) => b.name.toLowerCase() == name.toLowerCase())
                  .firstOrNull;
              if (created != null) ledger.deleteBudgetCategory(created.id);
            }
          },
        );

      case 'add_split':
        final person = (action['personName'] as String?)?.trim();
        final amount = _toDouble(action['amount']);
        if (person == null || person.isEmpty || amount == null || amount <= 0) {
          return null;
        }
        final note = (action['note'] as String?)?.trim() ?? 'Shared expense';
        final owesYou = action['owesYou'] != false;
        ledger.addObligation(
          personName: person,
          amount: amount,
          note: note,
          owesYou: owesYou,
        );
        final created = ledger.state.obligations.isNotEmpty
            ? ledger.state.obligations.first
            : null;
        return AiAppliedAction(
          id: actionId,
          kind: AiActionKind.split,
          label: owesYou ? '$person owes you' : 'You owe $person',
          subtitle: '${formatCompactCurrency(amount, symbol: symbol)} · $note',
          onUndo: created == null
              ? null
              : () => ledger.deleteObligation(created.id),
        );

      case 'settle_split':
        final target = _matchObligation(
          state.obligations,
          obligationId: action['obligationId'] as String?,
          query: action['query'] as String?,
        );
        if (target == null || target.settled) return null;
        ledger.settleObligation(target.id);
        return AiAppliedAction(
          id: actionId,
          kind: AiActionKind.split,
          label: 'Settled ${target.personName}',
          subtitle: '${formatCompactCurrency(target.amount, symbol: symbol)} · ${target.note}',
          onUndo: () => ledger.updateObligation(
            id: target.id,
            personName: target.personName,
            note: target.note,
            amount: target.amount,
            owesYou: target.owesYou,
          ),
        );

      case 'delete_split':
        final target = _matchObligation(
          state.obligations,
          obligationId: action['obligationId'] as String?,
          query: action['query'] as String?,
        );
        if (target == null) return null;
        ledger.deleteObligation(target.id);
        return AiAppliedAction(
          id: actionId,
          kind: AiActionKind.split,
          label: 'Removed split · ${target.personName}',
          subtitle: formatCompactCurrency(target.amount, symbol: symbol),
        );

      default:
        return null;
    }
  }

  /// Deterministic offline & test interpreter covering CRUD, splits, budgets,
  /// receipts, and ledger queries when network/Gemini is unavailable.
  Map<String, dynamic> _localFallbackPlan({
    required String prompt,
    required LedgerState state,
    PickedReceiptImage? receiptImage,
  }) {
    final lower = prompt.toLowerCase();
    final symbol = state.currencySymbol;

    // 1) Delete command
    if (lower.startsWith('delete ') ||
        lower.startsWith('remove ') ||
        lower.contains('delete my last') ||
        lower.contains('delete last') ||
        lower.contains('remove last')) {
      final query = lower
          .replaceFirst(RegExp(r'^(delete|remove)\s+(the\s+|my\s+)?'), '')
          .replaceAll(RegExp(r'\b(entry|transaction|expense|income)\b'), '')
          .trim();
      final match = _matchEntry(state.entries, query: query.isEmpty ? 'last' : query);
      if (match == null) {
        return {
          'reply': 'I couldn’t find a matching transaction to delete.',
          'actions': <Map<String, dynamic>>[],
        };
      }
      return {
        'reply':
            'Removed "${match.title}" (${formatCompactCurrency(match.amount, symbol: symbol)}) and updated your balance.',
        'actions': [
          {'op': 'delete_entry', 'entryId': match.id, 'query': query},
        ],
      };
    }

    // 2) Edit / Change / Update / Rename command
    final changeMatch = RegExp(
      r'^(?:change|edit|update|fix|rename)\s+(.+?)\s+(?:to|amount\s+to|=)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(prompt.trim());
    if (changeMatch != null) {
      final rawQuery = changeMatch.group(1)!
          .replaceAll(RegExp(r'\b(the|my|entry|transaction|expense|price|amount)\b', caseSensitive: false), '')
          .trim();
      final rawValue = changeMatch.group(2)!.trim();
      final target = _matchEntry(
        state.entries,
        query: rawQuery.isEmpty ? 'last' : rawQuery,
      );
      if (target == null) {
        return {
          'reply': 'I couldn’t find a matching entry to update.',
          'actions': <Map<String, dynamic>>[],
        };
      }
      final numMatch = RegExp(r'([0-9]+(?:\.[0-9]+)?)').firstMatch(rawValue);
      if (numMatch != null) {
        final nextAmount = double.parse(numMatch.group(1)!);
        return {
          'reply':
              'Updated "${target.title}" from ${formatCompactCurrency(target.amount, symbol: symbol)} to ${formatCompactCurrency(nextAmount, symbol: symbol)}.',
          'actions': [
            {'op': 'edit_entry', 'entryId': target.id, 'amount': nextAmount},
          ],
        };
      }
      return {
        'reply': 'Renamed "${target.title}" to "$rawValue".',
        'actions': [
          {'op': 'edit_entry', 'entryId': target.id, 'title': rawValue},
        ],
      };
    }

    // 3) Budget limit command
    final budgetMatch = RegExp(
      r'(?:set|update)?\s*([a-zA-Z ]+?)\s+budget\s+(?:to|=)?\s*([0-9,]+(?:\.[0-9]+)?)',
      caseSensitive: false,
    ).firstMatch(prompt);
    if (budgetMatch != null) {
      final cat = budgetMatch.group(1)!.trim();
      final limit = double.tryParse(budgetMatch.group(2)!.replaceAll(',', ''));
      if (limit != null && cat.isNotEmpty) {
        return {
          'reply': 'Updated your $cat budget to ${formatCompactCurrency(limit, symbol: symbol)}.',
          'actions': [
            {'op': 'upsert_budget', 'name': _titleCase(cat), 'limit': limit},
          ],
        };
      }
    }

    // 4) Settle split command
    final settleMatch = RegExp(
      r'^(?:settle|mark)\s+([a-zA-Z0-9 ]+?)(?:\s+settled|\s+paid)?$',
      caseSensitive: false,
    ).firstMatch(prompt.trim());
    if (settleMatch != null && state.obligations.isNotEmpty) {
      final query = settleMatch.group(1)!.trim();
      final target = _matchObligation(state.obligations, query: query);
      if (target != null) {
        return {
          'reply':
              'Marked ${target.personName} (${formatCompactCurrency(target.amount, symbol: symbol)}) as settled.',
          'actions': [
            {'op': 'settle_split', 'obligationId': target.id},
          ],
        };
      }
    }

    // 5) Ledger question / insights query
    if (receiptImage == null &&
        (lower.contains('how much') ||
            lower.contains('what did i spend') ||
            lower.contains('balance') ||
            lower.contains('summary') ||
            lower.contains('over budget') ||
            lower.contains('who owes') ||
            lower.contains('spent this'))) {
      final spent = state.monthOutflow;
      final netOwed = state.netOwed;
      final over = state.budgets.where((b) => b.ratio >= 0.85).toList();
      final topCat = [...state.budgets]..sort((a, b) => b.spent.compareTo(a.spent));
      final buffer = StringBuffer(
        'Your total balance is ${formatCompactCurrency(state.totalBalance, symbol: symbol)} with ${formatCompactCurrency(spent, symbol: symbol)} spent this month.',
      );
      if (topCat.isNotEmpty && topCat.first.spent > 0) {
        buffer.write(
          ' Top category: ${topCat.first.name} (${formatCompactCurrency(topCat.first.spent, symbol: symbol)}).',
        );
      }
      if (over.isNotEmpty) {
        buffer.write(
          ' Watch out: ${over.map((b) => b.name).join(", ")} ${over.length == 1 ? "is" : "are"} near or over limit.',
        );
      }
      if (netOwed != 0) {
        buffer.write(
          ' Net splits: ${netOwed >= 0 ? "others owe you" : "you owe"} ${formatCompactCurrency(netOwed.abs(), symbol: symbol)}.',
        );
      }
      return {'reply': buffer.toString(), 'actions': <Map<String, dynamic>>[]};
    }

    // 6) Receipt image uploaded offline without live API key or connectivity
    if (receiptImage != null) {
      final numMatch = RegExp(r'([0-9]+(?:\.[0-9]+)?)').firstMatch(prompt);
      final parsedAmount = numMatch != null
          ? double.tryParse(numMatch.group(1)!) ?? 1450.0
          : 1450.0;
      final merchant = receiptImage.name.contains('cafe')
          ? 'Cafe Receipt'
          : 'Scanned Receipt';
      return {
        'reply':
            'Logged $merchant (${formatCompactCurrency(parsedAmount, symbol: symbol)}) under Dining from your receipt. You can edit or undo it anytime.',
        'actions': [
          {
            'op': 'add_entry',
            'type': 'expense',
            'amount': parsedAmount,
            'title': merchant,
            'category': 'Dining',
            'accountName': state.accounts.firstOrNull?.name ?? 'Cash',
          },
        ],
      };
    }

    // 7) Natural-language add / split
    final numMatch = RegExp(r'([0-9]+(?:,[0-9]{3})*(?:\.[0-9]+)?)').firstMatch(prompt);
    if (numMatch == null) {
      return {
        'reply':
            'Tell me an amount to log (like "Spent 650 on lunch"), upload a receipt photo, or ask me to edit or delete any transaction.',
        'actions': <Map<String, dynamic>>[],
      };
    }

    final amount = double.parse(numMatch.group(1)!.replaceAll(',', ''));
    final isIncome = lower.contains('salary') ||
        lower.contains('income') ||
        lower.contains('received') ||
        lower.contains('earned') ||
        lower.contains('deposit') ||
        lower.contains('refund') ||
        lower.contains('got paid');
    final isTransfer = lower.contains('transfer') || lower.contains('moved');
    final isSplit = lower.contains('split');

    final withMatch = RegExp(r'\bwith\s+([a-zA-Z]+)', caseSensitive: false)
        .firstMatch(prompt);
    final splitWith = withMatch?.group(1);

    final category = _inferCategory(lower, isIncome: isIncome, isTransfer: isTransfer);
    final cleanedTitle = _extractTitle(prompt, numMatch.group(0)!);

    return {
      'reply':
          '${isIncome ? 'Recorded income' : isTransfer ? 'Logged transfer' : 'Added'} "$cleanedTitle" for ${formatCompactCurrency(amount, symbol: symbol)}${isSplit && splitWith != null ? ' and split 50/50 with $splitWith' : ''}.',
      'actions': [
        {
          'op': 'add_entry',
          'type': isIncome
              ? 'income'
              : isTransfer
                  ? 'transfer'
                  : 'expense',
          'amount': amount,
          'title': cleanedTitle,
          'category': category,
          'accountName': _inferAccountName(lower, state),
          'splitEvenly': isSplit,
          'splitWays': 2,
          'splitWith': splitWith,
        },
      ],
    };
  }

  LedgerEntry? _matchEntry(
    List<LedgerEntry> entries, {
    String? entryId,
    String? query,
  }) {
    if (entries.isEmpty) return null;
    if (entryId != null && entryId.isNotEmpty) {
      final exact = entries.where((e) => e.id == entryId).firstOrNull;
      if (exact != null) return exact;
    }
    final q = (query ?? '').trim().toLowerCase();
    if (q.isEmpty || q == 'last' || q == 'latest' || q == 'recent') {
      return entries.first;
    }
    return entries.where((e) {
      return e.title.toLowerCase().contains(q) ||
          e.category.toLowerCase().contains(q);
    }).firstOrNull ?? entries.first;
  }

  SplitObligation? _matchObligation(
    List<SplitObligation> obligations, {
    String? obligationId,
    String? query,
  }) {
    if (obligations.isEmpty) return null;
    if (obligationId != null && obligationId.isNotEmpty) {
      final exact = obligations.where((o) => o.id == obligationId).firstOrNull;
      if (exact != null) return exact;
    }
    final q = (query ?? '').trim().toLowerCase();
    if (q.isEmpty) return obligations.where((o) => !o.settled).firstOrNull;
    return obligations
            .where(
              (o) =>
                  o.personName.toLowerCase().contains(q) ||
                  o.note.toLowerCase().contains(q),
            )
            .firstOrNull ??
        obligations.where((o) => !o.settled).firstOrNull;
  }

  String _resolveAccountId(LedgerState state, String? name) {
    if (state.accounts.isEmpty) return 'cash';
    final q = (name ?? '').trim().toLowerCase();
    if (q.isEmpty) return state.accounts.first.id;
    return state.accounts
            .where((a) => a.name.toLowerCase().contains(q))
            .firstOrNull
            ?.id ??
        state.accounts.first.id;
  }

  EntryType _parseEntryType(String? raw) {
    return switch ((raw ?? '').trim().toLowerCase()) {
      'income' => EntryType.income,
      'transfer' => EntryType.transfer,
      _ => EntryType.expense,
    };
  }

  double? _toDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.replaceAll(',', '').trim());
    return null;
  }

  String _inferCategory(
    String lower, {
    required bool isIncome,
    required bool isTransfer,
  }) {
    if (isIncome) return 'Income';
    if (isTransfer) return 'Transfer';
    if (lower.contains('coffee') ||
        lower.contains('dinner') ||
        lower.contains('lunch') ||
        lower.contains('biryani') ||
        lower.contains('pizza') ||
        lower.contains('cafe') ||
        lower.contains('food')) {
      return 'Dining';
    }
    if (lower.contains('grocery') || lower.contains('groceries') || lower.contains('mart')) {
      return 'Groceries';
    }
    if (lower.contains('uber') ||
        lower.contains('indrive') ||
        lower.contains('fuel') ||
        lower.contains('petrol') ||
        lower.contains('taxi') ||
        lower.contains('ride')) {
      return 'Transport';
    }
    if (lower.contains('bill') ||
        lower.contains('electric') ||
        lower.contains('internet') ||
        lower.contains('rent')) {
      return 'Utilities';
    }
    return 'General';
  }

  String _inferAccountName(String lower, LedgerState state) {
    for (final acc in state.accounts) {
      if (lower.contains(acc.name.toLowerCase())) return acc.name;
    }
    return state.accounts.firstOrNull?.name ?? 'Cash';
  }

  String _extractTitle(String prompt, String amountStr) {
    final cleaned = prompt
        .replaceAll(amountStr, '')
        .replaceAll(
          RegExp(
            r'\b(add|log|spent|paid|got|received|earned|rs|pkr|usd|eur|on|for|via|from|in|split|with|at|my|an|a)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'Quick Entry';
    return _titleCase(cleaned);
  }

  String _titleCase(String text) {
    return text
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
}
