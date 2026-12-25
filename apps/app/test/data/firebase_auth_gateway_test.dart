import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/firebase_native_gateway.dart';
import 'package:saldo/data/firebase_rest_gateway.dart';

class _FakeGoogleSignInAdapter implements GoogleSignInAdapter {
  int initCalls = 0;
  int authCalls = 0;
  int signOutCalls = 0;
  String? idTokenToReturn = 'google-id-token-1';

  @override
  Future<void> initialize({String? serverClientId}) async {
    initCalls += 1;
  }

  @override
  Future<String?> authenticateForIdToken() async {
    authCalls += 1;
    return idTokenToReturn;
  }

  @override
  Future<void> signOut() async {
    signOutCalls += 1;
  }
}

class _FakeNativeAuthClient implements NativeAuthClient {
  int popupCalls = 0;
  int googleCredentialCalls = 0;
  int signOutCalls = 0;
  AuthSession? _session;
  final _changes = StreamController<AuthSession?>.broadcast();

  @override
  AuthSession? get currentSession => _session;

  @override
  Stream<AuthSession?> get authChanges => _changes.stream;

  @override
  Future<AuthSession> signInWithEmail(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> signInWithGooglePopup() async {
    popupCalls += 1;
    _session = AuthSession(
      uid: 'uid-web-1',
      email: 'web@saldo.app',
      displayName: 'Web User',
      idToken: 'web-token',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      provider: 'google',
    );
    _changes.add(_session);
    return _session!;
  }

  @override
  Future<AuthSession> signInWithGoogleIdToken(String idToken) async {
    googleCredentialCalls += 1;
    _session = AuthSession(
      uid: 'uid-native-1',
      email: 'native@saldo.app',
      displayName: 'Native User',
      idToken: idToken,
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      provider: 'google',
    );
    _changes.add(_session);
    return _session!;
  }

  @override
  Future<void> sendEmailSignInLink(String email, {required bool isWeb}) async {}

  @override
  Future<AuthSession?> refreshSession() async => _session;

  @override
  Future<void> signOut() async {
    signOutCalls += 1;
    _session = null;
    _changes.add(null);
  }

  @override
  void dispose() {
    unawaited(_changes.close());
  }
}

void main() {
  test('web_platform_skips_google_sign_in_init_and_sign_out', () async {
    final googleAdapter = _FakeGoogleSignInAdapter();
    final nativeAuth = _FakeNativeAuthClient();
    final gateway = FirebaseNativeGateway(
      isWeb: true,
      authClient: nativeAuth,
      googleAdapter: googleAdapter,
    );
    addTearDown(gateway.dispose);

    final session = await gateway.signInWithGoogle();
    expect(session.uid, 'uid-web-1');
    expect(nativeAuth.popupCalls, 1);
    expect(nativeAuth.googleCredentialCalls, 0);
    expect(googleAdapter.initCalls, 0);
    expect(googleAdapter.authCalls, 0);

    await gateway.signOut();
    expect(nativeAuth.signOutCalls, 1);
    expect(googleAdapter.signOutCalls, 0);
    expect(gateway.currentSession, isNull);
  });

  test('rest_gateway_signs_in_and_refreshes_expired_id_token', () async {
    var clock = DateTime.utc(2026, 12, 26, 10, 0);
    var refreshCalls = 0;
    final seenAuthHeaders = <String>[];

    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/accounts:signInWithPassword')) {
        return http.Response(
          jsonEncode({
            'localId': 'uid-rest-1',
            'email': 'haris@saldo.app',
            'displayName': 'Haris',
            'idToken': 'tok-initial',
            'refreshToken': 'ref-initial',
            'expiresIn': '3600',
          }),
          200,
        );
      }

      if (path.endsWith('/v1/token')) {
        refreshCalls += 1;
        expect(request.body, contains('grant_type=refresh_token'));
        expect(request.body, contains('refresh_token=ref-initial'));
        return http.Response(
          jsonEncode({
            'user_id': 'uid-rest-1',
            'id_token': 'tok-refreshed',
            'refresh_token': 'ref-rotated',
            'expires_in': '3600',
          }),
          200,
        );
      }

      if (path.contains('/documents/users/uid-rest-1')) {
        seenAuthHeaders.add(request.headers['Authorization'] ?? '');
        if (path.endsWith('/users/uid-rest-1')) {
          return http.Response(
            jsonEncode({
              'fields': {
                'currency': {'stringValue': 'PKR'},
                'onboardingCompleted': {'booleanValue': true},
              },
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'documents': []}), 200);
      }

      return http.Response('{"error":{"message":"NOT_FOUND"}}', 404);
    });

    final gateway = FirebaseRestGateway(
      projectId: 'saldo-32bad',
      apiKey: 'test-api-key',
      client: client,
      now: () => clock,
    );
    addTearDown(gateway.dispose);

    final signedIn =
        await gateway.signInWithEmail('haris@saldo.app', 'secret123');
    expect(signedIn.uid, 'uid-rest-1');
    expect(signedIn.idToken, 'tok-initial');
    expect(refreshCalls, 0);

    // Advance past token expiry before fetching snapshot.
    clock = clock.add(const Duration(hours: 2));
    final snapshot = await gateway.fetchPersonalSnapshot('uid-rest-1');

    expect(refreshCalls, 1);
    expect(gateway.currentSession?.idToken, 'tok-refreshed');
    expect(gateway.currentSession?.refreshToken, 'ref-rotated');
    expect(seenAuthHeaders, isNotEmpty);
    expect(
      seenAuthHeaders.every((h) => h == 'Bearer tok-refreshed'),
      isTrue,
    );
    expect(snapshot.onboardingCompleted, isTrue);
    expect(snapshot.currency, 'PKR');
  });
}
