/// Modular personal wallets, journal, budgets, and offline sync controller.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/backend_gateway.dart';
import '../data/local_store.dart';
import '../domain/accounting_engine.dart';
import '../domain/models.dart';
import 'state_models.dart';

export 'state_models.dart' show LedgerViewState;

/// Manages personal wallets, balanced journal entries, budgets, and cloud sync.
class LedgerController extends ChangeNotifier {
  LedgerController({required this._gateway, required this._store});

  final BackendGateway _gateway;
  final LocalStore _store;
  LedgerViewState _state = const LedgerViewState();
  String? Function()? _activeUserIdResolver;
  int _scopeGen = 0;
  bool _disposed = false, _flushing = false;

  LedgerViewState get state => _state;
  void setActiveUserIdResolver(String? Function() resolver) => _activeUserIdResolver = resolver;

  String? get _cloudUid {
    final resolved = _activeUserIdResolver != null ? _activeUserIdResolver!() : _gateway.currentSession?.uid;
    return (resolved != null && resolved.isNotEmpty && resolved != 'offline') ? resolved : null;
  }

  /// Clears in-memory state on sign-out and invalidates in-flight async work.
  void reset() { _scopeGen += 1; _flushing = false; _state = const LedgerViewState(); _notify(); }

  Future<void> hydrate(String scope, {PersonalSnapshot? snapshotOverride}) async {
    final gen = ++_scopeGen;
    final snap = snapshotOverride ?? await _store.loadSnapshot(scope) ?? const PersonalSnapshot.empty();
    final queue = await _store.loadQueue(scope);
    if (gen != _scopeGen || _disposed) return;
    _state = LedgerViewState(
      scope: scope, accounts: List.unmodifiable(snap.accounts),
      entries: List.unmodifiable(snap.entries), budgets: List.unmodifiable(snap.budgets),
      subscriptions: List.unmodifiable(snap.subscriptions), rollups: Map.unmodifiable(snap.rollups),
      currency: snap.currency, monthStartDay: snap.monthStartDay, weekStartDay: snap.weekStartDay,
      onboardingCompleted: snap.onboardingCompleted, pendingSyncCount: queue.length,
    );
    await _persistMerged(scope, gen);
    if (gen == _scopeGen) _notify();
  }

  Future<void> completeOnboarding({
    required String currency, required int monthStartDay, required String weekStartDay,
    required List<LedgerAccount> wallets, List<BudgetLimit> initialBudgets = const [],
  }) async {
    final gen = _scopeGen, scope = _state.scope, normCcy = currency.trim().toUpperCase();
    final normWallets = wallets.map((w) => w.copyWith(currency: w.currency.isEmpty ? normCcy : w.currency)).toList();
    _state = _state.copyWith(
      currency: normCcy, monthStartDay: monthStartDay.clamp(1, 28), weekStartDay: weekStartDay,
      accounts: List.unmodifiable(normWallets),
      budgets: initialBudgets.isEmpty ? _state.budgets : List.unmodifiable(initialBudgets),
      onboardingCompleted: true,
    );
    await _persistMerged(scope, gen);
    await _enqueueAndFlush('upsertProfile', {
      'currency': _state.currency, 'monthStartDay': _state.monthStartDay,
      'weekStartDay': _state.weekStartDay, 'onboardingCompleted': true,
    }, scope: scope, gen: gen);
    for (final w in normWallets) {
      await _enqueueAndFlush('upsertAccount', w.toJson(), mutationId: 'acc_${w.id}', scope: scope, gen: gen);
    }
    for (final b in initialBudgets) {
      await _enqueueAndFlush('upsertBudget', b.toJson(), mutationId: 'bud_${b.id}', scope: scope, gen: gen);
    }
    if (gen == _scopeGen) _notify();
  }

  Future<JournalEntry> addExpense({
    required int amountMinor, required String category, required String memo,
    required String walletId, String? currency, DateTime? occurredAt,
  }) async {
    final w = _accountById(walletId);
    final entry = AccountingEngine.buildExpense(
      id: newScopedId('exp'), amountMinor: amountMinor, currency: currency ?? w?.currency ?? _state.currency,
      category: category, memo: memo, walletId: walletId, fundingClass: w?.accountClass ?? AccountClass.asset,
      occurredAt: (occurredAt ?? DateTime.now()).toUtc(), createdByUid: _cloudUid,
    );
    await commitEntry(entry);
    return entry;
  }

  Future<JournalEntry> addIncome({
    required int amountMinor, required String category, required String memo,
    required String walletId, String? currency, DateTime? occurredAt,
  }) async {
    final w = _accountById(walletId);
    final entry = AccountingEngine.buildIncome(
      id: newScopedId('inc'), amountMinor: amountMinor, currency: currency ?? w?.currency ?? _state.currency,
      category: category, memo: memo, walletId: walletId, targetClass: w?.accountClass ?? AccountClass.asset,
      occurredAt: (occurredAt ?? DateTime.now()).toUtc(), createdByUid: _cloudUid,
    );
    await commitEntry(entry);
    return entry;
  }

  Future<JournalEntry> addTransfer({
    required int amountMinor, required String fromWalletId, required String toWalletId,
    required String memo, String? currency, DateTime? occurredAt,
  }) async {
    final from = _accountById(fromWalletId), to = _accountById(toWalletId);
    final entry = AccountingEngine.buildTransfer(
      id: newScopedId('trf'), amountMinor: amountMinor, currency: currency ?? from?.currency ?? _state.currency,
      fromWalletId: fromWalletId, toWalletId: toWalletId,
      fromClass: from?.accountClass ?? AccountClass.asset, toClass: to?.accountClass ?? AccountClass.asset,
      memo: memo, occurredAt: (occurredAt ?? DateTime.now()).toUtc(), createdByUid: _cloudUid,
    );
    await commitEntry(entry);
    return entry;
  }

  Future<JournalEntry> voidEntry(String entryId) async {
    final original = _state.entries.firstWhere((e) => e.id == entryId, orElse: () => throw StateError('Entry not found.'));
    final reversal = AccountingEngine.buildReversal(
      id: newScopedId('rev'), original: original, occurredAt: DateTime.now().toUtc(), createdByUid: _cloudUid,
    );
    await commitEntry(reversal, voidEntryId: original.id, rollupOccurredAtOverride: original.occurredAt);
    return reversal;
  }

  /// Applies a balanced [JournalEntry], updates balances/rollups, and queues sync.
  Future<void> commitEntry(
    JournalEntry entry, {
    String? voidEntryId,
    Map<String, int> counterpartyDeltasMinor = const {},
    DateTime? rollupOccurredAtOverride,
  }) async {
    final gen = _scopeGen, scope = _state.scope;
    AccountingEngine.assertBalanced(entry.postings);
    final deltas = <String, int>{};
    for (final p in entry.postings) {
      if (p.accountClass == AccountClass.asset || p.accountClass == AccountClass.liability) {
        deltas.update(p.accountId, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor);
      }
    }
    final nextAccounts = _state.accounts.map((a) {
      final d = deltas[a.id];
      return d == null ? a : a.copyWith(balanceMinor: a.balanceMinor + d);
    }).toList();
    final nextEntries = [
      for (final e in _state.entries)
        if (e.id == voidEntryId) e.copyWith(status: EntryStatus.voided) else e,
      if (_state.entries.every((e) => e.id != entry.id)) entry,
    ];
    final rollupDelta = rollupDeltaForEntry(entry, monthAnchor: rollupOccurredAtOverride);
    final nextRollups = rollupDelta == null ? _state.rollups : applyRollupDelta(_state.rollups, rollupDelta);
    _state = _state.copyWith(
      accounts: List.unmodifiable(nextAccounts), entries: List.unmodifiable(nextEntries),
      rollups: Map.unmodifiable(nextRollups),
    );
    await _persistMerged(scope, gen);
    await _enqueueAndFlush('journalBatch', {
      'entry': entry.toJson(), 'accountDeltasMinor': deltas,
      'counterpartyDeltasMinor': counterpartyDeltasMinor,
      'rollupDelta': rollupDelta?.toJson(), 'voidEntryId': ?voidEntryId,
    }, mutationId: 'journal_${entry.id}', scope: scope, gen: gen);
    if (gen == _scopeGen) _notify();
  }

  Future<void> upsertAccount(LedgerAccount a) => _upsertItem('upsertAccount', 'acc_${a.id}', a.toJson(),
      () => _state = _state.copyWith(accounts: List.unmodifiable(upsertById(_state.accounts, a, (x) => x.id))));
  Future<void> upsertBudget(BudgetLimit b) => _upsertItem('upsertBudget', 'bud_${b.id}', b.toJson(),
      () => _state = _state.copyWith(budgets: List.unmodifiable(upsertById(_state.budgets, b, (x) => x.id))));
  Future<void> upsertSubscription(RecurringPlan s) => _upsertItem('upsertSubscription', 'sub_${s.id}', s.toJson(),
      () => _state = _state.copyWith(subscriptions: List.unmodifiable(upsertById(_state.subscriptions, s, (x) => x.id))));

  /// Flushes queued mutations in FIFO order, acknowledging only succeeded IDs.
  Future<void> flushPendingSync() async {
    final uid = _cloudUid, gen = _scopeGen, scope = _state.scope;
    if (_flushing || uid == null) return;
    _flushing = true;
    try {
      final queue = await _store.loadQueue(scope);
      if (queue.isEmpty || gen != _scopeGen || _disposed) return;
      _state = _state.copyWith(isSyncing: true, clearError: true);
      _notify();
      final acked = <String>{};
      String? error;
      for (final m in queue) {
        if (gen != _scopeGen || _disposed) break;
        try {
          await _executeMutation(uid, m);
          acked.add(m.id);
        } on BackendException catch (e) {
          error = e.message;
          break;
        } catch (_) {
          error = 'Changes are saved on this device and will sync later.';
          break;
        }
      }
      final remaining = await _store.acknowledgeMutations(scope, acked);
      if (gen == _scopeGen && !_disposed) {
        _state = _state.copyWith(isSyncing: false, pendingSyncCount: remaining.length, syncError: error, clearError: error == null);
        _notify();
      }
    } finally {
      if (gen == _scopeGen) _flushing = false;
    }
  }

  Future<void> refreshPendingCount() async {
    final gen = _scopeGen;
    final queue = await _store.loadQueue(_state.scope);
    if (gen != _scopeGen || _disposed) return;
    _state = _state.copyWith(pendingSyncCount: queue.length);
    _notify();
  }

  Future<void> _executeMutation(String uid, PendingMutation m) async {
    final p = m.payload;
    switch (m.kind) {
      case 'journalBatch':
        final rawRollup = p['rollupDelta'];
        await _gateway.commitJournalBatch(
          uid: uid, entry: JournalEntry.fromJson(Map<String, Object?>.from(p['entry'] as Map)),
          accountDeltasMinor: parseIntMap(p['accountDeltasMinor']),
          counterpartyDeltasMinor: parseIntMap(p['counterpartyDeltasMinor']),
          rollupDelta: rawRollup is Map ? MonthlyRollup.fromJson(Map<String, Object?>.from(rawRollup)) : null,
          voidEntryId: p['voidEntryId']?.toString(),
        );
      case 'appendSharedEntry':
        await _gateway.appendSharedEntry(
          kind: p['kind']?.toString() ?? 'tab', targetId: p['targetId']?.toString() ?? '',
          entry: JournalEntry.fromJson(Map<String, Object?>.from(p['entry'] as Map)),
        );
      case 'upsertAccount': await _gateway.upsertAccount(uid, LedgerAccount.fromJson(p));
      case 'upsertBudget': await _gateway.upsertBudget(uid, BudgetLimit.fromJson(p));
      case 'upsertSubscription': await _gateway.upsertSubscription(uid, RecurringPlan.fromJson(p));
      case 'upsertContact': await _gateway.upsertContact(uid, Counterparty.fromJson(p));
      case 'upsertGroup': await _gateway.upsertGroup(uid, SharedGroup.fromJson(p));
      case 'upsertProfile':
        await _gateway.upsertProfile(
          uid, currency: p['currency']?.toString() ?? _state.currency,
          monthStartDay: (p['monthStartDay'] as num?)?.toInt() ?? _state.monthStartDay,
          weekStartDay: p['weekStartDay']?.toString() ?? _state.weekStartDay,
          onboardingCompleted: p['onboardingCompleted'] == true,
        );
    }
  }

  Future<String> exportJson() async => _store.exportJson(await _store.loadSnapshot(_state.scope) ?? const PersonalSnapshot.empty());
  Future<String> exportCsv() async => _store.exportCsv(await _store.loadSnapshot(_state.scope) ?? const PersonalSnapshot.empty());

  Future<void> _upsertItem(String kind, String id, Map<String, Object?> payload, void Function() apply) async {
    final gen = _scopeGen, scope = _state.scope;
    apply();
    await _persistMerged(scope, gen);
    await _enqueueAndFlush(kind, payload, mutationId: id, scope: scope, gen: gen);
    if (gen == _scopeGen) _notify();
  }

  Future<void> _persistMerged(String scope, int gen) async {
    if (gen != _scopeGen || _disposed) return;
    final s = _state;
    await _store.updateSnapshot(scope, (cur) => cur.copyWith(
      accounts: s.accounts,
      entries: {for (final e in cur.entries) e.id: e, for (final e in s.entries) e.id: e}.values.toList(),
      budgets: s.budgets, subscriptions: s.subscriptions, rollups: s.rollups,
      currency: s.currency, monthStartDay: s.monthStartDay, weekStartDay: s.weekStartDay,
      onboardingCompleted: s.onboardingCompleted,
    ));
  }

  Future<void> _enqueueAndFlush(String kind, Map<String, Object?> payload, {String? mutationId, required String scope, required int gen}) async {
    await _store.enqueue(scope, PendingMutation(id: mutationId ?? newScopedId(kind), kind: kind, payload: payload, createdAt: DateTime.now().toUtc()));
    final queue = await _store.loadQueue(scope);
    if (gen != _scopeGen || _disposed) return;
    _state = _state.copyWith(pendingSyncCount: queue.length);
    if (_cloudUid != null) await flushPendingSync();
  }

  LedgerAccount? _accountById(String id) {
    for (final a in _state.accounts) { if (a.id == id) return a; }
    return null;
  }

  void _notify() { if (!_disposed) notifyListeners(); }
  @override
  void dispose() { _disposed = true; super.dispose(); }
}
