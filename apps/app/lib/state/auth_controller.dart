/// Modular authentication controller for Saldo v3.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/backend_gateway.dart';
import '../data/local_store.dart';
import 'ledger_controller.dart';
import 'people_controller.dart';

/// Immutable UI authentication snapshot.
class AuthState {
  const AuthState({
    required this.signedIn,
    required this.isGuest,
    required this.uid,
    required this.email,
    required this.displayName,
    this.lastAuthMethod,
    this.isBusy = false,
    this.errorMessage,
    this.infoMessage,
  });

  const AuthState.signedOut({
    this.lastAuthMethod,
    this.errorMessage,
    this.infoMessage,
  })  : signedIn = false,
        isGuest = false,
        uid = '',
        email = '',
        displayName = '',
        isBusy = false;

  final bool signedIn;
  final bool isGuest;
  final String uid;
  final String email;
  final String displayName;
  final String? lastAuthMethod;
  final bool isBusy;
  final String? errorMessage;
  final String? infoMessage;

  AuthState copyWith({
    bool? signedIn,
    bool? isGuest,
    String? uid,
    String? email,
    String? displayName,
    String? lastAuthMethod,
    bool? isBusy,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
  }) =>
      AuthState(
        signedIn: signedIn ?? this.signedIn,
        isGuest: isGuest ?? this.isGuest,
        uid: uid ?? this.uid,
        email: email ?? this.email,
        displayName: displayName ?? this.displayName,
        lastAuthMethod: lastAuthMethod ?? this.lastAuthMethod,
        isBusy: isBusy ?? this.isBusy,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      );
}

/// Manages Firebase Auth sessions, offline Guest mode, and guest-to-user merge.
class AuthController extends ChangeNotifier {
  AuthController({
    required this._gateway,
    required this._store,
    this._ledger,
    this._people,
  }) {
    _ledger?.setActiveUserIdResolver(() => _state.signedIn ? _state.uid : null);
    _authSub = _gateway.authChanges.listen(_onGatewayAuthChange);
  }

  final BackendGateway _gateway;
  final LocalStore _store;
  LedgerController? _ledger;
  PeopleController? _people;
  StreamSubscription<AuthSession?>? _authSub;
  AuthState _state = const AuthState.signedOut();
  bool _initialized = false;
  bool _disposed = false;
  bool _activating = false;

  AuthState get state => _state;

  void attachControllers({LedgerController? ledger, PeopleController? people}) {
    if (ledger != null) {
      _ledger = ledger;
      _ledger!.setActiveUserIdResolver(() => _state.signedIn ? _state.uid : null);
    }
    if (people != null) _people = people;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    final isGuest = await _store.loadGuestMode();
    if (isGuest) {
      await continueAsGuest();
      return;
    }
    final saved = await _store.loadSession();
    if (saved != null && saved.uid.isNotEmpty) {
      await _activateUserSession(saved, refreshRemote: true);
    }
  }

  /// Enters or re-enters offline Guest mode without resetting onboarding.
  Future<void> continueAsGuest() async {
    await _store.saveGuestMode(true);
    await _store.saveSession(null);
    await _people?.unbindCloudUser();
    _state = const AuthState(
      signedIn: true,
      isGuest: true,
      uid: 'offline',
      email: 'offline@saldo.local',
      displayName: 'Guest',
    );
    await _ledger?.hydrate('offline');
    await _people?.hydrate('offline');
    _notify();
  }

  Future<bool> signInWithEmail(String email, String password) => _runAuth(
        'email',
        () => _gateway.signInWithEmail(email, password),
      );

  Future<bool> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) =>
      _runAuth(
        'email',
        () => _gateway.signUpWithEmail(
          email: email,
          password: password,
          displayName: displayName,
        ),
      );

  Future<bool> signInWithGoogle() => _runAuth(
        'google',
        _gateway.signInWithGoogle,
      );

  Future<bool> sendEmailSignInLink(String email) async {
    _state = _state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    _notify();
    try {
      await _gateway.sendEmailSignInLink(email);
      _state = _state.copyWith(
        isBusy: false,
        lastAuthMethod: 'emailLink',
        infoMessage: 'Check your email for a sign-in link.',
      );
      _notify();
      return true;
    } on BackendException catch (e) {
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notify();
      return false;
    }
  }

  Future<void> signOut() async {
    final wasGuest = _state.isGuest;
    await _people?.unbindCloudUser();
    if (!wasGuest) {
      try {
        await _gateway.signOut();
      } catch (_) {
        // Proceed with local sign-out even when offline.
      }
    }
    await _store.saveGuestMode(false);
    await _store.saveSession(null);
    _state = AuthState.signedOut(lastAuthMethod: _state.lastAuthMethod);
    _notify();
  }

  Future<bool> _runAuth(String method, Future<AuthSession> Function() action) async {
    _state = _state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    _notify();
    try {
      final session = await action();
      await _activateUserSession(session, method: method, refreshRemote: true);
      return true;
    } on BackendException catch (e) {
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notify();
      return false;
    } catch (_) {
      _state = _state.copyWith(
        isBusy: false,
        errorMessage: 'Could not sign you in right now. Please try again.',
      );
      _notify();
      return false;
    }
  }

  void _onGatewayAuthChange(AuthSession? session) {
    if (_activating || session == null || session.uid.isEmpty) return;
    if (_state.signedIn && !_state.isGuest && _state.uid == session.uid) {
      unawaited(_store.saveSession(session));
    }
  }

  Future<void> _activateUserSession(
    AuthSession session, {
    String? method,
    required bool refreshRemote,
  }) async {
    _activating = true;
    try {
      await _store.saveGuestMode(false);
      await _store.saveSession(session);
      _state = AuthState(
        signedIn: true,
        isGuest: false,
        uid: session.uid,
        email: session.email,
        displayName: session.displayName.isEmpty
            ? deriveDisplayName(session.email)
            : session.displayName,
        lastAuthMethod: method ?? session.provider,
      );

      PersonalSnapshot? remote;
      if (refreshRemote) {
        try {
          remote = await _gateway.fetchPersonalSnapshot(session.uid);
        } catch (_) {
          // Stay responsive with cached local data when offline.
        }
      }

      final base = remote ?? await _store.loadSnapshot(session.uid);
      final merged = await _store.mergeGuestIntoUser(
        session.uid,
        baseUserSnapshot: base,
      );
      final effective = merged?.snapshot ?? base ?? const PersonalSnapshot.empty();

      await _ledger?.hydrate(session.uid, snapshotOverride: effective);
      await _people?.hydrate(session.uid, snapshotOverride: effective);
      await _people?.bindCloudUser(session.uid);
      if (_ledger != null && _ledger!.state.pendingSyncCount > 0) {
        await _ledger!.flushPendingSync();
      }
      _notify();
    } finally {
      _activating = false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_authSub?.cancel());
    super.dispose();
  }
}
