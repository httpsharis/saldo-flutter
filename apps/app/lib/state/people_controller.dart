/// Modular 1-on-1 tabs, Splitwise groups, and live multi-user sync controller.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/backend_gateway.dart';
import '../data/local_store.dart';
import '../domain/accounting_engine.dart';
import '../domain/models.dart';
import '../domain/split_engine.dart';
import 'ledger_controller.dart';
import 'state_models.dart';

export 'state_models.dart' show PeopleState;

/// Manages 1-on-1 tabs, Splitwise groups, and real-time shared Firestore streams.
/// Entries omit `walletId` by default so personal wallet cash stays isolated.
class PeopleController extends ChangeNotifier {
  PeopleController({required this._gateway, required this._store, required this._ledger});

  final BackendGateway _gateway;
  final LocalStore _store;
  final LedgerController _ledger;

  PeopleState _state = const PeopleState();
  StreamSubscription<List<SharedRecord>>? _tabsSub, _groupsSub;
  final Map<String, StreamSubscription<List<JournalEntry>>> _entrySubs = {};
  int _scopeGen = 0;
  bool _disposed = false;

  PeopleState get state => _state;
  int tabBalanceMinor(String contactId) => _state.contacts.where((c) => c.id == contactId).fold(0, (_, c) => c.balanceMinor);
  int get totalReceivablesMinor => _state.contacts.where((c) => c.balanceMinor > 0).fold(0, (s, c) => s + c.balanceMinor);
  int get totalPayablesMinor => _state.contacts.where((c) => c.balanceMinor < 0).fold(0, (s, c) => s - c.balanceMinor);
  int get netPeopleBalanceMinor => totalReceivablesMinor - totalPayablesMinor;

  /// Clears in-memory people/shared state and unsubscribes live streams.
  Future<void> reset() async { _scopeGen += 1; await _cancelStreams(); _state = const PeopleState(); _notify(); }

  Future<void> hydrate(String scope, {PersonalSnapshot? snapshotOverride}) async {
    final gen = ++_scopeGen, scopeChanged = scope != _state.scope;
    if (scopeChanged) await _cancelStreams();
    final snap = snapshotOverride ?? await _store.loadSnapshot(scope) ?? const PersonalSnapshot.empty();
    if (gen != _scopeGen || _disposed) return;
    _state = PeopleState(
      scope: scope, contacts: List.unmodifiable(snap.counterparties), groups: List.unmodifiable(snap.groups),
      tabEntries: List.unmodifiable(snap.entries.where((e) => e.sharedTabId != null && e.groupId == null).toList()),
      groupEntries: List.unmodifiable(snap.entries.where((e) => e.groupId != null).toList()),
      sharedTabs: scopeChanged ? const [] : _state.sharedTabs,
      sharedGroups: scopeChanged ? const [] : _state.sharedGroups,
      sharedEntriesByKey: scopeChanged ? const {} : _state.sharedEntriesByKey,
    );
    _notify();
  }

  Future<Counterparty> addContact({String? id, required String name, String currency = 'PKR', String note = ''}) async {
    final gen = _scopeGen, scope = _state.scope;
    final contact = Counterparty(id: id ?? newScopedId('cp'), name: name.trim(), currency: currency.trim().toUpperCase(), note: note.trim());
    _state = _state.copyWith(contacts: List.unmodifiable(upsertById(_state.contacts, contact, (c) => c.id)));
    await _persistSlice(scope, gen);
    await _store.enqueue(scope, PendingMutation(id: 'cp_${contact.id}', kind: 'upsertContact', payload: contact.toJson(), createdAt: DateTime.now().toUtc()));
    await _ledger.refreshPendingCount();
    if (gen == _scopeGen) _notify();
    return contact;
  }

  Future<JournalEntry> recordTabCharge({
    required String counterpartyId, required int amountMinor, required bool youPaid,
    String memo = '', String? currency, String? walletId, DateTime? occurredAt,
  }) => _recordTabEvent(
        counterpartyId: counterpartyId, deltaMinor: youPaid ? amountMinor : -amountMinor, walletId: walletId,
        entry: AccountingEngine.buildDirectTabCharge(
          id: newScopedId('tab'), counterpartyId: counterpartyId, amountMinor: amountMinor,
          youPaid: youPaid, countAsExpense: false, occurredAt: (occurredAt ?? DateTime.now()).toUtc(),
          currency: currency ?? _contactById(counterpartyId)?.currency ?? _ledger.state.currency,
          memo: memo, walletId: walletId, sharedTabId: counterpartyId, createdByUid: _gateway.currentSession?.uid,
        ),
      );

  Future<JournalEntry> recordSettlement({
    required String counterpartyId, required int amountMinor, required bool youPaidThem,
    String memo = '', String? currency, String? walletId, DateTime? occurredAt,
  }) => _recordTabEvent(
        counterpartyId: counterpartyId, deltaMinor: youPaidThem ? amountMinor : -amountMinor, walletId: walletId,
        entry: AccountingEngine.buildSettlement(
          id: newScopedId('set'), counterpartyId: counterpartyId, amountMinor: amountMinor,
          youPaidThem: youPaidThem, occurredAt: (occurredAt ?? DateTime.now()).toUtc(),
          currency: currency ?? _contactById(counterpartyId)?.currency ?? _ledger.state.currency,
          memo: memo, walletId: walletId, sharedTabId: counterpartyId, createdByUid: _gateway.currentSession?.uid,
        ),
      );

  Future<JournalEntry> _recordTabEvent({
    required String counterpartyId, required int deltaMinor, required JournalEntry entry, String? walletId,
  }) async {
    final gen = _scopeGen, scope = _state.scope;
    final existing = _contactById(counterpartyId) ?? Counterparty(id: counterpartyId, name: counterpartyId, currency: _ledger.state.currency);
    final updated = existing.copyWith(balanceMinor: existing.balanceMinor + deltaMinor);
    _state = _state.copyWith(
      contacts: List.unmodifiable(upsertById(_state.contacts, updated, (c) => c.id)),
      tabEntries: List.unmodifiable([..._state.tabEntries, entry]),
    );
    await _persistSlice(scope, gen);
    if (walletId != null && walletId.isNotEmpty) {
      await _ledger.commitEntry(entry, counterpartyDeltasMinor: {counterpartyId: deltaMinor});
    } else {
      await _enqueueJournal(scope, entry, counterpartyDeltas: {counterpartyId: deltaMinor});
    }
    if (gen == _scopeGen) _notify();
    return entry;
  }

  Future<SharedGroup> createLocalGroup({
    String? id, required String name, required List<String> memberIds,
    Map<String, String> memberNames = const {}, String currency = 'PKR',
  }) async {
    final gen = _scopeGen, scope = _state.scope;
    final group = SharedGroup(id: id ?? newScopedId('grp'), name: name.trim(), memberIds: memberIds, memberNames: memberNames, currency: currency.trim().toUpperCase());
    _state = _state.copyWith(groups: List.unmodifiable(upsertById(_state.groups, group, (g) => g.id)));
    await _persistSlice(scope, gen);
    await _store.enqueue(scope, PendingMutation(id: 'grp_${group.id}', kind: 'upsertGroup', payload: group.toJson(), createdAt: DateTime.now().toUtc()));
    await _ledger.refreshPendingCount();
    if (gen == _scopeGen) _notify();
    return group;
  }

  /// Adds one canonical balanced group bill; wallets change only when [walletId] is set.
  Future<JournalEntry> addGroupBill({
    required String groupId, required String selfId, required String paidByMemberId,
    required int totalMinor, required String currency, required String category,
    required String memo, required List<String> participantIds, required SplitMode mode,
    Map<String, num> weightsOrValues = const {}, String? remainderReceiverId,
    String? walletId, DateTime? occurredAt,
  }) async {
    final gen = _scopeGen, scope = _state.scope, at = (occurredAt ?? DateTime.now()).toUtc();
    final hasWallet = walletId != null && walletId.isNotEmpty && paidByMemberId == selfId;
    final JournalEntry entry;
    if (hasWallet) {
      entry = SplitEngine.buildGroupBill(
        id: newScopedId('gbill'), groupId: groupId, totalMinor: totalMinor, currency: currency,
        category: category, memo: memo, occurredAt: at, selfId: selfId, paidByMemberId: paidByMemberId,
        participantIds: participantIds, mode: mode, walletId: walletId,
        weightsOrValues: weightsOrValues, remainderReceiverId: remainderReceiverId,
        createdByUid: _gateway.currentSession?.uid,
      );
    } else {
      final shares = SplitEngine.allocate(totalMinor: totalMinor, participantIds: participantIds, mode: mode, weightsOrValues: weightsOrValues, remainderReceiverId: remainderReceiverId);
      final nets = <String, int>{paidByMemberId: totalMinor};
      for (final s in shares.entries) { nets.update(s.key, (v) => v - s.value, ifAbsent: () => -s.value); }
      final postings = [
        for (final e in nets.entries)
          if (e.value != 0)
            Posting(accountId: AccountingEngine.personAccountId(e.key), accountClass: AccountClass.counterparty, amountMinor: e.value, currency: currency.trim().toUpperCase(), counterpartyId: e.key),
      ];
      if (postings.length >= 2) AccountingEngine.assertBalanced(postings);
      entry = JournalEntry(id: newScopedId('gbill'), occurredAt: at, memo: memo, category: category, postings: postings, groupId: groupId, createdByUid: _gateway.currentSession?.uid);
    }
    _state = _state.copyWith(groupEntries: List.unmodifiable([..._state.groupEntries, entry]));
    await _persistSlice(scope, gen);
    if (hasWallet) {
      await _ledger.commitEntry(entry);
    } else if (entry.postings.length >= 2) {
      await _enqueueJournal(scope, entry);
    }
    if (gen == _scopeGen) _notify();
    return entry;
  }

  /// Voids a tab or group entry cleanly across PeopleController and LedgerController.
  Future<JournalEntry> voidPeopleEntry(String entryId) async {
    final gen = _scopeGen, scope = _state.scope;
    final original = _state.tabEntries.where((e) => e.id == entryId).firstOrNull ?? _state.groupEntries.where((e) => e.id == entryId).firstOrNull ?? _ledger.state.entries.where((e) => e.id == entryId).firstOrNull;
    if (original == null) throw StateError('Entry not found.');
    final reversal = AccountingEngine.buildReversal(id: newScopedId('rev'), original: original, occurredAt: DateTime.now().toUtc(), createdByUid: _gateway.currentSession?.uid);
    final isTab = original.sharedTabId != null && original.groupId == null, isGroup = original.groupId != null;
    final deltas = <String, int>{};
    if (isTab) {
      for (final p in reversal.postings.where((p) => p.accountClass == AccountClass.counterparty)) {
        final cpId = p.counterpartyId ?? p.accountId.replaceFirst('person:', '');
        deltas.update(cpId, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor);
      }
    }
    _state = _state.copyWith(
      contacts: List.unmodifiable(deltas.isEmpty ? _state.contacts : _state.contacts.map((c) => deltas.containsKey(c.id) ? c.copyWith(balanceMinor: c.balanceMinor + deltas[c.id]!) : c).toList()),
      tabEntries: List.unmodifiable(isTab ? [..._state.tabEntries.map((e) => e.id == original.id ? e.copyWith(status: EntryStatus.voided) : e), reversal] : _state.tabEntries),
      groupEntries: List.unmodifiable(isGroup ? [..._state.groupEntries.map((e) => e.id == original.id ? e.copyWith(status: EntryStatus.voided) : e), reversal] : _state.groupEntries),
    );
    await _persistSlice(scope, gen);
    if (_ledger.state.entries.any((e) => e.id == original.id)) {
      await _ledger.commitEntry(reversal, voidEntryId: original.id, counterpartyDeltasMinor: deltas, rollupOccurredAtOverride: original.occurredAt);
    } else { await _enqueueJournal(scope, reversal, counterpartyDeltas: deltas, voidEntryId: original.id); }
    if (gen == _scopeGen) _notify();
    return reversal;
  }

  /// Returns zero-sum net balances (`+` receives, `-` owes) for [groupId].
  Map<String, int> groupNetBalancesMinor(String groupId, {String selfId = 'self'}) {
    final groupList = _state.groupEntries.where((e) => e.groupId == groupId).toList();
    final reversedIds = {for (final e in [...groupList, ..._ledger.state.entries]) if (e.isReversal) e.reversesEntryId!};
    final ledgerVoided = {for (final e in _ledger.state.entries) if (e.status == EntryStatus.voided) e.id};
    final nets = <String, int>{};
    for (final entry in groupList) {
      if (entry.status == EntryStatus.voided || entry.isReversal || reversedIds.contains(entry.id) || ledgerVoided.contains(entry.id)) continue;
      final isWalletBill = entry.postings.any((p) => p.accountClass != AccountClass.counterparty);
      for (final p in entry.postings) {
        if (p.accountClass != AccountClass.counterparty) continue;
        final id = p.counterpartyId ?? p.accountId.replaceFirst('person:', '');
        if (isWalletBill) { nets.update(id, (v) => v - p.amountMinor, ifAbsent: () => -p.amountMinor); nets.update(selfId, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor); }
        else { nets.update(id, (v) => v + p.amountMinor, ifAbsent: () => p.amountMinor); }
      }
    }
    return {for (final e in nets.entries) if (e.value != 0) e.key: e.value};
  }

  List<SettlementTransfer> simplifiedDebtsForGroup(String groupId, {String selfId = 'self'}) {
    final nets = groupNetBalancesMinor(groupId, selfId: selfId);
    return nets.isEmpty ? const [] : SplitEngine.simplifyDebts(nets);
  }

  Future<void> bindCloudUser(String uid) async {
    final gen = ++_scopeGen;
    await _cancelStreams();
    if (gen != _scopeGen || _disposed) return;
    _tabsSub = _gateway.watchSharedTabs(uid).listen((tabs) => _onSharedListUpdate('tab', tabs, gen), onError: (Object e) => _setError(e, gen));
    _groupsSub = _gateway.watchSharedGroups(uid).listen((groups) => _onSharedListUpdate('group', groups, gen), onError: (Object e) => _setError(e, gen));
  }

  Future<void> unbindCloudUser() async { _scopeGen += 1; await _cancelStreams(); }
  Future<void> _cancelStreams() async {
    await _tabsSub?.cancel(); await _groupsSub?.cancel();
    _tabsSub = null; _groupsSub = null;
    for (final sub in _entrySubs.values) { await sub.cancel(); }
    _entrySubs.clear();
  }

  Future<SharedRecord> createLiveSharedTab({required String name, required String currency}) => _gateway.createSharedTab(name: name, currency: currency);
  Future<SharedRecord> createLiveSharedGroup({required String name, required String currency}) => _gateway.createSharedGroup(name: name, currency: currency);
  Future<InviteRecord> createInvite({required String kind, required String targetId}) => _gateway.createInvite(kind: kind, targetId: targetId);

  Future<SharedRecord> acceptInvite(String code) async {
    final gen = _scopeGen;
    final rec = await _gateway.acceptInvite(code);
    if (gen != _scopeGen || _disposed) return rec;
    _subscribeEntries(rec.kind, rec.id, gen);
    _state = rec.kind == 'tab'
        ? _state.copyWith(sharedTabs: List.unmodifiable(upsertById(_state.sharedTabs, rec, (r) => r.id)))
        : _state.copyWith(sharedGroups: List.unmodifiable(upsertById(_state.sharedGroups, rec, (r) => r.id)));
    _notify();
    return rec;
  }

  Future<void> appendLiveSharedEntry({required String kind, required String targetId, required JournalEntry entry}) async {
    final gen = _scopeGen, scope = _state.scope, key = '$kind:$targetId';
    final merged = LocalStore.mergeSharedEntries(_state.sharedEntriesByKey[key] ?? const [], [entry]);
    _state = _state.copyWith(sharedEntriesByKey: Map.unmodifiable({..._state.sharedEntriesByKey, key: merged}));
    await _store.saveSharedEntries(scope, kind, targetId, merged);
    if (gen == _scopeGen) _notify();
    try {
      await _gateway.appendSharedEntry(kind: kind, targetId: targetId, entry: entry);
    } on BackendException catch (e) {
      await _store.enqueue(scope, PendingMutation(
        id: 'shared_${kind}_${targetId}_${entry.id}', kind: 'appendSharedEntry',
        payload: {'kind': kind, 'targetId': targetId, 'entry': entry.toJson()}, createdAt: DateTime.now().toUtc(),
      ));
      await _ledger.refreshPendingCount();
      _setError(e, gen);
    }
  }

  void _onSharedListUpdate(String kind, List<SharedRecord> records, int gen) {
    if (gen != _scopeGen || _disposed) return;
    _state = kind == 'tab' ? _state.copyWith(sharedTabs: List.unmodifiable(records)) : _state.copyWith(sharedGroups: List.unmodifiable(records));
    for (final rec in records) { _subscribeEntries(kind, rec.id, gen); }
    _notify();
  }

  void _subscribeEntries(String kind, String targetId, int gen) {
    final key = '$kind:$targetId';
    if (_entrySubs.containsKey(key)) return;
    final scope = _state.scope;
    _entrySubs[key] = _gateway.watchSharedEntries(kind: kind, targetId: targetId).listen((remote) async {
      final disk = await _store.loadSharedEntries(scope, kind, targetId);
      if (gen != _scopeGen || _disposed) return;
      // Re-read in-memory optimistic entries after await so none are dropped.
      final current = _state.sharedEntriesByKey[key] ?? const [];
      final merged = LocalStore.mergeSharedEntries([...disk, ...current], remote);
      _state = _state.copyWith(sharedEntriesByKey: Map.unmodifiable({..._state.sharedEntriesByKey, key: merged}));
      await _store.saveSharedEntries(scope, kind, targetId, merged);
      if (gen == _scopeGen) _notify();
    }, onError: (Object e) => _setError(e, gen));
  }

  void _setError(Object error, int gen) { if (gen == _scopeGen && !_disposed) { _state = _state.copyWith(lastError: error.toString()); _notify(); } }
  Counterparty? _contactById(String id) { for (final c in _state.contacts) { if (c.id == id) return c; } return null; }

  Future<void> _enqueueJournal(String scope, JournalEntry entry, {Map<String, int> counterpartyDeltas = const {}, String? voidEntryId}) async {
    await _store.enqueue(scope, PendingMutation(
      id: 'journal_${entry.id}', kind: 'journalBatch',
      payload: {'entry': entry.toJson(), 'accountDeltasMinor': const <String, int>{}, 'counterpartyDeltasMinor': counterpartyDeltas, 'rollupDelta': null, 'voidEntryId': ?voidEntryId},
      createdAt: DateTime.now().toUtc(),
    ));
    await _ledger.refreshPendingCount();
  }

  Future<void> _persistSlice(String scope, int gen) async {
    if (gen != _scopeGen || _disposed) return;
    final s = _state;
    await _store.updateSnapshot(scope, (cur) => cur.copyWith(
      counterparties: s.contacts, groups: s.groups,
      entries: {for (final e in cur.entries) e.id: e, for (final e in [...s.tabEntries, ...s.groupEntries]) e.id: e}.values.toList(),
    ));
  }

  void _notify() { if (!_disposed) notifyListeners(); }
  @override
  void dispose() { _disposed = true; unawaited(unbindCloudUser()); super.dispose(); }
}
