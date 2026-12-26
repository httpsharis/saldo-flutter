import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/core/theme.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/local_store.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/features/auth/auth_forms.dart';
import 'package:saldo/features/auth/onboarding_screen.dart';
import 'package:saldo/features/auth/welcome_screen.dart';
import 'package:saldo/features/shell/app_shell.dart';
import 'package:saldo/main.dart';
import 'package:saldo/state/app_scope.dart';
import 'package:saldo/state/auth_controller.dart';
import 'package:saldo/state/ledger_controller.dart';
import 'package:saldo/state/people_controller.dart';

class _MemoryPrefs extends LocalPrefs {
  final Map<String, String> _data = {};
  @override
  Future<String?> getString(String key) async => _data[key];
  @override
  Future<void> setString(String key, String value) async => _data[key] = value;
  @override
  Future<void> remove(String key) async => _data.remove(key);
}

class _FakeGateway implements BackendGateway {
  AuthSession? _session;
  final _authCtrl = StreamController<AuthSession?>.broadcast();
  final List<String> calls = [];
  String? nextError;
  PersonalSnapshot remoteSnapshot = const PersonalSnapshot.empty();

  @override
  AuthSession? get currentSession => _session;

  @override
  Stream<AuthSession?> get authChanges => _authCtrl.stream;

  AuthSession _makeSession(String email, String provider, {String name = 'Amina'}) {
    final s = AuthSession(
      uid: 'uid-v3-1',
      email: email,
      displayName: name,
      idToken: 'tok-v3',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      provider: provider,
    );
    _session = s;
    _authCtrl.add(s);
    return s;
  }

  void _maybeThrow() {
    if (nextError != null) {
      final msg = nextError!;
      nextError = null;
      throw BackendException(msg, isAuthError: true);
    }
  }

  @override
  Future<AuthSession> signInWithEmail(String email, String password) async {
    calls.add('signInWithEmail:$email');
    _maybeThrow();
    return _makeSession(email, 'email');
  }

  @override
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    calls.add('signUpWithEmail:$email:${displayName ?? ''}');
    _maybeThrow();
    return _makeSession(email, 'email', name: displayName ?? 'Amina');
  }

  @override
  Future<AuthSession> signInWithGoogle() async {
    calls.add('signInWithGoogle');
    _maybeThrow();
    return _makeSession('amina@saldo.app', 'google');
  }

  @override
  Future<void> sendEmailSignInLink(String email) async {
    calls.add('sendEmailSignInLink:$email');
    _maybeThrow();
  }

  @override
  Future<AuthSession?> refreshSession() async => _session;

  @override
  void restoreSession(AuthSession session) => _session = session;

  @override
  Future<void> signOut() async {
    calls.add('signOut');
    _session = null;
    _authCtrl.add(null);
  }

  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async => remoteSnapshot;

  @override
  Future<void> commitJournalBatch({
    required String uid,
    required JournalEntry entry,
    required Map<String, int> accountDeltasMinor,
    required MonthlyRollup? rollupDelta,
    String? voidEntryId,
    Map<String, int> counterpartyDeltasMinor = const {},
  }) async {}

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
  Stream<List<SharedRecord>> watchSharedTabs(String uid) => const Stream.empty();

  @override
  Stream<List<SharedRecord>> watchSharedGroups(String uid) => const Stream.empty();

  @override
  Stream<List<JournalEntry>> watchSharedEntries({
    required String kind,
    required String targetId,
  }) =>
      const Stream.empty();

  @override
  Future<void> appendSharedEntry({
    required String kind,
    required String targetId,
    required JournalEntry entry,
  }) async {}

  @override
  void dispose() => unawaited(_authCtrl.close());
}

void main() {
  test('Theme tokens forbid pure black, blue, purple and enforce tabular numerals', () {
    final theme = SaldoV3Theme.light();
    final palette = [
      SaldoColors.canvas,
      SaldoColors.surface,
      SaldoColors.surfaceMuted,
      SaldoColors.ink,
      SaldoColors.inkMuted,
      SaldoColors.inkWhisper,
      SaldoColors.hairline,
      SaldoColors.emerald,
      SaldoColors.emeraldBright,
      SaldoColors.emeraldSoft,
      SaldoColors.terracotta,
      SaldoColors.terracottaSoft,
      SaldoColors.amber,
      SaldoColors.amberSoft,
      theme.colorScheme.primary,
      theme.colorScheme.secondary,
      theme.colorScheme.surface,
      theme.colorScheme.onSurface,
      theme.colorScheme.error,
      theme.scaffoldBackgroundColor,
    ];
    const forbidden = {
      0xFF000000,
      0xFF2196F3,
      0xFF3B82F6,
      0xFF9C27B0,
      0xFF673AB7,
      0xFF8B5CF6,
    };
    for (final c in palette) {
      expect(forbidden.contains(c.toARGB32()), isFalse, reason: 'Forbidden color $c');
    }
    expect(SaldoColors.canvas, const Color(0xFFF7F7F4));
    expect(SaldoColors.ink, const Color(0xFF111312));
    expect(SaldoColors.inkWhisper, const Color(0xFF636B65));
    expect(SaldoColors.emerald, const Color(0xFF137336));
    expect(SaldoColors.terracotta, const Color(0xFFB53B0A));

    final numStyle = SaldoText.numeral(const TextStyle(fontSize: 28));
    expect(numStyle.fontFeatures, contains(const FontFeature.tabularFigures()));

    final physics = const BouncingScrollBehavior().getScrollPhysics(
      _FakeBuildContext(),
    );
    expect(physics, isA<BouncingScrollPhysics>());
    expect(
      theme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<CupertinoPageTransitionsBuilder>(),
    );
  });

  testWidgets(
    'Welcome -> Guest -> 4-step Onboarding -> AppShell and restart skips Welcome & Onboarding',
    (WidgetTester tester) async {
      final prefs = _MemoryPrefs();
      final store = LocalStore(prefs: prefs);
      final gw1 = _FakeGateway();
      addTearDown(gw1.dispose);

      await tester.pumpWidget(SaldoApp(v3LocalStore: store, v3Gateway: gw1));
      await tester.pumpAndSettle();

      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue as Guest'), findsOneWidget);

      await tester.tap(find.text('Continue as Guest'));
      await tester.pumpAndSettle();

      // Step 1: Currency
      expect(find.text('Choose your currency'), findsOneWidget);
      await tester.tap(find.text('USD'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 2: Billing cycle
      expect(find.text('Set your monthly cycle'), findsOneWidget);
      await tester.tap(find.text('15th'));
      await tester.tap(find.text('Sunday'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 3: Starting wallet (optional balance)
      expect(find.text('Add your first wallet'), findsOneWidget);
      await tester.tap(find.text('Bank'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Main Bank');
      await tester.enterText(find.byType(TextField).at(1), '2500');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 4: Summary -> Open Saldo
      expect(find.text('All set'), findsOneWidget);
      expect(find.textContaining('USD'), findsWidgets);
      expect(find.textContaining('Main Bank'), findsOneWidget);
      await tester.tap(find.text('Open Saldo'));
      await tester.pumpAndSettle();

      expect(find.byType(AppShell), findsOneWidget);
      expect(find.text('Home'), findsWidgets);

      // Recreate SaldoApp with the same LocalStore -> shows SaldoSkeleton while bootstrapping, then skips Welcome & Onboarding!
      final gw2 = _FakeGateway();
      addTearDown(gw2.dispose);
      await tester.pumpWidget(
        SaldoApp(key: const ValueKey('relaunch'), v3LocalStore: store, v3Gateway: gw2),
      );
      expect(find.byType(SaldoSkeleton), findsWidgets);
      expect(find.byType(WelcomeScreen), findsNothing);
      await tester.pumpAndSettle();

      expect(find.byType(WelcomeScreen), findsNothing);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(AppShell), findsOneWidget);
    },
  );

  testWidgets('Onboarding Step 3 allows skipping starting wallet cleanly at 0', (
    WidgetTester tester,
  ) async {
    final store = LocalStore(prefs: _MemoryPrefs());
    final gw = _FakeGateway();
    final ledger = LedgerController(gateway: gw, store: store);
    final people = PeopleController(gateway: gw, store: store, ledger: ledger);
    final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
    addTearDown(() {
      auth.dispose();
      people.dispose();
      ledger.dispose();
      gw.dispose();
    });
    await auth.continueAsGuest();

    await tester.pumpWidget(
      SaldoApp(
        v3AuthController: auth,
        v3LedgerController: ledger,
        v3PeopleController: people,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Skip for now'), findsOneWidget);
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();

    expect(find.text('All set'), findsOneWidget);
    await tester.tap(find.text('Open Saldo'));
    await tester.pumpAndSettle();

    expect(ledger.state.onboardingCompleted, isTrue);
    expect(ledger.state.accounts.first.balanceMinor, 0);
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('Email sign-in, sign-up, email link, and Google sign-in wire to BackendGateway', (
    WidgetTester tester,
  ) async {
    final store = LocalStore(prefs: _MemoryPrefs());
    final gw = _FakeGateway();
    final ledger = LedgerController(gateway: gw, store: store);
    final people = PeopleController(gateway: gw, store: store, ledger: ledger);
    final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
    addTearDown(() {
      auth.dispose();
      people.dispose();
      ledger.dispose();
      gw.dispose();
    });

    await tester.pumpWidget(
      SaldoApp(
        v3AuthController: auth,
        v3LedgerController: ledger,
        v3PeopleController: people,
      ),
    );
    await tester.pumpAndSettle();

    // Google sign-in from Welcome
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(gw.calls, contains('signInWithGoogle'));
    expect(auth.state.signedIn, isTrue);
    expect(find.byType(OnboardingScreen), findsOneWidget);

    // Sign out -> Welcome shows "Last used" pill on Google
    await tester.runAsync(auth.signOut);
    await tester.pumpAndSettle();
    expect(find.text('Last used'), findsOneWidget);

    // Open Email Sign-In form
    await tester.tap(find.text('Sign in with email'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthFormsScreen), findsOneWidget);

    // Validation rejects empty/bad fields before hitting gateway
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(gw.calls.where((c) => c.startsWith('signInWithEmail')), isEmpty);

    // Send email sign-in link
    await tester.enterText(find.byType(TextField).at(0), 'amina@saldo.app');
    await tester.tap(find.text('Send sign-in link'));
    await tester.pumpAndSettle();
    expect(gw.calls, contains('sendEmailSignInLink:amina@saldo.app'));
    expect(find.textContaining('Check your email'), findsOneWidget);

    // Backend error renders warm banner without raw codes + password visibility toggle works
    gw.nextError = 'Email or password did not match. Please try again.';
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(find.byTooltip('Hide password'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), 'wrongpass');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Email or password did not match. Please try again.'), findsOneWidget);

    // Switch to Create account and sign up
    await tester.tap(find.text('Create account').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Amina');
    await tester.enterText(find.byType(TextField).at(1), 'new@saldo.app');
    await tester.enterText(find.byType(TextField).at(2), 'secret123');
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(gw.calls, contains('signUpWithEmail:new@saldo.app:Amina'));
    expect(auth.state.signedIn, isTrue);
    expect(find.byType(OnboardingScreen), findsOneWidget);
  });

  testWidgets(
    'AppShell switches tabs, triggers Quick Add, and has zero overflow across all 4 viewports',
    (WidgetTester tester) async {
      const viewports = [
        Size(360, 800),
        Size(390, 844),
        Size(768, 1024),
        Size(1280, 800),
      ];
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final store = LocalStore(prefs: _MemoryPrefs());
      final gw = _FakeGateway();
      final ledger = LedgerController(gateway: gw, store: store);
      final people = PeopleController(gateway: gw, store: store, ledger: ledger);
      final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
      addTearDown(() {
        auth.dispose();
        people.dispose();
        ledger.dispose();
        gw.dispose();
      });

      for (final size in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        // Verify Welcome, AuthForms, and Onboarding have zero overflow
        for (final screen in const [
          WelcomeScreen(),
          AuthFormsScreen(),
          OnboardingScreen(),
        ]) {
          await tester.pumpWidget(
            AppScope(
              auth: auth,
              ledger: ledger,
              people: people,
              child: MaterialApp(theme: SaldoV3Theme.light(), home: screen),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Overflow on $screen at $size');
        }

        // Verify AppShell tab switching + Quick Add at each viewport
        var quickAddCount = 0;
        await tester.pumpWidget(
          AppScope(
            auth: auth,
            ledger: ledger,
            people: people,
            child: MaterialApp(
              theme: SaldoV3Theme.light(),
              home: AppShell(
                onQuickAdd: () => quickAddCount++,
                homeBuilder: (_) => const Center(child: Text('Body:Home')),
                peopleBuilder: (_) => const Center(child: Text('Body:People')),
                planBuilder: (_) => const Center(child: Text('Body:Plan')),
                profileBuilder: (_) => const Center(child: Text('Body:Profile')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Body:Home'), findsOneWidget);

        await tester.tap(find.text('People'));
        await tester.pumpAndSettle();
        expect(find.text('Body:People'), findsOneWidget);

        await tester.tap(find.text('Plan'));
        await tester.pumpAndSettle();
        expect(find.text('Body:Plan'), findsOneWidget);

        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();
        expect(find.text('Body:Profile'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Quick add'));
        await tester.pumpAndSettle();
        expect(quickAddCount, 1);
        expect(tester.takeException(), isNull, reason: 'Overflow on AppShell at $size');
      }
    },
  );

  testWidgets('AppShell IndexedStack preserves stateful TextField text across tab switches', (
    WidgetTester tester,
  ) async {
    final store = LocalStore(prefs: _MemoryPrefs());
    final gw = _FakeGateway();
    final ledger = LedgerController(gateway: gw, store: store);
    final people = PeopleController(gateway: gw, store: store, ledger: ledger);
    final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
    addTearDown(() { auth.dispose(); people.dispose(); ledger.dispose(); gw.dispose(); });

    await tester.pumpWidget(
      AppScope(
        auth: auth, ledger: ledger, people: people,
        child: MaterialApp(
          theme: SaldoV3Theme.light(),
          home: AppShell(
            homeBuilder: (_) => const _StatefulDraftBox(),
            peopleBuilder: (_) => const Center(child: Text('Body:People')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Coffee with Ali');
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    expect(find.text('Body:People'), findsOneWidget);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Coffee with Ali'), findsOneWidget);
  });

  testWidgets('SaldoPressable activates via keyboard Enter/Space and exposes semantic tap when excludeSemantics is true', (
    WidgetTester tester,
  ) async {
    var count = 0;
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: SaldoV3Theme.light(),
          home: Scaffold(
            body: Center(
              child: SaldoPressable(
                semanticLabel: 'Quick add',
                excludeSemantics: true,
                onTap: () => count++,
                child: const Icon(Icons.add_rounded),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Semantic tap action works even when excludeSemantics is true
      final node = tester.getSemantics(find.bySemanticsLabel('Quick add'));
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.tap(find.semantics.byLabel('Quick add'));
      await tester.pumpAndSettle();
      expect(count, 1);

      // Keyboard Tab -> Enter and Space both activate
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(count, 2);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(count, 3);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Onboarding rejects invalid/negative balance and recovers cleanly when save fails', (
    WidgetTester tester,
  ) async {
    final store = LocalStore(prefs: _MemoryPrefs());
    final gw = _FakeGateway();
    final ledger = _ThrowingOnceLedgerController(gateway: gw, store: store);
    final people = PeopleController(gateway: gw, store: store, ledger: ledger);
    final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
    addTearDown(() { auth.dispose(); people.dispose(); ledger.dispose(); gw.dispose(); });
    await auth.continueAsGuest();

    await tester.pumpWidget(
      SaldoApp(v3AuthController: auth, v3LedgerController: ledger, v3PeopleController: people),
    );
    await tester.pumpAndSettle();

    // Advance to Step 3
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Negative balance blocked with inline error
    await tester.enterText(find.byType(TextField).at(1), '-500');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('valid non-negative balance'), findsOneWidget);
    expect(find.text('Add your first wallet'), findsOneWidget);

    // Non-numeric balance blocked on swipe as well
    await tester.enterText(find.byType(TextField).at(1), 'abc');
    await tester.fling(find.text('Add your first wallet'), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('valid non-negative balance'), findsOneWidget);
    expect(find.text('Add your first wallet'), findsOneWidget);

    // Valid balance advances to Step 4
    await tester.enterText(find.byType(TextField).at(1), '1200');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('All set'), findsOneWidget);

    // First save fails -> recovers out of saving state and shows retryable banner
    await tester.tap(find.text('Open Saldo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save your setup'), findsOneWidget);
    expect(find.text('Open Saldo'), findsOneWidget);

    // Retry succeeds -> enters AppShell
    await tester.tap(find.text('Open Saldo'));
    await tester.pumpAndSettle();
    expect(ledger.state.onboardingCompleted, isTrue);
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('Guest to real account upgrade pops pushed auth routes back to root', (
    WidgetTester tester,
  ) async {
    final store = LocalStore(prefs: _MemoryPrefs());
    final gw = _FakeGateway();
    final ledger = LedgerController(gateway: gw, store: store);
    final people = PeopleController(gateway: gw, store: store, ledger: ledger);
    final auth = AuthController(gateway: gw, store: store, ledger: ledger, people: people);
    addTearDown(() { auth.dispose(); people.dispose(); ledger.dispose(); gw.dispose(); });

    await auth.continueAsGuest();
    await ledger.completeOnboarding(
      currency: 'PKR', monthStartDay: 1, weekStartDay: 'Monday',
      wallets: const [LedgerAccount(id: 'w1', name: 'Cash', accountClass: AccountClass.asset)],
    );

    await tester.pumpWidget(
      SaldoApp(v3AuthController: auth, v3LedgerController: ledger, v3PeopleController: people),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);

    // Push AuthFormsScreen from Guest AppShell (e.g. "Upgrade account")
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(nav.push<void>(MaterialPageRoute(builder: (_) => const AuthFormsScreen())));
    await tester.pumpAndSettle();
    expect(find.byType(AuthFormsScreen), findsOneWidget);

    // Signing in upgrades Guest -> real account and pops pushed route cleanly to root
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(auth.state.signedIn, isTrue);
    expect(auth.state.isGuest, isFalse);
    expect(find.byType(AuthFormsScreen), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
  });
}

class _StatefulDraftBox extends StatefulWidget {
  const _StatefulDraftBox();
  @override
  State<_StatefulDraftBox> createState() => _StatefulDraftBoxState();
}

class _StatefulDraftBoxState extends State<_StatefulDraftBox> {
  final _ctrl = TextEditingController();
  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(20), child: TextField(controller: _ctrl)));
}

class _ThrowingOnceLedgerController extends LedgerController {
  _ThrowingOnceLedgerController({required super.gateway, required super.store});
  bool _failedOnce = false;

  @override
  Future<void> completeOnboarding({
    required String currency, required int monthStartDay, required String weekStartDay,
    required List<LedgerAccount> wallets, List<BudgetLimit> initialBudgets = const [],
  }) async {
    if (!_failedOnce) {
      _failedOnce = true;
      throw StateError('Simulated storage write error');
    }
    return super.completeOnboarding(
      currency: currency, monthStartDay: monthStartDay, weekStartDay: weekStartDay,
      wallets: wallets, initialBudgets: initialBudgets,
    );
  }
}

class _FakeBuildContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
