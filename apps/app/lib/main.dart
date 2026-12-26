/// Entry point and root widget wiring Saldo° v3 [AppScope] and [SaldoV3Theme].
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'data/backend_gateway.dart';
import 'data/local_store.dart';
import 'data/services/notification_service.dart';
import 'features/auth/onboarding_screen.dart';
import 'features/auth/welcome_screen.dart';
import 'features/shell/app_shell.dart';
import 'state/app_scope.dart';
import 'state/auth_controller.dart';
import 'state/ledger_controller.dart';
import 'state/people_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(SaldoApp(firebaseReady: await initializeFirebaseSafely()));
}

/// Root widget wiring pure Saldo° v3 controllers, theme, and root route gate.
class SaldoApp extends StatefulWidget {
  const SaldoApp({
    super.key,
    this.v3AuthController,
    this.v3LedgerController,
    this.v3PeopleController,
    this.v3LocalStore,
    this.v3Gateway,
    this.firebaseReady = false,
  });

  final AuthController? v3AuthController;
  final LedgerController? v3LedgerController;
  final PeopleController? v3PeopleController;
  final LocalStore? v3LocalStore;
  final BackendGateway? v3Gateway;
  final bool firebaseReady;

  @override
  State<SaldoApp> createState() => _SaldoAppState();
}

class _SaldoAppState extends State<SaldoApp> with WidgetsBindingObserver {
  final _navKey = GlobalKey<NavigatorState>();
  BackendGateway? _ownedGateway;
  late AuthController _v3Auth;
  late LedgerController _v3Ledger;
  late PeopleController _v3People;
  late bool _ownsV3Auth, _ownsV3Ledger, _ownsV3People;
  bool _v3Bootstrapping = false, _wasV3SignedIn = false, _wasV3RealAccount = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setupV3();
  }

  void _setupV3() {
    _ownsV3Auth = widget.v3AuthController == null;
    _ownsV3Ledger = widget.v3LedgerController == null;
    _ownsV3People = widget.v3PeopleController == null;
    final store = widget.v3LocalStore ?? LocalStore();
    var gw = widget.v3Gateway;
    if ((_ownsV3Auth || _ownsV3Ledger || _ownsV3People) && gw == null) {
      _ownedGateway = createDefaultGateway(firebaseInitialized: widget.firebaseReady);
      gw = _ownedGateway;
    }
    _v3Ledger = widget.v3LedgerController ?? LedgerController(gateway: gw!, store: store);
    _v3People = widget.v3PeopleController ?? PeopleController(gateway: gw!, store: store, ledger: _v3Ledger);
    _v3Auth = widget.v3AuthController ?? AuthController(gateway: gw!, store: store, ledger: _v3Ledger, people: _v3People);
    if (!_ownsV3Auth && (_ownsV3Ledger || _ownsV3People)) {
      _v3Auth.attachControllers(ledger: _v3Ledger, people: _v3People);
    }
    _wasV3SignedIn = _v3Auth.state.signedIn;
    _wasV3RealAccount = _v3Auth.state.signedIn && !_v3Auth.state.isGuest;
    _v3Auth.addListener(_onV3Auth);
    _v3Bootstrapping = _ownsV3Auth;
    if (_v3Bootstrapping) unawaited(_bootstrapV3());
  }

  void _disposeV3() {
    _v3Auth.removeListener(_onV3Auth);
    if (_ownsV3Auth) _v3Auth.dispose();
    if (_ownsV3People) _v3People.dispose();
    if (_ownsV3Ledger) _v3Ledger.dispose();
    _ownedGateway?.dispose();
    _ownedGateway = null;
  }

  @override
  void didUpdateWidget(covariant SaldoApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    final v3Changed = widget.v3AuthController != oldWidget.v3AuthController ||
        widget.v3LedgerController != oldWidget.v3LedgerController ||
        widget.v3PeopleController != oldWidget.v3PeopleController ||
        widget.v3LocalStore != oldWidget.v3LocalStore ||
        widget.v3Gateway != oldWidget.v3Gateway;
    if (v3Changed) {
      _disposeV3();
      _setupV3();
    }
  }

  Future<void> _bootstrapV3() async {
    try {
      await _v3Auth.initialize();
      if (widget.v3LocalStore == null && widget.v3Gateway == null) {
        unawaited(NotificationService().ensureCompulsoryScheduled());
      }
    } catch (_) {
      // Degrade gracefully to WelcomeScreen on unexpected startup failure.
    } finally {
      if (mounted) setState(() => _v3Bootstrapping = false);
    }
  }

  void _onV3Auth() {
    final st = _v3Auth.state;
    final nowSignedIn = st.signedIn;
    final nowReal = st.signedIn && !st.isGuest;
    if ((nowSignedIn && !_wasV3SignedIn) || (nowReal && !_wasV3RealAccount)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = mounted ? _navKey.currentState : null;
        if (nav != null && nav.canPop()) nav.popUntil((r) => r.isFirst);
      });
    }
    _wasV3SignedIn = nowSignedIn;
    _wasV3RealAccount = nowReal;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_v3Ledger.flushPendingSync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeV3();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
        auth: _v3Auth,
        ledger: _v3Ledger,
        people: _v3People,
        child: MaterialApp(
          navigatorKey: _navKey,
          title: 'Saldo',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const BouncingScrollBehavior(),
          theme: SaldoV3Theme.light(),
          home: _V3RootGate(isBootstrapping: _v3Bootstrapping),
        ),
      );
}

class _V3RootGate extends StatelessWidget {
  const _V3RootGate({required this.isBootstrapping});
  final bool isBootstrapping;

  @override
  Widget build(BuildContext context) {
    if (isBootstrapping) return const _StartupSkeleton();
    final auth = AppScope.authOf(context), ledger = AppScope.ledgerOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([auth, ledger]),
      builder: (_, _) {
        if (!auth.state.signedIn) return const WelcomeScreen();
        if (!ledger.state.onboardingCompleted) return const OnboardingScreen();
        return const AppShell();
      },
    );
  }
}

class _StartupSkeleton extends StatelessWidget {
  const _StartupSkeleton();

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: SaldoColors.canvas,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SaldoWordmark(fontSize: 28),
                    SizedBox(height: 24),
                    SaldoCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SaldoSkeleton(width: 140, height: 14),
                          SizedBox(height: 14),
                          SaldoSkeleton(width: 220, height: 28),
                          SizedBox(height: 18),
                          SaldoSkeleton(height: 44, radius: 14),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
