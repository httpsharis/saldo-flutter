/// Modular 1-on-1 tabs, Splitwise groups, and live multi-user sync controller.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/backend_gateway.dart';
import '../data/local_store.dart';
import '../domain/accounting_engine.dart';
import '../domain/models.dart';
import '../domain/split_engine.dart';
import 'ledger_controller.dart';

/// Immutable snapshot of people tabs, local groups, and live shared streams.
class PeopleState {
  const PeopleState({
    this.scope = 'offline', this.contacts = const [], this.groups = const [],
    this.tabEntries = const [], this.groupEntries = const [],
    this.sharedTabs = const [], this.sharedGroups = const [],
    this.sharedEntriesByKey = const {}, this.lastError,
  });

  final String scope;
  final List<Counterparty> contacts;
  final List<SharedGroup> groups;
  final List<JournalEntry> tabEntries, groupEntries;
  final List<SharedRecord> sharedTabs, sharedGroups;
  final Map<String, List<JournalEntry>> sharedEntriesByKey;
  final String? lastError;

  PeopleState copyWith({
    String? scope, List<Counterparty>? contacts, List<SharedGroup>? groups,
    List<JournalEntry>? tabEntries, List<JournalEntry>? groupEntries,
    List<SharedRecord>? sharedTabs, List<SharedRecord>? sharedGroups,
    Map<String, List<JournalEntry>>? sharedEntriesByKey,
    String? lastError, bool clearError = false,
  }) => PeopleState(
        scope: scope ?? this.scope, contacts: contacts ?? this.contacts,
        groups: groups ?? this.groups, tabEntries: tabEntries ?? this.tabEntries,
        groupEntries: groupEntries ?? this.groupEntries,
        sharedTabs: sharedTabs ?? this.sharedTabs, sharedGroups: sharedGroups ?? this.sharedGroups,
        sharedEntriesByKey: sharedEntriesByKey ?? this.sharedEntriesByKey,
        lastError: clearError ? null : (lastError ?? this.lastError),
      );
}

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
  bool _disposed = false;

  PeopleState get state => _state;

  int tabBalanceMinor(String contactId) =>
      _state.contacts.where((c) => c.id == contactId).fold(0, (_, c) => c.balanceMinor);

  int get totalReceivablesMinor =>
      _state.contacts.where((c) => c.balanceMinor > 0).fold(0, (s, c) => s + c.balanceMinor);

  int get totalPayablesMinor =>
      _state.contacts.where((c) => c.balanceMinor < 0).fold(0, (s, c) => s - c.balanceMinor);

  int get netPeopleBalanceMinor => totalReceivablesMinor - totalPayablesMinor;

  Future<void> hydrate(String scope, {PersonalSnapshot? snapshotOverride}) async {
    final snap = snapshotOverride ?? await _store.loadSnapshot(scope) ?? const PersonalSnapshot.empty();
    _state = _state.copyWith(
      scope: scope, contacts: List.unmodifiable(snap.counterparties),
      groups: List.unmodifiable(snap.groups),
      tabEntries: List.unmodifiable(snap.entries.where((e) => e.sharedTabId != null && e.groupId == null).toList()),
      groupEntries: List.unmodifiable(snap.entries.where((e) => e.groupId != null).toList()),
    );
    _notify();
  }

  Future<Counterparty> addContact({String? id, required String name, String currency = 'PKR', String note = ''}) async {
    final contact = Counterparty(
      id: id ?? _newPeopleId('cp'), name: name.trim(),
      currency: currency.trim().toUpperCase(), note: note.trim(),
    );
    _state = _state.copyWith(contacts: List.unmodifiable(_upsert(_state.contacts, contact, (c) => c.id)));
    await _persistSlice();
    await _enqueueContact(contact);
    _notify();
    return contact;
  }

  /// Records a 1-on-1 tab charge (`walletId == null` keeps personal wallets untouched).
  Future<JournalEntry> recordTabCharge({
    required String counterpartyId, required int amountMinor, required bool youPaid,
    String memo = '', String? currency, String? walletId, DateTime? occurredAt,
  }) => _recordTabEvent(
        counterpartyId: counterpartyId, deltaMinor: youPaid ? amountMinor : -amountMinor, walletId: walletId,
        entry: AccountingEngine.buildDirectTabCharge(
          id: _newPeopleId('tab'), counterpartyId: counterpartyId, amountMinor: amountMinor,
          youPaid: youPaid, countAsExpense: false, occurredAt: (occurredAt ?? DateTime.now()).toUtc(),
          currency: currency ?? _contactById(counterpartyId)?.currency ?? _ledger.state.currency,
          memo: memo, walletId: walletId, sharedTabId: counterpartyId, createdByUid: _gateway.currentSession?.uid,
        ),
      );

  /// Settles part or all of a 1-on-1 tab (`walletId == null` keeps personal wallets untouched).
  Future<JournalEntry> recordSettlement({
    required String counterpartyId, required int amountMinor, required bool youPaidThem,
    String memo = '', String? currency, String? walletId, DateTime? occurredAt,
  }) => _recordTabEvent(
        counterpartyId: counterpartyId, deltaMinor: youPaidThem ? amountMinor : -amountMinor, walletId: walletId,
        entry: AccountingEngine.buildSettlement(
          id: _newPeopleId('set'), counterpartyId: counterpartyId, amountMinor: amountMinor,
          youPaidThem: youPaidThem, occurredAt: (occurredAt ?? DateTime.now()).toUtc(),
          currency: currency ?? _contactById(counterpartyId)?.currency ?? _ledger.state.currency,
          memo: memo, walletId: walletId, sharedTabId: counterpartyId, createdByUid: _gateway.currentSession?.uid,
        ),
      );

  Future<JournalEntry> _recordTabEvent({
    required String counterpartyId, required int deltaMinor,
    required JournalEntry entry, String? walletId,
  }) async {
    final existing = _contactById(counterpartyId) ?? Counterparty(id: counterpartyId, name: counterpartyId, currency: _ledger.state.currency);
    final updated = existing.copyWith(balanceMinor: existing.balanceMinor + deltaMinor);
    _state = _state.copyWith(
      contacts: List.unmodifiable(_upsert(_state.contacts, updated, (c) => c.id)),
      tabEntries: List.unmodifiable([..._state.tabEntries, entry]),
    );
    await _enqueueContact(updated);
    if (walletId != null && walletId.isNotEmpty) {
      await _ledger.commitEntry(entry);
    } else {
      await _persistSlice();
    }
    _notify();
    return entry;
  }

  Future<SharedGroup> createLocalGroup({
    String? id, required String name, required List<String> memberIds,
    Map<String, String> memberNames = const {}, String currency = 'PKR',
  }) async {
    final group = SharedGroup(
      id: id ?? _newPeopleId('grp'), name: name.trim(),
      memberIds: memberIds, memberNames: memberNames, currency: currency.trim().toUpperCase(),
    );
    _state = _state.copyWith(groups: List.unmodifiable(_upsert(_state.groups, group, (g) => g.id)));
    await _persistSlice();
    await _store.enqueue(_state.scope, PendingMutation(
      id: 'grp_${group.id}', kind: 'upsertGroup', payload: group.toJson(), createdAt: DateTime.now().toUtc(),
    ));
    _notify();
    return group;
  }

  /// Adds a balanced group bill; personal wallets change only if [walletId] is set.
  Future<JournalEntry> addGroupBill({
    required String groupId, required String selfId, required String paidByMemberId,
    required int totalMinor, required String currency, required String category,
    required String memo, required List<String> participantIds, required SplitMode mode,
    Map<String, num> weightsOrValues = const {}, String? remainderReceiverId,
    String? walletId, DateTime? occurredAt,
  }) async {
    final at = (occurredAt ?? DateTime.now()).toUtc();
    final shares = SplitEngine.allocate(
      totalMinor: totalMinor, participantIds: participantIds, mode: mode,
      weightsOrValues: weightsOrValues, remainderReceiverId: remainderReceiverId,
    );
    // Group-level zero-sum posting keeps member math valid even for third-party bills.
    final nets = <String, int>{paidByMemberId: totalMinor};
    for (final s in shares.entries) {
      nets.update(s.key, (v) => v - s.value, ifAbsent: () => -s.value);
    }
    final postings = [
      for (final e in nets.entries)
        if (e.value != 0)
          Posting(
            accountId: AccountingEngine.personAccountId(e.key), accountClass: AccountClass.counterparty,
            amountMinor: e.value, currency: currency.trim().toUpperCase(), counterpartyId: e.key,
          ),
    ];
    final groupEntry = JournalEntry(
      id: _newPeopleId('gbill'), occurredAt: at, memo: memo, category: category,
      postings: postings, groupId: groupId, createdByUid: _gateway.currentSession?.uid,
    );
    if (postings.length >= 2) AccountingEngine.assertBalanced(postings);
    _state = _state.copyWith(groupEntries: List.unmodifiable([..._state.groupEntries, groupEntry]));
    await _persistSlice();
    if (walletId != null && walletId.isNotEmpty && paidByMemberId == selfId) {
      await _ledger.commitEntry(SplitEngine.buildGroupBill(
        id: _newPeopleId('wbill'), groupId: groupId, totalMinor: totalMinor, currency: currency,
        category: category, memo: memo, occurredAt: at, selfId: selfId, paidByMemberId: paidByMemberId,
        participantIds: participantIds, mode: mode, walletId: walletId,
        weightsOrValues: weightsOrValues, remainderReceiverId: remainderReceiverId,
        createdByUid: _gateway.currentSession?.uid,
      ));
    }
    _notify();
    return groupEntry;
  }

  /// Returns zero-sum net balances (`+` receives, `-` owes) for [groupId].
  Map<String, int> groupNetBalancesMinor(String groupId) {
    final raw = AccountingEngine.recomputeBalancesMinor(_state.groupEntries.where((e) => e.groupId == groupId));
    return {
      for (final e in raw.entries)
        if (e.key.startsWith('person:') && e.value != 0) e.key.substring('person:'.length): e.value,
    };
  }

  /// Computes minimal settlement transfers for [groupId] via [SplitEngine].
  List<SettlementTransfer> simplifiedDebtsForGroup(String groupId) {
    final nets = groupNetBalancesMinor(groupId);
    return nets.isEmpty ? const [] : SplitEngine.simplifyDebts(nets);
  }

  Future<void> bindCloudUser(String uid) async {
    await unbindCloudUser();
    _tabsSub = _gateway.watchSharedTabs(uid).listen((tabs) => _onSharedListUpdate('tab', tabs), onError: _setError);
    _groupsSub = _gateway.watchSharedGroups(uid).listen((groups) => _onSharedListUpdate('group', groups), onError: _setError);
  }

  Future<void> unbindCloudUser() async {
    await _tabsSub?.cancel();
    await _groupsSub?.cancel();
    _tabsSub = null;
    _groupsSub = null;
    for (final sub in _entrySubs.values) {
      await sub.cancel();
    }
    _entrySubs.clear();
  }

  Future<SharedRecord> createLiveSharedTab({required String name, required String currency}) =>
      _gateway.createSharedTab(name: name, currency: currency);
  Future<SharedRecord> createLiveSharedGroup({required String name, required String currency}) =>
      _gateway.createSharedGroup(name: name, currency: currency);
  Future<InviteRecord> createInvite({required String kind, required String targetId}) =>
      _gateway.createInvite(kind: kind, targetId: targetId);

  Future<SharedRecord> acceptInvite(String code) async {
    final rec = await _gateway.acceptInvite(code);
    _subscribeEntries(rec.kind, rec.id);
    _state = rec.kind == 'tab'
        ? _state.copyWith(sharedTabs: List.unmodifiable(_upsert(_state.sharedTabs, rec, (r) => r.id)))
        : _state.copyWith(sharedGroups: List.unmodifiable(_upsert(_state.sharedGroups, rec, (r) => r.id)));
    _notify();
    return rec;
  }

  Future<void> appendLiveSharedEntry({
    required String kind, required String targetId, required JournalEntry entry,
  }) async {
    final key = '$kind:$targetId';
    final merged = LocalStore.mergeSharedEntries(_state.sharedEntriesByKey[key] ?? const [], [entry]);
    _state = _state.copyWith(sharedEntriesByKey: Map.unmodifiable({..._state.sharedEntriesByKey, key: merged}));
    await _store.saveSharedEntries(_state.scope, kind, targetId, merged);
    _notify();
    try {
      await _gateway.appendSharedEntry(kind: kind, targetId: targetId, entry: entry);
    } on BackendException catch (e) {
      _setError(e);
    }
  }

  void _onSharedListUpdate(String kind, List<SharedRecord> records) {
    _state = kind == 'tab'
        ? _state.copyWith(sharedTabs: List.unmodifiable(records))
        : _state.copyWith(sharedGroups: List.unmodifiable(records));
    for (final rec in records) {
      _subscribeEntries(kind, rec.id);
    }
    _notify();
  }

  void _subscribeEntries(String kind, String targetId) {
    final key = '$kind:$targetId';
    if (_entrySubs.containsKey(key)) return;
    _entrySubs[key] = _gateway.watchSharedEntries(kind: kind, targetId: targetId).listen((remote) async {
      final local = _state.sharedEntriesByKey[key] ?? await _store.loadSharedEntries(_state.scope, kind, targetId);
      final merged = LocalStore.mergeSharedEntries(local, remote);
      _state = _state.copyWith(sharedEntriesByKey: Map.unmodifiable({..._state.sharedEntriesByKey, key: merged}));
      await _store.saveSharedEntries(_state.scope, kind, targetId, merged);
      _notify();
    }, onError: _setError);
  }

  void _setError(Object error) { _state = _state.copyWith(lastError: error.toString()); _notify(); }

  Counterparty? _contactById(String id) {
    for (final c in _state.contacts) { if (c.id == id) return c; }
    return null;
  }

  Future<void> _enqueueContact(Counterparty c) => _store.enqueue(_state.scope, PendingMutation(
        id: 'cp_${c.id}', kind: 'upsertContact', payload: c.toJson(), createdAt: DateTime.now().toUtc(),
      ));

  Future<void> _persistSlice() async {
    final existing = await _store.loadSnapshot(_state.scope) ?? const PersonalSnapshot.empty();
    final byId = <String, JournalEntry>{
      for (final e in existing.entries) e.id: e,
      for (final e in [..._state.tabEntries, ..._state.groupEntries]) e.id: e,
    };
    await _store.saveSnapshot(_state.scope, existing.copyWith(
      counterparties: _state.contacts, groups: _state.groups, entries: byId.values.toList(),
    ));
  }

  void _notify() { if (!_disposed) notifyListeners(); }

  @override
  void dispose() { _disposed = true; unawaited(unbindCloudUser()); super.dispose(); }
}

List<T> _upsert<T>(List<T> items, T item, String Function(T) idOf) {
  final id = idOf(item);
  final idx = items.indexWhere((x) => idOf(x) == id);
  if (idx == -1) return [...items, item];
  return List<T>.from(items)..[idx] = item;
}

String _newPeopleId(String prefix) {
  final r = Random.secure();
  return '${prefix}_${List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join()}';
}
