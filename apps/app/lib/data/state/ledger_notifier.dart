/// Flutter-native ChangeNotifier authentication and ledger controllers for Saldo.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/ledger_models.dart';
import '../services/local_prefs.dart';
import '../services/supabase_service.dart';

/// Authentication session state for Saldo.
class AuthState {
  const AuthState({
    required this.signedIn,
    required this.isDemo,
    required this.userName,
    required this.email,
    this.userId = '',
    this.accessToken,
    this.lastUsedMethod,
    this.isBusy = false,
    this.pendingVerificationEmail,
    this.errorMessage,
    this.infoMessage,
  });

  const AuthState.signedOut({
    this.lastUsedMethod,
    this.pendingVerificationEmail,
    this.errorMessage,
    this.infoMessage,
  })  : signedIn = false,
        isDemo = false,
        userName = '',
        email = '',
        userId = '',
        accessToken = null,
        isBusy = false;

  final bool signedIn;
  final bool isDemo;
  final String userName;
  final String email;
  final String userId;
  final String? accessToken;
  final AuthMethod? lastUsedMethod;
  final bool isBusy;
  final String? pendingVerificationEmail;
  final String? errorMessage;
  final String? infoMessage;

  AuthState copyWith({
    bool? signedIn,
    bool? isDemo,
    String? userName,
    String? email,
    String? userId,
    String? accessToken,
    bool clearAccessToken = false,
    AuthMethod? lastUsedMethod,
    bool clearLastUsedMethod = false,
    bool? isBusy,
    String? pendingVerificationEmail,
    bool clearPendingVerificationEmail = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    String? infoMessage,
    bool clearInfoMessage = false,
  }) {
    return AuthState(
      signedIn: signedIn ?? this.signedIn,
      isDemo: isDemo ?? this.isDemo,
      userName: userName ?? this.userName,
      email: email ?? this.email,
      userId: userId ?? this.userId,
      accessToken:
          clearAccessToken ? null : (accessToken ?? this.accessToken),
      lastUsedMethod:
          clearLastUsedMethod ? null : (lastUsedMethod ?? this.lastUsedMethod),
      isBusy: isBusy ?? this.isBusy,
      pendingVerificationEmail: clearPendingVerificationEmail
          ? null
          : (pendingVerificationEmail ?? this.pendingVerificationEmail),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      infoMessage:
          clearInfoMessage ? null : (infoMessage ?? this.infoMessage),
    );
  }
}

/// Manages real Supabase authentication, deep-link callbacks, persisted
/// `lastUsedMethod`, and offline Demo Mode via [ChangeNotifier].
class AuthController extends ChangeNotifier {
  AuthController({
    LocalPrefs? prefs,
    SupabaseService? supabase,
    LedgerController? ledger,
    MethodChannel? deepLinkChannel,
    Future<bool> Function(Uri uri)? urlLauncher,
  })  : _prefs = prefs ?? LocalPrefs(),
        _supabase = supabase ?? SupabaseService(),
        _deepLinkChannel =
            deepLinkChannel ?? const MethodChannel('saldo/deep_links'),
        _urlLauncher = urlLauncher ?? _defaultUrlLauncher {
    if (ledger != null) {
      attachLedger(ledger);
    }
  }

  final LocalPrefs _prefs;
  final SupabaseService _supabase;
  final MethodChannel _deepLinkChannel;
  final Future<bool> Function(Uri uri) _urlLauncher;

  LedgerController? _ledger;
  AuthState _state = const AuthState.signedOut();
  bool _initialized = false;
  bool _disposed = false;
  AuthMethod? _pendingOAuthMethod;
  bool _pendingVerificationIsSignup = false;
  double _pendingStartingCash = 0.0;
  final Set<String> _handledDeepLinks = <String>{};

  /// Current immutable authentication snapshot.
  AuthState get state => _state;

  /// Whether Supabase environment keys are configured.
  bool get isSupabaseConfigured => _supabase.isConfigured;

  /// Binds a [LedgerController] so auth transitions reset or seed ledger state.
  void attachLedger(LedgerController ledger) {
    _ledger = ledger;
    _ledger?._attachServices(supabase: _supabase, auth: this);
  }

  static Future<bool> _defaultUrlLauncher(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  /// Restores persisted `lastUsedMethod` and active session, and hooks
  /// Android deep links (`saldo://auth-callback`).
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    _registerDeepLinkListener();

    final savedMethodRaw =
        await _prefs.getString(LocalPrefsKeys.lastAuthMethod);
    final savedMethod = _parseAuthMethod(savedMethodRaw);
    final savedToken = await _prefs.getString(LocalPrefsKeys.accessToken);
    final savedRefresh = await _prefs.getString(LocalPrefsKeys.refreshToken);
    final savedEmail = await _prefs.getString(LocalPrefsKeys.userEmail);
    final savedName = await _prefs.getString(LocalPrefsKeys.userName);
    final savedUserId = await _prefs.getString(LocalPrefsKeys.userId);
    final savedOffline = await _prefs.getString(LocalPrefsKeys.offlineMode);

    if (!_disposed && !_state.signedIn) {
      if (savedOffline == 'true') {
        _state = AuthState(
          signedIn: true,
          isDemo: false,
          userName: (savedName != null && savedName.isNotEmpty)
              ? savedName
              : 'My Wallet',
          email: 'offline@saldo.local',
          userId: 'offline',
          lastUsedMethod: savedMethod,
        );
        await _ledger?.hydrateForScope('offline');
        _notifySafe();
      } else if (savedToken != null &&
          savedToken.isNotEmpty &&
          savedEmail != null &&
          savedEmail.isNotEmpty) {
        final scope =
            (savedUserId != null && savedUserId.isNotEmpty) ? savedUserId : savedEmail;
        _state = AuthState(
          signedIn: true,
          isDemo: false,
          userName: (savedName != null && savedName.isNotEmpty)
              ? savedName
              : SupabaseService.deriveNameFromEmail(savedEmail),
          email: savedEmail,
          userId: savedUserId ?? '',
          accessToken: savedToken,
          lastUsedMethod: savedMethod,
        );
        await _ledger?.hydrateForScope(scope);
        _notifySafe();

        if (_supabase.isConfigured) {
          unawaited(
            _refreshAndSyncSession(
              accessToken: savedToken,
              refreshToken: savedRefresh,
              userId: savedUserId ?? '',
            ),
          );
          unawaited(_ledger?.flushPendingSync() ?? Future<void>.value());
        }
      } else if (savedMethod != null) {
        _state = _state.copyWith(lastUsedMethod: savedMethod);
        _notifySafe();
      }
    }

    await _checkInitialDeepLink();
  }

  /// Launches Google OAuth via Supabase in the external browser.
  Future<bool> signInWithGoogle() async {
    if (!_supabase.isConfigured) {
      _setError(
        'Google sign-in requires Supabase configuration (.env.json).',
      );
      return false;
    }

    _registerDeepLinkListener();
    _pendingOAuthMethod = AuthMethod.google;
    _state = _state.copyWith(
      isBusy: true,
      clearErrorMessage: true,
      clearInfoMessage: true,
    );
    _notifySafe();

    try {
      final uri = _supabase.buildGoogleOAuthUri();
      final launched = await _urlLauncher(uri);
      if (!launched) {
        _state = _state.copyWith(
          isBusy: false,
          errorMessage: 'Could not open browser for Google sign-in.',
        );
        _notifySafe();
        return false;
      }

      _state = _state.copyWith(
        isBusy: false,
        infoMessage: 'Complete Google sign-in in your browser to return.',
      );
      _notifySafe();
      return true;
    } catch (e) {
      _state = _state.copyWith(
        isBusy: false,
        errorMessage: e.toString(),
      );
      _notifySafe();
      return false;
    }
  }

  /// Processes an incoming `saldo://auth-callback` URI from OAuth or Magic Link.
  Future<bool> handleDeepLink(Uri uri) async {
    if (uri.scheme != 'saldo' || uri.host != 'auth-callback') {
      return false;
    }
    final raw = uri.toString();
    if (_handledDeepLinks.contains(raw)) return false;
    _handledDeepLinks.add(raw);

    if (!_supabase.isConfigured) {
      _setError('Supabase is not configured to complete sign-in.');
      return false;
    }

    final method = _pendingOAuthMethod ?? AuthMethod.google;
    _state = _state.copyWith(
      isBusy: true,
      clearErrorMessage: true,
      clearInfoMessage: true,
    );
    _notifySafe();

    try {
      final result = await _supabase.completeOAuthCallback(uri);
      await _completeAuthenticatedSession(
        result: result,
        method: method,
        startingCash: _pendingStartingCash,
      );
      _pendingStartingCash = 0.0;
      _pendingOAuthMethod = null;
      _pendingVerificationIsSignup = false;
      return true;
    } on SupabaseAuthException catch (e) {
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notifySafe();
      return false;
    } catch (_) {
      _state = _state.copyWith(
        isBusy: false,
        errorMessage: 'Could not complete sign-in callback.',
      );
      _notifySafe();
      return false;
    }
  }

  /// Signs in with email and password via Supabase (or local fallback when offline).
  Future<bool> signInWithPassword(String email, String password) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty || !trimmed.contains('@') || password.isEmpty) {
      _setError('Enter a valid email address and password.');
      return false;
    }

    if (!_supabase.isConfigured) {
      final name = SupabaseService.deriveNameFromEmail(trimmed);
      await _prefs.setString(
        LocalPrefsKeys.lastAuthMethod,
        _encodeAuthMethod(AuthMethod.password),
      );
      await _prefs.setString(LocalPrefsKeys.userEmail, trimmed);
      await _prefs.setString(LocalPrefsKeys.userName, name);
      _state = AuthState(
        signedIn: true,
        isDemo: false,
        userName: name,
        email: trimmed,
        lastUsedMethod: AuthMethod.password,
      );
      _ledger?.resetForFreshUser();
      _ledger?.markOnboardingCompleted();
      _notifySafe();
      return true;
    }

    _state = _state.copyWith(
      isBusy: true,
      clearErrorMessage: true,
      clearInfoMessage: true,
    );
    _notifySafe();

    try {
      final result = await _supabase.signInWithPassword(trimmed, password);
      await _completeAuthenticatedSession(
        result: result,
        method: AuthMethod.password,
      );
      return true;
    } on SupabaseAuthException catch (e) {
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notifySafe();
      return false;
    } catch (_) {
      _state = _state.copyWith(
        isBusy: false,
        errorMessage: 'Unable to sign in right now. Please try again.',
      );
      _notifySafe();
      return false;
    }
  }

  /// Sends a passwordless Magic Link and 6-digit OTP email.
  Future<bool> sendMagicLink(String email) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty || !trimmed.contains('@')) {
      _setError('Enter a valid email address.');
      return false;
    }
    if (!_supabase.isConfigured) {
      _setError('Magic Link sign-in requires Supabase configuration.');
      return false;
    }

    _registerDeepLinkListener();
    _state = _state.copyWith(
      isBusy: true,
      clearErrorMessage: true,
      clearInfoMessage: true,
    );
    _notifySafe();

    try {
      await _supabase.sendMagicLinkOrOtp(trimmed);
      _pendingOAuthMethod = AuthMethod.magicLink;
      _pendingVerificationIsSignup = false;
      _state = _state.copyWith(
        isBusy: false,
        pendingVerificationEmail: trimmed,
        infoMessage: 'Check your email for a login link or 6-digit code',
      );
      _notifySafe();
      return true;
    } on SupabaseAuthException catch (e) {
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notifySafe();
      return false;
    } catch (_) {
      _state = _state.copyWith(
        isBusy: false,
        errorMessage: 'Could not send login link. Please try again.',
      );
      _notifySafe();
      return false;
    }
  }

  /// Verifies a 6-digit email OTP code from Magic Link or Sign Up.
  Future<bool> verifyEmailCode(String email, String code) async {
    final trimmedEmail = email.trim();
    final trimmedCode = code.trim();
    if (trimmedEmail.isEmpty || trimmedCode.isEmpty) {
      _setError('Enter the verification code sent to your email.');
      return false;
    }
    if (!_supabase.isConfigured) {
      _setError('Verification requires Supabase configuration.');
      return false;
    }

    _state = _state.copyWith(
      isBusy: true,
      clearErrorMessage: true,
      clearInfoMessage: true,
    );
    _notifySafe();

    try {
      SupabaseAuthResult result;
      try {
        result = await _supabase.verifyEmailOtp(
          email: trimmedEmail,
          token: trimmedCode,
          type: 'email',
        );
      } on SupabaseAuthException {
        if (!_pendingVerificationIsSignup) rethrow;
        result = await _supabase.verifyEmailOtp(
          email: trimmedEmail,
          token: trimmedCode,
          type: 'signup',
        );
      }

      final wasSignup = _pendingVerificationIsSignup;
      final method = wasSignup
          ? AuthMethod.password
          : AuthMethod.magicLink;
      final startingCash = _pendingStartingCash;
      _pendingStartingCash = 0.0;
      _pendingVerificationIsSignup = false;
      _pendingOAuthMethod = null;

      await _completeAuthenticatedSession(
        result: result,
        method: method,
        startingCash: startingCash,
        isNewSignup: wasSignup,
      );
      return true;
    } on SupabaseAuthException catch (e) {
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notifySafe();
      return false;
    } catch (_) {
      _state = _state.copyWith(
        isBusy: false,
        errorMessage: 'Code verification failed. Please try again.',
      );
      _notifySafe();
      return false;
    }
  }

  /// Creates a new Saldo account and resets ledger to a clean start.
  Future<bool> signUp({
    required String name,
    required String email,
    required String password,
    double startingCash = 0,
  }) async {
    final trimmedName = name.trim();
    final trimmedEmail = email.trim();
    if (trimmedName.isEmpty) {
      _setError('Enter your full name to create an account.');
      return false;
    }
    if (trimmedEmail.isEmpty || !trimmedEmail.contains('@')) {
      _setError('Enter a valid email address.');
      return false;
    }
    if (password.length < 6) {
      _setError('Password must be at least 6 characters.');
      return false;
    }

    if (!_supabase.isConfigured) {
      await _prefs.setString(
        LocalPrefsKeys.lastAuthMethod,
        _encodeAuthMethod(AuthMethod.password),
      );
      await _prefs.setString(LocalPrefsKeys.userEmail, trimmedEmail);
      await _prefs.setString(LocalPrefsKeys.userName, trimmedName);
      _state = AuthState(
        signedIn: true,
        isDemo: false,
        userName: trimmedName,
        email: trimmedEmail,
        lastUsedMethod: AuthMethod.password,
      );
      _ledger?.resetForFreshUser(startingCash: startingCash);
      _notifySafe();
      return true;
    }

    _registerDeepLinkListener();
    _state = _state.copyWith(
      isBusy: true,
      clearErrorMessage: true,
      clearInfoMessage: true,
    );
    _notifySafe();

    try {
      final result = await _supabase.signUp(
        email: trimmedEmail,
        password: password,
        fullName: trimmedName,
      );

      if (result.emailConfirmationRequired) {
        _pendingOAuthMethod = AuthMethod.password;
        _pendingVerificationIsSignup = true;
        _pendingStartingCash = startingCash;
        _state = _state.copyWith(
          isBusy: false,
          pendingVerificationEmail: trimmedEmail,
          infoMessage:
              'Account created! Check $trimmedEmail for a confirmation link or 6-digit code.',
        );
        _notifySafe();
        return true;
      }

      await _completeAuthenticatedSession(
        result: result,
        method: AuthMethod.password,
        startingCash: startingCash,
        isNewSignup: true,
      );
      return true;
    } on SupabaseAuthException catch (e) {
      _state = _state.copyWith(isBusy: false, errorMessage: e.message);
      _notifySafe();
      return false;
    } catch (_) {
      _state = _state.copyWith(
        isBusy: false,
        errorMessage: 'Could not create account. Please try again.',
      );
      _notifySafe();
      return false;
    }
  }

  /// Legacy synchronous sign-in helper retained for existing callers/tests.
  void signIn(String email, String password) {
    final trimmed = email.trim();
    if (trimmed.isEmpty || password.isEmpty) return;

    if (_supabase.isConfigured) {
      unawaited(signInWithPassword(trimmed, password));
      return;
    }

    final name = SupabaseService.deriveNameFromEmail(trimmed);
    _state = AuthState(
      signedIn: true,
      isDemo: false,
      userName: name,
      email: trimmed,
      lastUsedMethod: AuthMethod.password,
    );
    _ledger?.resetForFreshUser();
    _ledger?.markOnboardingCompleted();
    _notifySafe();
    unawaited(
      _prefs.setString(
        LocalPrefsKeys.lastAuthMethod,
        _encodeAuthMethod(AuthMethod.password),
      ),
    );
  }

  /// Signs into the pre-seeded offline demo workspace.
  void signInDemo() {
    _ledger?.setActiveScope('demo');
    _ledger?.loadDemoData();
    _state = AuthState(
      signedIn: true,
      isDemo: true,
      userName: 'Haris (Demo)',
      email: 'demo@saldo.app',
      lastUsedMethod: _state.lastUsedMethod,
    );
    _notifySafe();
  }

  /// Signs into a 100% local Guest wallet persisted across restarts.
  /// Shows Onboarding on first Guest setup, then goes straight to Home on
  /// subsequent visits while keeping local Guest entries/wallets intact.
  Future<void> signInOffline({String userName = 'Guest'}) async {
    final trimmed = userName.trim().isEmpty ? 'Guest' : userName.trim();
    _ledger?.prepareScopeWithoutOverwrite();
    _state = AuthState(
      signedIn: true,
      isDemo: false,
      userName: trimmed,
      email: 'guest@saldo.local',
      userId: 'offline',
      lastUsedMethod: _state.lastUsedMethod,
    );
    _notifySafe();
    await _prefs.setString(LocalPrefsKeys.offlineMode, 'true');
    await _prefs.setString(LocalPrefsKeys.userName, trimmed);
    await _ledger?.hydrateForScope('offline');
    _notifySafe();
  }

  /// Clears the active session while preserving `lastUsedMethod`.
  Future<void> signOut() async {
    _state = AuthState.signedOut(lastUsedMethod: _state.lastUsedMethod);
    _notifySafe();
    await _prefs.clearSession();
  }

  /// Updates the user's display name locally and syncs to Supabase Auth + `profiles`
  /// when signed into a real account.
  Future<void> updateDisplayName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    _state = _state.copyWith(userName: trimmed);
    _notifySafe();
    await _prefs.setString(LocalPrefsKeys.userName, trimmed);

    final token = _state.accessToken;
    if (_supabase.isConfigured &&
        _state.signedIn &&
        !_state.isDemo &&
        token != null &&
        token.isNotEmpty) {
      await _supabase.updateUserDisplayName(
        accessToken: token,
        fullName: trimmed,
      );
      if (_state.userId.isNotEmpty) {
        await _supabase.upsertProfile(
          accessToken: token,
          userId: _state.userId,
          email: _state.email,
          fullName: trimmed,
        );
      }
    }
  }

  /// Clears transient error, info, or pending OTP state.
  void clearMessages({bool clearPendingVerification = false}) {
    _state = _state.copyWith(
      clearErrorMessage: true,
      clearInfoMessage: true,
      clearPendingVerificationEmail: clearPendingVerification,
    );
    _notifySafe();
  }

  Future<void> _completeAuthenticatedSession({
    required SupabaseAuthResult result,
    required AuthMethod method,
    double startingCash = 0,
    bool isNewSignup = false,
  }) async {
    final methodStr = _encodeAuthMethod(method);
    await _prefs.setString(LocalPrefsKeys.lastAuthMethod, methodStr);
    if (result.accessToken != null && result.accessToken!.isNotEmpty) {
      await _prefs.setString(LocalPrefsKeys.accessToken, result.accessToken!);
    }
    if (result.refreshToken != null && result.refreshToken!.isNotEmpty) {
      await _prefs.setString(LocalPrefsKeys.refreshToken, result.refreshToken!);
    }
    await _prefs.setString(LocalPrefsKeys.userEmail, result.email);
    await _prefs.setString(LocalPrefsKeys.userName, result.fullName);
    await _prefs.setString(LocalPrefsKeys.userId, result.userId);

    _state = AuthState(
      signedIn: true,
      isDemo: false,
      userName: result.fullName,
      email: result.email,
      userId: result.userId,
      accessToken: result.accessToken,
      lastUsedMethod: method,
    );

    final scope = result.userId.isNotEmpty ? result.userId : result.email;
    await _ledger?.hydrateForScope(
      scope,
      startingCash: startingCash,
      forceOnboarding: isNewSignup,
    );
    await _ledger?.mergeGuestDataIntoUser(scope);
    if (!isNewSignup) {
      _ledger?.markOnboardingCompleted();
    }
    await _prefs.remove(LocalPrefsKeys.offlineMode);
    _notifySafe();

    if (_supabase.isConfigured &&
        result.accessToken != null &&
        result.accessToken!.isNotEmpty &&
        result.userId.isNotEmpty) {
      unawaited(
        _syncCloudStarterData(
          accessToken: result.accessToken!,
          userId: result.userId,
          email: result.email,
          fullName: result.fullName,
          startingCash: startingCash,
        ),
      );
    }
  }

  Future<void> _syncCloudStarterData({
    required String accessToken,
    required String userId,
    required String email,
    required String fullName,
    double startingCash = 0,
  }) async {
    await _supabase.upsertProfile(
      accessToken: accessToken,
      userId: userId,
      email: email,
      fullName: fullName,
    );
    final snapshot = await _supabase.fetchOrSeedStarterData(
      accessToken: accessToken,
      userId: userId,
      startingCash: startingCash,
    );
    if (snapshot != null && !_disposed && _state.signedIn && !_state.isDemo) {
      _ledger?.applySyncedSnapshot(snapshot);
    }
  }

  Future<void> _refreshAndSyncSession({
    required String accessToken,
    required String? refreshToken,
    required String userId,
  }) async {
    var activeToken = accessToken;
    var activeUserId = userId;
    try {
      final user = await _supabase.fetchUser(
        accessToken: accessToken,
        refreshToken: refreshToken,
      );
      activeUserId = user.userId.isNotEmpty ? user.userId : activeUserId;
    } catch (_) {
      if (refreshToken != null && refreshToken.isNotEmpty) {
        final refreshed = await _supabase.refreshSession(refreshToken);
        if (refreshed != null && refreshed.accessToken != null) {
          activeToken = refreshed.accessToken!;
          activeUserId =
              refreshed.userId.isNotEmpty ? refreshed.userId : activeUserId;
          await _prefs.setString(LocalPrefsKeys.accessToken, activeToken);
          if (refreshed.refreshToken != null) {
            await _prefs.setString(
              LocalPrefsKeys.refreshToken,
              refreshed.refreshToken!,
            );
          }
          if (!_disposed && _state.signedIn && !_state.isDemo) {
            _state = _state.copyWith(
              accessToken: activeToken,
              userId: activeUserId,
            );
            _notifySafe();
          }
        }
      }
    }

    if (activeUserId.isNotEmpty && _state.signedIn && !_state.isDemo) {
      final snapshot = await _supabase.fetchOrSeedStarterData(
        accessToken: activeToken,
        userId: activeUserId,
      );
      if (snapshot != null && !_disposed && _state.signedIn && !_state.isDemo) {
        _ledger?.applySyncedSnapshot(snapshot);
      }
    }
  }

  void _registerDeepLinkListener() {
    try {
      _deepLinkChannel.setMethodCallHandler((call) async {
        if (call.method == 'onLink') {
          final url = call.arguments;
          if (url is String && url.isNotEmpty) {
            final uri = Uri.tryParse(url);
            if (uri != null) {
              await handleDeepLink(uri);
            }
          }
        }
      });
    } on MissingPluginException {
      // No native deep-link channel on desktop/unit tests.
    } on FlutterError {
      // Binding not initialized in pure unit tests.
    } on AssertionError {
      // BinaryMessenger not initialized in pure unit tests.
    }
  }

  Future<void> _checkInitialDeepLink() async {
    try {
      final initial =
          await _deepLinkChannel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.isNotEmpty) {
        final uri = Uri.tryParse(initial);
        if (uri != null) {
          await handleDeepLink(uri);
        }
      }
    } on MissingPluginException {
      // No native deep-link channel on desktop/unit tests.
    } on FlutterError {
      // Binding not initialized in pure unit tests.
    } on AssertionError {
      // BinaryMessenger not initialized in pure unit tests.
    }
  }

  void _setError(String message) {
    _state = _state.copyWith(
      isBusy: false,
      errorMessage: message,
      clearInfoMessage: true,
    );
    _notifySafe();
  }

  void _notifySafe() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static String _encodeAuthMethod(AuthMethod method) => switch (method) {
        AuthMethod.google => 'google',
        AuthMethod.password => 'password',
        AuthMethod.magicLink => 'magic_link',
      };

  static AuthMethod? _parseAuthMethod(String? raw) => switch (raw) {
        'google' => AuthMethod.google,
        'password' => AuthMethod.password,
        'magic_link' => AuthMethod.magicLink,
        _ => null,
      };
}

/// Full reactive ledger state across accounts, entries, budgets, and splits.
class LedgerState {
  const LedgerState({
    required this.accounts,
    required this.entries,
    required this.budgets,
    required this.obligations,
    required this.proposals,
    this.splitGroups = const [],
    this.subscriptions = const [],
    this.currencySymbol = 'Rs',
    this.monthStartDay = 1,
    this.weekStartDay = 'Monday',
    this.onboardingCompleted = true,
    this.accountFilterId,
    this.searchQuery = '',
    this.dateRange = DateFilterRange.all,
    this.isDemoData = true,
  });

  final List<Account> accounts;
  final List<LedgerEntry> entries;
  final List<BudgetCategory> budgets;
  final List<SplitObligation> obligations;
  final List<AiProposal> proposals;
  final List<SplitGroup> splitGroups;
  final List<RecurringBill> subscriptions;

  /// Unique sorted friend names known from saved groups and obligations.
  List<String> get knownFriends {
    final seen = <String>{};
    final result = <String>[];
    for (final g in splitGroups) {
      for (final m in g.members) {
        final key = m.trim().toLowerCase();
        if (key.isNotEmpty && key != 'you' && seen.add(key)) {
          result.add(m.trim());
        }
      }
    }
    for (final o in obligations) {
      final key = o.personName.trim().toLowerCase();
      if (key.isNotEmpty && key != 'you' && seen.add(key)) {
        result.add(o.personName.trim());
      }
    }
    return result;
  }
  final String currencySymbol;
  final int monthStartDay;
  final String weekStartDay;
  final bool onboardingCompleted;
  final String? accountFilterId;
  final String searchQuery;
  final DateFilterRange dateRange;
  final bool isDemoData;

  /// Sum of balances across all accounts included in net spendable total.
  double get totalBalance => accounts
      .where((account) => account.includeInTotal)
      .fold(0.0, (sum, account) => sum + account.balance);

  int get _weekStartWeekday => switch (weekStartDay.toLowerCase()) {
        'sunday' => DateTime.sunday,
        'saturday' => DateTime.saturday,
        _ => DateTime.monday,
      };

  DateTime _currentWeekStart(DateTime todayStart) {
    final offset = (todayStart.weekday - _weekStartWeekday + 7) % 7;
    return todayStart.subtract(Duration(days: offset));
  }

  DateTime _currentCycleStart(DateTime now) {
    final day = monthStartDay.clamp(1, 28);
    if (now.day >= day) {
      return DateTime(now.year, now.month, day);
    }
    return DateTime(now.year, now.month - 1, day);
  }

  /// Entries filtered by [accountFilterId], [dateRange], and [searchQuery].
  List<LedgerEntry> get filteredEntries {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = _currentWeekStart(todayStart);
    final cycleStart = _currentCycleStart(now);
    final query = searchQuery.trim().toLowerCase();

    return entries.where((e) {
      if (accountFilterId != null &&
          e.accountId != accountFilterId &&
          e.toAccountId != accountFilterId) {
        return false;
      }

      final ts = e.timestamp;
      final matchesDate = switch (dateRange) {
        DateFilterRange.all => true,
        DateFilterRange.today => ts.year == now.year &&
            ts.month == now.month &&
            ts.day == now.day,
        DateFilterRange.thisWeek => !ts.isBefore(weekStart),
        DateFilterRange.thisMonth => !ts.isBefore(cycleStart),
      };
      if (!matchesDate) return false;

      if (query.isNotEmpty) {
        final haystack =
            '${e.title} ${e.category} ${e.note ?? ''}'.toLowerCase();
        if (!haystack.contains(query)) return false;
      }

      return true;
    }).toList();
  }

  /// Entries belonging to the current billing cycle anchored to [monthStartDay].
  List<LedgerEntry> get cycleEntries {
    final anchor = isDemoData ? DateTime(2025, 12, 18, 23, 59) : DateTime.now();
    final cycleStart = _currentCycleStart(anchor);
    final nextCycleStart = DateTime(
      cycleStart.year,
      cycleStart.month + 1,
      cycleStart.day,
    );
    return entries
        .where(
          (e) =>
              !e.timestamp.isBefore(cycleStart) &&
              e.timestamp.isBefore(nextCycleStart),
        )
        .toList();
  }

  /// Total income recorded in the current billing cycle.
  double get cycleIncome => cycleEntries
      .where((e) => e.type == EntryType.income)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Total expenses recorded in the current billing cycle.
  double get cycleExpense => cycleEntries
      .where((e) => e.type == EntryType.expense)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Expense totals grouped by category for the current billing cycle (sorted descending).
  Map<String, double> get cycleSpendByCategory {
    final totals = <String, double>{};
    for (final e in cycleEntries) {
      if (e.type != EntryType.expense) continue;
      final cat = e.category.trim().isEmpty ? 'Other' : e.category.trim();
      totals[cat] = (totals[cat] ?? 0.0) + e.amount;
    }
    final sorted = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map<String, double>.fromEntries(sorted);
  }

  /// Estimated normalized monthly total across all active packages & subscriptions.
  double get monthlySubscriptionsTotal => subscriptions.fold(
        0.0,
        (sum, bill) => sum + bill.monthlyEquivalent,
      );

  /// Entries belonging to the current 7-day window anchored to [weekStartDay].
  List<LedgerEntry> get weekEntries {
    final anchor = isDemoData ? DateTime(2025, 12, 18, 23, 59) : DateTime.now();
    final todayStart = DateTime(anchor.year, anchor.month, anchor.day);
    final weekStart = _currentWeekStart(todayStart);
    final weekEnd = weekStart.add(const Duration(days: 7));
    return entries
        .where(
          (e) =>
              !e.timestamp.isBefore(weekStart) && e.timestamp.isBefore(weekEnd),
        )
        .toList();
  }

  /// Total income recorded in the current week.
  double get weekIncome => weekEntries
      .where((e) => e.type == EntryType.income)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Total expenses recorded in the current week.
  double get weekExpense => weekEntries
      .where((e) => e.type == EntryType.expense)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Expense totals grouped by category for the current week (sorted descending).
  Map<String, double> get weekSpendByCategory {
    final totals = <String, double>{};
    for (final e in weekEntries) {
      if (e.type != EntryType.expense) continue;
      final cat = e.category.trim().isEmpty ? 'Other' : e.category.trim();
      totals[cat] = (totals[cat] ?? 0.0) + e.amount;
    }
    final sorted = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map<String, double>.fromEntries(sorted);
  }

  /// Total income recorded in the ledger.
  double get monthInflow => entries
      .where((e) => e.type == EntryType.income)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Total expenses recorded in the ledger.
  double get monthOutflow => entries
      .where((e) => e.type == EntryType.expense)
      .fold(0.0, (sum, e) => sum + e.amount);

  /// Total unsettled amount owed to the user.
  double get owedToYou => obligations
      .where((o) => !o.settled && o.owesYou)
      .fold(0.0, (sum, o) => sum + o.amount);

  /// Total unsettled amount the user owes others.
  double get youOwe => obligations
      .where((o) => !o.settled && !o.owesYou)
      .fold(0.0, (sum, o) => sum + o.amount);

  /// Net casual split position (`owedToYou - youOwe`).
  double get netOwed => owedToYou - youOwe;

  /// Sum of all monthly category caps.
  double get monthlyBudgetLimit =>
      budgets.fold(0.0, (sum, b) => sum + b.limit);

  /// Sum of current spend across tracked budget categories.
  double get monthlySpent => budgets.fold(0.0, (sum, b) => sum + b.spent);

  /// Ratio of monthly budget consumed (`monthlySpent / monthlyBudgetLimit`).
  double get budgetUsedRatio =>
      monthlyBudgetLimit <= 0 ? 0.0 : monthlySpent / monthlyBudgetLimit;

  /// Remaining safe daily spend across the rest of the current billing cycle.
  double get dailyAllowance {
    final remaining = monthlyBudgetLimit - monthlySpent;
    if (remaining <= 0) return 0.0;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final cycleStart = _currentCycleStart(now);
    final nextCycleStart = DateTime(
      cycleStart.year,
      cycleStart.month + 1,
      cycleStart.day,
    );
    final remainingDays =
        nextCycleStart.difference(todayStart).inDays.clamp(1, 31);
    return remaining / remainingDays;
  }

  /// Seven-day spend velocity anchored to [weekStartDay].
  List<double> get weeklySpend {
    if (isDemoData) {
      return const [
        1450.0,
        2100.0,
        1850.0,
        4250.0,
        2600.0,
        3100.0,
        1210.0,
      ];
    }
    final totals = List<double>.filled(7, 0.0);
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = _currentWeekStart(todayStart);
    final weekEnd = weekStart.add(const Duration(days: 7));
    for (final entry in entries) {
      if (entry.type != EntryType.expense) continue;
      if (!entry.timestamp.isBefore(weekStart) &&
          entry.timestamp.isBefore(weekEnd)) {
        final dayIdx =
            entry.timestamp.difference(weekStart).inDays.clamp(0, 6);
        totals[dayIdx] += entry.amount;
      }
    }
    return totals;
  }

  LedgerState copyWith({
    List<Account>? accounts,
    List<LedgerEntry>? entries,
    List<BudgetCategory>? budgets,
    List<SplitObligation>? obligations,
    List<AiProposal>? proposals,
    List<SplitGroup>? splitGroups,
    List<RecurringBill>? subscriptions,
    String? currencySymbol,
    int? monthStartDay,
    String? weekStartDay,
    bool? onboardingCompleted,
    String? accountFilterId,
    bool clearAccountFilter = false,
    String? searchQuery,
    DateFilterRange? dateRange,
    bool? isDemoData,
  }) {
    return LedgerState(
      accounts: accounts ?? this.accounts,
      entries: entries ?? this.entries,
      budgets: budgets ?? this.budgets,
      obligations: obligations ?? this.obligations,
      proposals: proposals ?? this.proposals,
      splitGroups: splitGroups ?? this.splitGroups,
      subscriptions: subscriptions ?? this.subscriptions,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      monthStartDay: monthStartDay ?? this.monthStartDay,
      weekStartDay: weekStartDay ?? this.weekStartDay,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      accountFilterId: clearAccountFilter
          ? null
          : (accountFilterId ?? this.accountFilterId),
      searchQuery: searchQuery ?? this.searchQuery,
      dateRange: dateRange ?? this.dateRange,
      isDemoData: isDemoData ?? this.isDemoData,
    );
  }
}

/// Manages accounts, entries, budgets, split obligations, and AI proposals.
class LedgerController extends ChangeNotifier {
  LedgerController({LocalPrefs? prefs})
      : _prefs = prefs ?? LocalPrefs(),
        _state = _seedInitialState();

  final LocalPrefs _prefs;
  LedgerState _state;
  int _nextId = 100;
  String? _activeScopeId;
  bool _hydrating = false;
  bool _syncing = false;
  DateTime? _lastSyncedAt;
  final List<Map<String, dynamic>> _pendingOps = [];
  SupabaseService? _supabase;
  AuthController? _auth;

  /// Current immutable ledger snapshot.
  LedgerState get state => _state;

  /// Number of local changes queued for cloud sync when offline.
  int get pendingSyncCount => _pendingOps.length;

  /// Whether a background or manual cloud sync flush is running.
  bool get isSyncing => _syncing;

  /// Timestamp of the last completed cloud sync flush.
  DateTime? get lastSyncedAt => _lastSyncedAt;

  void setActiveScope(String scopeId) {
    _activeScopeId = scopeId.trim().isEmpty ? 'offline' : scopeId.trim();
  }

  /// Marks onboarding complete cleanly (used when signing into an existing account).
  void markOnboardingCompleted() {
    if (_state.onboardingCompleted) return;
    _state = _state.copyWith(onboardingCompleted: true);
    notifyListeners();
  }

  /// Prepares an immediate clean UI state before async local hydration completes,
  /// without overwriting any previously persisted disk snapshot.
  void prepareScopeWithoutOverwrite() {
    _hydrating = true;
    _activeScopeId = null;
    resetForFreshUser();
    _hydrating = false;
  }

  /// Hydrates a locally saved ledger snapshot for [scopeId] so the app works
  /// seamlessly offline across restarts, falling back to a clean ledger if empty.
  Future<void> hydrateForScope(
    String scopeId, {
    double startingCash = 0,
    bool forceOnboarding = false,
  }) async {
    final normalizedScope = scopeId.trim().isEmpty ? 'offline' : scopeId.trim();
    _activeScopeId = normalizedScope;
    await _loadPendingOps(normalizedScope);
    final raw = await _prefs.getString(
      '${LocalPrefsKeys.ledgerSnapshotPrefix}$normalizedScope',
    );
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final accountsRaw = decoded['accounts'] as List<dynamic>? ?? const [];
          final entriesRaw = decoded['entries'] as List<dynamic>? ?? const [];
          final budgetsRaw = decoded['budgets'] as List<dynamic>? ?? const [];
          final obligationsRaw =
              decoded['obligations'] as List<dynamic>? ?? const [];
          final groupsRaw =
              decoded['splitGroups'] as List<dynamic>? ?? const [];
          final subsRaw = decoded['subscriptions'] as List<dynamic>? ?? const [];

          final restoredAccounts = accountsRaw
              .whereType<Map>()
              .map((m) => Account.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          if (restoredAccounts.isNotEmpty) {
            _hydrating = true;
            _nextId = (decoded['nextId'] as num?)?.toInt() ?? _nextId;
            _state = LedgerState(
              accounts: restoredAccounts,
              entries: entriesRaw
                  .whereType<Map>()
                  .map((m) => LedgerEntry.fromJson(Map<String, dynamic>.from(m)))
                  .toList(),
              budgets: budgetsRaw
                  .whereType<Map>()
                  .map((m) => BudgetCategory.fromJson(Map<String, dynamic>.from(m)))
                  .toList(),
              obligations: obligationsRaw
                  .whereType<Map>()
                  .map((m) => SplitObligation.fromJson(Map<String, dynamic>.from(m)))
                  .toList(),
              splitGroups: groupsRaw
                  .whereType<Map>()
                  .map((m) => SplitGroup.fromJson(Map<String, dynamic>.from(m)))
                  .toList(),
              subscriptions: subsRaw
                  .whereType<Map>()
                  .map((m) => RecurringBill.fromJson(Map<String, dynamic>.from(m)))
                  .toList(),
              proposals: const [],
              currencySymbol: decoded['currencySymbol'] as String? ?? 'Rs',
              monthStartDay:
                  (decoded['monthStartDay'] as num?)?.toInt().clamp(1, 28) ?? 1,
              weekStartDay: decoded['weekStartDay'] as String? ?? 'Monday',
              onboardingCompleted: forceOnboarding
                  ? false
                  : (decoded['onboardingCompleted'] != false),
              isDemoData: decoded['isDemoData'] == true,
            );
            notifyListeners();
            _hydrating = false;
            return;
          }
        }
      } catch (_) {
        // Ignore corrupt cache cleanly.
      }
    }
    resetForFreshUser(startingCash: startingCash);
  }

  /// Merges any local Guest ledger (`ledger_snapshot_offline`) into an
  /// authenticated cloud account so guest data is never orphaned or lost.
  Future<void> mergeGuestDataIntoUser(String targetUserId) async {
    if (targetUserId.trim().isEmpty || targetUserId == 'offline') return;
    final guestRaw = await _prefs.getString(
      '${LocalPrefsKeys.ledgerSnapshotPrefix}offline',
    );
    if (guestRaw == null || guestRaw.trim().isEmpty) return;

    try {
      final decoded = jsonDecode(guestRaw);
      if (decoded is! Map<String, dynamic>) return;

      final guestEntries = (decoded['entries'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => LedgerEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final guestAccounts = (decoded['accounts'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => Account.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final guestObligations =
          (decoded['obligations'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((m) => SplitObligation.fromJson(Map<String, dynamic>.from(m)))
              .toList();
      final guestGroups =
          (decoded['splitGroups'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((m) => SplitGroup.fromJson(Map<String, dynamic>.from(m)))
              .toList();
      final guestBudgets = (decoded['budgets'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => BudgetCategory.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final guestSubs =
          (decoded['subscriptions'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((m) => RecurringBill.fromJson(Map<String, dynamic>.from(m)))
              .toList();

      final hasCustomWallet = guestAccounts.any((a) => a.balance != 0) ||
          guestAccounts.length > 2;
      final hasData = guestEntries.isNotEmpty ||
          guestObligations.isNotEmpty ||
          guestGroups.isNotEmpty ||
          guestSubs.isNotEmpty ||
          hasCustomWallet;
      if (!hasData) {
        await _prefs.remove('${LocalPrefsKeys.ledgerSnapshotPrefix}offline');
        return;
      }

      final existingEntryIds = _state.entries.map((e) => e.id).toSet();
      final mergedEntries = [
        ...guestEntries.where((e) => !existingEntryIds.contains(e.id)),
        ..._state.entries,
      ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

      final mergedAccounts = _state.entries.isEmpty && guestAccounts.isNotEmpty
          ? guestAccounts
          : [
              ..._state.accounts,
              ...guestAccounts.where(
                (ga) => !_state.accounts.any(
                  (ua) => ua.name.toLowerCase() == ga.name.toLowerCase(),
                ),
              ),
            ];

      final mergedBudgets = _state.entries.isEmpty && guestBudgets.isNotEmpty
          ? guestBudgets
          : [
              ..._state.budgets,
              ...guestBudgets.where(
                (gb) => !_state.budgets.any(
                  (ub) => ub.name.toLowerCase() == gb.name.toLowerCase(),
                ),
              ),
            ];

      final existingOblIds = _state.obligations.map((o) => o.id).toSet();
      final mergedObligations = [
        ...guestObligations.where((o) => !existingOblIds.contains(o.id)),
        ..._state.obligations,
      ];

      final mergedGroups = [
        ...guestGroups,
        ..._state.splitGroups.where(
          (sg) => !guestGroups.any(
            (gg) => gg.name.toLowerCase() == sg.name.toLowerCase(),
          ),
        ),
      ];

      _state = _state.copyWith(
        accounts: mergedAccounts,
        entries: mergedEntries,
        budgets: mergedBudgets,
        obligations: mergedObligations,
        splitGroups: mergedGroups,
        subscriptions:
            guestSubs.isNotEmpty ? guestSubs : _state.subscriptions,
        currencySymbol: decoded['currencySymbol'] as String? ??
            _state.currencySymbol,
        monthStartDay:
            (decoded['monthStartDay'] as num?)?.toInt().clamp(1, 28) ??
                _state.monthStartDay,
        weekStartDay:
            decoded['weekStartDay'] as String? ?? _state.weekStartDay,
        onboardingCompleted: true,
      );

      for (final acc in mergedAccounts) {
        _enqueueOpInternal({'op': 'add_account', 'account': acc.toJson()});
      }
      for (final entry in guestEntries) {
        _enqueueOpInternal({'op': 'add_entry', 'entry': entry.toJson()});
      }
      _persistPendingOps();
      notifyListeners();

      await _prefs.remove('${LocalPrefsKeys.ledgerSnapshotPrefix}offline');
      await _prefs.remove('${LocalPrefsKeys.pendingSyncOpsPrefix}offline');
      unawaited(flushPendingSync());
    } catch (_) {
      // Preserve guest data safely if JSON fails.
    }
  }

  Future<void> _loadPendingOps(String scope) async {
    _pendingOps.clear();
    final raw = await _prefs.getString(
      '${LocalPrefsKeys.pendingSyncOpsPrefix}$scope',
    );
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        for (final item in list) {
          if (item is Map) {
            _pendingOps.add(Map<String, dynamic>.from(item));
          }
        }
      }
    } catch (_) {}
  }

  void _enqueueOpInternal(Map<String, dynamic> op) {
    _pendingOps.add(op);
  }

  void _persistPendingOps() {
    final scope = _activeScopeId;
    if (scope == null || scope == 'demo') return;
    if (_pendingOps.isEmpty) {
      unawaited(_prefs.remove('${LocalPrefsKeys.pendingSyncOpsPrefix}$scope'));
    } else {
      unawaited(
        _prefs.setString(
          '${LocalPrefsKeys.pendingSyncOpsPrefix}$scope',
          jsonEncode(_pendingOps),
        ),
      );
    }
  }

  /// Flushes queued offline mutations to Supabase whenever network is available.
  Future<int> flushPendingSync() async {
    final authState = _auth?.state;
    final token = authState?.accessToken;
    if (_syncing ||
        _supabase == null ||
        !_supabase!.isConfigured ||
        authState == null ||
        !authState.signedIn ||
        authState.isDemo ||
        authState.userId.isEmpty ||
        authState.userId == 'offline' ||
        token == null ||
        token.isEmpty) {
      return _pendingOps.length;
    }

    if (_pendingOps.isEmpty) {
      _lastSyncedAt = DateTime.now();
      notifyListeners();
      return 0;
    }

    _syncing = true;
    notifyListeners();

    final remaining = <Map<String, dynamic>>[];
    for (var i = 0; i < _pendingOps.length; i++) {
      final op = _pendingOps[i];
      var ok = false;
      try {
        switch (op['op']) {
          case 'add_account':
            final accMap = op['account'];
            if (accMap is Map) {
              ok = await _supabase!.syncNewAccount(
                accessToken: token,
                userId: authState.userId,
                account: Account.fromJson(Map<String, dynamic>.from(accMap)),
              );
            }
          case 'add_entry':
            final entryMap = op['entry'];
            if (entryMap is Map) {
              ok = await _supabase!.syncNewTransaction(
                accessToken: token,
                userId: authState.userId,
                entry: LedgerEntry.fromJson(Map<String, dynamic>.from(entryMap)),
              );
            }
          case 'delete_entry':
            final txId = op['transactionId'] as String? ?? '';
            ok = await _supabase!.reverseTransactionAtomic(
              accessToken: token,
              transactionId: txId,
            );
          default:
            ok = true;
        }
      } catch (_) {
        ok = false;
      }
      if (!ok) {
        remaining.addAll(_pendingOps.sublist(i));
        break;
      }
    }

    _pendingOps
      ..clear()
      ..addAll(remaining);
    _syncing = false;
    if (_pendingOps.isEmpty) {
      _lastSyncedAt = DateTime.now();
    }
    _persistPendingOps();
    notifyListeners();
    return _pendingOps.length;
  }

  void _persistSnapshot() {
    if (_hydrating || _activeScopeId == null || _activeScopeId == 'demo') return;
    final payload = jsonEncode({
      'nextId': _nextId,
      'currencySymbol': _state.currencySymbol,
      'monthStartDay': _state.monthStartDay,
      'weekStartDay': _state.weekStartDay,
      'onboardingCompleted': _state.onboardingCompleted,
      'isDemoData': _state.isDemoData,
      'accounts': _state.accounts.map((a) => a.toJson()).toList(),
      'entries': _state.entries.map((e) => e.toJson()).toList(),
      'budgets': _state.budgets.map((b) => b.toJson()).toList(),
      'obligations': _state.obligations.map((o) => o.toJson()).toList(),
      'splitGroups': _state.splitGroups.map((g) => g.toJson()).toList(),
      'subscriptions': _state.subscriptions.map((s) => s.toJson()).toList(),
    });
    unawaited(
      _prefs.setString(
        '${LocalPrefsKeys.ledgerSnapshotPrefix}$_activeScopeId',
        payload,
      ),
    );
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    _persistSnapshot();
  }

  void _attachServices({
    required SupabaseService supabase,
    required AuthController auth,
  }) {
    _supabase = supabase;
    _auth = auth;
  }

  String _generateId(String prefix) {
    _nextId += 1;
    return '$prefix-$_nextId';
  }

  /// Resets the ledger for a real signed-in user starting cleanly from [startingCash].
  void resetForFreshUser({
    double startingCash = 0,
    bool onboardingCompleted = false,
    List<Account>? syncedAccounts,
    List<LedgerEntry>? syncedEntries,
    List<BudgetCategory>? syncedBudgets,
    List<SplitObligation>? syncedObligations,
  }) {
    final accounts = (syncedAccounts != null && syncedAccounts.isNotEmpty)
        ? syncedAccounts
        : [
            Account(
              id: 'acc-cash',
              name: 'Cash Wallet',
              kind: 'Cash',
              balance: startingCash,
              isPrimary: true,
            ),
            const Account(
              id: 'acc-bank',
              name: 'Bank Account',
              kind: 'Bank',
              balance: 0.0,
            ),
          ];

    final budgets = (syncedBudgets != null && syncedBudgets.isNotEmpty)
        ? syncedBudgets
        : const [
            BudgetCategory(
              id: 'groceries',
              name: 'Groceries',
              spent: 0.0,
              limit: 10000.0,
            ),
            BudgetCategory(
              id: 'dining-out',
              name: 'Dining Out',
              spent: 0.0,
              limit: 6000.0,
            ),
            BudgetCategory(
              id: 'transport',
              name: 'Transport',
              spent: 0.0,
              limit: 5000.0,
            ),
          ];

    final hasRemoteActivity = (syncedEntries != null && syncedEntries.isNotEmpty) ||
        (syncedAccounts != null && syncedAccounts.isNotEmpty);

    _state = LedgerState(
      accounts: accounts,
      entries: syncedEntries ?? const [],
      budgets: budgets,
      obligations: syncedObligations ?? const [],
      proposals: const [],
      onboardingCompleted: onboardingCompleted || hasRemoteActivity,
      isDemoData: false,
    );
    notifyListeners();
  }

  /// Updates the user's monthly reset day (`1..28`) and week start day.
  void setCycleSettings({
    int? monthStartDay,
    String? weekStartDay,
  }) {
    final nextMonth = monthStartDay?.clamp(1, 28) ?? _state.monthStartDay;
    final nextWeek = weekStartDay ?? _state.weekStartDay;
    if (nextMonth == _state.monthStartDay && nextWeek == _state.weekStartDay) {
      return;
    }
    _state = _state.copyWith(
      monthStartDay: nextMonth,
      weekStartDay: nextWeek,
    );
    notifyListeners();
  }

  /// Finalizes first-run onboarding choices (currency, calendar cycle, wallets,
  /// and optional starter budgets) and persists the setup.
  void completeOnboarding({
    required String currencySymbol,
    required int monthStartDay,
    required String weekStartDay,
    required List<Account> wallets,
    List<BudgetCategory>? budgets,
  }) {
    final normalizedWallets = wallets.isNotEmpty
        ? [
            wallets.first.copyWith(isPrimary: true),
            ...wallets.skip(1),
          ]
        : _state.accounts;

    _state = _state.copyWith(
      currencySymbol:
          currencySymbol.trim().isEmpty ? _state.currencySymbol : currencySymbol.trim(),
      monthStartDay: monthStartDay.clamp(1, 28),
      weekStartDay: weekStartDay,
      accounts: normalizedWallets,
      budgets: budgets ?? _state.budgets,
      onboardingCompleted: true,
    );
    notifyListeners();
  }

  /// Re-opens onboarding from Settings so preferences can be re-configured.
  void reopenOnboarding() {
    _state = _state.copyWith(onboardingCompleted: false);
    notifyListeners();
  }

  /// Applies a cloud-synced snapshot without discarding local starter budgets
  /// when the remote account has no budgets yet.
  void applySyncedSnapshot(SyncedLedgerSnapshot snapshot) {
    final snapshotIds = snapshot.entries.map((e) => e.id).toSet();
    final localUnsynced = _state.entries
        .where((e) => e.id.startsWith('entry-') && !snapshotIds.contains(e.id))
        .toList();

    _state = _state.copyWith(
      accounts: snapshot.accounts.isNotEmpty
          ? snapshot.accounts
          : _state.accounts,
      entries: snapshot.entries.isNotEmpty
          ? [...localUnsynced, ...snapshot.entries]
          : _state.entries,
      budgets:
          snapshot.budgets.isNotEmpty ? snapshot.budgets : _state.budgets,
      isDemoData: false,
    );
    notifyListeners();
  }

  /// Loads the pre-seeded Demo Mode dataset (`Rs 148,250`, sample logs, splits).
  void loadDemoData() {
    _state = _seedInitialState();
    notifyListeners();
  }

  /// Updates the active search filter query across title, category, and note.
  void setSearchQuery(String query) {
    if (_state.searchQuery == query) return;
    _state = _state.copyWith(searchQuery: query);
    notifyListeners();
  }

  /// Updates the active date window filter.
  void setDateRange(DateFilterRange range) {
    if (_state.dateRange == range) return;
    _state = _state.copyWith(dateRange: range);
    notifyListeners();
  }

  /// Clears account, search, and date range filters.
  void clearFilters() {
    _state = _state.copyWith(
      clearAccountFilter: true,
      searchQuery: '',
      dateRange: DateFilterRange.all,
    );
    notifyListeners();
  }

  /// Adds an immutable ledger entry and updates balances, budgets, and splits.
  void addEntry({
    required EntryType type,
    required double amount,
    required String title,
    required String category,
    required String accountId,
    String? toAccountId,
    String? note,
    DateTime? timestamp,
    bool splitEvenly = false,
    int splitWays = 2,
    String? splitWith,
    bool recordSplitObligation = true,
  }) {
    if (amount <= 0) return;

    final resolvedAccountId =
        _state.accounts.any((a) => a.id == accountId) || _state.accounts.isEmpty
            ? accountId
            : _state.accounts.first.id;

    final normalizedWays = splitEvenly ? splitWays.clamp(2, 20) : 1;
    final entry = LedgerEntry(
      id: _generateId('entry'),
      type: type,
      amount: amount,
      title: title.trim().isEmpty ? category : title.trim(),
      category: category,
      accountId: resolvedAccountId,
      toAccountId: toAccountId,
      note: note?.trim().isEmpty == true ? null : note?.trim(),
      timestamp: timestamp ?? DateTime.now(),
      isSplit: splitEvenly,
      splitWays: normalizedWays,
      splitWith: splitWith,
    );

    final updatedAccounts = _applyEntryToAccounts(
      _state.accounts,
      entry,
      sign: 1,
    );
    final updatedBudgets = _applyEntryToBudgets(
      _state.budgets,
      entry,
      sign: 1,
    );

    final updatedObligations = [..._state.obligations];
    if (recordSplitObligation && splitEvenly && type == EntryType.expense) {
      final shareOwed = amount * (normalizedWays - 1) / normalizedWays;
      final person = (splitWith != null && splitWith.trim().isNotEmpty)
          ? splitWith.trim()
          : 'Split (${normalizedWays - 1}x)';
      updatedObligations.insert(
        0,
        SplitObligation(
          id: _generateId('obl'),
          personName: person,
          note: entry.title,
          amount: shareOwed,
          owesYou: true,
        ),
      );
    }

    _state = _state.copyWith(
      accounts: updatedAccounts,
      entries: [entry, ..._state.entries],
      budgets: updatedBudgets,
      obligations: updatedObligations,
    );
    notifyListeners();

    _syncEntryIfAuthenticated(entry);
  }

  /// Edits an existing ledger entry, reversing its previous balance & budget
  /// impact before applying [updated].
  void updateEntry(LedgerEntry updated) {
    if (updated.amount <= 0) return;
    final index = _state.entries.indexWhere((e) => e.id == updated.id);
    if (index == -1) return;

    final previous = _state.entries[index];
    final revertedAccounts = _applyEntryToAccounts(
      _state.accounts,
      previous,
      sign: -1,
    );
    final nextAccounts = _applyEntryToAccounts(
      revertedAccounts,
      updated,
      sign: 1,
    );

    final revertedBudgets = _applyEntryToBudgets(
      _state.budgets,
      previous,
      sign: -1,
    );
    final nextBudgets = _applyEntryToBudgets(
      revertedBudgets,
      updated,
      sign: 1,
    );

    final nextEntries = [
      for (var i = 0; i < _state.entries.length; i++)
        if (i == index) updated else _state.entries[i],
    ];

    _state = _state.copyWith(
      accounts: nextAccounts,
      entries: nextEntries,
      budgets: nextBudgets,
    );
    notifyListeners();
  }

  /// Deletes a ledger entry by [id] and reverses its balance & budget impact.
  void deleteEntry(String id) {
    final index = _state.entries.indexWhere((e) => e.id == id);
    if (index == -1) return;

    final target = _state.entries[index];
    final nextAccounts = _applyEntryToAccounts(
      _state.accounts,
      target,
      sign: -1,
    );
    final nextBudgets = _applyEntryToBudgets(
      _state.budgets,
      target,
      sign: -1,
    );
    final nextEntries = [
      for (var i = 0; i < _state.entries.length; i++)
        if (i != index) _state.entries[i],
    ];

    _state = _state.copyWith(
      accounts: nextAccounts,
      entries: nextEntries,
      budgets: nextBudgets,
    );
    notifyListeners();

    final authState = _auth?.state;
    final token = authState?.accessToken;
    if (_supabase != null &&
        authState != null &&
        authState.signedIn &&
        !authState.isDemo &&
        authState.userId != 'offline' &&
        token != null &&
        token.isNotEmpty) {
      unawaited(
        _supabase!
            .reverseTransactionAtomic(
              accessToken: token,
              transactionId: id,
            )
            .then((ok) {
          if (!ok && !id.startsWith('entry-')) {
            _enqueueOpInternal({'op': 'delete_entry', 'transactionId': id});
            _persistPendingOps();
            notifyListeners();
          }
        }),
      );
    }
  }

  /// Restores a previously deleted [entry] and reapplies its balance & budget impact.
  void restoreEntry(LedgerEntry entry) {
    if (_state.entries.any((e) => e.id == entry.id)) return;
    final nextAccounts = _applyEntryToAccounts(_state.accounts, entry, sign: 1);
    final nextBudgets = _applyEntryToBudgets(_state.budgets, entry, sign: 1);
    final nextEntries = [entry, ..._state.entries]
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    _state = _state.copyWith(
      accounts: nextAccounts,
      entries: nextEntries,
      budgets: nextBudgets,
    );
    notifyListeners();
    _syncEntryIfAuthenticated(entry);
  }

  /// Adds a new custom account and optionally syncs it when signed in.
  void addAccount({
    required String name,
    required String kind,
    double initialBalance = 0,
    bool includeInTotal = true,
    int? colorValue,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    final account = Account(
      id: _generateId('acc'),
      name: trimmed,
      kind: kind.trim().isEmpty ? 'Cash' : kind.trim(),
      balance: initialBalance,
      isPrimary: _state.accounts.isEmpty,
      includeInTotal: includeInTotal,
      colorValue: colorValue,
    );

    _state = _state.copyWith(accounts: [..._state.accounts, account]);
    notifyListeners();

    final authState = _auth?.state;
    final token = authState?.accessToken;
    if (_supabase != null &&
        authState != null &&
        authState.signedIn &&
        !authState.isDemo &&
        authState.userId != 'offline' &&
        token != null &&
        token.isNotEmpty &&
        authState.userId.isNotEmpty) {
      unawaited(
        _supabase!
            .syncNewAccount(
              accessToken: token,
              userId: authState.userId,
              account: account,
            )
            .then((ok) {
          if (!ok) {
            _enqueueOpInternal({'op': 'add_account', 'account': account.toJson()});
            _persistPendingOps();
            notifyListeners();
          }
        }),
      );
    }
  }

  /// Updates an existing account's name, kind, balance, color, and total-inclusion flag.
  void updateAccount({
    required String id,
    required String name,
    required String kind,
    required double balance,
    bool? includeInTotal,
    int? colorValue,
  }) {
    final trimmed = name.trim();
    final index = _state.accounts.indexWhere((a) => a.id == id);
    if (index == -1 || trimmed.isEmpty) return;

    final nextAccounts = [
      for (var i = 0; i < _state.accounts.length; i++)
        if (i == index)
          _state.accounts[i].copyWith(
            name: trimmed,
            kind: kind.trim().isEmpty ? _state.accounts[i].kind : kind.trim(),
            balance: balance,
            includeInTotal: includeInTotal,
            colorValue: colorValue,
          )
        else
          _state.accounts[i],
    ];
    _state = _state.copyWith(accounts: nextAccounts);
    notifyListeners();
  }

  /// Deletes a custom account (keeps at least one account in the ledger).
  void deleteAccount(String id) {
    if (_state.accounts.length <= 1) return;
    final remaining = _state.accounts.where((a) => a.id != id).toList();
    if (remaining.length == _state.accounts.length) return;

    final hasPrimary = remaining.any((a) => a.isPrimary);
    final normalized = hasPrimary
        ? remaining
        : [
            remaining.first.copyWith(isPrimary: true),
            ...remaining.skip(1),
          ];

    _state = _state.copyWith(
      accounts: normalized,
      clearAccountFilter: _state.accountFilterId == id,
    );
    notifyListeners();
  }

  /// Creates or updates a budget category limit by [name].
  void upsertBudgetCategory({
    required String name,
    required double limit,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || limit < 0) return;

    final existingIdx = _state.budgets.indexWhere(
      (b) => _matchesBudget(b, trimmed),
    );

    if (existingIdx != -1) {
      final existing = _state.budgets[existingIdx];
      final nextBudgets = [
        for (var i = 0; i < _state.budgets.length; i++)
          if (i == existingIdx)
            existing.copyWith(name: trimmed, limit: limit)
          else
            _state.budgets[i],
      ];
      _state = _state.copyWith(budgets: nextBudgets);
      notifyListeners();
      return;
    }

    final spent = _state.entries
        .where(
          (e) =>
              e.type == EntryType.expense &&
              e.category.trim().toLowerCase() == trimmed.toLowerCase(),
        )
        .fold(0.0, (sum, e) => sum + e.amount);

    final created = BudgetCategory(
      id: _slugify(trimmed),
      name: trimmed,
      spent: spent,
      limit: limit,
    );

    _state = _state.copyWith(budgets: [..._state.budgets, created]);
    notifyListeners();
  }

  /// Updates an existing budget category's name and monthly limit by [id].
  void updateBudgetCategory({
    required String id,
    required String name,
    required double limit,
  }) {
    final trimmed = name.trim();
    final index = _state.budgets.indexWhere((b) => b.id == id);
    if (index == -1 || trimmed.isEmpty || limit < 0) return;

    final nextBudgets = [
      for (var i = 0; i < _state.budgets.length; i++)
        if (i == index)
          _state.budgets[i].copyWith(name: trimmed, limit: limit)
        else
          _state.budgets[i],
    ];
    _state = _state.copyWith(budgets: nextBudgets);
    notifyListeners();
  }

  /// Deletes a budget category by [id].
  void deleteBudgetCategory(String id) {
    final nextBudgets = _state.budgets.where((b) => b.id != id).toList();
    if (nextBudgets.length == _state.budgets.length) return;
    _state = _state.copyWith(budgets: nextBudgets);
    notifyListeners();
  }

  /// Settles all or a custom partial [customAmount] of an open obligation,
  /// optionally logging the payment to [accountId] (or updating Splits only).
  void settleObligation(
    String id, {
    double? customAmount,
    bool recordInWallet = true,
    String? accountId,
    DateTime? timestamp,
  }) {
    final index = _state.obligations.indexWhere((o) => o.id == id);
    if (index == -1) return;

    final obligation = _state.obligations[index];
    if (obligation.settled) return;

    final payAmount =
        (customAmount ?? obligation.amount).clamp(0.0, obligation.amount);
    if (payAmount <= 0) return;

    final remaining = ((obligation.amount - payAmount) * 100).round() / 100.0;
    final isFullySettled = remaining <= 0.009;
    final nextPaid = ((obligation.paidAmount + payAmount) * 100).round() / 100.0;

    final updatedObligation = obligation.copyWith(
      amount: isFullySettled ? nextPaid : remaining,
      paidAmount: nextPaid,
      settled: isFullySettled,
    );

    final updatedObligations = [
      for (var i = 0; i < _state.obligations.length; i++)
        if (i == index) updatedObligation else _state.obligations[i],
    ];

    _state = _state.copyWith(obligations: updatedObligations);

    if (recordInWallet) {
      final targetAccountId = accountId ??
          _state.accounts
              .firstWhere(
                (a) => a.isPrimary,
                orElse: () => _state.accounts.first,
              )
              .id;
      final settlementType =
          obligation.owesYou ? EntryType.income : EntryType.expense;
      final label = isFullySettled
          ? 'Settled: ${obligation.personName}'
          : 'Partial settle: ${obligation.personName}';

      addEntry(
        type: settlementType,
        amount: payAmount,
        title: label,
        category: 'Settlement',
        accountId: targetAccountId,
        timestamp: timestamp,
      );
      return;
    }

    notifyListeners();
  }

  /// Reopens a settled split back into open obligations.
  void reopenObligation(String id) {
    final index = _state.obligations.indexWhere((o) => o.id == id);
    if (index == -1) return;
    final updated = [
      for (var i = 0; i < _state.obligations.length; i++)
        if (i == index)
          _state.obligations[i].copyWith(settled: false)
        else
          _state.obligations[i],
    ];
    _state = _state.copyWith(obligations: updated);
    notifyListeners();
  }

  /// Creates one or more person/group split obligations with equal or custom
  /// shares, flexible payer (`'You'` or friend), optional group saving, and an
  /// explicit toggle controlling whether the main wallet balance is affected.
  void createSplitBill({
    required double totalAmount,
    required String title,
    required List<String> friends,
    String paidBy = 'You',
    bool splitEqually = true,
    Map<String, double>? customShares,
    bool affectWallet = true,
    String? accountId,
    String category = 'Dining',
    String? groupName,
    String? saveGroupName,
  }) {
    final cleanedFriends = <String>[];
    final seen = <String>{};
    for (final raw in friends) {
      final name = raw.trim();
      final key = name.toLowerCase();
      if (name.isNotEmpty && key != 'you' && seen.add(key)) {
        cleanedFriends.add(name);
      }
    }
    if (totalAmount <= 0 || cleanedFriends.isEmpty) return;

    final now = DateTime.now();
    final noteText = title.trim().isEmpty ? 'Shared bill' : title.trim();
    final participantCount = cleanedFriends.length + 1;
    final resolvedPaidBy = paidBy.trim().isEmpty ? 'You' : paidBy.trim();
    final resolvedGroup = (saveGroupName != null && saveGroupName.trim().isNotEmpty)
        ? saveGroupName.trim()
        : (groupName != null && groupName.trim().isNotEmpty)
            ? groupName.trim()
            : null;

    double shareFor(String name) {
      if (splitEqually || customShares == null) {
        return (totalAmount / participantCount * 100).round() / 100.0;
      }
      return (customShares[name] ?? 0.0).clamp(0.0, totalAmount);
    }

    final newObligations = <SplitObligation>[];
    if (resolvedPaidBy.toLowerCase() == 'you') {
      for (final friend in cleanedFriends) {
        final share = shareFor(friend);
        if (share <= 0) continue;
        newObligations.add(
          SplitObligation(
            id: _generateId('obl'),
            personName: friend,
            note: noteText,
            amount: share,
            owesYou: true,
            groupName: resolvedGroup,
            paidBy: 'You',
            totalBillAmount: totalAmount,
            participantCount: participantCount,
            createdAt: now,
            syncedToWallet: affectWallet,
          ),
        );
      }
    } else {
      final yourShare = shareFor('You');
      if (yourShare > 0) {
        newObligations.add(
          SplitObligation(
            id: _generateId('obl'),
            personName: resolvedPaidBy,
            note: noteText,
            amount: yourShare,
            owesYou: false,
            groupName: resolvedGroup,
            paidBy: resolvedPaidBy,
            totalBillAmount: totalAmount,
            participantCount: participantCount,
            createdAt: now,
            syncedToWallet: affectWallet,
          ),
        );
      }
    }

    if (newObligations.isEmpty) return;

    var nextGroups = _state.splitGroups;
    if (saveGroupName != null && saveGroupName.trim().isNotEmpty) {
      final groupTitle = saveGroupName.trim();
      final idx = nextGroups.indexWhere(
        (g) => g.name.toLowerCase() == groupTitle.toLowerCase(),
      );
      if (idx != -1) {
        nextGroups = [
          for (var i = 0; i < nextGroups.length; i++)
            if (i == idx)
              nextGroups[i].copyWith(members: cleanedFriends)
            else
              nextGroups[i],
        ];
      } else {
        nextGroups = [
          SplitGroup(
            id: _generateId('grp'),
            name: groupTitle,
            members: cleanedFriends,
          ),
          ...nextGroups,
        ];
      }
    }

    _state = _state.copyWith(
      obligations: [...newObligations, ..._state.obligations],
      splitGroups: nextGroups,
    );

    if (affectWallet) {
      final targetAccId = accountId ??
          (_state.accounts.isNotEmpty ? _state.accounts.first.id : 'acc-cash');
      final walletAmount = resolvedPaidBy.toLowerCase() == 'you'
          ? totalAmount
          : shareFor('You');
      if (walletAmount > 0) {
        addEntry(
          type: EntryType.expense,
          amount: walletAmount,
          title: resolvedPaidBy.toLowerCase() == 'you'
              ? noteText
              : '$noteText (your share)',
          category: category,
          accountId: targetAccId,
          timestamp: now,
          splitEvenly: true,
          splitWays: participantCount,
          splitWith: cleanedFriends.join(', '),
          recordSplitObligation: false,
        );
        return;
      }
    }

    notifyListeners();
  }

  /// Saves or updates a reusable split group.
  void saveSplitGroup({
    required String name,
    required List<String> members,
  }) {
    final trimmed = name.trim();
    final cleanedMembers = members
        .map((m) => m.trim())
        .where((m) => m.isNotEmpty && m.toLowerCase() != 'you')
        .toSet()
        .toList();
    if (trimmed.isEmpty || cleanedMembers.isEmpty) return;

    final existingIdx = _state.splitGroups.indexWhere(
      (g) => g.name.toLowerCase() == trimmed.toLowerCase(),
    );
    final nextGroups = existingIdx != -1
        ? [
            for (var i = 0; i < _state.splitGroups.length; i++)
              if (i == existingIdx)
                _state.splitGroups[i].copyWith(members: cleanedMembers)
              else
                _state.splitGroups[i],
          ]
        : [
            SplitGroup(
              id: _generateId('grp'),
              name: trimmed,
              members: cleanedMembers,
            ),
            ..._state.splitGroups,
          ];
    _state = _state.copyWith(splitGroups: nextGroups);
    notifyListeners();
  }

  /// Deletes a saved split group by [id].
  void deleteSplitGroup(String id) {
    final next = _state.splitGroups.where((g) => g.id != id).toList();
    if (next.length == _state.splitGroups.length) return;
    _state = _state.copyWith(splitGroups: next);
    notifyListeners();
  }

  /// Records a new casual split or IOU obligation.
  void addObligation({
    required String personName,
    required String note,
    required double amount,
    required bool owesYou,
    String? groupName,
    String? paidBy,
    double? totalBillAmount,
    int participantCount = 2,
    bool syncedToWallet = false,
  }) {
    if (amount <= 0 || personName.trim().isEmpty) return;

    final trimmedPerson = personName.trim();
    final obligation = SplitObligation(
      id: _generateId('obl'),
      personName: trimmedPerson,
      note: note.trim().isEmpty ? 'Split' : note.trim(),
      amount: amount,
      owesYou: owesYou,
      groupName: groupName,
      paidBy: paidBy ?? (owesYou ? 'You' : trimmedPerson),
      totalBillAmount: totalBillAmount ?? amount,
      participantCount: participantCount,
      createdAt: DateTime.now(),
      syncedToWallet: syncedToWallet,
    );

    _state = _state.copyWith(
      obligations: [obligation, ..._state.obligations],
    );
    notifyListeners();
  }

  /// Updates an existing split or IOU obligation by [id].
  void updateObligation({
    required String id,
    required String personName,
    required String note,
    required double amount,
    required bool owesYou,
  }) {
    final trimmedPerson = personName.trim();
    final index = _state.obligations.indexWhere((o) => o.id == id);
    if (index == -1 || trimmedPerson.isEmpty || amount <= 0) return;

    final nextObligations = [
      for (var i = 0; i < _state.obligations.length; i++)
        if (i == index)
          _state.obligations[i].copyWith(
            personName: trimmedPerson,
            note: note.trim().isEmpty ? 'Split' : note.trim(),
            amount: amount,
            owesYou: owesYou,
          )
        else
          _state.obligations[i],
    ];
    _state = _state.copyWith(obligations: nextObligations);
    notifyListeners();
  }

  /// Deletes a split or IOU obligation by [id].
  void deleteObligation(String id) {
    final nextObligations =
        _state.obligations.where((o) => o.id != id).toList();
    if (nextObligations.length == _state.obligations.length) return;
    _state = _state.copyWith(obligations: nextObligations);
    notifyListeners();
  }

  /// Updates the active currency symbol (e.g., `'Rs'`, `'\$'`, `'€'`).
  void setCurrencySymbol(String symbol) {
    final trimmed = symbol.trim();
    if (trimmed.isEmpty || _state.currencySymbol == trimmed) return;
    _state = _state.copyWith(currencySymbol: trimmed);
    notifyListeners();
  }

  /// Adds a scheduled recurring bill, package, or subscription.
  void addRecurringBill({
    required String name,
    required double amount,
    required String cycle,
    required DateTime nextDueDate,
    String category = 'Subscription',
    bool autoRemind = true,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || amount <= 0) return;

    final bill = RecurringBill(
      id: _generateId('bill'),
      name: trimmed,
      amount: amount,
      cycle: cycle.trim().isEmpty ? 'Monthly' : cycle.trim(),
      nextDueDate: nextDueDate,
      category: category.trim().isEmpty ? 'Subscription' : category.trim(),
      autoRemind: autoRemind,
    );
    _state = _state.copyWith(
      subscriptions: [..._state.subscriptions, bill],
    );
    notifyListeners();
  }

  /// Updates an existing recurring bill or package.
  void updateRecurringBill(RecurringBill updated) {
    final idx = _state.subscriptions.indexWhere((b) => b.id == updated.id);
    if (idx < 0) return;
    final nextBills = [..._state.subscriptions];
    nextBills[idx] = updated;
    _state = _state.copyWith(subscriptions: nextBills);
    notifyListeners();
  }

  /// Logs a package/subscription renewal expense into the wallet and advances [nextDueDate].
  void payAndRenewRecurringBill(String id, {String? accountId}) {
    final idx = _state.subscriptions.indexWhere((b) => b.id == id);
    if (idx < 0 || _state.accounts.isEmpty) return;
    final bill = _state.subscriptions[idx];
    final targetAccount = accountId ??
        _state.accounts
            .firstWhere((a) => a.isPrimary, orElse: () => _state.accounts.first)
            .id;

    addEntry(
      type: EntryType.expense,
      amount: bill.amount,
      title: bill.name,
      category: bill.category,
      accountId: targetAccount,
      note: '${bill.cycle} package renewal',
    );

    final nextBills = [..._state.subscriptions];
    nextBills[idx] = bill.copyWith(
      nextDueDate: bill.computeNextDueDate(bill.nextDueDate),
    );
    _state = _state.copyWith(subscriptions: nextBills);
    notifyListeners();
  }

  /// Deletes a recurring bill by [id].
  void deleteRecurringBill(String id) {
    final nextBills =
        _state.subscriptions.where((b) => b.id != id).toList();
    if (nextBills.length == _state.subscriptions.length) return;
    _state = _state.copyWith(subscriptions: nextBills);
    notifyListeners();
  }

  /// Confirms an AI proposal, posting its ledger entry and split obligation.
  void confirmAiProposal(AiProposal proposal) {
    if (proposal.confirmed) return;

    addEntry(
      type: proposal.type,
      amount: proposal.totalAmount,
      title: proposal.title,
      category: proposal.category,
      accountId: proposal.accountId,
      splitEvenly: proposal.splitEvenly,
      splitWays: proposal.splitWays,
      splitWith: proposal.splitWith,
    );

    final updatedProposals = _state.proposals
        .map(
          (item) => item.id == proposal.id
              ? item.copyWith(confirmed: true)
              : item,
        )
        .toList();

    _state = _state.copyWith(proposals: updatedProposals);
    notifyListeners();
  }

  /// Filters ledger entries by [accountId], or clears the filter when `null`.
  void setAccountFilter(String? accountId) {
    _state = _state.copyWith(
      accountFilterId: accountId,
      clearAccountFilter: accountId == null,
    );
    notifyListeners();
  }

  /// Exports all ledger entries in RFC 4180 CSV format.
  String exportCsv() {
    final buffer = StringBuffer('id,date,type,title,category,accountId,amount\n');
    for (final entry in _state.entries) {
      final fields = [
        entry.id,
        entry.timestamp.toIso8601String(),
        entry.type.name,
        entry.title,
        entry.category,
        entry.accountId,
        entry.signedAmount.toStringAsFixed(2),
      ].map(_escapeCsvField);
      buffer.writeln(fields.join(','));
    }
    return buffer.toString();
  }

  /// Exports the full user ledger (wallets, transactions, budgets, splits,
  /// groups & preferences) as portable formatted JSON.
  String exportJsonBackup() {
    return const JsonEncoder.withIndent('  ').convert({
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'currencySymbol': _state.currencySymbol,
      'monthStartDay': _state.monthStartDay,
      'weekStartDay': _state.weekStartDay,
      'accounts': _state.accounts.map((a) => a.toJson()).toList(),
      'entries': _state.entries.map((e) => e.toJson()).toList(),
      'budgets': _state.budgets.map((b) => b.toJson()).toList(),
      'obligations': _state.obligations.map((o) => o.toJson()).toList(),
      'splitGroups': _state.splitGroups.map((g) => g.toJson()).toList(),
      'subscriptions': _state.subscriptions.map((s) => s.toJson()).toList(),
    });
  }

  void _syncEntryIfAuthenticated(LedgerEntry entry) {
    final authState = _auth?.state;
    final token = authState?.accessToken;
    if (_supabase != null &&
        authState != null &&
        authState.signedIn &&
        !authState.isDemo &&
        authState.userId != 'offline' &&
        token != null &&
        token.isNotEmpty &&
        authState.userId.isNotEmpty) {
      unawaited(
        _supabase!
            .syncNewTransaction(
              accessToken: token,
              userId: authState.userId,
              entry: entry,
            )
            .then((ok) {
          if (!ok) {
            _enqueueOpInternal({'op': 'add_entry', 'entry': entry.toJson()});
            _persistPendingOps();
            notifyListeners();
          }
        }),
      );
    }
  }

  static List<Account> _applyEntryToAccounts(
    List<Account> accounts,
    LedgerEntry entry, {
    required int sign,
  }) {
    final delta = entry.amount * sign;
    return accounts.map((account) {
      return switch (entry.type) {
        EntryType.expense => account.id == entry.accountId
            ? account.copyWith(balance: account.balance - delta)
            : account,
        EntryType.income => account.id == entry.accountId
            ? account.copyWith(balance: account.balance + delta)
            : account,
        EntryType.transfer => account.id == entry.accountId
            ? account.copyWith(balance: account.balance - delta)
            : (entry.toAccountId != null && account.id == entry.toAccountId)
                ? account.copyWith(balance: account.balance + delta)
                : account,
      };
    }).toList();
  }

  static List<BudgetCategory> _applyEntryToBudgets(
    List<BudgetCategory> budgets,
    LedgerEntry entry, {
    required int sign,
  }) {
    if (entry.type != EntryType.expense) return budgets;
    return budgets.map((budget) {
      if (!_matchesBudget(budget, entry.category)) return budget;
      final nextSpent =
          (budget.spent + entry.amount * sign).clamp(0.0, double.infinity);
      return budget.copyWith(spent: nextSpent);
    }).toList();
  }

  static bool _matchesBudget(BudgetCategory budget, String category) {
    final normalized = category.trim().toLowerCase();
    return budget.name.toLowerCase() == normalized ||
        budget.id.toLowerCase() == normalized;
  }

  static String _slugify(String name) {
    final slug = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isEmpty ? 'budget-${name.hashCode.abs()}' : slug;
  }

  static String _escapeCsvField(String value) {
    final needsQuotes =
        value.contains(',') || value.contains('"') || value.contains('\n');
    if (!needsQuotes) return value;
    return '"${value.replaceAll('"', '""')}"';
  }

  static LedgerState _seedInitialState() {
    final now = DateTime(2025, 12, 18, 14, 30);
    return LedgerState(
      accounts: const [
        Account(
          id: 'acc-cash',
          name: 'Cash Wallet',
          kind: 'Cash',
          balance: 28250.0,
        ),
        Account(
          id: 'acc-checking',
          name: 'Meezan Checking',
          kind: 'Checking',
          balance: 95000.0,
          isPrimary: true,
        ),
        Account(
          id: 'acc-vault',
          name: 'Savings Vault',
          kind: 'Vault',
          balance: 25000.0,
        ),
      ],
      entries: [
        LedgerEntry(
          id: 'entry-1',
          type: EntryType.expense,
          amount: 480.0,
          title: 'Third Wave Coffee',
          category: 'Dining Out',
          accountId: 'acc-cash',
          timestamp: now.subtract(const Duration(hours: 2)),
        ),
        LedgerEntry(
          id: 'entry-2',
          type: EntryType.income,
          amount: 85000.0,
          title: 'December Salary',
          category: 'Income',
          accountId: 'acc-checking',
          timestamp: now.subtract(const Duration(days: 1)),
        ),
        LedgerEntry(
          id: 'entry-3',
          type: EntryType.expense,
          amount: 4200.0,
          title: 'Carrefour Groceries',
          category: 'Groceries',
          accountId: 'acc-checking',
          timestamp: now.subtract(const Duration(days: 2)),
        ),
        LedgerEntry(
          id: 'entry-4',
          type: EntryType.expense,
          amount: 2500.0,
          title: 'Metro Fuel Station',
          category: 'Transport',
          accountId: 'acc-checking',
          timestamp: now.subtract(const Duration(days: 3)),
        ),
      ],
      budgets: const [
        BudgetCategory(
          id: 'groceries',
          name: 'Groceries',
          spent: 6800.0,
          limit: 10000.0,
        ),
        BudgetCategory(
          id: 'dining-out',
          name: 'Dining Out',
          spent: 7360.0,
          limit: 8000.0,
        ),
        BudgetCategory(
          id: 'transport',
          name: 'Transport',
          spent: 2400.0,
          limit: 6000.0,
        ),
      ],
      obligations: const [
        SplitObligation(
          id: 'obl-1',
          personName: 'Hamza',
          note: 'Dinner split',
          amount: 1600.0,
          owesYou: true,
          groupName: 'Dinner Crew',
          paidBy: 'You',
          totalBillAmount: 3200.0,
          participantCount: 2,
          syncedToWallet: true,
        ),
        SplitObligation(
          id: 'obl-2',
          personName: 'Ali',
          note: 'Trip fuel',
          amount: 4800.0,
          owesYou: true,
          paidBy: 'You',
          totalBillAmount: 9600.0,
          participantCount: 2,
          syncedToWallet: true,
        ),
        SplitObligation(
          id: 'obl-3',
          personName: 'Sara',
          note: 'Lunch tab',
          amount: 1200.0,
          owesYou: false,
          paidBy: 'Sara',
          totalBillAmount: 2400.0,
          participantCount: 2,
          syncedToWallet: false,
        ),
      ],
      splitGroups: const [
        SplitGroup(
          id: 'grp-dinner',
          name: 'Dinner Crew',
          members: ['Hamza', 'Zain'],
        ),
      ],
      proposals: const [
        AiProposal(
          id: 'ai-1',
          title: 'Xander\'s Dinner',
          category: 'Dining Out',
          totalAmount: 3600.0,
          accountId: 'acc-checking',
          splitEvenly: true,
          splitWays: 2,
          splitWith: 'Hamza',
          rationale: 'Matched dinner receipt and 50/50 split with Hamza.',
        ),
      ],
      subscriptions: [
        RecurringBill(
          id: 'bill-1',
          name: 'Fiber Internet',
          amount: 3500.0,
          cycle: 'Monthly',
          nextDueDate: now.add(const Duration(days: 7)),
        ),
        RecurringBill(
          id: 'bill-2',
          name: 'iCloud+',
          amount: 900.0,
          cycle: 'Monthly',
          nextDueDate: now.add(const Duration(days: 12)),
        ),
      ],
    );
  }
}

/// Inherited scope exposing [AuthController] and [LedgerController] to descendants.
class SaldoScope extends InheritedNotifier<Listenable> {
  SaldoScope({
    super.key,
    required this.auth,
    required this.ledger,
    required super.child,
  }) : super(notifier: Listenable.merge([auth, ledger])) {
    auth.attachLedger(ledger);
  }

  final AuthController auth;
  final LedgerController ledger;

  /// Subscribes [context] to [SaldoScope] and returns [AuthController].
  static AuthController authOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SaldoScope>()!.auth;

  /// Subscribes [context] to [SaldoScope] and returns [LedgerController].
  static LedgerController ledgerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SaldoScope>()!.ledger;
}
