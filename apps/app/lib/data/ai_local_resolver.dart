/// Deterministic local entity resolver, query engine, and offline NL parser.
library;

import '../core/money.dart';
import '../domain/accounting_engine.dart';
import '../domain/analytics_engine.dart';
import '../domain/models.dart';
import '../domain/search_engine.dart';
import '../state/state_models.dart';
import 'ai_models.dart';
import 'services/media_picker_service.dart';

typedef AiPreviewFn = AiImpactPreview Function(AiActionDraft, LedgerViewState, PeopleState);

/// Builds proposals locally without network access or state mutation.
abstract final class AiLocalResolver {
  static const Map<String, List<String>> _catKeywords = {
    'Food': ['food', 'groceries', 'grocery', 'coffee', 'lunch', 'dinner', 'breakfast', 'biryani', 'pizza', 'burger', 'tea', 'chai', 'snack', 'restaurant', 'cafe'],
    'Transport': ['uber', 'careem', 'indrive', 'fuel', 'petrol', 'gas', 'ride', 'taxi', 'bus', 'flight', 'parking', 'transport'],
    'Bills': ['rent', 'electricity', 'bill', 'internet', 'wifi', 'water', 'utility', 'utilities', 'mobile', 'phone'],
    'Subscriptions': ['netflix', 'spotify', 'youtube', 'icloud', 'gym', 'subscription', 'package', 'prime'],
    'Health': ['medicine', 'pharmacy', 'doctor', 'hospital', 'health', 'clinic'],
    'Shopping': ['shopping', 'clothes', 'shoes', 'shirt', 'amazon', 'daraz', 'electronics'],
    'Entertainment': ['movie', 'cinema', 'game', 'concert', 'bowling', 'entertainment'],
  };

  /// Deduplicated active entries across personal ledger and people slices, newest first.
  static List<JournalEntry> activeEntries(LedgerViewState ledger, PeopleState people) {
    final byId = <String, JournalEntry>{
      for (final e in people.tabEntries) e.id: e,
      for (final e in people.groupEntries) e.id: e,
      for (final e in ledger.entries) e.id: e,
    };
    final reversed = {for (final e in byId.values) if (e.isReversal) e.reversesEntryId!};
    return byId.values.where((e) => e.status != EntryStatus.voided && !e.isReversal && !reversed.contains(e.id)).toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
  }

  /// Half-open billing cycle bounds `[lastStart, thisStart)` and `[thisStart, nextStart)`.
  static ({DateTime lastStart, DateTime thisStart, DateTime nextStart}) cycleBounds(DateTime ref, int startDay) {
    final d = startDay.clamp(1, 28);
    DateTime at(int y, int m) => ref.isUtc ? DateTime.utc(y, m, d) : DateTime(y, m, d);
    return ref.day >= d
        ? (lastStart: at(ref.year, ref.month - 1), thisStart: at(ref.year, ref.month), nextStart: at(ref.year, ref.month + 1))
        : (lastStart: at(ref.year, ref.month - 2), thisStart: at(ref.year, ref.month - 1), nextStart: at(ref.year, ref.month));
  }

  static AiProposal analyze({
    required String prompt, required LedgerViewState ledger, required PeopleState people,
    required AiPreviewFn previewBuilder, PickedReceiptImage? receipt, DateTime? now,
  }) {
    final ref = (now ?? DateTime.now()).toUtc(), raw = prompt.trim(), lower = raw.toLowerCase();
    if (raw.isEmpty) {
      return AiAnswerProposal(message: receipt != null ? 'Receipt scanning needs live AI access. Type the amount and note to log it now.' : 'Ask a question or type a command like "spent 500 on coffee" or "split 3000 dinner with Ali and Sara".');
    }
    return _tryQuery(raw, lower, ledger, people, ref) ??
        _tryEditOrVoid(raw, lower, ledger, people, ref, previewBuilder) ??
        _tryPlanOrWallet(raw, lower, ledger, people, ref, previewBuilder) ??
        _tryTransfer(raw, ledger, people, ref, previewBuilder) ??
        _trySplit(raw, lower, ledger, people, ref, previewBuilder) ??
        _tryPeople(raw, ledger, people, ref, previewBuilder) ??
        _tryFlow(raw, lower, ledger, people, ref, previewBuilder) ??
        AiAnswerProposal(message: receipt != null ? 'Receipt scanning requires live AI access. Enter the amount and note to log this receipt.' : 'Could not read a clear amount or action. Try "spent 850 on groceries from cash" or "who owes me".');
  }

  static AiAnswerProposal? _tryQuery(String raw, String lower, LedgerViewState l, PeopleState p, DateTime ref) {
    final ccy = l.currency;
    if (RegExp(r'\b(who owes me|who do i owe|people balances|owes me)\b').hasMatch(lower)) {
      final pos = p.contacts.where((c) => c.balanceMinor > 0).toList(), neg = p.contacts.where((c) => c.balanceMinor < 0).toList();
      if (pos.isEmpty && neg.isEmpty) return const AiAnswerProposal(message: 'Everyone is settled up right now.');
      return AiAnswerProposal(message: [
        if (pos.isNotEmpty) 'Owed to you: ${pos.map((c) => '${c.name} (${Money.formatCompactMinor(c.balanceMinor, currency: c.currency)})').join(', ')}.',
        if (neg.isNotEmpty) 'You owe: ${neg.map((c) => '${c.name} (${Money.formatCompactMinor(-c.balanceMinor, currency: c.currency)})').join(', ')}.',
      ].join(' '));
    }
    if (RegExp(r'\b(net worth|total balance|my balance)\b').hasMatch(lower)) {
      final s = AccountingEngine.computeSummary(accounts: l.accounts, counterparties: p.contacts, baseCurrency: ccy);
      return AiAnswerProposal(message: 'Net worth is ${Money.formatCompactMinor(s.netWorthMinor, currency: ccy)} (Wallets ${Money.formatCompactMinor(s.availableMinor, currency: ccy)}, Owed to you ${Money.formatCompactMinor(s.receivablesMinor, currency: ccy)}, You owe ${Money.formatCompactMinor(s.payablesMinor, currency: ccy)}).');
    }
    if (RegExp(r'\b(summary|recap)\b').hasMatch(lower)) {
      final b = cycleBounds(ref, l.monthStartDay), isLast = lower.contains('last month');
      final r = AnalyticsEngine.computeMonthlyRollup(activeEntries(l, p), isLast ? b.lastStart : b.thisStart, isLast ? b.thisStart : b.nextStart);
      return AiAnswerProposal(message: '${isLast ? 'Last month' : 'This month'}: Income ${Money.formatCompactMinor(r.incomeMinor, currency: ccy)}, Spending ${Money.formatCompactMinor(r.expenseMinor, currency: ccy)}, Net ${Money.formatCompactMinor(r.netFlowMinor, currency: ccy)} across ${r.entryCount} transactions.');
    }
    if (RegExp(r'\b(how much|total spent|what did i spend|spending on)\b').hasMatch(lower)) {
      final q = raw.replaceAll(RegExp(r'\b(how much|did i|have i|total|what|spend|spent|spending|on|my|in total)\b', caseSensitive: false), ' ').replaceAll('?', '').replaceAll(RegExp(r'\s+'), ' ').trim();
      final res = SearchEngine.search(entries: activeEntries(l, p), wallets: l.accounts, contacts: p.contacts, groups: p.groups, budgets: l.budgets, subscriptions: l.subscriptions, filter: LedgerFilter(query: q), now: ref, monthStartDay: l.monthStartDay, weekStartDay: l.weekStartDay);
      final spendEntries = res.entries.where((e) => SearchEngine.expenseShareMinor(e) > 0).toList();
      final totalSpent = spendEntries.fold(0, (s, e) => s + SearchEngine.expenseShareMinor(e));
      final period = res.activeMonthLabel != null ? ' in ${res.activeMonthLabel}' : '';
      return AiAnswerProposal(message: 'You spent ${Money.formatCompactMinor(totalSpent, currency: ccy)}$period across ${spendEntries.length} matching transactions.');
    }
    return null;
  }

  static AiProposal? _tryEditOrVoid(String raw, String lower, LedgerViewState l, PeopleState p, DateTime ref, AiPreviewFn preview) {
    final entries = activeEntries(l, p);
    if (RegExp(r'^(delete|remove|void|undo|cancel)\b').hasMatch(lower)) {
      final t = _resolveEntry(raw.replaceFirst(RegExp(r'^(delete|remove|void|undo|cancel)\b', caseSensitive: false), ''), entries, l, p, ref);
      if (t == null) return const AiAnswerProposal(message: 'Could not find a matching transaction to remove.');
      final d = AiActionDraft(type: AiActionType.voidEntry, amountMinor: SearchEngine.primaryAmountMinor(t), currency: t.postings.isNotEmpty ? t.postings.first.currency : l.currency, category: t.category, memo: t.memo, occurredAt: t.occurredAt, targetEntryId: t.id);
      return AiConfirmProposal(message: 'Review before removing this transaction.', draft: d, preview: preview(d, l, p));
    }
    final m = RegExp(r'^(?:change|edit|update|fix)\s+(.+?)\s+to\s+([\d,]+(?:\.\d+)?)\s*$', caseSensitive: false).firstMatch(raw);
    if (m == null) return null;
    final t = _resolveEntry(m.group(1)!, entries, l, p, ref);
    if (t == null) return const AiAnswerProposal(message: 'Could not match that transaction or new amount.');
    final kind = SearchEngine.classifyEntry(t);
    if (kind == EntryKindFilter.split || kind == EntryKindFilter.tab) return const AiAnswerProposal(message: 'Splits and person tabs cannot be edited directly—undo and add a new one instead.');
    final entryCcy = t.postings.isNotEmpty ? t.postings.first.currency : l.currency, amt = Money.parseToMinor(m.group(2)!, currency: entryCcy);
    if (amt == null || amt <= 0) return const AiAnswerProposal(message: 'Could not match that transaction or new amount.');
    final wIds = {for (final w in l.accounts) w.id};
    final d = AiActionDraft(type: AiActionType.editEntry, amountMinor: amt, currency: entryCcy, category: t.category, memo: t.memo, occurredAt: t.occurredAt, walletId: t.postings.where((x) => wIds.contains(x.accountId)).map((x) => x.accountId).firstOrNull, targetEntryId: t.id);
    return AiConfirmProposal(message: 'Review the updated amount before saving.', draft: d, preview: preview(d, l, p));
  }

  static AiProposal? _tryPlanOrWallet(String raw, String lower, LedgerViewState l, PeopleState p, DateTime ref, AiPreviewFn preview) {
    final ccy = l.currency;
    if (lower.contains('budget')) {
      final amt = _firstAmt(raw, ccy);
      if (amt == null) return null;
      final catText = raw.replaceAll(RegExp(r'\b(set|create|update|add|monthly|budget|to|at|for|rs\.?|pkr)\b', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'[\d,]+(?:\.\d+)?'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final cat = catText.isEmpty ? 'General' : _title(catText);
      final d = AiActionDraft(type: AiActionType.upsertBudget, amountMinor: amt, budgetLimitMinor: amt, currency: ccy, category: cat, memo: '$cat monthly budget', occurredAt: ref);
      return AiConfirmProposal(message: 'Confirm monthly budget for $cat.', draft: d, preview: preview(d, l, p));
    }
    if (RegExp(r'\b(package|subscription|recurring)\b').hasMatch(lower)) {
      final daysM = RegExp(r'every\s+(\d+)\s+days?', caseSensitive: false).firstMatch(raw);
      final days = daysM != null ? int.parse(daysM.group(1)!) : (lower.contains('weekly') ? 7 : (lower.contains('yearly') ? 365 : 30));
      final stripped = raw.replaceAll(RegExp(r'every\s+\d+\s+days?', caseSensitive: false), ' ');
      final w = _wallet(raw, l.accounts), wCcy = w?.currency ?? ccy, amt = _firstAmt(stripped, wCcy);
      if (amt == null) return null;
      final label = _title(stripped.replaceAll(RegExp(r'\b(add|create|new|package|subscription|recurring|monthly|weekly|yearly|plan|for|at|rs\.?|pkr)\b', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'[\d,]+(?:\.\d+)?'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim());
      final d = AiActionDraft(type: AiActionType.upsertPackage, amountMinor: amt, currency: wCcy, category: 'Subscriptions', memo: label.isEmpty ? 'Package' : label, occurredAt: ref, cycleDays: days, walletId: w?.id);
      return AiConfirmProposal(message: 'Confirm recurring package for ${d.memo}.', draft: d, preview: preview(d, l, p));
    }
    final wm = RegExp(r'\b(?:add|create|new)\s+(wallet|account|bank|card)\s+([a-zA-Z][\w\s]{0,24})', caseSensitive: false).firstMatch(raw);
    if (wm == null) return null;
    final name = _title(wm.group(2)!.replaceAll(RegExp(r'[\d,]+(?:\.\d+)?'), '').trim());
    final d = AiActionDraft(type: AiActionType.upsertWallet, amountMinor: _firstAmt(raw, ccy) ?? 0, currency: ccy, category: 'Wallet', memo: name.isEmpty ? 'New Wallet' : name, occurredAt: ref, accountClass: wm.group(1)!.toLowerCase() == 'card' ? AccountClass.liability : AccountClass.asset);
    return AiConfirmProposal(message: 'Confirm new wallet details.', draft: d, preview: preview(d, l, p));
  }

  static AiProposal? _tryTransfer(String raw, LedgerViewState l, PeopleState p, DateTime ref, AiPreviewFn preview) {
    final m = RegExp(r'\b(?:transfer|move)\b.*?\bfrom\s+(.+?)\s+to\s+(.+)$', caseSensitive: false).firstMatch(raw);
    if (m == null) return null;
    final fromW = _wallet(m.group(1)!, l.accounts), toW = _wallet(m.group(2)!, l.accounts);
    final amt = _firstAmt(raw, fromW?.currency ?? l.currency);
    if (amt == null || fromW == null || toW == null) return null;
    final d = AiActionDraft(type: AiActionType.transfer, amountMinor: amt, currency: fromW.currency, category: 'Transfer', memo: '${fromW.name} to ${toW.name}', occurredAt: ref, walletId: fromW.id, toWalletId: toW.id);
    return AiConfirmProposal(message: 'Confirm wallet transfer.', draft: d, preview: preview(d, l, p));
  }

  static AiProposal? _trySplit(String raw, String lower, LedgerViewState l, PeopleState p, DateTime ref, AiPreviewFn preview) {
    if (!RegExp(r'\bsplit\b').hasMatch(lower)) return null;
    final explicitW = _wallet(raw, l.accounts), ccy = (explicitW ?? _primary(l.accounts))?.currency ?? l.currency, amt = _firstAmt(raw, ccy);
    if (amt == null) return null;

    var mode = SplitMode.equal, work = raw;
    final nums = <num>[];
    final pcts = RegExp(r'(\d+(?:\.\d+)?)\s*%').allMatches(work).toList();
    if (pcts.isNotEmpty) {
      mode = SplitMode.percentage;
      for (final m in pcts) { nums.add(num.parse(m.group(1)!)); }
      work = work.replaceAll(RegExp(r'\d+(?:\.\d+)?\s*%'), ' ');
    } else if (RegExp(r'\b(exact|shares?|ratio)\b', caseSensitive: false).hasMatch(work)) {
      final kw = RegExp(r'\b(exact|shares?|ratio)\b(.*)$', caseSensitive: false).firstMatch(work)!;
      mode = kw.group(1)!.toLowerCase() == 'exact' ? SplitMode.exact : SplitMode.shares;
      for (final n in RegExp(r'[\d,]+(?:\.\d+)?').allMatches(kw.group(2)!)) {
        final v = mode == SplitMode.exact ? Money.parseToMinor(n.group(0)!, currency: ccy) : num.tryParse(n.group(0)!);
        if (v != null) nums.add(v);
      }
      work = work.substring(0, kw.start);
    }

    String? payerToken;
    final paidM = RegExp(r'(?:,\s*|\s+)([A-Za-z][A-Za-z ]{0,20}?)\s+paid\b|\bpaid\s+by\s+([A-Za-z][A-Za-z ]{0,20})', caseSensitive: false).firstMatch(work);
    if (paidM != null) {
      payerToken = (paidM.group(1) ?? paidM.group(2))?.trim();
      work = '${work.substring(0, paidM.start)} ${work.substring(paidM.end)}';
    }
    final withM = RegExp(r'\bwith\s+(.+)$', caseSensitive: false).firstMatch(work);
    if (withM == null) return null;
    final rawNames = withM.group(1)!.replaceAll(RegExp(r'\b(from|in|using|outside\s+wallet|keep\s+separate)\b.*$', caseSensitive: false), '')
        .split(RegExp(r',|\band\b|&', caseSensitive: false)).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (rawNames.isEmpty) return null;

    final ids = <String>['self'], names = <String, String>{'self': 'You'};
    for (final name in rawNames) {
      final res = _resolveContact(name, p.contacts, raw);
      if (res.clarify != null) return res.clarify;
      final id = res.contact?.id ?? 'new:${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
      if (!ids.contains(id)) { ids.add(id); names[id] = res.contact?.name ?? _title(name); }
    }

    var paidBySelf = true;
    String? paidById = 'self';
    if (payerToken != null && !const {'i', 'me', 'you'}.contains(payerToken.toLowerCase())) {
      final payer = _resolveContact(payerToken, p.contacts, raw);
      if (payer.clarify != null) return payer.clarify;
      paidBySelf = false;
      final matchedId = ids.where((id) => names[id]!.toLowerCase() == payerToken!.toLowerCase()).firstOrNull;
      paidById = payer.contact?.id ?? matchedId ?? 'new:${payerToken.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
      if (!ids.contains(paidById)) { ids.add(paidById); names[paidById] = payer.contact?.name ?? _title(payerToken); }
    }

    final weights = {for (var i = 0; i < ids.length && i < nums.length; i++) ids[i]: nums[i]};
    final memoRaw = work.substring(0, withM.start).replaceAll(RegExp(r'\bsplit\b', caseSensitive: false), '')
        .replaceFirst(RegExp(r'[\d,]+(?:\.\d+)?'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final memo = memoRaw.isEmpty ? 'Shared bill' : _title(memoRaw);
    final keepSeparate = !paidBySelf || lower.contains('outside') || lower.contains('separate');
    final w = keepSeparate ? null : (explicitW ?? _primary(l.accounts));
    final grp = p.groups.where((g) => g.memberIds.length == ids.length && g.memberIds.toSet().containsAll(ids)).firstOrNull;

    final d = AiActionDraft(
      type: AiActionType.addGroupBill, amountMinor: amt, currency: w?.currency ?? ccy, category: _inferCat(memo), memo: memo,
      occurredAt: ref, walletId: w?.id, groupId: grp?.id, groupName: grp?.name ?? '$memo split',
      paidBySelf: paidBySelf, paidById: paidById, participantIds: ids, participantNames: names,
      splitMode: mode, splitWeights: weights, keepSeparate: keepSeparate,
    );
    return AiConfirmProposal(message: 'Review split shares before saving.', draft: d, preview: preview(d, l, p));
  }

  static AiProposal? _tryPeople(String raw, LedgerViewState l, PeopleState p, DateTime ref, AiPreviewFn preview) {
    final ccy = l.currency;
    final theyM = RegExp(r'^([A-Za-z][A-Za-z ]{0,24}?)\s+(?:paid|covered|bought)\s+(?:me\s+)?([\d,]+(?:\.\d+)?)(?:\s+for\s+(.+))?$', caseSensitive: false).firstMatch(raw);
    if (theyM != null && !const {'i', 'me', 'we', 'spent', 'paid'}.contains(theyM.group(1)!.trim().toLowerCase())) {
      final amt = Money.parseToMinor(theyM.group(2)!, currency: ccy);
      if (amt != null && amt > 0) {
        final token = theyM.group(1)!.trim(), res = _resolveContact(token, p.contacts, raw);
        if (res.clarify != null) return res.clarify;
        final memo = _title((theyM.group(3) ?? 'Shared expense').replaceFirst(RegExp(r'^my\s+', caseSensitive: false), ''));
        final d = AiActionDraft(type: AiActionType.addTabCharge, amountMinor: amt, currency: ccy, category: _inferCat(memo), memo: memo, occurredAt: ref, counterpartyId: res.contact?.id, counterpartyName: res.contact?.name ?? _title(token), paidBySelf: false, keepSeparate: true);
        return AiConfirmProposal(message: 'Review 1-on-1 tab entry (wallets stay untouched).', draft: d, preview: preview(d, l, p));
      }
    }

    final setM = RegExp(r'\b(?:settle|settled)\s+([\d,]+(?:\.\d+)?)\s+with\s+([A-Za-z][A-Za-z ]{0,24})', caseSensitive: false).firstMatch(raw);
    if (setM != null) {
      final token = setM.group(2)!.replaceAll(RegExp(r'\b(from|via|using|in)\b.*$', caseSensitive: false), '').trim();
      final res = _resolveContact(token, p.contacts, raw);
      if (res.clarify != null) return res.clarify;
      final w = _wallet(raw, l.accounts), amtCcy = w?.currency ?? res.contact?.currency ?? ccy;
      final amt = Money.parseToMinor(setM.group(1)!, currency: amtCcy);
      if (amt != null && amt > 0) {
        final name = res.contact?.name ?? _title(token);
        final d = AiActionDraft(type: AiActionType.settlePerson, amountMinor: amt, currency: amtCcy, category: 'Settlement', memo: 'Settled with $name', occurredAt: ref, walletId: w?.id, counterpartyId: res.contact?.id, counterpartyName: name, paidBySelf: (res.contact?.balanceMinor ?? -1) <= 0, keepSeparate: w == null);
        return AiConfirmProposal(message: 'Confirm settlement details.', draft: d, preview: preview(d, l, p));
      }
    }

    final gaveM = RegExp(r'\b(gave|paid|lent)\s+(?:to\s+)?([A-Za-z][A-Za-z ]{0,24}?)\s+([\d,]+(?:\.\d+)?)|\b(gave|paid|lent)\s+([\d,]+(?:\.\d+)?)\s+to\s+([A-Za-z][A-Za-z ]{0,24})', caseSensitive: false).firstMatch(raw);
    if (gaveM == null) return null;
    final verb = (gaveM.group(1) ?? gaveM.group(4))!.toLowerCase();
    final token = (gaveM.group(2) ?? gaveM.group(6))!.replaceAll(RegExp(r'\b(from|via|using|in)\b.*$', caseSensitive: false), '').trim();
    final w = _wallet(raw, l.accounts), amtCcy = w?.currency ?? ccy;
    final rawNum = (gaveM.group(3) ?? gaveM.group(5))!, amt = Money.parseToMinor(rawNum, currency: amtCcy);
    if (amt == null || amt <= 0 || (verb != 'lent' && !p.contacts.any((c) => _contactHit(c, token)))) return null;
    final res = _resolveContact(token, p.contacts, raw);
    if (res.clarify != null) return res.clarify;
    final wSuf = w != null ? ' from ${w.name}' : '', name = res.contact?.name ?? _title(token);
    if (verb != 'lent' && res.contact != null && res.contact!.balanceMinor < 0) {
      final aFmt = Money.formatCompactMinor(amt, currency: amtCcy), oweFmt = Money.formatCompactMinor(-res.contact!.balanceMinor, currency: res.contact!.currency);
      return AiClarifyProposal(
        question: 'You currently owe $name $oweFmt. How should we record $aFmt?',
        options: [
          AiClarifyOption(label: 'Settle $aFmt of what you owe $name', resolvedPrompt: 'settle $rawNum with $name$wSuf'),
          AiClarifyOption(label: 'Record as new $aFmt loan to $name', resolvedPrompt: 'lent $rawNum to $name$wSuf'),
        ],
      );
    }
    final d = AiActionDraft(type: AiActionType.addTabCharge, amountMinor: amt, currency: amtCcy, category: 'Person Tab', memo: verb == 'lent' ? 'Loan to $name' : 'Paid $name', occurredAt: ref, walletId: w?.id, counterpartyId: res.contact?.id, counterpartyName: name, paidBySelf: true, keepSeparate: w == null);
    return AiConfirmProposal(message: 'Confirm 1-on-1 tab entry.', draft: d, preview: preview(d, l, p));
  }

  static AiProposal? _tryFlow(String raw, String lower, LedgerViewState l, PeopleState p, DateTime ref, AiPreviewFn preview) {
    final date = SearchEngine.parseDateQuery(raw, now: ref, monthStartDay: l.monthStartDay, weekStartDay: l.weekStartDay);
    final work = date?.residualQuery ?? raw, w = _wallet(work, l.accounts) ?? _primary(l.accounts);
    final flowCcy = w?.currency ?? l.currency, amt = _firstAmt(work, flowCcy);
    if (amt == null || amt <= 0) return null;
    final isInc = RegExp(r'\b(received|earned|salary|income|freelance|bonus|deposit|deposited|got paid)\b').hasMatch(lower);
    var memo = work.replaceAll(RegExp(r'\b(spent|paid|bought|received|earned|got|on|for|from|in|into|via|using|rs\.?|pkr)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'[\d,]+(?:\.\d+)?'), ' ');
    if (w != null) memo = memo.replaceAll(RegExp(RegExp.escape(w.name), caseSensitive: false), ' ');
    final clean = _title(memo.replaceAll(RegExp(r'\s+'), ' ').trim());
    final cat = isInc ? (lower.contains('salary') ? 'Salary' : (lower.contains('freelance') ? 'Freelance' : 'Income')) : _inferCat(clean);
    final d = AiActionDraft(type: isInc ? AiActionType.addIncome : AiActionType.addExpense, amountMinor: amt, currency: flowCcy, category: cat, memo: clean.isEmpty ? (isInc ? 'Income' : 'Expense') : clean, occurredAt: date != null ? date.start.add(const Duration(hours: 12)) : ref, walletId: w?.id);
    return AiConfirmProposal(message: isInc ? 'Confirm income before adding.' : 'Confirm expense before adding.', draft: d, preview: preview(d, l, p));
  }

  static JournalEntry? _resolveEntry(String desc, List<JournalEntry> entries, LedgerViewState l, PeopleState p, DateTime ref) {
    final q = desc.replaceAll(RegExp(r"\b(last|latest|recent|the|my|entry|transaction|expense|income)\b|'s\b", caseSensitive: false), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (q.isEmpty) return entries.firstOrNull;
    return SearchEngine.search(entries: entries, wallets: l.accounts, contacts: p.contacts, groups: p.groups, budgets: l.budgets, subscriptions: l.subscriptions, filter: LedgerFilter(query: q), now: ref).entries.firstOrNull;
  }

  static ({Counterparty? contact, AiClarifyProposal? clarify}) _resolveContact(String token, List<Counterparty> contacts, String fullPrompt) {
    final norm = token.trim().toLowerCase();
    final exact = contacts.where((c) => c.name.trim().toLowerCase() == norm).toList();
    if (exact.length == 1) return (contact: exact.first, clarify: null);
    final hits = contacts.where((c) => _contactHit(c, norm)).toList();
    if (hits.length == 1) return (contact: hits.first, clarify: null);
    if (hits.length > 1) {
      return (
        contact: null,
        clarify: AiClarifyProposal(
          question: 'Multiple people match "$token". Who did you mean?',
          options: [for (final c in hits) AiClarifyOption(label: c.name, resolvedPrompt: fullPrompt.replaceFirst(RegExp(r'\b' + RegExp.escape(token.trim()) + r'\b', caseSensitive: false), c.name))],
        ),
      );
    }
    return (contact: null, clarify: null);
  }

  static bool _contactHit(Counterparty c, String t) => t.trim().isNotEmpty && (c.name.trim().toLowerCase() == t.trim().toLowerCase() || c.name.trim().toLowerCase().split(RegExp(r'\s+')).contains(t.trim().toLowerCase()));
  static LedgerAccount? _wallet(String text, List<LedgerAccount> ws) {
    final low = text.toLowerCase();
    final sorted = ws.toList()..sort((a, b) => b.name.length.compareTo(a.name.length));
    return sorted.where((w) => w.name.trim().isNotEmpty && low.contains(w.name.trim().toLowerCase())).firstOrNull;
  }
  static LedgerAccount? _primary(List<LedgerAccount> ws) => ws.where((w) => w.isPrimary).firstOrNull ?? ws.firstOrNull;
  static int? _firstAmt(String text, String ccy) { final m = RegExp(r'\b([\d,]+(?:\.\d+)?)\b').firstMatch(text); return m == null ? null : Money.parseToMinor(m.group(1)!, currency: ccy); }
  static String _inferCat(String text) { final l = text.toLowerCase(); for (final e in _catKeywords.entries) { if (e.value.any(l.contains)) return e.key; } return 'General'; }
  static String _title(String s) => s.trim().isEmpty ? '' : s.trim().split(RegExp(r'\s+')).map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
}
