/// Pure REST Firebase Auth + Firestore gateway for Linux desktop and tests.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../core/config.dart';
import '../domain/accounting_engine.dart';
import '../domain/models.dart';
import 'backend_gateway.dart';
import 'services/doh_http_client_stub.dart'
    if (dart.library.io) 'services/doh_http_client_io.dart';

/// Stateless HTTP implementation of [BackendGateway] using Firebase REST APIs.
class FirebaseRestGateway implements BackendGateway {
  FirebaseRestGateway({
    this.projectId = AppConfig.firebaseProjectId,
    this.apiKey = AppConfig.firebaseWebApiKey,
    http.Client? client,
    AuthSession? initialSession,
    this.authBaseUrl = 'https://identitytoolkit.googleapis.com',
    this.tokenBaseUrl = 'https://securetoken.googleapis.com',
    this.firestoreBaseUrl = 'https://firestore.googleapis.com',
    DateTime Function()? now,
    this.pollInterval = const Duration(seconds: 4),
  })  : _client = client ?? createResilientHttpClient(),
        _ownsClient = client == null,
        _session = initialSession,
        _now = now ?? (() => DateTime.now().toUtc()) {
    _authChanges.add(initialSession);
  }

  final String projectId;
  final String apiKey;
  final http.Client _client;
  final bool _ownsClient;
  final String authBaseUrl;
  final String tokenBaseUrl;
  final String firestoreBaseUrl;
  final DateTime Function() _now;
  final Duration pollInterval;

  AuthSession? _session;
  int _sessionGen = 0;
  Object? _refreshToken;
  Future<AuthSession?>? _inFlightRefresh;
  final _authChanges = StreamController<AuthSession?>.broadcast();
  final _sharedTick = StreamController<void>.broadcast();

  String get _docsRoot =>
      'projects/$projectId/databases/(default)/documents';
  String get _docsBaseUrl => '$firestoreBaseUrl/v1/$_docsRoot';

  @override
  AuthSession? get currentSession => _session;

  @override
  Stream<AuthSession?> get authChanges => _authChanges.stream;

  void _setSession(AuthSession? next) {
    _sessionGen += 1;
    _refreshToken = null;
    _inFlightRefresh = null;
    _session = next;
    if (!_authChanges.isClosed) _authChanges.add(next);
  }

  @override
  void restoreSession(AuthSession session) {
    _setSession(session);
  }

  void _ensureConfigured() {
    if (projectId.isEmpty || apiKey.isEmpty) {
      throw const BackendException(
        'Cloud sync is not configured yet on this build.',
        isAuthError: true,
      );
    }
  }

  Future<Map<String, dynamic>> _authPost(String endpoint, Map<String, Object?> body) async {
    _ensureConfigured();
    final uri = Uri.parse('$authBaseUrl/v1/$endpoint?key=$apiKey');
    final res = await _send(() => _client.post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        ));
    final decoded = _tryDecode(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final err = (decoded['error'] as Map?)?['message']?.toString();
      throw BackendException(
        friendlyBackendError(err, err),
        code: err,
        isAuthError: true,
      );
    }
    return decoded;
  }

  AuthSession _sessionFromAuth(Map<String, dynamic> j, {required String provider, String? fallbackName}) {
    final email = j['email']?.toString() ?? '';
    final expiresIn = int.tryParse(j['expiresIn']?.toString() ?? '') ?? 3600;
    final rawName = j['displayName']?.toString();
    return AuthSession(
      uid: j['localId']?.toString() ?? '',
      email: email,
      displayName: (rawName != null && rawName.trim().isNotEmpty)
          ? rawName.trim()
          : (fallbackName?.trim().isNotEmpty == true ? fallbackName!.trim() : deriveDisplayName(email)),
      idToken: j['idToken']?.toString() ?? '',
      refreshToken: j['refreshToken']?.toString(),
      expiresAt: _now().toUtc().add(Duration(seconds: expiresIn)),
      provider: provider,
    );
  }

  @override
  Future<AuthSession> signInWithEmail(String email, String password) async {
    final data = await _authPost('accounts:signInWithPassword', {
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });
    final session = _sessionFromAuth(data, provider: 'email');
    _setSession(session);
    return session;
  }

  @override
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final data = await _authPost('accounts:signUp', {
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });
    final trimmedName = displayName?.trim();
    if (trimmedName != null && trimmedName.isNotEmpty && data['idToken'] != null) {
      await _authPost('accounts:update', {
        'idToken': data['idToken'],
        'displayName': trimmedName,
        'returnSecureToken': false,
      });
    }
    final session = _sessionFromAuth(data, provider: 'email', fallbackName: trimmedName);
    _setSession(session);
    return session;
  }

  @override
  Future<AuthSession> signInWithGoogle() => throw const BackendException(
        'Google sign-in on Linux uses email sign-in or a magic link instead.',
        isAuthError: true,
      );

  @override
  Future<void> sendEmailSignInLink(String email) async {
    await _authPost('accounts:sendOobCode', {
      'requestType': 'EMAIL_SIGNIN',
      'email': email.trim(),
      'continueUrl': AppConfig.authRedirectUri(isWeb: false),
      'canHandleCodeInApp': true,
    });
  }

  @override
  Future<AuthSession?> refreshSession() {
    final current = _session;
    if (current == null || current.refreshToken == null || current.refreshToken!.isEmpty) {
      return Future.value(current);
    }
    final existing = _inFlightRefresh;
    if (existing != null) return existing;
    final token = Object();
    final expectedGen = _sessionGen;
    _refreshToken = token;
    final future = _doRefreshSession(current, expectedGen, token);
    _inFlightRefresh = future;
    return future;
  }

  Future<AuthSession?> _doRefreshSession(
    AuthSession current,
    int expectedGen,
    Object token,
  ) async {
    try {
      _ensureConfigured();
      final uri = Uri.parse('$tokenBaseUrl/v1/token?key=$apiKey');
      final res = await _send(() => _client.post(
            uri,
            headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
            body: 'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(current.refreshToken!)}',
          ));
      final decoded = _tryDecode(res.body);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final err = (decoded['error'] as Map?)?['message']?.toString();
        throw BackendException(
          friendlyBackendError(err, 'Session expired. Please sign in again.'),
          code: err,
          isAuthError: true,
        );
      }
      if (_sessionGen != expectedGen) return _session;
      final expiresIn = int.tryParse(decoded['expires_in']?.toString() ?? '') ?? 3600;
      final refreshed = current.copyWith(
        idToken: decoded['id_token']?.toString() ?? current.idToken,
        refreshToken: decoded['refresh_token']?.toString() ?? current.refreshToken,
        expiresAt: _now().toUtc().add(Duration(seconds: expiresIn)),
      );
      _session = refreshed;
      if (!_authChanges.isClosed) _authChanges.add(refreshed);
      return refreshed;
    } finally {
      if (identical(_refreshToken, token)) {
        _refreshToken = null;
        _inFlightRefresh = null;
      }
    }
  }

  @override
  Future<void> signOut() async => _setSession(null);

  Future<AuthSession> _validSession({bool forceRefresh = false}) async {
    final s = _session;
    if (s == null || s.uid.isEmpty) {
      throw const BackendException('Sign in to sync your account.', isAuthError: true);
    }
    if (forceRefresh || s.isExpired(now: _now())) {
      final next = await refreshSession();
      if (next == null) throw const BackendException('Please sign in again.', isAuthError: true);
      return next;
    }
    return s;
  }

  Future<http.Response> _authedRequest(
    String method,
    String url, {
    Object? jsonBody,
  }) async {
    Future<http.Response> execute(AuthSession s) {
      final uri = Uri.parse(url);
      final headers = {
        'Authorization': 'Bearer ${s.idToken}',
        if (jsonBody != null) 'Content-Type': 'application/json',
      };
      final encoded = jsonBody == null ? null : jsonEncode(jsonBody);
      return _send(() => switch (method) {
            'GET' => _client.get(uri, headers: headers),
            'POST' => _client.post(uri, headers: headers, body: encoded),
            'PATCH' => _client.patch(uri, headers: headers, body: encoded),
            _ => throw ArgumentError('Unsupported HTTP method: $method'),
          });
    }

    var s = await _validSession();
    var res = await execute(s);
    if (res.statusCode == 401 && (s.refreshToken?.isNotEmpty ?? false)) {
      final latest = _session;
      s = (latest != null && latest.idToken != s.idToken)
          ? latest
          : await _validSession(forceRefresh: true);
      res = await execute(s);
    }
    return res;
  }

  void _throwIfError(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    final decoded = _tryDecode(res.body);
    final errObj = decoded['error'];
    final status = errObj is Map ? errObj['status']?.toString() : null;
    final msg = errObj is Map ? errObj['message']?.toString() : null;
    throw BackendException(
      friendlyBackendError(status, msg),
      code: status,
      isAuthError: res.statusCode == 401 || res.statusCode == 403,
      isNetworkError: res.statusCode >= 500,
    );
  }

  Future<List<Map<String, Object?>>> _listAllDocs(String rel) async {
    final all = <Map<String, Object?>>[];
    String? pageToken;
    do {
      final query = StringBuffer('pageSize=300');
      if (pageToken != null && pageToken.isNotEmpty) {
        query.write('&pageToken=${Uri.encodeQueryComponent(pageToken)}');
      }
      final res = await _authedRequest('GET', '$_docsBaseUrl/$rel?$query');
      if (res.statusCode == 404) break;
      _throwIfError(res);
      final body = _tryDecode(res.body);
      final docs = body['documents'];
      if (docs is List) {
        for (final d in docs.whereType<Map>()) {
          final map = Map<String, dynamic>.from(d);
          final id = (map['name']?.toString() ?? '').split('/').last;
          all.add({'id': id, ..._decodeDocFields(map)});
        }
      }
      final nextToken = body['nextPageToken']?.toString();
      pageToken = (nextToken != null && nextToken.isNotEmpty && nextToken != pageToken)
          ? nextToken
          : null;
    } while (pageToken != null);
    return all;
  }

  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async {
    Future<Map<String, Object?>> getDoc(String rel) async {
      final res = await _authedRequest('GET', '$_docsBaseUrl/$rel');
      if (res.statusCode == 404) return const {};
      _throwIfError(res);
      return _decodeDocFields(_tryDecode(res.body));
    }

    final results = await Future.wait([
      getDoc('users/$uid'),
      _listAllDocs('users/$uid/accounts'),
      _listAllDocs('users/$uid/contacts'),
      _listAllDocs('users/$uid/journal'),
      _listAllDocs('users/$uid/budgets'),
      _listAllDocs('users/$uid/subscriptions'),
      _listAllDocs('users/$uid/groups'),
      _listAllDocs('users/$uid/rollups'),
    ]);

    final profile = results[0] as Map<String, Object?>;
    final rollupList = results[7] as List<Map<String, Object?>>;
    return PersonalSnapshot(
      accounts: (results[1] as List<Map<String, Object?>>).map(LedgerAccount.fromJson).toList(),
      counterparties: (results[2] as List<Map<String, Object?>>).map(Counterparty.fromJson).toList(),
      entries: (results[3] as List<Map<String, Object?>>).map(JournalEntry.fromJson).toList(),
      budgets: (results[4] as List<Map<String, Object?>>).map(BudgetLimit.fromJson).toList(),
      subscriptions: (results[5] as List<Map<String, Object?>>).map(RecurringPlan.fromJson).toList(),
      groups: (results[6] as List<Map<String, Object?>>).map(SharedGroup.fromJson).toList(),
      rollups: {
        for (final r in rollupList)
          (r['id']?.toString() ?? ''): MonthlyRollup.fromJson({'monthKey': r['id'], ...r}),
      },
      currency: profile['currency']?.toString() ?? 'PKR',
      monthStartDay: ((profile['monthStartDay'] as num?)?.toInt() ?? 1).clamp(1, 28),
      weekStartDay: profile['weekStartDay']?.toString() ?? 'Monday',
      onboardingCompleted: profile['onboardingCompleted'] == true,
    );
  }

  @override
  Future<void> commitJournalBatch({
    required String uid,
    required JournalEntry entry,
    required Map<String, int> accountDeltasMinor,
    required MonthlyRollup? rollupDelta,
    String? voidEntryId,
    Map<String, int> counterpartyDeltasMinor = const {},
  }) async {
    AccountingEngine.assertBalanced(entry.postings);
    final writes = <Map<String, Object?>>[
      {
        'update': {
          'name': '$_docsRoot/users/$uid/journal/${entry.id}',
          'fields': _encodeFields(entry.toJson()),
        },
        // Idempotency guard: fails atomically if this journal entry already committed.
        'currentDocument': {'exists': false},
      },
    ];
    if (voidEntryId != null && voidEntryId.isNotEmpty) {
      writes.add({
        'update': {
          'name': '$_docsRoot/users/$uid/journal/$voidEntryId',
          'fields': _encodeFields(const {'status': 'voided'}),
        },
        'updateMask': {
          'fieldPaths': ['status'],
        },
      });
    }
    for (final d in accountDeltasMinor.entries) {
      if (d.value == 0) continue;
      writes.add(_incrementWrite('users/$uid/accounts/${d.key}', {'balanceMinor': d.value}));
    }
    for (final d in counterpartyDeltasMinor.entries) {
      if (d.value == 0) continue;
      writes.add(_incrementWrite('users/$uid/contacts/${d.key}', {'balanceMinor': d.value}));
    }
    if (rollupDelta != null) {
      final transforms = <Map<String, Object?>>[
        _incTransform('incomeMinor', rollupDelta.incomeMinor),
        _incTransform('expenseMinor', rollupDelta.expenseMinor),
        _incTransform('entryCount', rollupDelta.entryCount),
        for (final c in rollupDelta.byCategoryMinor.entries)
          if (c.value != 0)
            _incTransform(_restFieldPath(['byCategoryMinor', c.key]), c.value),
      ];
      writes.add({
        'update': {
          'name': '$_docsRoot/users/$uid/rollups/${rollupDelta.monthKey}',
          'fields': _encodeFields({'monthKey': rollupDelta.monthKey}),
        },
        'updateMask': {
          'fieldPaths': ['monthKey'],
        },
        'updateTransforms': transforms,
      });
    }
    final res = await _authedRequest('POST', '$_docsBaseUrl:commit', jsonBody: {'writes': writes});
    if (res.statusCode == 409) return;
    if (res.statusCode == 400) {
      final errObj = _tryDecode(res.body)['error'];
      final status = (errObj is Map ? errObj['status']?.toString() : '')?.toUpperCase() ?? '';
      final msg = (errObj is Map ? errObj['message']?.toString() : '')?.toLowerCase() ?? '';
      if (status == 'ALREADY_EXISTS' || msg.contains('already exists')) return;
      if (status == 'FAILED_PRECONDITION') {
        final check = await _authedRequest('GET', '$_docsBaseUrl/users/$uid/journal/${entry.id}');
        if (check.statusCode == 200) return;
      }
    }
    _throwIfError(res);
  }

  Future<void> _patchDoc(String rel, Map<String, Object?> data) async {
    final mask = data.keys.map((k) => 'updateMask.fieldPaths=${Uri.encodeQueryComponent(k)}').join('&');
    final res = await _authedRequest(
      'PATCH',
      '$_docsBaseUrl/$rel${mask.isEmpty ? '' : '?$mask'}',
      jsonBody: {'fields': _encodeFields(data)},
    );
    _throwIfError(res);
  }

  @override
  Future<void> upsertAccount(String uid, LedgerAccount account) =>
      _patchDoc('users/$uid/accounts/${account.id}', account.toJson());

  @override
  Future<void> upsertBudget(String uid, BudgetLimit budget) =>
      _patchDoc('users/$uid/budgets/${budget.id}', budget.toJson());

  @override
  Future<void> upsertSubscription(String uid, RecurringPlan plan) =>
      _patchDoc('users/$uid/subscriptions/${plan.id}', plan.toJson());

  @override
  Future<void> upsertContact(String uid, Counterparty contact) =>
      _patchDoc('users/$uid/contacts/${contact.id}', contact.toJson());

  @override
  Future<void> upsertGroup(String uid, SharedGroup group) =>
      _patchDoc('users/$uid/groups/${group.id}', group.toJson());

  @override
  Future<void> upsertProfile(
    String uid, {
    required String currency,
    required int monthStartDay,
    required String weekStartDay,
    required bool onboardingCompleted,
    String? displayName,
  }) =>
      _patchDoc('users/$uid', {
        'currency': currency,
        'monthStartDay': monthStartDay,
        'weekStartDay': weekStartDay,
        'onboardingCompleted': onboardingCompleted,
        'displayName': ?displayName,
        'updatedAt': _now().toUtc().toIso8601String(),
      });

  Future<SharedRecord> _createShared(String kind, String name, String currency, String? id) async {
    final s = await _validSession();
    final col = sharedCollectionForKind(kind);
    final docId = id ?? _randomRestId(kind);
    final rec = SharedRecord(
      id: docId,
      kind: kind,
      name: name.trim(),
      currency: currency.trim().toUpperCase(),
      memberUids: [s.uid],
      memberNames: {s.uid: s.displayName.isEmpty ? deriveDisplayName(s.email) : s.displayName},
      createdByUid: s.uid,
      ownerUid: s.uid,
      updatedAt: _now().toUtc(),
    );
    final res = await _authedRequest(
      'POST',
      '$_docsBaseUrl/$col?documentId=${Uri.encodeQueryComponent(docId)}',
      jsonBody: {'fields': _encodeFields(rec.toJson())},
    );
    _throwIfError(res);
    _sharedTick.add(null);
    return rec;
  }

  @override
  Future<SharedRecord> createSharedTab({
    required String name,
    required String currency,
    String? id,
  }) =>
      _createShared('tab', name, currency, id);

  @override
  Future<SharedRecord> createSharedGroup({
    required String name,
    required String currency,
    String? id,
  }) =>
      _createShared('group', name, currency, id);

  @override
  Future<InviteRecord> createInvite({
    required String kind,
    required String targetId,
    String? code,
  }) async {
    final s = await _validSession();
    sharedCollectionForKind(kind);
    final inviteCode = code ?? _randomRestCode(8);
    final invite = InviteRecord(
      code: inviteCode,
      kind: kind,
      targetId: targetId,
      createdByUid: s.uid,
      createdAt: _now().toUtc(),
    );
    final res = await _authedRequest(
      'POST',
      '$_docsBaseUrl/invites?documentId=${Uri.encodeQueryComponent(inviteCode)}',
      jsonBody: {'fields': _encodeFields(invite.toJson())},
    );
    _throwIfError(res);
    return invite;
  }

  @override
  Future<SharedRecord> acceptInvite(String code) async {
    final s = await _validSession();
    final trimmed = code.trim();
    if (trimmed.isEmpty || trimmed.contains('/')) {
      throw const BackendException('Enter a valid invite code.');
    }
    final inviteRes = await _authedRequest('GET', '$_docsBaseUrl/invites/$trimmed');
    if (inviteRes.statusCode == 404) {
      throw const BackendException('Invite link was not found or expired.');
    }
    _throwIfError(inviteRes);
    final invite = InviteRecord.fromJson(
      _decodeDocFields(_tryDecode(inviteRes.body)),
      code: trimmed,
    );
    if (invite.claimedByUid != null) {
      throw const BackendException('This invite link has already been used.');
    }
    final col = sharedCollectionForKind(invite.kind);
    final nowIso = _now().toUtc().toIso8601String();
    final displayName = s.displayName.isEmpty ? deriveDisplayName(s.email) : s.displayName;

    // Read-free atomic commit: never GET target doc before membership commits.
    final commitRes = await _authedRequest(
      'POST',
      '$_docsBaseUrl:commit',
      jsonBody: {
        'writes': [
          {
            'update': {
              'name': '$_docsRoot/$col/${invite.targetId}',
              'fields': _encodeFields({
                'memberNames': {s.uid: displayName},
                'lastInviteCode': trimmed,
                'updatedAt': nowIso,
              }),
            },
            'updateMask': {
              'fieldPaths': [
                _restFieldPath(['memberNames', s.uid]),
                'lastInviteCode',
                'updatedAt',
              ],
            },
            'updateTransforms': [
              {
                'fieldPath': 'memberUids',
                'appendMissingElements': {
                  'values': [
                    {'stringValue': s.uid},
                  ],
                },
              },
            ],
          },
          {
            'update': {
              'name': '$_docsRoot/invites/$trimmed',
              'fields': _encodeFields({
                'claimedByUid': s.uid,
                'claimedAt': nowIso,
              }),
            },
            'updateMask': {
              'fieldPaths': ['claimedByUid', 'claimedAt'],
            },
          },
        ],
      },
    );
    _throwIfError(commitRes);

    final joinedRes = await _authedRequest('GET', '$_docsBaseUrl/$col/${invite.targetId}');
    _throwIfError(joinedRes);
    _sharedTick.add(null);
    return SharedRecord.fromJson(
      _decodeDocFields(_tryDecode(joinedRes.body)),
      idOverride: invite.targetId,
      kindOverride: invite.kind,
    );
  }

  Future<List<SharedRecord>> _queryShared(String kind, String uid) async {
    final col = sharedCollectionForKind(kind);
    final res = await _authedRequest(
      'POST',
      '$_docsBaseUrl:runQuery',
      jsonBody: {
        'structuredQuery': {
          'from': [
            {'collectionId': col},
          ],
          'where': {
            'fieldFilter': {
              'field': {'fieldPath': 'memberUids'},
              'op': 'ARRAY_CONTAINS',
              'value': {'stringValue': uid},
            },
          },
          'orderBy': [
            {
              'field': {'fieldPath': 'updatedAt'},
              'direction': 'DESCENDING',
            },
          ],
        },
      },
    );
    _throwIfError(res);
    final decoded = jsonDecode(res.body);
    if (decoded is! List) return const [];
    final out = <SharedRecord>[];
    for (final row in decoded) {
      if (row is! Map || row['document'] is! Map) continue;
      final doc = Map<String, dynamic>.from(row['document'] as Map);
      final id = (doc['name']?.toString() ?? '').split('/').last;
      out.add(SharedRecord.fromJson(_decodeDocFields(doc), idOverride: id, kindOverride: kind));
    }
    return out;
  }

  Stream<List<T>> _pollStream<T>(Future<List<T>> Function() loader) {
    late StreamController<List<T>> controller;
    Timer? timer;
    StreamSubscription<void>? tickSub;
    var issuedSeq = 0;
    var appliedSeq = 0;

    Future<void> emit() async {
      if (controller.isClosed) return;
      final mySeq = ++issuedSeq;
      try {
        final value = await loader();
        if (mySeq <= appliedSeq || controller.isClosed) return;
        appliedSeq = mySeq;
        controller.add(value);
      } catch (e, st) {
        if (mySeq <= appliedSeq || controller.isClosed) return;
        appliedSeq = mySeq;
        controller.addError(e, st);
      }
    }

    controller = StreamController<List<T>>(
      onListen: () {
        unawaited(emit());
        tickSub = _sharedTick.stream.listen((_) => unawaited(emit()));
        timer = Timer.periodic(pollInterval, (_) => unawaited(emit()));
      },
      onCancel: () async {
        timer?.cancel();
        await tickSub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<SharedRecord>> watchSharedTabs(String uid) =>
      _pollStream(() => _queryShared('tab', uid));

  @override
  Stream<List<SharedRecord>> watchSharedGroups(String uid) =>
      _pollStream(() => _queryShared('group', uid));

  @override
  Stream<List<JournalEntry>> watchSharedEntries({
    required String kind,
    required String targetId,
  }) =>
      _pollStream(() async {
        final col = sharedCollectionForKind(kind);
        final docs = await _listAllDocs('$col/$targetId/entries');
        final items = docs.map(JournalEntry.fromJson).toList()
          ..sort((a, b) {
            final c = a.occurredAt.compareTo(b.occurredAt);
            return c != 0 ? c : a.id.compareTo(b.id);
          });
        return items;
      });

  @override
  Future<void> appendSharedEntry({
    required String kind,
    required String targetId,
    required JournalEntry entry,
  }) async {
    final s = await _validSession();
    AccountingEngine.assertBalanced(entry.postings);
    final col = sharedCollectionForKind(kind);
    final stamped = entry.createdByUid == s.uid ? entry : entry.copyWith(createdByUid: s.uid);
    final res = await _authedRequest(
      'POST',
      '$_docsBaseUrl:commit',
      jsonBody: {
        'writes': [
          {
            'update': {
              'name': '$_docsRoot/$col/$targetId/entries/${stamped.id}',
              'fields': _encodeFields(stamped.toJson()),
            },
          },
          {
            'update': {
              'name': '$_docsRoot/$col/$targetId',
              'fields': _encodeFields({'updatedAt': _now().toUtc().toIso8601String()}),
            },
            'updateMask': {
              'fieldPaths': ['updatedAt'],
            },
          },
        ],
      },
    );
    _throwIfError(res);
    _sharedTick.add(null);
  }

  Map<String, Object?> _incrementWrite(String rel, Map<String, int> deltas) => {
        'transform': {
          'document': '$_docsRoot/$rel',
          'fieldTransforms': [
            for (final d in deltas.entries) _incTransform(d.key, d.value),
          ],
        },
      };

  static Map<String, Object?> _incTransform(String fieldPath, int delta) => {
        'fieldPath': fieldPath,
        'increment': {'integerValue': delta.toString()},
      };

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    try {
      return await call();
    } catch (e) {
      throw BackendException(
        'You appear to be offline. Changes are saved on this device.',
        code: e.runtimeType.toString(),
        isNetworkError: true,
      );
    }
  }

  @override
  void dispose() {
    unawaited(_authChanges.close());
    unawaited(_sharedTick.close());
    if (_ownsClient) _client.close();
  }
}

Map<String, dynamic> _tryDecode(String raw) {
  if (raw.trim().isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  } catch (_) {
    return const {};
  }
}

Map<String, Object?> _decodeDocFields(Map<String, dynamic> doc) {
  final fields = doc['fields'];
  if (fields is! Map) return const {};
  return {
    for (final e in fields.entries)
      e.key.toString(): _decodeValue(e.value),
  };
}

Object? _decodeValue(Object? raw) {
  if (raw is! Map) return null;
  if (raw.containsKey('nullValue')) return null;
  if (raw.containsKey('booleanValue')) return raw['booleanValue'] == true;
  if (raw.containsKey('integerValue')) return int.tryParse(raw['integerValue'].toString()) ?? 0;
  if (raw.containsKey('doubleValue')) return (raw['doubleValue'] as num?)?.toDouble() ?? 0.0;
  if (raw.containsKey('stringValue')) return raw['stringValue']?.toString() ?? '';
  if (raw.containsKey('timestampValue')) return raw['timestampValue']?.toString() ?? '';
  if (raw.containsKey('arrayValue')) {
    final values = (raw['arrayValue'] as Map?)?['values'];
    if (values is! List) return const [];
    return values.map(_decodeValue).toList();
  }
  if (raw.containsKey('mapValue')) {
    final fields = (raw['mapValue'] as Map?)?['fields'];
    if (fields is! Map) return const {};
    return {for (final e in fields.entries) e.key.toString(): _decodeValue(e.value)};
  }
  return null;
}

Map<String, Object?> _encodeFields(Map<String, Object?> data) => {
      for (final e in data.entries) e.key: _encodeValue(e.value),
    };

Map<String, Object?> _encodeValue(Object? value) {
  if (value == null) return const {'nullValue': null};
  if (value is bool) return {'booleanValue': value};
  if (value is int) return {'integerValue': value.toString()};
  if (value is double) return {'doubleValue': value};
  if (value is num) return {'doubleValue': value.toDouble()};
  if (value is DateTime) return {'stringValue': value.toUtc().toIso8601String()};
  if (value is String) return {'stringValue': value};
  if (value is List) {
    return {
      'arrayValue': {'values': value.map(_encodeValue).toList()},
    };
  }
  if (value is Map) {
    return {
      'mapValue': {
        'fields': {for (final e in value.entries) e.key.toString(): _encodeValue(e.value)},
      },
    };
  }
  return {'stringValue': value.toString()};
}

final RegExp _simpleField = RegExp(r'^[_a-zA-Z][_a-zA-Z0-9]*$');
String _restFieldPath(List<String> segments) => segments.map((s) {
      if (_simpleField.hasMatch(s)) return s;
      final escaped = s.replaceAll(r'\', r'\\').replaceAll('`', r'\`');
      return '`$escaped`';
    }).join('.');

String _randomRestId(String prefix) {
  final r = Random.secure();
  final hex = List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${prefix}_$hex';
}

String _randomRestCode(int len) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(len, (_) => chars[r.nextInt(chars.length)]).join();
}
