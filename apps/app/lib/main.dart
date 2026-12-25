/// Entry point and root widget wiring [SaldoScope] and [SaldoTheme].
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'core/theme/saldo_theme.dart';
import 'data/backend_gateway.dart';
import 'data/local_store.dart';
import 'data/services/notification_service.dart';
import 'data/state/ledger_notifier.dart' as legacy;
import 'state/app_scope.dart';
import 'state/auth_controller.dart';
import 'state/ledger_controller.dart';
import 'state/people_controller.dart';
import 'ui/auth/welcome_screen.dart';
import 'ui/onboarding/onboarding_screen.dart';
import 'ui/shell/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final firebaseReady = await initializeFirebaseSafely();
  runApp(SaldoApp(firebaseReady: firebaseReady));
}

/// Root application widget wiring both [AppScope] (v3) and legacy [legacy.SaldoScope].
class SaldoApp extends StatefulWidget {
  const SaldoApp({
    super.key,
    this.authController,
    this.ledgerController,
    this.v3AuthController,
    this.v3LedgerController,
    this.v3PeopleController,
    this.firebaseReady = false,
  });

  final legacy.AuthController? authController;
  final legacy.LedgerController? ledgerController;
  final AuthController? v3AuthController;
  final LedgerController? v3LedgerController;
  final PeopleController? v3PeopleController;
  final bool firebaseReady;

  @override
  State<SaldoApp> createState() => _SaldoAppState();
}

class _SaldoAppState extends State<SaldoApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late legacy.AuthController _auth;
  late legacy.LedgerController _ledger;
  late bool _ownsAuth;
  late bool _ownsLedger;
  BackendGateway? _gateway;
  late AuthController _v3Auth;
  late LedgerController _v3Ledger;
  late PeopleController _v3People;
  late bool _ownsV3Auth;
  late bool _ownsV3Ledger;
  late bool _ownsV3People;
  bool _wasRealAccountSession = false;

  bool _isRealAccountSession(legacy.AuthState s) =>
      s.signedIn && !s.isDemo && s.userId != 'offline';

  void _handleAuthTransition() {
    final isNowReal = _isRealAccountSession(_auth.state);
    if (isNowReal && !_wasRealAccountSession) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final nav = _navigatorKey.currentState;
        if (nav != null && nav.canPop()) {
          nav.popUntil((route) => route.isFirst);
        }
      });
    }
    _wasRealAccountSession = isNowReal;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsAuth = widget.authController == null;
    _ownsLedger = widget.ledgerController == null;
    _auth = widget.authController ?? legacy.AuthController();
    _ledger = widget.ledgerController ?? legacy.LedgerController();
    _auth.attachLedger(_ledger);

    _ownsV3Auth = widget.v3AuthController == null;
    _ownsV3Ledger = widget.v3LedgerController == null;
    _ownsV3People = widget.v3PeopleController == null;
    final store = LocalStore();
    if (_ownsV3Auth || _ownsV3Ledger || _ownsV3People) {
      _gateway = createDefaultGateway(firebaseInitialized: widget.firebaseReady);
    }
    _v3Ledger = widget.v3LedgerController ??
        LedgerController(gateway: _gateway!, store: store);
    _v3People = widget.v3PeopleController ??
        PeopleController(gateway: _gateway!, store: store, ledger: _v3Ledger);
    _v3Auth = widget.v3AuthController ??
        AuthController(
          gateway: _gateway!,
          store: store,
          ledger: _v3Ledger,
          people: _v3People,
        );
    if (_ownsAuth && _ownsV3Auth) unawaited(_v3Auth.initialize());

    _wasRealAccountSession = _isRealAccountSession(_auth.state);
    _auth.addListener(_handleAuthTransition);
    if (_ownsAuth) {
      unawaited(_auth.initialize());
      unawaited(NotificationService().ensureCompulsoryScheduled());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_ledger.flushPendingSync());
      unawaited(_v3Ledger.flushPendingSync());
    }
  }

  @override
  void didUpdateWidget(covariant SaldoApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.authController != oldWidget.authController) {
      _auth.removeListener(_handleAuthTransition);
      if (_ownsAuth) _auth.dispose();
      _ownsAuth = widget.authController == null;
      _auth = widget.authController ?? legacy.AuthController();
      _wasRealAccountSession = _isRealAccountSession(_auth.state);
      _auth.addListener(_handleAuthTransition);
      if (_ownsAuth) {
        unawaited(_auth.initialize());
      }
    }
    if (widget.ledgerController != oldWidget.ledgerController) {
      if (_ownsLedger) _ledger.dispose();
      _ownsLedger = widget.ledgerController == null;
      _ledger = widget.ledgerController ?? legacy.LedgerController();
    }
    _auth.attachLedger(_ledger);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_handleAuthTransition);
    if (_ownsAuth) _auth.dispose();
    if (_ownsLedger) _ledger.dispose();
    if (_ownsV3Auth) _v3Auth.dispose();
    if (_ownsV3People) _v3People.dispose();
    if (_ownsV3Ledger) _v3Ledger.dispose();
    _gateway?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      auth: _v3Auth,
      ledger: _v3Ledger,
      people: _v3People,
      child: legacy.SaldoScope(
        auth: _auth,
        ledger: _ledger,
        child: MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'Saldo',
          debugShowCheckedModeBanner: false,
          theme: SaldoTheme.light(),
          home: const _SaldoRootGate(),
        ),
      ),
    );
  }
}

class _SaldoRootGate extends StatelessWidget {
  const _SaldoRootGate();

  @override
  Widget build(BuildContext context) {
    final auth = legacy.SaldoScope.authOf(context);
    final ledger = legacy.SaldoScope.ledgerOf(context);
    if (!auth.state.signedIn) return const WelcomeScreen();
    if (!auth.state.isDemo && !ledger.state.onboardingCompleted) {
      return const OnboardingScreen();
    }
    return const AppShell();
  }
}
