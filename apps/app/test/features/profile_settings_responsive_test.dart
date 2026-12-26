import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saldo/core/theme.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/local_store.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/data/services/notification_service.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/features/auth/auth_forms.dart';
import 'package:saldo/features/profile/analytics_charts.dart';
import 'package:saldo/features/profile/profile_screen.dart';
import 'package:saldo/features/profile/settings_screen.dart';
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

class _FakeNotifications extends NotificationService {
  _FakeNotifications() : super(prefs: _MemPrefs());
  ReminderSettings stored = const ReminderSettings(enabled: true, morningHour: 8, morningMinute: 30, eveningHour: 20, eveningMinute: 45);
  int testSentCount = 0;
  int saveCount = 0;

  @override
  Future<ReminderSettings> loadSettings() async => stored;
  @override
  Future<bool> saveAndApply(ReminderSettings settings) async {
    stored = settings.copyWith(enabled: true);
    saveCount += 1;
    return true;
  }
  @override
  Future<void> sendTestReminder({bool isEvening = false}) async { testSentCount += 1; }
}

class _FakeGateway implements BackendGateway {
  final _auth = StreamController<AuthSession?>.broadcast();
  AuthSession? _session;
  int flushCalls = 0;

  @override
  AuthSession? get currentSession => _session;
  @override
  Stream<AuthSession?> get authChanges => _auth.stream;
  @override
  Future<AuthSession> signInWithEmail(String email, String password) async => _session = AuthSession(uid: 'u1', email: email, displayName: 'Harry Khan', idToken: 't', refreshToken: 'r', provider: 'email', expiresAt: DateTime.now().add(const Duration(hours: 1)));
  @override
  Future<AuthSession> signUpWithEmail({required String email, required String password, String? displayName}) => signInWithEmail(email, password);
  @override
  Future<AuthSession> signInWithGoogle() => throw UnimplementedError();
  @override
  Future<void> sendEmailSignInLink(String email) async {}
  @override
  Future<AuthSession?> refreshSession() async => _session;
  @override
  void restoreSession(AuthSession session) => _session = session;
  @override
  Future<void> signOut() async => _session = null;
  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async => const PersonalSnapshot.empty();
  @override
  Future<void> commitJournalBatch({required String uid, required JournalEntry entry, required Map<String, int> accountDeltasMinor, required MonthlyRollup? rollupDelta, String? voidEntryId, Map<String, int> counterpartyDeltasMinor = const {}}) async { flushCalls += 1; }
  @override
  Future<void> upsertAccount(String uid, LedgerAccount account) async { flushCalls += 1; }
  @override
  Future<void> upsertBudget(String uid, BudgetLimit budget) async { flushCalls += 1; }
  @override
  Future<void> upsertSubscription(String uid, RecurringPlan plan) async { flushCalls += 1; }
  @override
  Future<void> upsertContact(String uid, Counterparty contact) async { flushCalls += 1; }
  @override
  Future<void> upsertGroup(String uid, SharedGroup group) async { flushCalls += 1; }
  @override
  Future<void> upsertProfile(String uid, {required String currency, required int monthStartDay, required String weekStartDay, required bool onboardingCompleted, String? displayName}) async { flushCalls += 1; }
  @override
  Future<SharedRecord> createSharedTab({required String name, required String currency, String? id}) => throw UnimplementedError();
  @override
  Future<SharedRecord> createSharedGroup({required String name, required String currency, String? id}) => throw UnimplementedError();
  @override
  Future<InviteRecord> createInvite({required String kind, required String targetId, String? code}) => throw UnimplementedError();
  @override
  Future<SharedRecord> acceptInvite(String code) => throw UnimplementedError();
  @override
  Stream<List<SharedRecord>> watchSharedTabs(String uid) => const Stream.empty();
  @override
  Stream<List<SharedRecord>> watchSharedGroups(String uid) => const Stream.empty();
  @override
  Stream<List<JournalEntry>> watchSharedEntries({required String kind, required String targetId}) => const Stream.empty();
  @override
  Future<void> appendSharedEntry({required String kind, required String targetId, required JournalEntry entry}) async {}
  @override
  void dispose() => unawaited(_auth.close());
}

Future<({AuthController auth, LedgerController ledger, PeopleController people, LocalStore store, _FakeGateway gw})> _seed() async {
  final store = LocalStore(prefs: _MemPrefs());
  final gw = _FakeGateway();
  final ledger = LedgerController(gateway: gw, store: store);
  final people = PeopleController(gateway: gw, store: store, ledger: ledger);
  final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
  await auth.continueAsGuest();
  await ledger.completeOnboarding(
    currency: 'PKR', monthStartDay: 1, weekStartDay: 'Monday',
    wallets: const [
      LedgerAccount(id: 'w_bank', name: 'Bank', accountClass: AccountClass.asset, subtype: 'bank', balanceMinor: 5000000, isPrimary: true),
      LedgerAccount(id: 'w_cash', name: 'Cash', accountClass: AccountClass.asset, subtype: 'cash', balanceMinor: 1000000),
    ],
    initialBudgets: const [BudgetLimit(id: 'b_food', category: 'Food', limitMinor: 500000)],
  );
  // Fixed reference date: Wed Dec 23, 2026
  // Prior month (Oct 2026): Expense 10,000
  await ledger.addExpense(amountMinor: 1000000, category: 'Food', memo: 'Oct Groceries', walletId: 'w_bank', occurredAt: DateTime(2026, 10, 12, 12));
  // Last month (Nov 2026): Income 40,000, Expense 8,000 (-20% vs prior, 80% saved)
  await ledger.addIncome(amountMinor: 4000000, category: 'Salary', memo: 'Nov Salary', walletId: 'w_bank', occurredAt: DateTime(2026, 11, 1, 9));
  await ledger.addExpense(amountMinor: 500000, category: 'Rent', memo: 'Nov Rent', walletId: 'w_bank', occurredAt: DateTime(2026, 11, 4, 10));
  await ledger.addExpense(amountMinor: 300000, category: 'Food', memo: 'Nov Food', walletId: 'w_cash', occurredAt: DateTime(2026, 11, 14, 13));
  // This week (Mon Dec 21 - Sun Dec 27, 2026):
  await ledger.addExpense(amountMinor: 150000, category: 'Transport', memo: 'Ride', walletId: 'w_cash', occurredAt: DateTime(2026, 12, 22, 11));
  await ledger.addExpense(amountMinor: 50000, category: 'Food', memo: 'Coffee', walletId: 'w_cash', occurredAt: DateTime(2026, 12, 23, 9));

  // People tabs: Sara owes you Rs 3,000; you owe Ali Rs 1,000
  await people.addContact(id: 'c_sara', name: 'Sara');
  await people.addContact(id: 'c_ali', name: 'Ali');
  await people.recordTabCharge(counterpartyId: 'c_sara', amountMinor: 300000, youPaid: true, memo: 'Tickets');
  await people.recordTabCharge(counterpartyId: 'c_ali', amountMinor: 100000, youPaid: false, memo: 'Dinner');
  return (auth: auth, ledger: ledger, people: people, store: store, gw: gw);
}

Widget _wrap(({AuthController auth, LedgerController ledger, PeopleController people, LocalStore store, _FakeGateway gw}) env, Widget child) => AppScope(
      auth: env.auth, ledger: env.ledger, people: env.people,
      child: MaterialApp(theme: SaldoV3Theme.light(), home: child),
    );

void main() {
  final now = DateTime(2026, 12, 23, 14);

  testWidgets('ProfileScreen shows Identity, Settings nav, Net Worth breakdown, Weekly/Monthly/Custom tabs, and Last Month Recap', (tester) async {
    final env = await _seed();
    final notif = _FakeNotifications();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });

    await tester.pumpWidget(_wrap(env, Scaffold(body: ProfileScreen(notificationService: notif, localStore: env.store, nowOverride: now))));
    await tester.pumpAndSettle();

    // 1. Identity card
    expect(find.text('Guest'), findsOneWidget);
    expect(find.text('Offline Guest'), findsOneWidget);
    expect(find.bySemanticsLabel('Settings'), findsOneWidget);

    // 2. Net Worth breakdown:
    // Wallets: 50,000 + 10,000 - 10,000 + 40,000 - 5,000 - 3,000 - 1,500 - 500 = 80,000
    // Owed to you: 3,000 | You owe: 1,000 | Net worth: 82,000
    expect(find.text('Net worth'), findsOneWidget);
    expect(find.text('Rs 82,000'), findsOneWidget);
    expect(find.text('Rs 80,000'), findsOneWidget);
    expect(find.text('Rs 3,000'), findsWidgets);
    expect(find.text('Rs 1,000'), findsOneWidget);

    // 3. Analytics Hub: starts on Weekly (Tue max spend = Rs 1,500; tap Wed -> Rs 500)
    expect(find.byType(WeeklyBarChart), findsOneWidget);
    expect(find.text('Tue · Rs 1,500'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Wed'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wed'));
    await tester.pumpAndSettle();
    expect(find.text('Wed · Rs 500'), findsOneWidget);

    // Switch to Monthly -> MonthlyCashflowChart
    await tester.scrollUntilVisible(find.text('Monthly'), -200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(find.byType(MonthlyCashflowChart), findsOneWidget);
    expect(find.text('6-month trend'), findsOneWidget);

    // Switch to Custom -> shows date-range pill + MonthlyCashflowChart
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.date_range_outlined), findsOneWidget);
    expect(find.byType(MonthlyCashflowChart), findsOneWidget);

    // 4. Last Month Recap card (Nov 2026: Spent Rs 8,000, Income Rs 40,000, Net saved +Rs 32,000, -20% vs prior, 80% saved)
    await tester.scrollUntilVisible(find.text('Last month recap'), 250, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Nov 2026'), findsOneWidget);
    expect(find.text('-20% vs prior'), findsOneWidget);
    expect(find.text('80% saved'), findsOneWidget);
    expect(find.text('3 entries'), findsOneWidget);
    expect(find.text('Rs 8,000'), findsOneWidget);
    expect(find.text('Rs 40,000'), findsOneWidget);
    expect(find.text('+Rs 32,000'), findsOneWidget);

    // 5. Scroll back to top and tap Settings gear -> pushes SettingsScreen
    await tester.drag(find.byType(ListView).first, const Offset(0, 800));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Always On'), findsOneWidget);
  });

  testWidgets('SettingsScreen updates preferences preserving wallets/budgets, runs reminders, JSON export/import, CSV export, mocked update check, and Sign Out', (tester) async {
    final env = await _seed();
    final notif = _FakeNotifications();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });

    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text']?.toString();
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    var versionPayload = {'version': '1.0.0', 'buildNumber': 1, 'apkUrl': '/downloads/saldo.apk'};
    final mockHttp = MockClient((req) async {
      expect(req.url.toString(), SettingsScreen.updateCheckUrl);
      return http.Response(jsonEncode(versionPayload), 200);
    });

    await tester.pumpWidget(_wrap(env, SettingsScreen(notificationService: notif, httpClient: mockHttp, localStore: env.store)));
    await tester.pumpAndSettle();

    // 1. Preferences: Currency PKR -> USD, Cycle start Day 1 -> Day 2, Week Monday -> Sunday (preserving 2 wallets & 1 budget!)
    await tester.tap(find.text('Currency'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(r'$ · USD'));
    await tester.pumpAndSettle();
    expect(env.ledger.state.currency, 'USD');
    expect(env.ledger.state.accounts, hasLength(2));
    expect(env.ledger.state.budgets, hasLength(1));

    await tester.tap(find.byTooltip('Increase start day'));
    await tester.pumpAndSettle();
    expect(env.ledger.state.monthStartDay, 2);

    await tester.tap(find.text('Sunday'));
    await tester.pumpAndSettle();
    expect(env.ledger.state.weekStartDay, 'Sunday');

    // 2. Always-On Daily Reminders
    await tester.scrollUntilVisible(find.text('Send test'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Always On'), findsOneWidget);
    expect(find.text('Morning 8:30 AM'), findsOneWidget);
    expect(find.text('Evening 8:45 PM'), findsOneWidget);
    await tester.tap(find.text('Send test'));
    await tester.pumpAndSettle();
    expect(notif.testSentCount, 1);

    // 3. Export JSON + CSV + Import JSON (invalid error then valid restore)
    await tester.scrollUntilVisible(find.text('Export JSON backup'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Export JSON backup'));
    await tester.pumpAndSettle();
    expect(find.text('JSON backup copied'), findsOneWidget);
    expect(clipboardText, isNotNull);
    expect(clipboardText, contains('"schemaVersion": 3'));
    final exportedBackup = clipboardText!;
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Export CSV'));
    await tester.pumpAndSettle();
    expect(clipboardText, contains('id,date,status,category,memo'));

    // Import JSON: first test invalid JSON error, then restore valid modified backup with EUR currency & new contact!
    final modified = Map<String, dynamic>.from(jsonDecode(exportedBackup) as Map);
    final snapMap = Map<String, dynamic>.from(modified['snapshot'] as Map);
    snapMap['currency'] = 'EUR';
    snapMap['counterparties'] = [
      ...(snapMap['counterparties'] as List),
      const Counterparty(id: 'c_zain', name: 'Zain', balanceMinor: 75000).toJson(),
    ];
    modified['snapshot'] = snapMap;

    await tester.tap(find.text('Import JSON backup'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '{not-json');
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Backup file is not valid JSON.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, jsonEncode(modified));
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(env.ledger.state.currency, 'EUR');
    expect(env.people.state.contacts.any((c) => c.name == 'Zain'), isTrue);
    final persisted = await env.store.loadSnapshot(env.ledger.state.scope);
    expect(persisted?.currency, 'EUR');
    expect(persisted?.counterparties.any((c) => c.name == 'Zain'), isTrue);

    // 4. App Updates: first "Up to date", then "Update available (v1.2.0)" + Download button
    await tester.scrollUntilVisible(find.text('App updates'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(find.text('Up to date'), findsOneWidget);

    versionPayload = {'version': '1.2.0', 'buildNumber': 2, 'apkUrl': '/downloads/saldo-1.2.0.apk'};
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(find.text('Update available (v1.2.0)'), findsOneWidget);
    expect(find.text('Download update'), findsOneWidget);

    // 5. Account: Guest shows Sign in or create account -> AuthFormsScreen, and Sign out confirms & signs out
    await tester.scrollUntilVisible(find.text('Sign out'), 250, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Sign in or create account'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthFormsScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(AuthFormsScreen))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(env.auth.state.signedIn, isFalse);
  });

  testWidgets('ProfileScreen and SettingsScreen render with zero RenderFlex overflow across all 4 viewports', (tester) async {
    const viewports = [Size(360, 800), Size(390, 844), Size(768, 1024), Size(1280, 800)];
    addTearDown(() { tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio(); });
    final env = await _seed();
    final notif = _FakeNotifications();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });

    for (final size in viewports) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(_wrap(env, Scaffold(body: ProfileScreen(notificationService: notif, localStore: env.store, nowOverride: now))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Overflow on ProfileScreen at $size');

      await tester.pumpWidget(_wrap(env, SettingsScreen(notificationService: notif, localStore: env.store)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Overflow on SettingsScreen at $size');
    }
  });

  testWidgets('ProfileScreen shows currency-scope note for foreign-currency balances and cloud JSON import syncs to gateway', (tester) async {
    final store = LocalStore(prefs: _MemPrefs());
    final gw = _FakeGateway();
    final ledger = LedgerController(gateway: gw, store: store);
    final people = PeopleController(gateway: gw, store: store, ledger: ledger);
    final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
    addTearDown(() { auth.dispose(); people.dispose(); ledger.dispose(); gw.dispose(); });
    await auth.signInWithEmail('harry@saldo.app', 'secret123');
    await ledger.completeOnboarding(
      currency: 'USD', monthStartDay: 1, weekStartDay: 'Monday',
      wallets: const [
        LedgerAccount(id: 'w_pkr', name: 'PKR Bank', accountClass: AccountClass.asset, currency: 'PKR', balanceMinor: 500000),
      ],
    );
    final env = (auth: auth, ledger: ledger, people: people, store: store, gw: gw);

    await tester.pumpWidget(_wrap(env, Scaffold(body: ProfileScreen(notificationService: _FakeNotifications(), localStore: store, nowOverride: now))));
    await tester.pumpAndSettle();
    expect(find.text('Showing USD balances only'), findsOneWidget);

    final backup = store.exportJson(const PersonalSnapshot(
      currency: 'EUR', monthStartDay: 5, weekStartDay: 'Sunday', onboardingCompleted: true,
      accounts: [LedgerAccount(id: 'w_eur', name: 'Euro Bank', accountClass: AccountClass.asset, currency: 'EUR', balanceMinor: 25000)],
    ));
    gw.flushCalls = 0;
    await tester.pumpWidget(_wrap(env, SettingsScreen(notificationService: _FakeNotifications(), localStore: store)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Import JSON backup'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Import JSON backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import JSON backup'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, backup);
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    expect(ledger.state.currency, 'EUR');
    expect(gw.flushCalls, greaterThanOrEqualTo(2));
  });
}
