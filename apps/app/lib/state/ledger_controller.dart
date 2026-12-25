/// Modular personal wallets, journal, budgets, and offline sync controller.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/backend_gateway.dart';
import '../data/local_store.dart';
import '../domain/accounting_engine.dart';
import '../domain/analytics_engine.dart';
import '../domain/models.dart';

/// Immutable personal ledger view state with derived analytics helpers.
class LedgerViewState {
  const LedgerViewState({
    this.scope = 'offline', this.accounts = const [], this.entries = const [],
    this.budgets = const [], this.subscriptions = const [], this.rollups = const {},
    this.currency = 'PKR', this.monthStartDay = 1, this.weekStartDay = 'Monday',
    this.onboardingCompleted = false, this.pendingSyncCount = 0,
    this.isSyncing = false, this.syncError,
  });

  final String scope, currency, weekStartDay;
  final List<LedgerAccount> accounts;
  final List<JournalEntry> entries;
  final List<BudgetLimit> budgets;
  final List<RecurringPlan> subscriptions;
  final Map<String, MonthlyRollup> rollups;
  final int monthStartDay, pendingSyncCount;
  final bool onboardingCompleted, isSyncing;
  final String? syncError;

  ({int availableMinor, int receivablesMinor, int payablesMinor, int netWorthMinor})
      get summary => AccountingEngine.computeSummary(accounts: accounts, baseCurrency: currency);

  MonthlyRollup rollupForCycle(DateTime start, DateTime end) =>
      AnalyticsEngine.computeMonthlyRollup(entries, start, end);

  ({int incomeMinor, int expenseMinor, Map<String, int> byCategoryMinor, List<int> dailyExpenseMinor})
      weeklySummary(DateTime weekStart) => AnalyticsEngine.computeWeeklySummary(entries, weekStart);

  LedgerViewState copyWith({
    String? scope, List<LedgerAccount>? accounts, List<JournalEntry>? entries,
    List<BudgetLimit>? budgets, List<RecurringPlan>? subscriptions,
    Map<String, MonthlyRollup>? rollups, String? currency, int? monthStartDay,
    String? weekStartDay, bool? onboardingCompleted, int? pendingSyncCount,
    bool? isSyncing, String? syncError, bool clearError = false,
  }) => LedgerViewState(
        scope: scope ?? this.scope, accounts: accounts ?? this.accounts,
        entries: entries ?? this.entries, budgets: budgets ?? this.budgets,
        subscriptions: subscriptions ?? this.subscriptions, rollups: rollups ?? this.rollups,
        currency: currency ?? this.currency, monthStartDay: monthStartDay ?? this.monthStartDay,
        weekStartDay: weekStartDay ?? this.weekStartDay,
        onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
        pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
        isSyncing: isSyncing ?? this.isSyncing,
        syncError: clearError ? null : (syncError ?? this.syncError),
      );
}

/// Manages personal wallets, balanced journal entries, budgets, and cloud sync.
class LedgerController extends ChangeNotifier {
  LedgerController({required this._gateway, required this._store});

  final BackendGateway _gateway;
  final LocalStore _store;
  LedgerViewState _state = const LedgerViewState();
  String? Function()? _activeUserIdResolver;
  bool _disposed = false;
  bool _flushing = false;

  LedgerViewState get state => _state;
  void setActiveUserIdResolver(String? Function() resolver) => _activeUserIdResolver = resolver;

  String? get _cloudUid {
    final resolved = _activeUserIdResolver?.call() ?? _gateway.currentSession?.uid;
    return (resolved != null && resolved.isNotEmpty && resolved != 'offline') ? resolved : null;
  }

  Future<void> hydrate(String scope, {PersonalSnapshot? snapshotOverride}) async {
    final snap = snapshotOverride ?? await _store.loadSnapshot(scope) ?? const PersonalSnapshot.empty();
    final queue = await _store.loadQueue(scope);
    _state = LedgerViewState(
      scope: scope, accounts: List.unmodifiable(snap.accounts),
      entries: List.unmodifiable(snap.entries), budgets: List.unmodifiable(snap.budgets),
      subscriptions: List.unmodifiable(snap.subscriptions), rollups: Map.unmodifiable(snap.rollups),
      currency: snap.currency, monthStartDay: snap.monthStartDay, weekStartDay: snap.weekStartDay,
      onboardingCompleted: snap.onboardingCompleted, pendingSyncCount: queue.length,
    );
    await _store.saveSnapshot(scope, await _combinedSnapshot());
    _notify();
  }

  Future<void> completeOnboarding({
    required String currency, required int monthStartDay, required String weekStartDay,
    required List<LedgerAccount> wallets, List<BudgetLimit> initialBudgets = const [],
  }) async {
    final normCcy = currency.trim().toUpperCase();
    final normWallets = wallets.map((w) => w.copyWith(currency: w.currency.isEmpty ? normCcy : w.currency)).toList();
    _state = _state.copyWith(
      currency: normCcy, monthStartDay: monthStartDay.clamp(1, 28), weekStartDay: weekStartDay,
      accounts: List.unmodifiable(normWallets),
      budgets: initialBudgets.isEmpty ? _state.budgets : List.unmodifiable(initialBudgets),
      onboardingCompleted: true,
    );
    await _persistSnapshot();
    await _enqueueAndFlush('upsertProfile', {
      'currency': _state.currency, 'monthStartDay': _state.monthStartDay,
      'weekStartDay': _state.weekStartDay, 'onboardingCompleted': true,
    });
    for (final w in normWallets) {
      await _enqueueAndFlush('upsertAccount', w.toJson());
    }
    for (final b in initialBudgets) {
      await _enqueueAndFlush('upsertBudget', b.toJson());
    }
    _notify();
  }

  Future<JournalEntry> addExpense({
    required int amountMinor, required String category, required String memo,
    required String walletId, String? currency, DateTime? occurredAt,
  }) async {
    final wallet = _accountById(walletId);
    final entry = AccountingEngine.buildExpense(
      id: _newId('exp'), amountMinor: amountMinor, currency: currency ?? wallet?.currency ?? _state.currency,
      category: category, memo: memo, walletId: walletId,
      fundingClass: wallet?.accountClass ?? AccountClass.asset,
      occurredAt: (occurredAt ?? DateTime.now()).toUtc(), createdByUid: _cloudUid,
    );
    await commitEntry(entry);
    return entry;
  }

  Future<JournalEntry> addIncome({
    required int amountMinor, required String category, required String memo,
    required String walletId, String? currency, DateTime? occurredAt,
  }) async {
    final wallet = _accountById(walletId);
    final entry = AccountingEngine.buildIncome(
      id: _newId('inc'), amountMinor: amountMinor, currency: currency ?? wallet?.currency ?? _state.currency,
      category: category, memo: memo, walletId: walletId,
      targetClass: wallet?.accountClass ?? AccountClass.asset,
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
      id: _newId('trf'), amountMinor: amountMinor, currency: currency ?? from?.currency ?? _state.currency,
      fromWalletId: fromWalletId, toWalletId: toWalletId,
      fromClass: from?.accountClass ?? AccountClass.asset, toClass: to?.accountClass ?? AccountClass.asset,
      memo: memo, occurredAt: (occurredAt ?? DateTime.now()).toUtc(), createdByUid: _cloudUid,
    );
    await commitEntry(entry);
    return entry;
  }

  Future<JournalEntry> voidEntry(String entryId) async {
    final original = _state.entries.firstWhere(
      (e) => e.id == entryId, orElse: () => throw StateError('Entry not found.'),
    );
    final reversal = AccountingEngine.buildReversal(
      id: _newId('rev'), original: original, occurredAt: DateTime.now().toUtc(), createdByUid: _cloudUid,
    );
    await commitEntry(reversal, voidEntryId: original.id);
    return reversal;
  }

  /// Applies a balanced [JournalEntry], updates materialized balances, and queues sync.
  Future<void> commitEntry(JournalEntry entry, {String? voidEntryId}) async {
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
      entry,
    ];
    final rollupDelta = _rollupDeltaFor(entry);
    final nextRollups = Map<String, MonthlyRollup>.from(_state.rollups);
    if (rollupDelta != null) {
      final prev = nextRollups[rollupDelta.monthKey];
      final cats = Map<String, int>.from(prev?.byCategoryMinor ?? const {});
      for (final c in rollupDelta.byCategoryMinor.entries) {
        cats.update(c.key, (v) => v + c.value, ifAbsent: () => c.value);
      }
      nextRollups[rollupDelta.monthKey] = MonthlyRollup(
        monthKey: rollupDelta.monthKey,
        incomeMinor: (prev?.incomeMinor ?? 0) + rollupDelta.incomeMinor,
        expenseMinor: (prev?.expenseMinor ?? 0) + rollupDelta.expenseMinor,
        byCategoryMinor: cats, entryCount: (prev?.entryCount ?? 0) + rollupDelta.entryCount,
      );
    }
    _state = _state.copyWith(
      accounts: List.unmodifiable(nextAccounts), entries: List.unmodifiable(nextEntries),
      rollups: Map.unmodifiable(nextRollups),
    );
    await _persistSnapshot();
    await _enqueueAndFlush('journalBatch', {
      'entry': entry.toJson(), 'accountDeltasMinor': deltas,
      'rollupDelta': rollupDelta?.toJson(), 'voidEntryId': ?voidEntryId,
    }, mutationId: 'journal_${entry.id}');
    _notify();
  }

  Future<void> upsertAccount(LedgerAccount account) => _upsertItem(
        account, 'upsertAccount', 'acc_${account.id}', account.toJson(),
        () => _state = _state.copyWith(accounts: List.unmodifiable(_upsertById(_state.accounts, account, (a) => a.id))),
      );

  Future<void> upsertBudget(BudgetLimit budget) => _upsertItem(
        budget, 'upsertBudget', 'bud_${budget.id}', budget.toJson(),
        () => _state = _state.copyWith(budgets: List.unmodifiable(_upsertById(_state.budgets, budget, (b) => b.id))),
      );

  Future<void> upsertSubscription(RecurringPlan plan) => _upsertItem(
        plan, 'upsertSubscription', 'sub_${plan.id}', plan.toJson(),
        () => _state = _state.copyWith(subscriptions: List.unmodifiable(_upsertById(_state.subscriptions, plan, (s) => s.id))),
      );

  /// Flushes queued personal mutations in FIFO order against [BackendGateway].
  Future<void> flushPendingSync() async {
    final uid = _cloudUid;
    if (_flushing || uid == null) return;
    _flushing = true;
    final queue = List<PendingMutation>.from(await _store.loadQueue(_state.scope));
    if (queue.isEmpty) { _flushing = false; return; }
    _state = _state.copyWith(isSyncing: true, clearError: true);
    _notify();
    final remaining = <PendingMutation>[];
    String? error;
    for (var i = 0; i < queue.length; i++) {
      try {
        await _executeMutation(uid, queue[i]);
      } on BackendException catch (e) {
        error = e.message;
        remaining.addAll(queue.sublist(i));
        break;
      } catch (_) {
        error = 'Changes are saved on this device and will sync later.';
        remaining.addAll(queue.sublist(i));
        break;
      }
    }
    await _store.saveQueue(_state.scope, remaining);
    _state = _state.copyWith(isSyncing: false, pendingSyncCount: remaining.length, syncError: error, clearError: error == null);
    _flushing = false;
    _notify();
  }

  Future<void> _executeMutation(String uid, PendingMutation m) async {
    final p = m.payload;
    switch (m.kind) {
      case 'journalBatch':
        final rawRollup = p['rollupDelta'];
        await _gateway.commitJournalBatch(
          uid: uid, entry: JournalEntry.fromJson(Map<String, Object?>.from(p['entry'] as Map)),
          accountDeltasMinor: (p['accountDeltasMinor'] as Map? ?? const {}).map((k, v) => MapEntry(k.toString(), (v as num).round())),
          rollupDelta: rawRollup is Map ? MonthlyRollup.fromJson(Map<String, Object?>.from(rawRollup)) : null,
          voidEntryId: p['voidEntryId']?.toString(),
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

  Future<String> exportJson() async => _store.exportJson(await _combinedSnapshot());
  Future<String> exportCsv() async => _store.exportCsv(await _combinedSnapshot());

  Future<void> _upsertItem(Object _, String kind, String id, Map<String, Object?> payload, void Function() apply) async {
    apply();
    await _persistSnapshot();
    await _enqueueAndFlush(kind, payload, mutationId: id);
    _notify();
  }

  Future<PersonalSnapshot> _combinedSnapshot() async {
    final existing = await _store.loadSnapshot(_state.scope);
    return PersonalSnapshot(
      accounts: _state.accounts, counterparties: existing?.counterparties ?? const [],
      entries: _state.entries, budgets: _state.budgets, subscriptions: _state.subscriptions,
      groups: existing?.groups ?? const [], rollups: _state.rollups, currency: _state.currency,
      monthStartDay: _state.monthStartDay, weekStartDay: _state.weekStartDay,
      onboardingCompleted: _state.onboardingCompleted,
    );
  }

  Future<void> _persistSnapshot() async => _store.saveSnapshot(_state.scope, await _combinedSnapshot());

  Future<void> _enqueueAndFlush(String kind, Map<String, Object?> payload, {String? mutationId}) async {
    await _store.enqueue(_state.scope, PendingMutation(
      id: mutationId ?? _newId(kind), kind: kind, payload: payload, createdAt: DateTime.now().toUtc(),
    ));
    final queue = await _store.loadQueue(_state.scope);
    _state = _state.copyWith(pendingSyncCount: queue.length);
    if (_cloudUid != null) await flushPendingSync();
  }

  LedgerAccount? _accountById(String id) {
    for (final a in _state.accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  MonthlyRollup? _rollupDeltaFor(JournalEntry entry) {
    var inc = 0, exp = 0;
    final cats = <String, int>{};
    for (final p in entry.postings) {
      if (p.accountClass == AccountClass.expense) {
        exp += p.baseAmountMinor;
        cats.update(entry.category, (v) => v + p.baseAmountMinor, ifAbsent: () => p.baseAmountMinor);
      } else if (p.accountClass == AccountClass.income) {
        inc += -p.baseAmountMinor;
      }
    }
    if (inc == 0 && exp == 0) return null;
    final at = entry.occurredAt.toUtc();
    return MonthlyRollup(
      monthKey: '${at.year.toString().padLeft(4, '0')}-${at.month.toString().padLeft(2, '0')}',
      incomeMinor: inc, expenseMinor: exp, byCategoryMinor: cats, entryCount: entry.isReversal ? -1 : 1,
    );
  }

  void _notify() { if (!_disposed) notifyListeners(); }

  @override
  void dispose() { _disposed = true; super.dispose(); }
}

List<T> _upsertById<T>(List<T> items, T item, String Function(T) idOf) {
  final id = idOf(item);
  final idx = items.indexWhere((x) => idOf(x) == id);
  if (idx == -1) return [...items, item];
  return List<T>.from(items)..[idx] = item;
}

String _newId(String prefix) {
  final r = Random.secure();
  return '${prefix}_${List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join()}';
}
