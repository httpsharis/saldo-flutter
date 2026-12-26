/// Modular authentication controller for Saldo v3.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/backend_gateway.dart';
import '../data/local_store.dart';
import 'ledger_controller.dart';
import 'people_controller.dart';
import 'state_models.dart';

export 'state_models.dart' show AuthState;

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
  int _authGen = 0;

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
    final gen = _authGen;
    final isGuest = await _store.loadGuestMode();
    if (gen != _authGen || _disposed) return;
    if (isGuest) {
      await continueAsGuest();
      return;
    }
    final saved = await _store.loadSession();
    if (gen != _authGen || _disposed) return;
    if (saved != null && saved.uid.isNotEmpty) {
      _gateway.restoreSession(saved);
      await _activateUserSession(saved, refreshRemote: true);
    }
  }

  /// Enters or re-enters offline Guest mode without resetting onboarding.
  Future<void> continueAsGuest() async {
    final gen = ++_authGen;
    await _store.saveGuestMode(true);
    await _store.saveSession(null);
    if (gen != _authGen || _disposed) return;
    await _people?.unbindCloudUser();
    if (gen != _authGen || _disposed) return;
    _state = const AuthState(
      signedIn: true,
      isGuest: true,
      uid: 'offline',
      email: 'offline@saldo.local',
      displayName: 'Guest',
    );
    await _ledger?.hydrate('offline');
    await _people?.hydrate('offline');
    if (gen == _authGen) _notify();
  }

  Future<bool> signInWithEmail(String email, String password) =>
      _runAuth('email', () => _gateway.signInWithEmail(email, password));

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

  Future<bool> signInWithGoogle() => _runAuth('google', _gateway.signInWithGoogle);

  Future<bool> sendEmailSignInLink(String email) async {
    final gen = _authGen;
    _state = _state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    _notify();
    try {
      await _gateway.sendEmailSignInLink(email);
      if (gen != _authGen || _disposed) return false;
      _state = _state.copyWith(
        isBusy: false,
        lastAuthMethod: 'emailLink',
        infoMessage: 'Check your email for a sign-in link.',
      );
      _notify();
      return true;
    } on BackendException catch (e) {
      if (gen != _authGen || _disposed) return false;
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notify();
      return false;
    }
  }

  Future<void> signOut() async {
    final wasGuest = _state.isGuest;
    final gen = ++_authGen;
    await _people?.reset();
    if (gen != _authGen || _disposed) return;
    _ledger?.reset();
    if (!wasGuest) {
      try {
        await _gateway.signOut();
      } catch (_) {
        // Proceed with local sign-out even when offline.
      }
    }
    if (gen != _authGen || _disposed) return;
    await _store.saveGuestMode(false);
    await _store.saveSession(null);
    if (gen != _authGen || _disposed) return;
    _state = AuthState.signedOut(lastAuthMethod: _state.lastAuthMethod);
    _notify();
  }

  Future<bool> _runAuth(String method, Future<AuthSession> Function() action) async {
    final gen = ++_authGen;
    _state = _state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    _notify();
    try {
      final session = await action();
      if (gen != _authGen || _disposed) return false;
      await _activateUserSession(session, method: method, refreshRemote: true);
      return true;
    } on BackendException catch (e) {
      if (gen != _authGen || _disposed) return false;
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notify();
      return false;
    } catch (_) {
      if (gen != _authGen || _disposed) return false;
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
    final gen = ++_authGen;
    _activating = true;
    try {
      await _store.saveGuestMode(false);
      await _store.saveSession(session);
      if (gen != _authGen || _disposed) return;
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
      if (gen != _authGen || _disposed) return;

      final base = remote ?? await _store.loadSnapshot(session.uid);
      final merged = await _store.mergeGuestIntoUser(session.uid, baseUserSnapshot: base);
      if (gen != _authGen || _disposed) return;
      final queue = await _store.loadQueue(session.uid);
      if (gen != _authGen || _disposed) return;

      final candidate = merged?.snapshot ?? base ?? const PersonalSnapshot.empty();
      // Only replay unacknowledged mutations onto a fresh remote snapshot;
      // local cache already reflects pending mutations.
      final effective = remote != null
          ? LocalStore.reconcileSnapshotWithQueue(candidate, queue)
          : candidate;
      await _ledger?.hydrate(session.uid, snapshotOverride: effective);
      await _people?.hydrate(session.uid, snapshotOverride: effective);
      if (gen != _authGen || _disposed) return;
      await _people?.bindCloudUser(session.uid);
      if (_ledger != null && _ledger!.state.pendingSyncCount > 0) {
        await _ledger!.flushPendingSync();
      }
      if (gen == _authGen) _notify();
    } finally {
      if (gen == _authGen) _activating = false;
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
