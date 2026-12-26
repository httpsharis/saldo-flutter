import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/local_store.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/state/auth_controller.dart';
import 'package:saldo/state/ledger_controller.dart';
import 'package:saldo/state/people_controller.dart';

class _FakeBackend implements BackendGateway {
  AuthSession? _session;
  final Map<String, PersonalSnapshot> remoteSnapshots = {};
  final List<JournalEntry> syncedEntries = [];
  final _authCtrl = StreamController<AuthSession?>.broadcast();

  @override
  AuthSession? get currentSession => _session;

  @override
  Stream<AuthSession?> get authChanges => _authCtrl.stream;

  @override
  Future<AuthSession> signInWithEmail(String email, String password) async {
    _session = AuthSession(
      uid: 'uid-cloud-42',
      email: email,
      displayName: 'Haris',
      idToken: 'tok-cloud',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      provider: 'email',
    );
    _authCtrl.add(_session);
    return _session!;
  }

  @override
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) =>
      signInWithEmail(email, password);

  @override
  Future<AuthSession> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<void> sendEmailSignInLink(String email) async {}

  @override
  Future<AuthSession?> refreshSession() async => _session;

  @override
  void restoreSession(AuthSession session) {
    _session = session;
  }

  @override
  Future<void> signOut() async {
    _session = null;
    _authCtrl.add(null);
  }

  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async =>
      remoteSnapshots[uid] ?? const PersonalSnapshot.empty();

  @override
  Future<void> commitJournalBatch({
    required String uid,
    required JournalEntry entry,
    required Map<String, int> accountDeltasMinor,
    required MonthlyRollup? rollupDelta,
    String? voidEntryId,
    Map<String, int> counterpartyDeltasMinor = const {},
  }) async {
    syncedEntries.add(entry);
  }

  @override
  Future<void> upsertAccount(String uid, LedgerAccount account) async {}

  @override
  Future<void> upsertBudget(String uid, BudgetLimit budget) async {}

  @override
  Future<void> upsertSubscription(String uid, RecurringPlan plan) async {}

  @override
  Future<void> upsertContact(String uid, Counterparty contact) async {}

  @override
  Future<void> upsertGroup(String uid, SharedGroup group) async {}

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
  }) =>
      throw UnimplementedError();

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
  }) =>
      throw UnimplementedError();

  @override
  Future<SharedRecord> acceptInvite(String code) => throw UnimplementedError();

  @override
  Stream<List<SharedRecord>> watchSharedTabs(String uid) =>
      Stream.value(const []);

  @override
  Stream<List<SharedRecord>> watchSharedGroups(String uid) =>
      Stream.value(const []);

  @override
  Stream<List<JournalEntry>> watchSharedEntries({
    required String kind,
    required String targetId,
  }) =>
      Stream.value(const []);

  @override
  Future<void> appendSharedEntry({
    required String kind,
    required String targetId,
    required JournalEntry entry,
  }) async {}

  @override
  void dispose() {
    unawaited(_authCtrl.close());
  }
}

void main() {
  test('guest_onboarding_runs_once_then_skips_on_reentry', () async {
    final prefs = LocalPrefs();
    final store = LocalStore(prefs: prefs);
    final gateway = _FakeBackend();
    final ledger = LedgerController(gateway: gateway, store: store);
    final people = PeopleController(gateway: gateway, store: store, ledger: ledger);
    final auth = AuthController(
      gateway: gateway,
      store: store,
      ledger: ledger,
      people: people,
    );
    addTearDown(() {
      gateway.dispose();
      auth.dispose();
      ledger.dispose();
      people.dispose();
    });

    await auth.continueAsGuest();
    expect(auth.state.isGuest, isTrue);
    expect(ledger.state.onboardingCompleted, isFalse);

    await ledger.completeOnboarding(
      currency: 'PKR',
      monthStartDay: 1,
      weekStartDay: 'Monday',
      wallets: const [
        LedgerAccount(
          id: 'guest-wallet',
          name: 'Cash',
          accountClass: AccountClass.asset,
          balanceMinor: 250000,
          isPrimary: true,
        ),
      ],
    );
    expect(ledger.state.onboardingCompleted, isTrue);

    await auth.signOut();
    expect(auth.state.signedIn, isFalse);

    await auth.continueAsGuest();
    expect(ledger.state.onboardingCompleted, isTrue);
    expect(ledger.state.accounts.single.balanceMinor, 250000);
  });

  test('guest_data_auto_merges_into_signed_in_user', () async {
    final prefs = LocalPrefs();
    final store = LocalStore(prefs: prefs);
    final gateway = _FakeBackend();
    gateway.remoteSnapshots['uid-cloud-42'] = const PersonalSnapshot(
      accounts: [
        LedgerAccount(
          id: 'cloud-wallet',
          name: 'Bank',
          accountClass: AccountClass.asset,
          balanceMinor: 1000000,
          isPrimary: true,
        ),
      ],
      currency: 'PKR',
      onboardingCompleted: true,
    );

    final ledger = LedgerController(gateway: gateway, store: store);
    final people = PeopleController(gateway: gateway, store: store, ledger: ledger);
    final auth = AuthController(
      gateway: gateway,
      store: store,
      ledger: ledger,
      people: people,
    );
    addTearDown(() {
      gateway.dispose();
      auth.dispose();
      ledger.dispose();
      people.dispose();
    });

    await auth.continueAsGuest();
    await ledger.completeOnboarding(
      currency: 'PKR',
      monthStartDay: 1,
      weekStartDay: 'Monday',
      wallets: const [
        LedgerAccount(
          id: 'guest-wallet',
          name: 'Cash',
          accountClass: AccountClass.asset,
          balanceMinor: 500000,
          isPrimary: true,
        ),
      ],
    );
    final guestExpense = await ledger.addExpense(
      amountMinor: 30000,
      category: 'Food',
      memo: 'Samosa',
      walletId: 'guest-wallet',
    );
    await people.addContact(id: 'cp-hamza', name: 'Hamza');

    await auth.signInWithEmail('haris@saldo.app', 'pass1234');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(auth.state.uid, 'uid-cloud-42');
    expect(ledger.state.accounts.map((a) => a.id).toSet(), {'cloud-wallet', 'guest-wallet'});
    expect(ledger.state.entries.map((e) => e.id), contains(guestExpense.id));
    expect(people.state.contacts.map((c) => c.id), contains('cp-hamza'));
    expect(gateway.syncedEntries.map((e) => e.id), contains(guestExpense.id));
    expect(await store.loadSnapshot('offline'), isNull);
  });

  test('people_controller_1on1_tab_and_group_simplification_stay_isolated_from_wallets', () async {
    final prefs = LocalPrefs();
    final store = LocalStore(prefs: prefs);
    final gateway = _FakeBackend();
    final ledger = LedgerController(gateway: gateway, store: store);
    final people = PeopleController(gateway: gateway, store: store, ledger: ledger);
    addTearDown(() {
      gateway.dispose();
      ledger.dispose();
      people.dispose();
    });

    await ledger.hydrate('offline');
    await people.hydrate('offline');
    await ledger.completeOnboarding(
      currency: 'PKR',
      monthStartDay: 1,
      weekStartDay: 'Monday',
      wallets: const [
        LedgerAccount(
          id: 'main-cash',
          name: 'Main Cash',
          accountClass: AccountClass.asset,
          balanceMinor: 1000000,
          isPrimary: true,
        ),
      ],
    );

    // 1-on-1 tab isolated from personal wallet (walletId omitted).
    await people.addContact(id: 'cp-ali', name: 'Ali');
    await people.recordTabCharge(
      counterpartyId: 'cp-ali',
      amountMinor: 50000,
      youPaid: true,
      memo: 'Bike fuel',
    );
    expect(ledger.state.accounts.single.balanceMinor, 1000000);
    expect(people.tabBalanceMinor('cp-ali'), 50000);

    // Group bills: A pays 900 for A, B, C; B pays 300 for B, C ->
    // Net: A +600 (+60000), B -150 (-15000), C -450 (-45000).
    await people.createLocalGroup(
      id: 'grp-trip',
      name: 'Murree Trip',
      memberIds: const ['self', 'b', 'c'],
      memberNames: const {'self': 'You', 'b': 'Bilal', 'c': 'Omar'},
    );
    await people.addGroupBill(
      groupId: 'grp-trip',
      selfId: 'self',
      paidByMemberId: 'self',
      totalMinor: 90000,
      currency: 'PKR',
      category: 'Food',
      memo: 'Dinner',
      participantIds: const ['self', 'b', 'c'],
      mode: SplitMode.equal,
    );
    await people.addGroupBill(
      groupId: 'grp-trip',
      selfId: 'self',
      paidByMemberId: 'b',
      totalMinor: 30000,
      currency: 'PKR',
      category: 'Snacks',
      memo: 'Tea',
      participantIds: const ['b', 'c'],
      mode: SplitMode.equal,
    );

    // Personal wallet remains untouched at Rs 10,000.00!
    expect(ledger.state.accounts.single.balanceMinor, 1000000);

    final nets = people.groupNetBalancesMinor('grp-trip');
    expect(nets, {'self': 60000, 'b': -15000, 'c': -45000});

    final transfers = people.simplifiedDebtsForGroup('grp-trip');
    expect(
      transfers,
      const [
        SettlementTransfer(fromId: 'c', toId: 'self', amountMinor: 45000),
        SettlementTransfer(fromId: 'b', toId: 'self', amountMinor: 15000),
      ],
    );
  });

  test('cross_controller_group_bill_with_wallet_and_tab_event_persist_cleanly_on_reload', () async {
    final prefs = LocalPrefs();
    final store = LocalStore(prefs: prefs);
    final gateway = _FakeBackend();
    final ledger = LedgerController(gateway: gateway, store: store);
    final people = PeopleController(gateway: gateway, store: store, ledger: ledger);
    addTearDown(() {
      gateway.dispose();
      ledger.dispose();
      people.dispose();
    });

    await ledger.hydrate('offline');
    await people.hydrate('offline');
    await ledger.completeOnboarding(
      currency: 'PKR',
      monthStartDay: 1,
      weekStartDay: 'Monday',
      wallets: const [
        LedgerAccount(
          id: 'w-main',
          name: 'Main',
          accountClass: AccountClass.asset,
          balanceMinor: 500000,
          isPrimary: true,
        ),
      ],
    );

    await people.addContact(id: 'cp-sara', name: 'Sara');
    await people.recordTabCharge(
      counterpartyId: 'cp-sara',
      amountMinor: 10000,
      youPaid: true,
      memo: 'Coffee',
      walletId: 'w-main',
    );
    await people.createLocalGroup(
      id: 'grp-flat',
      name: 'Flat',
      memberIds: const ['self', 'cp-sara'],
      memberNames: const {'self': 'You', 'cp-sara': 'Sara'},
    );
    await people.addGroupBill(
      groupId: 'grp-flat',
      selfId: 'self',
      paidByMemberId: 'self',
      totalMinor: 60000,
      currency: 'PKR',
      category: 'Utilities',
      memo: 'Internet',
      participantIds: const ['self', 'cp-sara'],
      mode: SplitMode.equal,
      walletId: 'w-main',
    );

    // Trigger a separate ledger write to prove it does not wipe contacts/tab/group entries.
    await ledger.addExpense(
      amountMinor: 5000,
      category: 'Snacks',
      memo: 'Chips',
      walletId: 'w-main',
    );

    // Simulate cold restart reload from LocalStore.
    final ledger2 = LedgerController(gateway: gateway, store: store);
    final people2 = PeopleController(gateway: gateway, store: store, ledger: ledger2);
    addTearDown(() {
      ledger2.dispose();
      people2.dispose();
    });
    await ledger2.hydrate('offline');
    await people2.hydrate('offline');

    expect(ledger2.state.accounts.single.balanceMinor, 500000 - 10000 - 60000 - 5000);
    expect(people2.state.contacts.single.balanceMinor, 10000);
    expect(people2.state.groupEntries.length, 1);
    expect(people2.groupNetBalancesMinor('grp-flat'), {'self': 30000, 'cp-sara': -30000});
    expect(
      people2.simplifiedDebtsForGroup('grp-flat'),
      const [SettlementTransfer(fromId: 'cp-sara', toId: 'self', amountMinor: 30000)],
    );
  });

  test('void_entry_attributes_rollup_decrement_to_original_month_and_sign_out_resets_state', () async {
    final prefs = LocalPrefs();
    final store = LocalStore(prefs: prefs);
    final gateway = _FakeBackend();
    final ledger = LedgerController(gateway: gateway, store: store);
    final people = PeopleController(gateway: gateway, store: store, ledger: ledger);
    final auth = AuthController(gateway: gateway, store: store, ledger: ledger, people: people);
    addTearDown(() {
      gateway.dispose();
      auth.dispose();
      ledger.dispose();
      people.dispose();
    });

    await auth.signInWithEmail('haris@saldo.app', 'pass1234');
    await ledger.completeOnboarding(
      currency: 'PKR',
      monthStartDay: 1,
      weekStartDay: 'Monday',
      wallets: const [
        LedgerAccount(
          id: 'w-1',
          name: 'Cash',
          accountClass: AccountClass.asset,
          balanceMinor: 100000,
          isPrimary: true,
        ),
      ],
    );
    final novEntry = await ledger.addExpense(
      amountMinor: 20000,
      category: 'Food',
      memo: 'Old lunch',
      walletId: 'w-1',
      occurredAt: DateTime.utc(2026, 11, 15, 12),
    );
    await people.addContact(id: 'cp-1', name: 'Zain');

    await ledger.voidEntry(novEntry.id);
    expect(ledger.state.rollups['2026-11']?.expenseMinor, 0);
    expect(ledger.state.rollups['2026-11']?.entryCount, 0);
    expect(ledger.state.rollups['2026-12'], isNull);

    await auth.signOut();
    expect(auth.state.signedIn, isFalse);
    expect(ledger.state.accounts, isEmpty);
    expect(ledger.state.entries, isEmpty);
    expect(people.state.contacts, isEmpty);
    expect(people.state.sharedTabs, isEmpty);
  });

  test('offline_restart_and_guest_merge_preserve_post_expense_wallet_balance', () async {
    final prefs = LocalPrefs();
    final store = LocalStore(prefs: prefs);
    final gateway = _OfflineAfterFetchFakeBackend();
    final ledger = LedgerController(gateway: gateway, store: store);
    final people = PeopleController(gateway: gateway, store: store, ledger: ledger);
    final auth = AuthController(gateway: gateway, store: store, ledger: ledger, people: people);
    addTearDown(() {
      gateway.dispose();
      auth.dispose();
      ledger.dispose();
      people.dispose();
    });

    // Guest onboarding + expense: 500,000 - 30,000 = 470,000.
    await auth.continueAsGuest();
    await ledger.completeOnboarding(
      currency: 'PKR',
      monthStartDay: 1,
      weekStartDay: 'Monday',
      wallets: const [
        LedgerAccount(
          id: 'w-guest',
          name: 'Cash',
          accountClass: AccountClass.asset,
          balanceMinor: 500000,
          isPrimary: true,
        ),
      ],
    );
    await ledger.addExpense(
      amountMinor: 30000,
      category: 'Food',
      memo: 'Samosa',
      walletId: 'w-guest',
    );
    expect(ledger.state.accounts.single.balanceMinor, 470000);

    // Guest signs in while remote returns empty snapshot -> balance must stay 470,000 (not 500,000).
    await auth.signInWithEmail('haris@saldo.app', 'pass1234');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      ledger.state.accounts.firstWhere((a) => a.id == 'w-guest').balanceMinor,
      470000,
    );

    // Cold offline restart (remote fetch throws) must also keep 470,000.
    gateway.failFetch = true;
    final ledger2 = LedgerController(gateway: gateway, store: store);
    final people2 = PeopleController(gateway: gateway, store: store, ledger: ledger2);
    final auth2 = AuthController(gateway: gateway, store: store, ledger: ledger2, people: people2);
    addTearDown(() {
      auth2.dispose();
      ledger2.dispose();
      people2.dispose();
    });
    await auth2.initialize();
    expect(
      ledger2.state.accounts.firstWhere((a) => a.id == 'w-guest').balanceMinor,
      470000,
    );
  });
}

class _OfflineAfterFetchFakeBackend extends _FakeBackend {
  bool failFetch = false;

  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async {
    if (failFetch) {
      throw const BackendException('Offline', isNetworkError: true);
    }
    return super.fetchPersonalSnapshot(uid);
  }
}
