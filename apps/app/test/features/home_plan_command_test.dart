import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/core/money.dart';
import 'package:saldo/core/theme.dart';
import 'package:saldo/data/ai_command_engine.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/local_store.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/domain/search_engine.dart';
import 'package:saldo/features/command/command_sheet.dart';
import 'package:saldo/features/home/entry_sheets.dart';
import 'package:saldo/features/home/home_screen.dart';
import 'package:saldo/features/planning/plan_screen.dart';
import 'package:saldo/features/quick_add/quick_add_sheet.dart';
import 'package:saldo/features/shell/app_shell.dart';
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

class _FakeGateway implements BackendGateway {
  final _auth = StreamController<AuthSession?>.broadcast();
  @override
  AuthSession? get currentSession => null;
  @override
  Stream<AuthSession?> get authChanges => _auth.stream;
  @override
  Future<AuthSession> signInWithEmail(String email, String password) => throw UnimplementedError();
  @override
  Future<AuthSession> signUpWithEmail({required String email, required String password, String? displayName}) => throw UnimplementedError();
  @override
  Future<AuthSession> signInWithGoogle() => throw UnimplementedError();
  @override
  Future<void> sendEmailSignInLink(String email) async {}
  @override
  Future<AuthSession?> refreshSession() async => null;
  @override
  void restoreSession(AuthSession session) {}
  @override
  Future<void> signOut() async {}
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

Future<({AuthController auth, LedgerController ledger, PeopleController people, _FakeGateway gw})> _seed() async {
  final store = LocalStore(prefs: _MemPrefs());
  final gw = _FakeGateway();
  final ledger = LedgerController(gateway: gw, store: store);
  final people = PeopleController(gateway: gw, store: store, ledger: ledger);
  final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
  await auth.continueAsGuest();
  await ledger.completeOnboarding(
    currency: 'PKR', monthStartDay: 1, weekStartDay: 'Monday',
    wallets: const [
      LedgerAccount(id: 'w_meezan', name: 'Meezan', accountClass: AccountClass.asset, subtype: 'bank', balanceMinor: 5000000, isPrimary: true),
      LedgerAccount(id: 'w_cash', name: 'Cash', accountClass: AccountClass.asset, subtype: 'cash', balanceMinor: 1000000),
    ],
  );
  final now = DateTime.now();
  final secondEntryAt = now.day > 1 ? DateTime(now.year, now.month, now.day - 1, 12) : DateTime(now.year, now.month, 1, 0, 5);
  await ledger.addExpense(amountMinor: 50000, category: 'Food', memo: 'Morning Coffee', walletId: 'w_cash', occurredAt: now);
  await ledger.addExpense(amountMinor: 120000, category: 'Transport', memo: 'Airport Ride', walletId: 'w_meezan', occurredAt: secondEntryAt);
  await people.addContact(id: 'c_ali', name: 'Ali');
  await people.addContact(id: 'c_sara', name: 'Sara');
  await people.recordTabCharge(counterpartyId: 'c_ali', amountMinor: 80000, youPaid: false, memo: 'Dinner tab');
  return (auth: auth, ledger: ledger, people: people, gw: gw);
}

Widget _wrap(({AuthController auth, LedgerController ledger, PeopleController people, _FakeGateway gw}) env, Widget child) => AppScope(
      auth: env.auth, ledger: env.ledger, people: env.people,
      child: MaterialApp(theme: SaldoV3Theme.light(), home: child),
    );

void main() {
  test('Money.evaluateExpression and formatEditable handle exact rational rounding and malformed commas', () {
    expect(Money.evaluateExpression('1200+350', currency: 'PKR'), 155000);
    expect(Money.evaluateExpression('1000-250', currency: 'PKR'), 75000);
    expect(Money.evaluateExpression('450+', currency: 'PKR'), 45000);
    expect(Money.evaluateExpression('250*3', currency: 'PKR'), 75000);
    expect(Money.evaluateExpression('1000/4', currency: 'PKR'), 25000);
    expect(Money.evaluateExpression('1.005+0', currency: 'PKR'), 101);
    expect(Money.evaluateExpression('1.005+0', currency: 'PKR'), Money.parseToMinor('1.005', currency: 'PKR'));
    expect(Money.evaluateExpression('1,200+350', currency: 'PKR'), 155000);
    expect(Money.evaluateExpression('1,23+1', currency: 'PKR'), isNull);
    expect(Money.evaluateExpression('12,50', currency: 'PKR'), isNull);
    expect(Money.evaluateExpression('100/0', currency: 'PKR'), isNull);
    expect(Money.evaluateExpression('', currency: 'PKR'), isNull);
    expect(Money.formatEditable(50050, currency: 'PKR'), '500.50');
    expect(Money.formatEditable(50000, currency: 'PKR'), '500');
    expect(Money.formatEditable(500, currency: 'JPY'), '500');
  });

  testWidgets('Home screen renders balance hero, wallets, People net, Spotlight bar + Split, day groups, and Filter sheet', (tester) async {
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    var peopleTapped = 0, splitTapped = 0;

    await tester.pumpWidget(_wrap(env, Scaffold(body: HomeScreen(onOpenPeople: () => peopleTapped++, onOpenSplit: () => splitTapped++))));
    await tester.pumpAndSettle();

    expect(find.text('Search or ask Saldo...'), findsOneWidget);
    expect(find.text('Split'), findsOneWidget);
    expect(find.text('Total available'), findsOneWidget);
    // Initial 50,000 + 10,000 - 500 - 1,200 = 58,300
    expect(find.text('Rs 58,300'), findsOneWidget);
    expect(find.text('Meezan'), findsWidgets);
    expect(find.text('Cash'), findsWidgets);
    expect(find.text('You owe'), findsOneWidget);
    expect(find.text('Rs 800'), findsWidgets);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Morning Coffee'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Airport Ride'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Airport Ride'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split'));
    await tester.tap(find.text('You owe'));
    await tester.pumpAndSettle();
    expect(splitTapped, 1);
    expect(peopleTapped, 1);

    // Open Filter sheet and filter by Transport category
    await tester.ensureVisible(find.byIcon(Icons.tune_rounded));
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Filter activity'), findsOneWidget);
    await tester.ensureVisible(find.text('Transport').last);
    await tester.tap(find.text('Transport').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(find.text('Airport Ride'), findsOneWidget);
    expect(find.text('Morning Coffee'), findsNothing);
    expect(find.textContaining('Filtered by: Transport'), findsOneWidget);

    // Clear filter and verify entry detail sheet inline edit + delete works cleanly
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Morning Coffee'), findsOneWidget);

    await tester.tap(find.text('Morning Coffee'));
    await tester.pumpAndSettle();
    expect(find.text('Transaction details'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '700');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    // 58,300 - 200 extra = 58,100
    expect(find.text('Rs 58,100'), findsOneWidget);
  });

  testWidgets('Quick Add keypad evaluates 1200+350 into Rs 1,550 expense and supports Transfer mode', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() { tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio(); });
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });

    await tester.pumpWidget(_wrap(env, const AppShell()));
    await tester.pumpAndSettle();
    expect(find.text('Rs 58,300'), findsOneWidget);

    // Open Quick Add from AppShell center +
    await tester.tap(find.bySemanticsLabel('Quick add'));
    await tester.pumpAndSettle();

    // Tap 1200+350 on keypad
    for (final key in ['1', '2', '0', '0', '+', '3', '5', '0']) {
      await tester.tap(find.bySemanticsLabel(key).last);
      await tester.pump();
    }
    expect(find.text('= Rs 1,550'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Team Lunch');
    await tester.tap(find.text('Save expense'));
    await tester.pumpAndSettle();

    // Balance drops 58,300 -> 56,750 and Team Lunch appears in Home feed
    expect(find.text('Rs 56,750'), findsOneWidget);
    expect(find.text('Team Lunch'), findsOneWidget);

    // Open Quick Add again for Transfer mode: transfer 2000 from Meezan to Cash
    await tester.tap(find.bySemanticsLabel('Quick add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();
    for (final key in ['2', '0', '0', '0']) {
      await tester.tap(find.bySemanticsLabel(key).last);
      await tester.pump();
    }
    await tester.tap(find.text('Save transfer'));
    await tester.pumpAndSettle();

    // Total available stays unchanged at 56,750 while Cash increases by 2,000 (9,500 -> 11,500)
    expect(find.text('Rs 56,750'), findsOneWidget);
    expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, 1150000);
  });

  testWidgets('Plan screen toggles Budgets | Packages, adds budget with live spend, adds package and logs payment', (tester) async {
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });

    await tester.pumpWidget(_wrap(env, const Scaffold(body: PlanScreen())));
    await tester.pumpAndSettle();

    // Add Food budget of 2,000 (Food spend this month is already Rs 500 -> 25%)
    await tester.tap(find.text('New budget').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '2000');
    await tester.tap(find.text('Save budget'));
    await tester.pumpAndSettle();

    expect(find.text('Food'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('Rs 1,500 left'), findsOneWidget);

    // Switch to Packages tab
    await tester.tap(find.text('Packages'));
    await tester.pumpAndSettle();
    expect(find.text('No packages yet'), findsOneWidget);

    // Add Spotify package
    await tester.tap(find.text('Add package').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Spotify');
    await tester.enterText(find.byType(TextField).at(1), '500');
    await tester.tap(find.text('Save package'));
    await tester.pumpAndSettle();

    expect(find.text('Spotify'), findsOneWidget);
    final beforeDue = env.ledger.state.subscriptions.first.nextDueAt;
    final beforeAvail = env.ledger.state.summary.availableMinor;

    // 1-tap Log payment advances due date by 30 days and posts Rs 500 expense
    await tester.tap(find.text('Log payment'));
    await tester.pumpAndSettle();
    expect(env.ledger.state.subscriptions.first.nextDueAt.difference(beforeDue).inDays, 30);
    expect(env.ledger.state.summary.availableMinor, beforeAvail - 50000);
  });

  testWidgets('Spotlight Command Sheet runs 0ms search, Always-Confirm AI card with live pill edit, Confirm + Undo, and Clarify chips', (tester) async {
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    final engine = AiCommandEngine(apiKey: '');

    await tester.pumpWidget(_wrap(env, Scaffold(body: Builder(builder: (ctx) => Center(child: FilledButton(onPressed: () => showCommandSheet(ctx, engine: engine), child: const Text('Open')))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // 1. 0 ms local search finds entry "Morning Coffee" and contact "Ali"
    await tester.enterText(find.byType(TextField).first, 'Coffee');
    await tester.pump();
    expect(find.text('Morning Coffee'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Ali');
    await tester.pump();
    expect(find.text('Ali'), findsAtLeastNWidgets(2));
    expect(find.text('You owe Rs 800'), findsOneWidget);

    // 2. Ask AI on split prompt -> Always-Confirm card WITHOUT mutating ledger beforehand!
    final entriesBefore = env.ledger.state.entries.length;
    final meezanBefore = env.ledger.state.accounts.firstWhere((w) => w.id == 'w_meezan').balanceMinor;
    await tester.enterText(find.byType(TextField).first, 'split 3000 dinner with Ali and Sara');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Ask Saldo'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm first'), findsOneWidget);
    expect(find.text('Split Dinner'), findsOneWidget);
    expect(env.ledger.state.entries.length, entriesBefore);
    expect(env.ledger.state.accounts.firstWhere((w) => w.id == 'w_meezan').balanceMinor, meezanBefore);

    // Toggle wallet pill -> cycles Meezan -> Cash -> Outside wallets -> Meezan!
    await tester.tap(find.text('Meezan').last);
    await tester.pumpAndSettle();
    expect(find.text('Cash'), findsWidgets);

    await tester.tap(find.text('Cash').last);
    await tester.pumpAndSettle();
    expect(find.text('Outside wallets'), findsOneWidget);
    expect(find.text('Untouched'), findsOneWidget);

    // Toggle back to wallet so Confirm deducts Meezan and Undo is available
    await tester.tap(find.text('Outside wallets'));
    await tester.pumpAndSettle();
    expect(find.text('Meezan'), findsWidgets);

    // Cycle SplitMode pill (Equal -> Exact -> % -> Shares -> Equal) without dead-ending Confirm!
    await tester.tap(find.text('Split: Equal'));
    await tester.pumpAndSettle();
    expect(find.text('Split: Exact'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm')).onPressed, isNotNull);
    await tester.tap(find.text('Split: Exact'));
    await tester.pumpAndSettle();
    expect(find.text('Split: %'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm')).onPressed, isNotNull);
    await tester.tap(find.text('Split: %'));
    await tester.pumpAndSettle();
    expect(find.text('Split: Shares'), findsOneWidget);
    await tester.tap(find.text('Split: Shares'));
    await tester.pumpAndSettle();
    expect(find.text('Split: Equal'), findsOneWidget);

    // Tap Confirm -> deducts 3,000 from Meezan and shows Undo button
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(env.ledger.state.accounts.firstWhere((w) => w.id == 'w_meezan').balanceMinor, meezanBefore - 300000);

    // Tap Undo -> restores Meezan balance and marks Undone!
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Undone'), findsOneWidget);
    expect(env.ledger.state.accounts.firstWhere((w) => w.id == 'w_meezan').balanceMinor, meezanBefore);

    // 3. Ambiguous prompt ("paid Ali 500" when you owe Ali 800) shows clarify chips!
    await tester.enterText(find.byType(TextField).first, 'paid Ali 500');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Ask Saldo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Settle'), findsOneWidget);
    expect(find.textContaining('loan'), findsOneWidget);

    // Tapping clarify chip resolves immediately into a Confirm Card
    await tester.tap(find.textContaining('Settle').first);
    await tester.pumpAndSettle();
    expect(find.text('Settle with Ali'), findsOneWidget);
    expect(find.text('Confirm first'), findsOneWidget);
  });

  testWidgets('HomeScreen and PlanScreen render with zero RenderFlex overflow across all 4 viewports', (tester) async {
    const viewports = [Size(360, 800), Size(390, 844), Size(768, 1024), Size(1280, 800)];
    addTearDown(() { tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio(); });
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    await env.ledger.upsertBudget(const BudgetLimit(id: 'b1', category: 'Food', limitMinor: 200000));
    await env.ledger.upsertSubscription(RecurringPlan(id: 'p1', name: 'Fiber Internet', amountMinor: 450000, nextDueAt: DateTime.now().add(const Duration(days: 3))));

    for (final size in viewports) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      for (final screen in const [HomeScreen(), PlanScreen()]) {
        await tester.pumpWidget(_wrap(env, Scaffold(body: screen)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Overflow on $screen at $size');
      }
    }
  });

  testWidgets('QuickAddSheet guards empty wallets and supports explicit Other-paid payer + deduplicated live preview', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() { tester.view.resetPhysicalSize(); tester.view.resetDevicePixelRatio(); });

    // 1. Empty wallet guard shows inline Add wallet CTA and prevents crash.
    final emptyStore = LocalStore(prefs: _MemPrefs());
    final emptyGw = _FakeGateway();
    final emptyLedger = LedgerController(gateway: emptyGw, store: emptyStore);
    final emptyPeople = PeopleController(gateway: emptyGw, store: emptyStore, ledger: emptyLedger);
    final emptyAuth = AuthController(gateway: emptyGw, store: emptyStore, ledger: emptyLedger, people: emptyPeople);
    addTearDown(() { emptyAuth.dispose(); emptyPeople.dispose(); emptyLedger.dispose(); emptyGw.dispose(); });
    await emptyAuth.continueAsGuest();
    final emptyEnv = (auth: emptyAuth, ledger: emptyLedger, people: emptyPeople, gw: emptyGw);

    await tester.pumpWidget(_wrap(emptyEnv, Scaffold(body: Builder(builder: (ctx) => Center(child: FilledButton(onPressed: () => showQuickAddSheet(ctx), child: const Text('QA')))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('QA'));
    await tester.pumpAndSettle();
    expect(find.text('Add wallet'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('5').last);
    await tester.pump();
    await tester.tap(find.text('Save expense'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Add a wallet first'), findsOneWidget);
    Navigator.of(tester.element(find.text('Save expense'))).pop();
    await tester.pumpAndSettle();

    // 2. Multi-participant Split with Other paid selects Sara explicitly and deduplicates preview.
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    await tester.pumpWidget(_wrap(env, Scaffold(body: Builder(builder: (ctx) => Center(child: FilledButton(onPressed: () => showQuickAddSheet(ctx, initialMode: QuickAddMode.split), child: const Text('SplitQA')))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SplitQA'));
    await tester.pumpAndSettle();

    // Select Sara in addition to Ali (default selected) -> 3 people total.
    await tester.tap(find.text('Sara'));
    await tester.pumpAndSettle();
    for (final key in ['3', '0', '0', '0']) {
      await tester.tap(find.bySemanticsLabel(key).last);
      await tester.pump();
    }
    expect(find.textContaining('Equal split (3 people)'), findsOneWidget);

    // Typing "Ali" (already selected) must deduplicate and stay at 3 people!
    await tester.enterText(find.byType(TextField).first, 'Ali');
    await tester.pump();
    expect(find.textContaining('Equal split (3 people)'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    // Switch to Other paid -> Keep outside wallets hides and Paid by selector appears.
    await tester.tap(find.text('Other paid'));
    await tester.pumpAndSettle();
    expect(find.text('Keep outside wallets'), findsNothing);
    expect(find.text('Paid by'), findsOneWidget);

    // Choose Sara as explicit payer and save.
    await tester.tap(find.text('Sara').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save split'));
    await tester.pumpAndSettle();

    final grp = env.people.state.groups.last;
    final nets = env.people.groupNetBalancesMinor(grp.id);
    // Sara paid 3,000 for 3 people -> Sara is owed +2,000; self & Ali each owe -1,000!
    expect(nets['c_sara'], 200000);
    expect(nets['self'], -100000);
    expect(nets['c_ali'], -100000);
  });

  testWidgets('PlanScreen guards empty wallets and Plan/Filter forms preserve fractional 500.50 amounts', (tester) async {
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    await env.ledger.upsertBudget(const BudgetLimit(id: 'b_frac', category: 'Food', limitMinor: 50050));
    await env.ledger.upsertSubscription(RecurringPlan(id: 'p_frac', name: 'Cloud Plan', amountMinor: 50050, nextDueAt: DateTime.now().add(const Duration(days: 2))));

    await tester.pumpWidget(_wrap(env, const Scaffold(body: PlanScreen())));
    await tester.pumpAndSettle();

    // Opening fractional budget edit form preserves "500.50" (not truncated to "500")!
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    expect(find.text('500.50'), findsOneWidget);
    Navigator.of(tester.element(find.text('Save budget'))).pop();
    await tester.pumpAndSettle();

    // Opening fractional package edit form preserves "500.50"!
    await tester.tap(find.text('Packages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cloud Plan'));
    await tester.pumpAndSettle();
    expect(find.text('500.50'), findsOneWidget);
    Navigator.of(tester.element(find.text('Save package'))).pop();
    await tester.pumpAndSettle();

    // Empty-wallet PlanScreen shows SnackBar guard instead of throwing when tapping Log payment.
    final emptyStore = LocalStore(prefs: _MemPrefs());
    final emptyGw = _FakeGateway();
    final emptyLedger = LedgerController(gateway: emptyGw, store: emptyStore);
    final emptyPeople = PeopleController(gateway: emptyGw, store: emptyStore, ledger: emptyLedger);
    final emptyAuth = AuthController(gateway: emptyGw, store: emptyStore, ledger: emptyLedger, people: emptyPeople);
    addTearDown(() { emptyAuth.dispose(); emptyPeople.dispose(); emptyLedger.dispose(); emptyGw.dispose(); });
    await emptyAuth.continueAsGuest();
    await emptyLedger.upsertSubscription(RecurringPlan(id: 'p_e', name: 'Fiber', amountMinor: 50000, nextDueAt: DateTime.now()));
    final emptyEnv = (auth: emptyAuth, ledger: emptyLedger, people: emptyPeople, gw: emptyGw);

    await tester.pumpWidget(_wrap(emptyEnv, const Scaffold(body: PlanScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Packages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log payment'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Add a wallet first'), findsOneWidget);

    // Filter sheet preserves fractional minMinor/maxMinor (50050 -> "500.50").
    await tester.pumpWidget(_wrap(env, Scaffold(body: Builder(builder: (ctx) => Center(child: FilledButton(
      onPressed: () => showFilterSheet(ctx, current: const LedgerFilter(minMinor: 50050, maxMinor: 125075), ledger: env.ledger.state),
      child: const Text('OpenFilter'),
    ))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OpenFilter'));
    await tester.pumpAndSettle();
    expect(find.text('500.50'), findsOneWidget);
    expect(find.text('1250.75'), findsOneWidget);
  });

  testWidgets('CommandSheet locks draft-editing pills and input while confirmation is in flight', (tester) async {
    final env = await _seed();
    addTearDown(() { env.auth.dispose(); env.people.dispose(); env.ledger.dispose(); env.gw.dispose(); });
    final gate = Completer<void>();
    final slowEngine = _SlowConfirmEngine(gate);

    await tester.pumpWidget(_wrap(env, Scaffold(body: Builder(builder: (ctx) => Center(child: FilledButton(onPressed: () => showCommandSheet(ctx, engine: slowEngine), child: const Text('Cmd')))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cmd'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'spent 500 on coffee from cash');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Ask Saldo'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm first'), findsOneWidget);

    // Start confirming (blocks on gate).
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pump();

    // Input field is locked and tapping wallet pill while confirming does NOT mutate the draft.
    expect(tester.widget<TextField>(find.byType(TextField).first).enabled, isFalse);
    await tester.tap(find.text('Cash').last);
    await tester.pump();
    expect(find.text('Cash'), findsWidgets);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
  });
}

class _SlowConfirmEngine extends AiCommandEngine {
  _SlowConfirmEngine(this.gate) : super(apiKey: '');
  final Completer<void> gate;

  @override
  Future<AiExecutionResult> executeConfirmed({required AiActionDraft draft, required LedgerController ledger, required PeopleController people}) async {
    await gate.future;
    return super.executeConfirmed(draft: draft, ledger: ledger, people: people);
  }
}
