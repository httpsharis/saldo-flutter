import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/firebase_native_gateway.dart';
import 'package:saldo/data/firebase_rest_gateway.dart';
import 'package:saldo/domain/accounting_engine.dart';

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

  test('rest_gateway_restore_session_across_cold_start', () async {
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer tok-restored');
      if (request.url.path.endsWith('/users/uid-cold-1')) {
        return http.Response(
          jsonEncode({
            'fields': {'currency': {'stringValue': 'USD'}, 'onboardingCompleted': {'booleanValue': true}},
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'documents': []}), 200);
    });
    final gateway = FirebaseRestGateway(
      projectId: 'saldo-32bad',
      apiKey: 'test-key',
      client: client,
    );
    addTearDown(gateway.dispose);

    final saved = AuthSession(
      uid: 'uid-cold-1',
      email: 'cold@saldo.app',
      displayName: 'Cold',
      idToken: 'tok-restored',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      provider: 'email',
    );
    gateway.restoreSession(saved);
    final snap = await gateway.fetchPersonalSnapshot('uid-cold-1');
    expect(snap.currency, 'USD');
    expect(gateway.currentSession?.uid, 'uid-cold-1');

    // refreshSession with null session returns null without throwing LateInitializationError.
    await gateway.signOut();
    expect(await gateway.refreshSession(), isNull);
  });

  test('rest_gateway_paginates_list_col_and_shared_entries', () async {
    final client = MockClient((request) async {
      final path = request.url.path;
      final token = request.url.queryParameters['pageToken'];
      if (path.endsWith('/users/uid-p/accounts')) {
        if (token == null) {
          return http.Response(
            jsonEncode({
              'documents': [
                {
                  'name': 'projects/saldo-32bad/databases/(default)/documents/users/uid-p/accounts/a1',
                  'fields': {'name': {'stringValue': 'Cash'}, 'balanceMinor': {'integerValue': '100'}},
                },
              ],
              'nextPageToken': 'page-2',
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'documents': [
              {
                'name': 'projects/saldo-32bad/databases/(default)/documents/users/uid-p/accounts/a2',
                'fields': {'name': {'stringValue': 'Bank'}, 'balanceMinor': {'integerValue': '200'}},
              },
            ],
          }),
          200,
        );
      }
      if (path.endsWith('/shared_tabs/t1/entries')) {
        if (token == null) {
          return http.Response(
            jsonEncode({
              'documents': [
                {
                  'name': 'projects/p/databases/(default)/documents/shared_tabs/t1/entries/e2',
                  'fields': {
                    'occurredAt': {'stringValue': '2026-12-26T12:00:00.000Z'},
                    'memo': {'stringValue': 'Later'},
                    'category': {'stringValue': 'Food'},
                    'postings': {'arrayValue': {'values': []}},
                  },
                },
              ],
              'nextPageToken': 'e-page-2',
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'documents': [
              {
                'name': 'projects/p/databases/(default)/documents/shared_tabs/t1/entries/e1',
                'fields': {
                  'occurredAt': {'stringValue': '2026-12-26T09:00:00.000Z'},
                  'memo': {'stringValue': 'Earlier'},
                  'category': {'stringValue': 'Food'},
                  'postings': {'arrayValue': {'values': []}},
                },
              },
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'documents': []}), 200);
    });

    final gateway = FirebaseRestGateway(
      projectId: 'saldo-32bad',
      apiKey: 'key',
      client: client,
      initialSession: AuthSession(
        uid: 'uid-p',
        email: 'p@saldo.app',
        displayName: 'P',
        idToken: 'tok',
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
        provider: 'email',
      ),
    );
    addTearDown(gateway.dispose);

    final snap = await gateway.fetchPersonalSnapshot('uid-p');
    expect(snap.accounts.map((a) => a.id), ['a1', 'a2']);

    final entries = await gateway.watchSharedEntries(kind: 'tab', targetId: 't1').first;
    expect(entries.map((e) => e.id), ['e1', 'e2']);
  });

  test('rest_gateway_commit_journal_batch_is_idempotent_on_already_exists', () async {
    var commitAttempt = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/documents:commit')) {
        commitAttempt += 1;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final journalWrite = (body['writes'] as List).first as Map<String, dynamic>;
        expect(journalWrite['currentDocument'], {'exists': false});
        if (commitAttempt == 1) {
          return http.Response('{"writeResults":[{}]}', 200);
        }
        if (commitAttempt == 2) {
          return http.Response(
            '{"error":{"status":"ALREADY_EXISTS","message":"Document already exists"}}',
            409,
          );
        }
        return http.Response(
          '{"error":{"status":"ABORTED","message":"Too much contention"}}',
          409,
        );
      }
      if (request.method == 'GET' && request.url.path.contains('/journal/exp-idem-1')) {
        return http.Response('{"error":{"status":"NOT_FOUND"}}', 404);
      }
      return http.Response('{}', 200);
    });

    final gateway = FirebaseRestGateway(
      projectId: 'saldo-32bad',
      apiKey: 'key',
      client: client,
      initialSession: AuthSession(
        uid: 'uid-idem',
        email: 'idem@saldo.app',
        displayName: 'Idem',
        idToken: 'tok',
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
        provider: 'email',
      ),
    );
    addTearDown(gateway.dispose);

    final entry = AccountingEngine.buildExpense(
      id: 'exp-idem-1',
      amountMinor: 50000,
      currency: 'PKR',
      category: 'Food',
      memo: 'Lunch',
      walletId: 'w-1',
      occurredAt: DateTime.utc(2026, 12, 26),
    );
    await gateway.commitJournalBatch(
      uid: 'uid-idem',
      entry: entry,
      accountDeltasMinor: const {'w-1': -50000},
      rollupDelta: null,
    );
    // 409 ALREADY_EXISTS succeeds idempotently.
    await gateway.commitJournalBatch(
      uid: 'uid-idem',
      entry: entry,
      accountDeltasMinor: const {'w-1': -50000},
      rollupDelta: null,
    );
    // 409 ABORTED with GET 404 must throw BackendException so queue retries.
    await expectLater(
      gateway.commitJournalBatch(
        uid: 'uid-idem',
        entry: entry,
        accountDeltasMinor: const {'w-1': -50000},
        rollupDelta: null,
      ),
      throwsA(isA<BackendException>()),
    );
    expect(commitAttempt, 3);
  });
}
