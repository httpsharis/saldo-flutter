import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/firebase_rest_gateway.dart';
import 'package:saldo/data/local_store.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/domain/accounting_engine.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/state/ledger_controller.dart';
import 'package:saldo/state/people_controller.dart';

class _InMemorySharedGateway implements BackendGateway {
  _InMemorySharedGateway({this.session}) {
    _authController.add(session);
  }

  AuthSession? session;
  bool failWrites = false;
  int commitCalls = 0;
  final List<Map<String, Object?>> committedBatches = [];
  final Map<String, SharedRecord> tabs = {};
  final Map<String, InviteRecord> invites = {};
  final Map<String, List<JournalEntry>> sharedEntries = {};
  final _authController = StreamController<AuthSession?>.broadcast();
  final _tabsController = StreamController<List<SharedRecord>>.broadcast();
  final _entryControllers = <String, StreamController<List<JournalEntry>>>{};

  String _key(String kind, String id) => '$kind:$id';

  StreamController<List<JournalEntry>> _entriesCtrl(String kind, String id) =>
      _entryControllers.putIfAbsent(
        _key(kind, id),
        () => StreamController<List<JournalEntry>>.broadcast(),
      );

  void emitRemoteTabEntry(String kind, String targetId, JournalEntry entry) {
    final list = sharedEntries.putIfAbsent(_key(kind, targetId), () => []);
    list.add(entry);
    _entriesCtrl(kind, targetId).add(List.unmodifiable(list));
  }

  @override
  AuthSession? get currentSession => session;

  @override
  Stream<AuthSession?> get authChanges => _authController.stream;

  @override
  Future<AuthSession> signInWithEmail(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<void> sendEmailSignInLink(String email) async {}

  @override
  Future<AuthSession?> refreshSession() async => session;

  @override
  void restoreSession(AuthSession session) {
    this.session = session;
  }

  @override
  Future<void> signOut() async {
    session = null;
    _authController.add(null);
  }

  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async =>
      const PersonalSnapshot.empty();

  @override
  Future<void> commitJournalBatch({
    required String uid,
    required JournalEntry entry,
    required Map<String, int> accountDeltasMinor,
    required MonthlyRollup? rollupDelta,
    String? voidEntryId,
    Map<String, int> counterpartyDeltasMinor = const {},
  }) async {
    if (failWrites) {
      throw const BackendException('Offline right now.', isNetworkError: true);
    }
    commitCalls += 1;
    committedBatches.add({
      'uid': uid,
      'entry': entry,
      'accountDeltasMinor': accountDeltasMinor,
      'rollupDelta': rollupDelta,
      'voidEntryId': voidEntryId,
    });
  }

  @override
  Future<void> upsertAccount(String uid, LedgerAccount account) async {
    if (failWrites) throw const BackendException('Offline', isNetworkError: true);
  }

  @override
  Future<void> upsertBudget(String uid, BudgetLimit budget) async {
    if (failWrites) throw const BackendException('Offline', isNetworkError: true);
  }

  @override
  Future<void> upsertSubscription(String uid, RecurringPlan plan) async {
    if (failWrites) throw const BackendException('Offline', isNetworkError: true);
  }

  @override
  Future<void> upsertContact(String uid, Counterparty contact) async {
    if (failWrites) throw const BackendException('Offline', isNetworkError: true);
  }

  @override
  Future<void> upsertGroup(String uid, SharedGroup group) async {
    if (failWrites) throw const BackendException('Offline', isNetworkError: true);
  }

  @override
  Future<void> upsertProfile(
    String uid, {
    required String currency,
    required int monthStartDay,
    required String weekStartDay,
    required bool onboardingCompleted,
    String? displayName,
  }) async {}

  @override
  Future<SharedRecord> createSharedTab({
    required String name,
    required String currency,
    String? id,
  }) async {
    final s = session!;
    final rec = SharedRecord(
      id: id ?? 'tab-1',
      kind: 'tab',
      name: name,
      currency: currency,
      memberUids: [s.uid],
      memberNames: {s.uid: s.displayName},
      createdByUid: s.uid,
      ownerUid: s.uid,
      updatedAt: DateTime.utc(2026, 12, 26),
    );
    tabs[rec.id] = rec;
    _tabsController.add(tabs.values.toList());
    return rec;
  }

  @override
  Future<SharedRecord> createSharedGroup({
    required String name,
    required String currency,
    String? id,
  }) =>
      throw UnimplementedError();

  @override
  Future<InviteRecord> createInvite({
    required String kind,
    required String targetId,
    String? code,
  }) async {
    final s = session!;
    final invite = InviteRecord(
      code: code ?? 'INV123',
      kind: kind,
      targetId: targetId,
      createdByUid: s.uid,
      createdAt: DateTime.utc(2026, 12, 26),
    );
    invites[invite.code] = invite;
    return invite;
  }

  @override
  Future<SharedRecord> acceptInvite(String code) async {
    final s = session!;
    final invite = invites[code]!;
    final tab = tabs[invite.targetId]!;
    final joined = tab.copyWith(
      memberUids: {...tab.memberUids, s.uid}.toList(),
      memberNames: {...tab.memberNames, s.uid: s.displayName},
      lastInviteCode: code,
    );
    tabs[joined.id] = joined;
    invites[code] = invite.copyWith(claimedByUid: s.uid);
    _tabsController.add(tabs.values.where((t) => t.memberUids.contains(s.uid)).toList());
    return joined;
  }

  @override
  Stream<List<SharedRecord>> watchSharedTabs(String uid) async* {
    yield tabs.values.where((t) => t.memberUids.contains(uid)).toList();
    yield* _tabsController.stream.map(
      (all) => all.where((t) => t.memberUids.contains(uid)).toList(),
    );
  }

  @override
  Stream<List<SharedRecord>> watchSharedGroups(String uid) =>
      Stream.value(const []);

  @override
  Stream<List<JournalEntry>> watchSharedEntries({
    required String kind,
    required String targetId,
  }) async* {
    yield List.unmodifiable(sharedEntries[_key(kind, targetId)] ?? const []);
    yield* _entriesCtrl(kind, targetId).stream;
  }

  @override
  Future<void> appendSharedEntry({
    required String kind,
    required String targetId,
    required JournalEntry entry,
  }) async {
    if (failWrites) throw const BackendException('Offline', isNetworkError: true);
    final list = sharedEntries.putIfAbsent(_key(kind, targetId), () => []);
    if (list.every((e) => e.id != entry.id)) list.add(entry);
    _entriesCtrl(kind, targetId).add(List.unmodifiable(list));
  }

  @override
  void dispose() {
    unawaited(_authController.close());
    unawaited(_tabsController.close());
    for (final c in _entryControllers.values) {
      unawaited(c.close());
    }
  }
}

void main() {
  test('offline_journal_entries_queue_and_flush_atomically_on_reconnect', () async {
    final session = AuthSession(
      uid: 'uid-1',
      email: 'haris@saldo.app',
      displayName: 'Haris',
      idToken: 'tok-1',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      provider: 'email',
    );
    final gateway = _InMemorySharedGateway(session: session)..failWrites = true;
    final store = LocalStore(prefs: LocalPrefs());
    final ledger = LedgerController(gateway: gateway, store: store);
    addTearDown(() {
      gateway.dispose();
      ledger.dispose();
    });

    await ledger.hydrate('uid-1');
    await ledger.completeOnboarding(
      currency: 'PKR',
      monthStartDay: 1,
      weekStartDay: 'Monday',
      wallets: const [
        LedgerAccount(
          id: 'wallet-cash',
          name: 'Cash',
          accountClass: AccountClass.asset,
          balanceMinor: 500000,
          isPrimary: true,
        ),
      ],
    );

    final e1 = await ledger.addExpense(
      amountMinor: 45000,
      category: 'Coffee',
      memo: 'Latte',
      walletId: 'wallet-cash',
      occurredAt: DateTime.utc(2026, 12, 26, 9),
    );
    final e2 = await ledger.addExpense(
      amountMinor: 120000,
      category: 'Groceries',
      memo: 'Fruit',
      walletId: 'wallet-cash',
      occurredAt: DateTime.utc(2026, 12, 26, 12),
    );

    expect(gateway.commitCalls, 0);
    expect(ledger.state.pendingSyncCount, greaterThanOrEqualTo(2));
    expect(ledger.state.accounts.single.balanceMinor, 335000);

    // Reconnect and flush atomically.
    gateway.failWrites = false;
    await ledger.flushPendingSync();

    expect(ledger.state.pendingSyncCount, 0);
    expect(gateway.committedBatches.map((b) => (b['entry'] as JournalEntry).id), [e1.id, e2.id]);
    expect(
      gateway.committedBatches.map((b) => (b['accountDeltasMinor'] as Map)['wallet-cash']),
      [-45000, -120000],
    );
  });

  test('concurrent_offline_shared_tab_entries_merge_without_balance_loss', () {
    final t0 = DateTime.utc(2026, 12, 26, 10);
    final localOnly = AccountingEngine.buildDirectTabCharge(
      id: 'entry-ali-1',
      counterpartyId: 'uid-b',
      amountMinor: 100000,
      youPaid: true,
      countAsExpense: false,
      occurredAt: t0,
      memo: 'Chai',
      sharedTabId: 'tab-1',
      createdByUid: 'uid-a',
    );
    final remoteOnly = AccountingEngine.buildDirectTabCharge(
      id: 'entry-sara-1',
      counterpartyId: 'uid-b',
      amountMinor: 40000,
      youPaid: false,
      countAsExpense: false,
      occurredAt: t0.add(const Duration(minutes: 2)),
      memo: 'Parking',
      sharedTabId: 'tab-1',
      createdByUid: 'uid-b',
    );
    final sharedBase = AccountingEngine.buildDirectTabCharge(
      id: 'entry-base',
      counterpartyId: 'uid-b',
      amountMinor: 25000,
      youPaid: true,
      countAsExpense: false,
      occurredAt: t0.subtract(const Duration(hours: 1)),
      memo: 'Water',
      sharedTabId: 'tab-1',
      createdByUid: 'uid-a',
    );

    final merged = LocalStore.mergeSharedEntries(
      [sharedBase, localOnly],
      [sharedBase, remoteOnly],
    );

    expect(merged.map((e) => e.id).toList(), ['entry-base', 'entry-ali-1', 'entry-sara-1']);
    final balances = AccountingEngine.recomputeBalancesMinor(merged);
    // +25,000 + 100,000 - 40,000 = +85,000 (Rs 850.00 net)
    expect(balances['person:uid-b'], 85000);
  });

  test('invite_accept_joins_shared_tab_and_streams_remote_entries', () async {
    final ops = <String>[];
    var memberReadAttemptedBeforeCommit = false;
    var committed = false;

    final client = MockClient((request) async {
      final path = request.url.path;
      ops.add('${request.method} $path');

      if (path.endsWith('/invites/INV-TAB-1') && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'fields': {
              'kind': {'stringValue': 'tab'},
              'targetId': {'stringValue': 'tab-99'},
              'createdByUid': {'stringValue': 'uid-owner'},
              'claimedByUid': {'nullValue': null},
              'createdAt': {'stringValue': '2026-12-26T00:00:00.000Z'},
            },
          }),
          200,
        );
      }

      if (path.endsWith('/shared_tabs/tab-99') && request.method == 'GET') {
        if (!committed) {
          memberReadAttemptedBeforeCommit = true;
          return http.Response('{"error":{"status":"PERMISSION_DENIED"}}', 403);
        }
        return http.Response(
          jsonEncode({
            'fields': {
              'name': {'stringValue': 'Flatmates'},
              'currency': {'stringValue': 'PKR'},
              'memberUids': {
                'arrayValue': {
                  'values': [
                    {'stringValue': 'uid-owner'},
                    {'stringValue': 'uid-joiner'},
                  ],
                },
              },
              'memberNames': {
                'mapValue': {
                  'fields': {
                    'uid-owner': {'stringValue': 'Ali'},
                    'uid-joiner': {'stringValue': 'Sara'},
                  },
                },
              },
              'createdByUid': {'stringValue': 'uid-owner'},
              'ownerUid': {'stringValue': 'uid-owner'},
              'lastInviteCode': {'stringValue': 'INV-TAB-1'},
              'updatedAt': {'stringValue': '2026-12-26T10:00:00.000Z'},
            },
          }),
          200,
        );
      }

      if (path.endsWith('/documents:commit') && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final writes = (body['writes'] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(writes.length, 2);

        final targetWrite = writes[0];
        final targetUpdate = targetWrite['update'] as Map<String, dynamic>;
        expect(targetUpdate['name'], endsWith('/shared_tabs/tab-99'));
        final transforms = (targetWrite['updateTransforms'] as List).cast<Map<String, dynamic>>();
        expect(
          transforms.single['appendMissingElements']['values'],
          [{'stringValue': 'uid-joiner'}],
        );
        final targetFields = targetUpdate['fields'] as Map<String, dynamic>;
        expect(targetFields['lastInviteCode'], {'stringValue': 'INV-TAB-1'});
        expect(
          targetFields['memberNames']['mapValue']['fields']['uid-joiner'],
          {'stringValue': 'Sara'},
        );

        final inviteWrite = writes[1];
        final inviteUpdate = inviteWrite['update'] as Map<String, dynamic>;
        expect(inviteUpdate['name'], endsWith('/invites/INV-TAB-1'));
        expect(
          (inviteUpdate['fields'] as Map<String, dynamic>)['claimedByUid'],
          {'stringValue': 'uid-joiner'},
        );
        committed = true;
        return http.Response(jsonEncode({'writeResults': [{}, {}]}), 200);
      }

      return http.Response('{}', 200);
    });

    final restGateway = FirebaseRestGateway(
      projectId: 'saldo-32bad',
      apiKey: 'key',
      client: client,
      initialSession: AuthSession(
        uid: 'uid-joiner',
        email: 'sara@saldo.app',
        displayName: 'Sara',
        idToken: 'tok-sara',
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
        provider: 'email',
      ),
    );
    addTearDown(restGateway.dispose);

    final joinedRest = await restGateway.acceptInvite('INV-TAB-1');
    expect(memberReadAttemptedBeforeCommit, isFalse);
    expect(joinedRest.memberUids, ['uid-owner', 'uid-joiner']);
    expect(joinedRest.lastInviteCode, 'INV-TAB-1');

    // Now verify live streaming of remote entries through PeopleController.
    final ownerSession = AuthSession(
      uid: 'uid-owner',
      email: 'ali@saldo.app',
      displayName: 'Ali',
      idToken: 'tok-ali',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      provider: 'email',
    );
    final memGateway = _InMemorySharedGateway(session: ownerSession);
    final tab = await memGateway.createSharedTab(name: 'Dinner Tab', currency: 'PKR', id: 'tab-live');
    final invite = await memGateway.createInvite(kind: 'tab', targetId: tab.id, code: 'JOIN9');
    memGateway.session = AuthSession(
      uid: 'uid-joiner',
      email: 'sara@saldo.app',
      displayName: 'Sara',
      idToken: 'tok-sara',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      provider: 'email',
    );

    final store = LocalStore(prefs: LocalPrefs());
    final ledger = LedgerController(gateway: memGateway, store: store);
    final people = PeopleController(gateway: memGateway, store: store, ledger: ledger);
    addTearDown(() {
      memGateway.dispose();
      ledger.dispose();
      people.dispose();
    });

    await people.bindCloudUser('uid-joiner');
    await people.acceptInvite(invite.code);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final remoteEntry = AccountingEngine.buildDirectTabCharge(
      id: 'remote-1',
      counterpartyId: 'uid-joiner',
      amountMinor: 150050,
      youPaid: true,
      countAsExpense: false,
      occurredAt: DateTime.utc(2026, 12, 26, 15),
      memo: 'Pizza',
      sharedTabId: 'tab-live',
      createdByUid: 'uid-owner',
    );
    memGateway.emitRemoteTabEntry('tab', 'tab-live', remoteEntry);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(people.state.sharedTabs.map((t) => t.id), contains('tab-live'));
    expect(
      people.state.sharedEntriesByKey['tab:tab-live']?.map((e) => e.id),
      ['remote-1'],
    );
  });

  test('json_export_and_import_roundtrip_preserves_minor_units_and_contacts', () {
    final store = LocalStore(prefs: LocalPrefs());
    final entry = AccountingEngine.buildExpense(
      id: 'exp-1',
      amountMinor: 123456,
      currency: 'PKR',
      category: 'Dining',
      memo: 'Biryani, special',
      walletId: 'acc-1',
      occurredAt: DateTime.utc(2026, 12, 26, 13, 30),
    );
    final snapshot = PersonalSnapshot(
      accounts: const [
        LedgerAccount(
          id: 'acc-1',
          name: 'Meezan Bank',
          accountClass: AccountClass.asset,
          balanceMinor: 876544,
          isPrimary: true,
        ),
      ],
      counterparties: const [
        Counterparty(
          id: 'cp-ali',
          name: 'Ali',
          balanceMinor: 50025,
          note: 'Lunch tab',
        ),
      ],
      entries: [entry],
      budgets: const [
        BudgetLimit(id: 'b-dining', category: 'Dining', limitMinor: 500000),
      ],
      subscriptions: [
        RecurringPlan(
          id: 'sub-1',
          name: 'Fiber',
          amountMinor: 350000,
          nextDueAt: DateTime.utc(2027, 1, 5),
        ),
      ],
      groups: [
        SharedGroup(
          id: 'grp-1',
          name: 'Trip',
          memberIds: const ['self', 'cp-ali'],
          memberNames: const {'self': 'You', 'cp-ali': 'Ali'},
        ),
      ],
      rollups: {
        '2026-12': MonthlyRollup(
          monthKey: '2026-12',
          incomeMinor: 0,
          expenseMinor: 123456,
          byCategoryMinor: const {'Dining': 123456},
          entryCount: 1,
        ),
      },
      currency: 'PKR',
      monthStartDay: 1,
      weekStartDay: 'Monday',
      onboardingCompleted: true,
    );

    final exported = store.exportJson(snapshot);
    final restored = store.importJson(exported).snapshot;

    expect(restored.accounts.single.balanceMinor, 876544);
    expect(restored.counterparties.single.id, 'cp-ali');
    expect(restored.counterparties.single.balanceMinor, 50025);
    expect(restored.entries.single.postings.first.amountMinor, 123456);
    expect(restored.budgets.single.limitMinor, 500000);
    expect(restored.subscriptions.single.amountMinor, 350000);
    expect(restored.groups.single.memberNames['cp-ali'], 'Ali');
    expect(restored.rollups['2026-12']?.expenseMinor, 123456);
  });

  test('csv_export_emits_valid_ledger_rows', () {
    final store = LocalStore(prefs: LocalPrefs());
    final snapshot = PersonalSnapshot(
      entries: [
        AccountingEngine.buildExpense(
          id: 'e-1',
          amountMinor: 125075,
          currency: 'PKR',
          category: 'Food',
          memo: 'Tea, "Masala"',
          walletId: 'w-1',
          occurredAt: DateTime.utc(2026, 12, 26, 8, 15),
        ),
      ],
    );

    final csv = store.exportCsv(snapshot);
    final lines = csv.trim().split('\n');
    expect(lines.length, 2);
    expect(
      lines.first,
      'id,date,status,category,memo,amount_minor,currency,formatted_amount,wallet_or_person,group_id,shared_tab_id,reverses_entry_id',
    );
    expect(lines[1], contains('e-1,2026-12-26T08:15:00.000Z,posted,Food'));
    expect(lines[1], contains('"Tea, ""Masala"""'));
    expect(lines[1], contains('125075,PKR'));
    expect(lines[1], contains('w-1'));
  });

  test('concurrent_queue_enqueue_during_flush_is_not_dropped', () async {
    final store = LocalStore(prefs: LocalPrefs());
    final first = PendingMutation(
      id: 'm-1',
      kind: 'upsertBudget',
      payload: const {'id': 'b1'},
      createdAt: DateTime.utc(2026, 12, 26),
    );
    final second = PendingMutation(
      id: 'm-2',
      kind: 'upsertBudget',
      payload: const {'id': 'b2'},
      createdAt: DateTime.utc(2026, 12, 26, 1),
    );
    final third = PendingMutation(
      id: 'm-3',
      kind: 'upsertBudget',
      payload: const {'id': 'b3'},
      createdAt: DateTime.utc(2026, 12, 26, 2),
    );

    await store.enqueue('u1', first);
    await Future.wait([
      store.enqueue('u1', second),
      store.enqueue('u1', third),
      store.acknowledgeMutations('u1', const {'m-1'}),
    ]);
    final remaining = await store.loadQueue('u1');
    expect(remaining.map((m) => m.id).toSet(), {'m-2', 'm-3'});
  });

  test('legacy_v2_non_ascii_contacts_get_distinct_ids', () {
    final snap = LocalStore.migrateLegacyV2Snapshot({
      'currencySymbol': 'Rs',
      'accounts': const [],
      'entries': const [],
      'obligations': const [
        {'person': 'علی', 'amount': 500, 'paidAmount': 0, 'direction': 'theyOwe', 'settled': false},
        {'person': 'احمد', 'amount': 800, 'paidAmount': 0, 'direction': 'youOwe', 'settled': false},
      ],
    });
    expect(snap, isNotNull);
    expect(snap!.counterparties.length, 2);
    final ids = snap.counterparties.map((c) => c.id).toSet();
    expect(ids.length, 2);
    expect(
      snap.counterparties.firstWhere((c) => c.name == 'علی').balanceMinor,
      50000,
    );
    expect(
      snap.counterparties.firstWhere((c) => c.name == 'احمد').balanceMinor,
      -80000,
    );
  });
}
