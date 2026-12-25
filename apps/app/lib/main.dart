/// Entry point and root widget wiring [SaldoScope] and [SaldoTheme].
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'core/theme/saldo_theme.dart';
import 'data/services/notification_service.dart';
import 'data/state/ledger_notifier.dart';
import 'ui/auth/welcome_screen.dart';
import 'ui/onboarding/onboarding_screen.dart';
import 'ui/shell/app_shell.dart';

void main() => runApp(const SaldoApp());

/// Root application widget that provides auth and ledger state via [SaldoScope].
class SaldoApp extends StatefulWidget {
  const SaldoApp({
    super.key,
    this.authController,
    this.ledgerController,
  });

  final AuthController? authController;
  final LedgerController? ledgerController;

  @override
  State<SaldoApp> createState() => _SaldoAppState();
}

class _SaldoAppState extends State<SaldoApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late AuthController _auth;
  late LedgerController _ledger;
  late bool _ownsAuth;
  late bool _ownsLedger;
  bool _wasRealAccountSession = false;

  bool _isRealAccountSession(AuthState s) =>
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
    _auth = widget.authController ?? AuthController();
    _ledger = widget.ledgerController ?? LedgerController();
    _auth.attachLedger(_ledger);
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
    }
  }

  @override
  void didUpdateWidget(covariant SaldoApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.authController != oldWidget.authController) {
      _auth.removeListener(_handleAuthTransition);
      if (_ownsAuth) _auth.dispose();
      _ownsAuth = widget.authController == null;
      _auth = widget.authController ?? AuthController();
      _wasRealAccountSession = _isRealAccountSession(_auth.state);
      _auth.addListener(_handleAuthTransition);
      if (_ownsAuth) {
        unawaited(_auth.initialize());
      }
    }
    if (widget.ledgerController != oldWidget.ledgerController) {
      if (_ownsLedger) _ledger.dispose();
      _ownsLedger = widget.ledgerController == null;
      _ledger = widget.ledgerController ?? LedgerController();
    }
    _auth.attachLedger(_ledger);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_handleAuthTransition);
    if (_ownsAuth) _auth.dispose();
    if (_ownsLedger) _ledger.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SaldoScope(
      auth: _auth,
      ledger: _ledger,
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'Saldo',
        debugShowCheckedModeBanner: false,
        theme: SaldoTheme.light(),
        home: const _SaldoRootGate(),
      ),
    );
  }
}

class _SaldoRootGate extends StatelessWidget {
  const _SaldoRootGate();

  @override
  Widget build(BuildContext context) {
    final auth = SaldoScope.authOf(context);
    final ledger = SaldoScope.ledgerOf(context);
    if (!auth.state.signedIn) return const WelcomeScreen();
    if (!auth.state.isDemo && !ledger.state.onboardingCompleted) {
      return const OnboardingScreen();
    }
    return const AppShell();
  }
}
