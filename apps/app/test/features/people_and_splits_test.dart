import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/core/theme.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/local_store.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/features/people/group_detail_screen.dart';
import 'package:saldo/features/people/people_screen.dart';
import 'package:saldo/features/people/person_tab_screen.dart';
import 'package:saldo/state/app_scope.dart';
import 'package:saldo/state/auth_controller.dart';
import 'package:saldo/state/ledger_controller.dart';
import 'package:saldo/state/people_controller.dart';

class _MemPrefs extends LocalPrefs {
  final Map<String, String> _m = {};
  @override
  Future<String?> getString(String key) async => _m[key];
  @override
  Future<void> setString(String key, String value) async => _m[key] = value;
  @override
  Future<void> remove(String key) async => _m.remove(key);
}

class _FakeCloudGateway implements BackendGateway {
  final _authCtrl = StreamController<AuthSession?>.broadcast();
  final _tabsCtrl = StreamController<List<SharedRecord>>.broadcast();
  final _groupsCtrl = StreamController<List<SharedRecord>>.broadcast();
  final Map<String, StreamController<List<JournalEntry>>> _entryCtrls = {};
  final Map<String, SharedRecord> _records = {};
  final Map<String, InviteRecord> _invites = {};
  final Map<String, List<JournalEntry>> _entries = {};
  AuthSession? _session;
  int _seq = 0;

  @override
  AuthSession? get currentSession => _session;
  @override
  Stream<AuthSession?> get authChanges => _authCtrl.stream;

  void seedSharedRecord(SharedRecord rec, {String? inviteCode}) {
    _records['${rec.kind}:${rec.id}'] = rec;
    if (inviteCode != null) {
      _invites[inviteCode] = InviteRecord(
        code: inviteCode, kind: rec.kind, targetId: rec.id,
        createdByUid: rec.createdByUid, createdAt: DateTime.now().toUtc(),
      );
    }
  }

  @override
  Future<AuthSession> signInWithEmail(String email, String password) async {
    _session = AuthSession(
      uid: 'u_me', email: email, displayName: 'Harry', idToken: 'tok',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)), provider: 'email',
    );
    _authCtrl.add(_session);
    return _session!;
  }

  @override
  Future<AuthSession> signUpWithEmail({required String email, required String password, String? displayName}) => signInWithEmail(email, password);
  @override
  Future<AuthSession> signInWithGoogle() => signInWithEmail('harry@saldo.app', 'pass');
  @override
  Future<void> sendEmailSignInLink(String email) async {}
  @override
  Future<AuthSession?> refreshSession() async => _session;
  @override
  void restoreSession(AuthSession session) => _session = session;
  @override
  Future<void> signOut() async { _session = null; _authCtrl.add(null); }
  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async => const PersonalSnapshot.empty();
  @override
  Future<void> commitJournalBatch({required String uid, required JournalEntry entry, required Map<String, int> accountDeltasMinor, required MonthlyRollup? rollupDelta, String? voidEntryId, Map<String, int> counterpartyDeltasMinor = const {}}) async {}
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
  Future<void> upsertProfile(String uid, {required String currency, required int monthStartDay, required String weekStartDay, required bool onboardingCompleted, String? displayName}) async {}

  @override
  Future<SharedRecord> createSharedTab({required String name, required String currency, String? id}) async {
    final uid = _session?.uid ?? 'u_me';
    final rec = SharedRecord(
      id: id ?? 'stab_${++_seq}', kind: 'tab', name: name, currency: currency,
      memberUids: [uid], memberNames: {uid: _session?.displayName ?? 'You'},
      createdByUid: uid, ownerUid: uid, updatedAt: DateTime.now().toUtc(),
    );
    _records['tab:${rec.id}'] = rec;
    _tabsCtrl.add(_records.values.where((r) => r.kind == 'tab' && r.memberUids.contains(uid)).toList());
    return rec;
  }

  @override
  Future<SharedRecord> createSharedGroup({required String name, required String currency, String? id}) async {
    final uid = _session?.uid ?? 'u_me';
    final rec = SharedRecord(
      id: id ?? 'sgrp_${++_seq}', kind: 'group', name: name, currency: currency,
      memberUids: [uid], memberNames: {uid: _session?.displayName ?? 'You'},
      createdByUid: uid, ownerUid: uid, updatedAt: DateTime.now().toUtc(),
    );
    _records['group:${rec.id}'] = rec;
    _groupsCtrl.add(_records.values.where((r) => r.kind == 'group' && r.memberUids.contains(uid)).toList());
    return rec;
  }

  @override
  Future<InviteRecord> createInvite({required String kind, required String targetId, String? code}) async {
    final c = code ?? 'INV${++_seq}XYZ';
    final inv = InviteRecord(code: c, kind: kind, targetId: targetId, createdByUid: _session?.uid ?? 'u_me', createdAt: DateTime.now().toUtc());
    _invites[c] = inv;
    return inv;
  }

  @override
  Future<SharedRecord> acceptInvite(String code) async {
    final inv = _invites[code.trim()];
    if (inv == null) throw const BackendException('Invite code not found.');
    final key = '${inv.kind}:${inv.targetId}';
    final rec = _records[key];
    if (rec == null) throw const BackendException('Shared record missing.');
    final uid = _session?.uid ?? 'u_me';
    final updated = rec.copyWith(
      memberUids: {...rec.memberUids, uid}.toList(),
      memberNames: {...rec.memberNames, uid: _session?.displayName ?? 'You'},
      lastInviteCode: code.trim(),
    );
    _records[key] = updated;
    return updated;
  }

  @override
  Stream<List<SharedRecord>> watchSharedTabs(String uid) => _tabsCtrl.stream;
  @override
  Stream<List<SharedRecord>> watchSharedGroups(String uid) => _groupsCtrl.stream;
  @override
  Stream<List<JournalEntry>> watchSharedEntries({required String kind, required String targetId}) =>
      _entryCtrls.putIfAbsent('$kind:$targetId', StreamController<List<JournalEntry>>.broadcast).stream;

  @override
  Future<void> appendSharedEntry({required String kind, required String targetId, required JournalEntry entry}) async {
    final key = '$kind:$targetId';
    final list = [...?_entries[key], entry];
    _entries[key] = list;
    _entryCtrls[key]?.add(list);
  }

  @override
  void dispose() {
    unawaited(_authCtrl.close());
    unawaited(_tabsCtrl.close());
    unawaited(_groupsCtrl.close());
    for (final c in _entryCtrls.values) { unawaited(c.close()); }
  }
}

Future<({AuthController auth, LedgerController ledger, PeopleController people, _FakeCloudGateway gw})> _seed({bool signedInCloud = false}) async {
  final store = LocalStore(prefs: _MemPrefs());
  final gw = _FakeCloudGateway();
  final ledger = LedgerController(gateway: gw, store: store);
  final people = PeopleController(gateway: gw, store: store, ledger: ledger);
  final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
  if (signedInCloud) {
    await auth.signInWithEmail('harry@saldo.app', 'secret123');
  } else {
    await auth.continueAsGuest();
  }
  await ledger.completeOnboarding(
    currency: 'PKR', monthStartDay: 1, weekStartDay: 'Monday',
    wallets: const [
      LedgerAccount(id: 'w_bank', name: 'Bank', accountClass: AccountClass.asset, subtype: 'bank', balanceMinor: 5000000, isPrimary: true),
      LedgerAccount(id: 'w_cash', name: 'Cash', accountClass: AccountClass.asset, subtype: 'cash', balanceMinor: 1000000),
    ],
  );
  await people.addContact(id: 'c_ali', name: 'Ali');
  await people.addContact(id: 'c_sara', name: 'Sara');
  return (auth: auth, ledger: ledger, people: people, gw: gw);
}

Widget _wrap(({AuthController auth, LedgerController ledger, PeopleController people, _FakeCloudGateway gw}) env, Widget child) => AppScope(
      auth: env.auth, ledger: env.ledger, people: env.people,
      child: MaterialApp(theme: SaldoV3Theme.light(), home: child),
    );

int _walletBalance(LedgerController ledger, String id) =>
    ledger.state.accounts.firstWhere((w) => w.id == id).balanceMinor;

void main() {
  testWidgets('1-on-1 tab isolates wallets by default, settles cleanly, deducts wallet when chosen, and undo reverses both', (tester) async {
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });

    await tester.pumpWidget(_wrap(env, const PersonTabScreen(contactId: 'c_ali')));
    await tester.pumpAndSettle();

    expect(find.text('All settled'), findsOneWidget);

    // 1) They paid Rs 600 -> Ali becomes -60000; Cash & Bank stay untouched!
    await tester.tap(find.text('They paid'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount (PKR)'), '600');
    await tester.enterText(find.widgetWithText(TextField, 'Note (optional)'), 'Chai & snacks');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(env.people.tabBalanceMinor('c_ali'), -60000);
    expect(_walletBalance(env.ledger, 'w_bank'), 5000000);
    expect(_walletBalance(env.ledger, 'w_cash'), 1000000);
    expect(find.text('You owe Ali'), findsOneWidget);
    expect(find.text('Chai & snacks'), findsOneWidget);

    // 2) Settle up outside wallets -> pre-filled with 600 -> zeros Ali, wallets untouched!
    await tester.tap(find.text('Settle up'));
    await tester.pumpAndSettle();
    final amtField = tester.widget<TextField>(find.widgetWithText(TextField, 'Amount (PKR)'));
    expect(amtField.controller?.text, '600');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(env.people.tabBalanceMinor('c_ali'), 0);
    expect(_walletBalance(env.ledger, 'w_bank'), 5000000);
    expect(_walletBalance(env.ledger, 'w_cash'), 1000000);
    expect(find.text('All settled'), findsOneWidget);

    // 3) I paid Rs 1,000 from Bank -> updates BOTH Ali (+100000) and Bank (4900000)
    await tester.tap(find.text('I paid'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Amount (PKR)'), '1000');
    await tester.enterText(find.widgetWithText(TextField, 'Note (optional)'), 'Concert ticket');
    await tester.tap(find.text('Deduct from wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(env.people.tabBalanceMinor('c_ali'), 100000);
    expect(_walletBalance(env.ledger, 'w_bank'), 4900000);
    expect(find.text('Ali owes you'), findsOneWidget);
    expect(find.text('Concert ticket'), findsOneWidget);

    // 4) Tap entry -> Undo reverses BOTH Ali (0) and Bank (5000000) and removes entry from active timeline
    await tester.tap(find.text('Concert ticket'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Undo entry'));
    await tester.pumpAndSettle();

    expect(env.people.tabBalanceMinor('c_ali'), 0);
    expect(_walletBalance(env.ledger, 'w_bank'), 5000000);
    expect(find.text('Concert ticket'), findsNothing);
    expect(find.text('All settled'), findsOneWidget);
  });

  testWidgets('Splitwise group supports Equal, Exact (validation blocked), % (validation blocked), Shares, Simplified Debts, and 1-tap Settle', (tester) async {
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    final group = await env.people.createLocalGroup(
      id: 'g_trip', name: 'Murree Trip',
      memberIds: const ['self', 'c_ali', 'c_sara'],
      memberNames: const {'self': 'You', 'c_ali': 'Ali', 'c_sara': 'Sara'},
    );

    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() { tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio(); });

    await tester.pumpWidget(_wrap(env, GroupDetailScreen(groupId: group.id)));
    await tester.pumpAndSettle();

    // 1) Equal mode: Rs 900 paid by You (outside wallets) -> 300 each
    await tester.tap(find.text('+ Add bill'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Total (PKR)'), '900');
    await tester.enterText(find.widgetWithText(TextField, 'Note'), 'Cabin');
    await tester.pumpAndSettle();
    expect(find.text('Per-person breakdown'), findsOneWidget);
    expect(find.text('Rs 300'), findsNWidgets(3));
    await tester.ensureVisible(find.text('Save split'));
    await tester.tap(find.text('Save split'));
    await tester.pumpAndSettle();

    expect(env.people.groupNetBalancesMinor(group.id), {'self': 60000, 'c_ali': -30000, 'c_sara': -30000});
    expect(_walletBalance(env.ledger, 'w_bank'), 5000000);
    expect(find.text('Ali pays You · Rs 300'), findsOneWidget);
    expect(find.text('Sara pays You · Rs 300'), findsOneWidget);

    // 2) Exact mode: Rs 1,000 paid by Ali -> mismatched sum blocked, then valid sum saves
    await tester.tap(find.text('+ Add bill'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Total (PKR)'), '1000');
    await tester.enterText(find.widgetWithText(TextField, 'Note'), 'Dinner');
    await tester.ensureVisible(find.byKey(const ValueKey('payer_c_ali')));
    await tester.tap(find.byKey(const ValueKey('payer_c_ali'))); // Paid by Ali
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Exact'));
    await tester.tap(find.text('Exact'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('exact_self')), '400');
    await tester.enterText(find.byKey(const ValueKey('exact_c_ali')), '300');
    await tester.pumpAndSettle();
    expect(find.text('Remaining: Rs 300'), findsOneWidget);
    await tester.ensureVisible(find.text('Save split'));
    await tester.tap(find.text('Save split'));
    await tester.pumpAndSettle();
    // Blocked because sum is 700 != 1000
    expect(find.text('Split a bill'), findsOneWidget);
    expect(env.people.state.groupEntries.length, 1);

    await tester.enterText(find.byKey(const ValueKey('exact_c_sara')), '300');
    await tester.pumpAndSettle();
    expect(find.text('Remaining: Rs 0'), findsOneWidget);
    await tester.ensureVisible(find.text('Save split'));
    await tester.tap(find.text('Save split'));
    await tester.pumpAndSettle();
    expect(env.people.state.groupEntries.length, 2);

    // 3) Percentage mode: Rs 1,000 paid by Sara -> 80% blocked, then 50/30/20 saves
    await tester.tap(find.text('+ Add bill'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Total (PKR)'), '1000');
    await tester.enterText(find.widgetWithText(TextField, 'Note'), 'Fuel');
    await tester.ensureVisible(find.byKey(const ValueKey('payer_c_sara')));
    await tester.tap(find.byKey(const ValueKey('payer_c_sara'))); // Paid by Sara
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('%'));
    await tester.tap(find.text('%'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('pct_self')), '50');
    await tester.enterText(find.byKey(const ValueKey('pct_c_ali')), '30');
    await tester.pumpAndSettle();
    expect(find.text('Total: 80% (must equal 100%)'), findsOneWidget);
    await tester.ensureVisible(find.text('Save split'));
    await tester.tap(find.text('Save split'));
    await tester.pumpAndSettle();
    expect(env.people.state.groupEntries.length, 2);

    await tester.enterText(find.byKey(const ValueKey('pct_c_sara')), '20');
    await tester.pumpAndSettle();
    expect(find.text('Total: 100%'), findsOneWidget);
    await tester.ensureVisible(find.text('Save split'));
    await tester.tap(find.text('Save split'));
    await tester.pumpAndSettle();
    expect(env.people.state.groupEntries.length, 3);

    // 4) Shares mode: Rs 600 paid by You -> You 1x, Ali 2x, Sara 1x => 150, 300, 150
    await tester.tap(find.text('+ Add bill'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Total (PKR)'), '600');
    await tester.enterText(find.widgetWithText(TextField, 'Note'), 'Coffee');
    await tester.ensureVisible(find.text('Shares'));
    await tester.tap(find.text('Shares'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('Increase share for Ali'));
    await tester.tap(find.bySemanticsLabel('Increase share for Ali'));
    await tester.pumpAndSettle();
    expect(find.text('2x'), findsOneWidget);
    await tester.ensureVisible(find.text('Save split'));
    await tester.tap(find.text('Save split'));
    await tester.pumpAndSettle();
    expect(env.people.state.groupEntries.length, 4);

    // Nets after all 4 bills:
    // Bill 1 (You paid 900 equal): You +600, Ali -300, Sara -300
    // Bill 2 (Ali paid 1000 exact 400/300/300): You -400, Ali +700, Sara -300
    // Bill 3 (Sara paid 1000 pct 50/30/20): You -500, Ali -300, Sara +800
    // Bill 4 (You paid 600 shares 1:2:1 => 150/300/150): You +450, Ali -300, Sara -150
    // Total: You +150, Ali -200, Sara +50 -> Ali pays You Rs 150, Ali pays Sara Rs 50
    expect(env.people.groupNetBalancesMinor(group.id), {'self': 15000, 'c_ali': -20000, 'c_sara': 5000});
    expect(find.text('Ali pays You · Rs 150'), findsOneWidget);
    expect(find.text('Ali pays Sara · Rs 50'), findsOneWidget);

    // 5) 1-tap Settle every simplified transfer -> drops simplified debts to zero, wallets untouched!
    while (find.text('Settle').evaluate().isNotEmpty) {
      await tester.ensureVisible(find.text('Settle').first);
      await tester.tap(find.text('Settle').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm settle'));
      await tester.pumpAndSettle();
    }

    expect(env.people.simplifiedDebtsForGroup(group.id), isEmpty);
    expect(find.text('Everyone is settled up.'), findsOneWidget);
    expect(_walletBalance(env.ledger, 'w_bank'), 5000000);
    expect(_walletBalance(env.ledger, 'w_cash'), 1000000);
  });

  testWidgets('Live invite creation, copy, and Join code acceptance work with cloud gateway and show calm Guest message offline', (tester) async {
    // Guest mode shows calm offline guidance for Join code
    final guestEnv = await _seed(signedInCloud: false);
    addTearDown(() { guestEnv.auth.dispose(); guestEnv.people.dispose(); guestEnv.ledger.dispose(); guestEnv.gw.dispose(); });
    await tester.pumpWidget(_wrap(guestEnv, const Scaffold(body: PeopleScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Join code'));
    await tester.pumpAndSettle();
    expect(find.textContaining('offline Guest mode'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    // Cloud signed-in mode: create invite + copy + accept invite via Join code
    final env = await _seed(signedInCloud: true);
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    String? copiedText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') { copiedText = (call.arguments as Map)['text']?.toString(); }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    env.gw.seedSharedRecord(
      SharedRecord(
        id: 'sgrp_hunza', kind: 'group', name: 'Hunza Live', currency: 'PKR',
        memberUids: const ['u_friend'], memberNames: const {'u_friend': 'Bilal'},
        createdByUid: 'u_friend', ownerUid: 'u_friend', updatedAt: DateTime.now().toUtc(),
      ),
      inviteCode: 'HUNZA9',
    );

    await tester.pumpWidget(_wrap(env, const Scaffold(body: PeopleScreen())));
    await tester.pumpAndSettle();

    // Join live group via Join code pill
    await tester.tap(find.text('Join code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Invite code'), 'HUNZA9');
    await tester.tap(find.text('Join live'));
    await tester.pumpAndSettle();
    expect(find.text('Joined "Hunza Live" live.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Switch to Groups tab and open the joined Live group
    await tester.tap(find.text('Groups'));
    await tester.pumpAndSettle();
    expect(find.text('Hunza Live'), findsOneWidget);
    expect(find.text('Live'), findsOneWidget);
    await tester.tap(find.text('Hunza Live'));
    await tester.pumpAndSettle();

    // Create & copy invite code from GroupDetailScreen
    await tester.tap(find.text('Invite'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create invite code'));
    await tester.pumpAndSettle();
    expect(find.text('Copy code'), findsOneWidget);
    await tester.tap(find.text('Copy code'));
    await tester.pumpAndSettle();
    expect(find.text('Code copied'), findsOneWidget);
    expect(copiedText, isNotNull);
    expect(copiedText, startsWith('INV'));
  });

  testWidgets('Zero RenderFlex overflow across 360x800, 390x844, 768x1024, and 1280x800 for PeopleScreen, PersonTabScreen, and GroupDetailScreen', (tester) async {
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    await env.people.recordTabCharge(counterpartyId: 'c_ali', amountMinor: 125000, youPaid: false, memo: 'Long restaurant bill with friends');
    final group = await env.people.createLocalGroup(
      id: 'g_apt', name: 'Apartment Shared Expenses',
      memberIds: const ['self', 'c_ali', 'c_sara'],
      memberNames: const {'self': 'You', 'c_ali': 'Ali', 'c_sara': 'Sara'},
    );
    await env.people.addGroupBill(
      groupId: group.id, selfId: 'self', paidByMemberId: 'self', totalMinor: 450000,
      currency: 'PKR', category: 'Bills', memo: 'Electricity & Internet',
      participantIds: const ['self', 'c_ali', 'c_sara'], mode: SplitMode.equal,
    );

    const viewports = [Size(360, 800), Size(390, 844), Size(768, 1024), Size(1280, 800)];
    final errors = <String>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.exceptionAsString());
    addTearDown(() {
      FlutterError.onError = prevOnError;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    try {
      for (final size in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        // 1) PeopleScreen (both tabs)
        await tester.pumpWidget(_wrap(env, const Scaffold(body: PeopleScreen())));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Groups'));
        await tester.pumpAndSettle();

        // 2) PersonTabScreen
        await tester.pumpWidget(_wrap(env, const PersonTabScreen(contactId: 'c_ali')));
        await tester.pumpAndSettle();

        // 3) GroupDetailScreen
        await tester.pumpWidget(_wrap(env, GroupDetailScreen(groupId: group.id)));
        await tester.pumpAndSettle();
      }
    } finally {
      FlutterError.onError = prevOnError;
    }

    expect(errors, isEmpty, reason: errors.join('\n'));
  });

  testWidgets('PeopleScreen isolates foreign currencies from summary strip and live GroupDetail credits creator and guards foreign wallet undo', (tester) async {
    final env = await _seed(signedInCloud: true);
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });

    await env.people.addContact(id: 'c_usd', name: 'Omar', currency: 'USD');
    await env.people.recordTabCharge(counterpartyId: 'c_usd', amountMinor: 5000, youPaid: true, currency: 'USD', memo: 'USD flight');
    await env.people.recordTabCharge(counterpartyId: 'c_ali', amountMinor: 100000, youPaid: true, currency: 'PKR', memo: 'PKR tea');

    await tester.pumpWidget(_wrap(env, const Scaffold(body: PeopleScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Other currencies shown in list'), findsOneWidget);
    // Owed to you should be Rs 1,000 (PKR only), not Rs 1,050
    expect(find.text('Rs 1,050'), findsNothing);

    // Join a live group and append a wallet-backed bill created by u_friend (Bilal)
    env.gw.seedSharedRecord(
      SharedRecord(
        id: 'sgrp_live', kind: 'group', name: 'Skardu Live', currency: 'PKR',
        memberUids: const ['u_friend'], memberNames: const {'u_friend': 'Bilal'},
        createdByUid: 'u_friend', ownerUid: 'u_friend', updatedAt: DateTime.now().toUtc(),
      ),
      inviteCode: 'SKARDU',
    );
    await env.people.acceptInvite('SKARDU');
    await env.gw.appendSharedEntry(
      kind: 'group',
      targetId: 'sgrp_live',
      entry: JournalEntry(
        id: 'gbill_bilal', occurredAt: DateTime.now().toUtc(), memo: 'Jeep rental', category: 'Transport',
        groupId: 'sgrp_live', createdByUid: 'u_friend',
        postings: [
          Posting(accountId: 'w_bilal', accountClass: AccountClass.asset, amountMinor: -200000, currency: 'PKR'),
          Posting(accountId: 'exp:transport', accountClass: AccountClass.expense, amountMinor: 100000, currency: 'PKR'),
          Posting(accountId: 'person:u_me', accountClass: AccountClass.counterparty, amountMinor: 100000, currency: 'PKR', counterpartyId: 'u_me'),
        ],
      ),
    );

    await tester.pumpWidget(_wrap(env, const GroupDetailScreen(sharedGroupId: 'sgrp_live')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Bilal paid'), findsOneWidget);
    expect(find.textContaining('You paid'), findsNothing);

    // Tapping Bilal's wallet-backed bill disables Undo with clear explanation
    await tester.tap(find.text('Jeep rental'));
    await tester.pumpAndSettle();
    expect(find.text('Only the person who paid from their wallet can undo this entry.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Undo bill')).onPressed, isNull);
  });
}
