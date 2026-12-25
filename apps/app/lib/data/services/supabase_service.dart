/// Minimal REST client for Supabase Auth (GoTrue) and PostgREST ledger sync.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/env/env.dart';
import '../models/ledger_models.dart';
import 'doh_http_client_stub.dart'
    if (dart.library.io) 'doh_http_client_io.dart';
import 'network_error_stub.dart' if (dart.library.io) 'network_error_io.dart';

/// Redirect scheme registered in AndroidManifest for Supabase OAuth & Magic Links.
const String kSaldoAuthRedirectUri = 'saldo://auth-callback';

/// User-friendly authentication error surfaced to the UI.
class SupabaseAuthException implements Exception {
  const SupabaseAuthException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Result returned from Supabase Auth endpoints.
class SupabaseAuthResult {
  const SupabaseAuthResult({
    required this.userId,
    required this.email,
    required this.fullName,
    this.accessToken,
    this.refreshToken,
    this.emailConfirmationRequired = false,
  });

  final String userId;
  final String email;
  final String fullName;
  final String? accessToken;
  final String? refreshToken;
  final bool emailConfirmationRequired;
}

/// Optional snapshot returned when loading or seeding a user's cloud ledger.
class SyncedLedgerSnapshot {
  const SyncedLedgerSnapshot({
    required this.accounts,
    required this.entries,
    required this.budgets,
  });

  final List<Account> accounts;
  final List<LedgerEntry> entries;
  final List<BudgetCategory> budgets;
}

/// Direct HTTP wrapper for Supabase GoTrue Auth and optional Postgres REST sync.
class SupabaseService {
  SupabaseService({
    http.Client? client,
    String? supabaseUrl,
    String? supabaseAnonKey,
  })  : _client = client ?? createResilientHttpClient(),
        _rawUrl = supabaseUrl ?? Env.supabaseUrl,
        _anonKey = supabaseAnonKey ?? Env.supabaseAnonKey;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  final Map<String, Map<String, String>> _accountIdMaps = {};

  final http.Client _client;
  final String _rawUrl;
  final String _anonKey;

  static const Duration _authTimeout = Duration(seconds: 15);
  static const Duration _syncTimeout = Duration(seconds: 6);

  String get _baseUrl => _rawUrl.endsWith('/')
      ? _rawUrl.substring(0, _rawUrl.length - 1)
      : _rawUrl;

  /// Returns `true` when Supabase URL and anon key are both present.
  bool get isConfigured => _baseUrl.isNotEmpty && _anonKey.isNotEmpty;

  Map<String, String> _authHeaders({String? bearerToken}) => {
        'apikey': _anonKey,
        'Authorization': 'Bearer ${bearerToken ?? _anonKey}',
        'Content-Type': 'application/json',
      };

  /// Signs in an existing user using email and password.
  Future<SupabaseAuthResult> signInWithPassword(
    String email,
    String password,
  ) async {
    _ensureConfigured();
    final uri = Uri.parse('$_baseUrl/auth/v1/token')
        .replace(queryParameters: const {'grant_type': 'password'});
    final json = await _postJson(
      uri,
      body: {'email': email.trim(), 'password': password},
    );
    return _parseSessionResult(json, fallbackEmail: email.trim());
  }

  /// Creates a new user account via email and password.
  Future<SupabaseAuthResult> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    _ensureConfigured();
    final uri = Uri.parse('$_baseUrl/auth/v1/signup')
        .replace(queryParameters: const {'redirect_to': kSaldoAuthRedirectUri});
    final json = await _postJson(
      uri,
      body: {
        'email': email.trim(),
        'password': password,
        'data': {'full_name': fullName.trim()},
      },
    );

    final sessionMap = _asMap(json['session']);
    final accessToken = _stringOrNull(json['access_token']) ??
        _stringOrNull(sessionMap?['access_token']);
    final userMap = _asMap(json['user']) ?? (json.containsKey('id') ? json : null);

    if (accessToken == null && userMap != null) {
      final resolvedEmail = _stringOrNull(userMap['email']) ?? email.trim();
      return SupabaseAuthResult(
        userId: _stringOrNull(userMap['id']) ?? '',
        email: resolvedEmail,
        fullName: _extractFullName(userMap, fallbackEmail: resolvedEmail),
        emailConfirmationRequired: true,
      );
    }

    return _parseSessionResult(
      json,
      fallbackEmail: email.trim(),
      fallbackName: fullName.trim(),
    );
  }

  /// Sends a Magic Link / 6-digit OTP email for passwordless sign-in or sign-up.
  Future<void> sendMagicLinkOrOtp(String email) async {
    _ensureConfigured();
    final uri = Uri.parse('$_baseUrl/auth/v1/otp').replace(
      queryParameters: const {'email_redirect_to': kSaldoAuthRedirectUri},
    );
    await _postJson(
      uri,
      body: {'email': email.trim(), 'create_user': true},
    );
  }

  /// Verifies a 6-digit email OTP code and returns the authenticated session.
  Future<SupabaseAuthResult> verifyEmailOtp({
    required String email,
    required String token,
    String type = 'email',
  }) async {
    _ensureConfigured();
    final uri = Uri.parse('$_baseUrl/auth/v1/verify');
    final json = await _postJson(
      uri,
      body: {
        'email': email.trim(),
        'token': token.trim(),
        'type': type,
      },
    );
    return _parseSessionResult(json, fallbackEmail: email.trim());
  }

  /// Builds the Supabase Google OAuth authorize URI targeting `saldo://auth-callback`.
  Uri buildGoogleOAuthUri() {
    _ensureConfigured();
    return Uri.parse('$_baseUrl/auth/v1/authorize').replace(
      queryParameters: const {
        'provider': 'google',
        'redirect_to': kSaldoAuthRedirectUri,
      },
    );
  }

  /// Completes a Supabase OAuth or Magic Link callback URI (`saldo://auth-callback`).
  Future<SupabaseAuthResult> completeOAuthCallback(Uri uri) async {
    _ensureConfigured();
    final fragmentParams = uri.fragment.isNotEmpty
        ? Uri.splitQueryString(uri.fragment)
        : const <String, String>{};
    final queryParams = uri.queryParameters;

    final errorDesc = fragmentParams['error_description'] ??
        queryParams['error_description'] ??
        fragmentParams['error'] ??
        queryParams['error'];
    if (errorDesc != null && errorDesc.isNotEmpty) {
      throw SupabaseAuthException(_translateErrorMessage(errorDesc));
    }

    var accessToken =
        fragmentParams['access_token'] ?? queryParams['access_token'];
    var refreshToken =
        fragmentParams['refresh_token'] ?? queryParams['refresh_token'];

    if ((accessToken == null || accessToken.isEmpty) &&
        (queryParams['code']?.isNotEmpty ?? false)) {
      final pkceUri = Uri.parse('$_baseUrl/auth/v1/token')
          .replace(queryParameters: const {'grant_type': 'pkce'});
      final tokenJson = await _postJson(
        pkceUri,
        body: {'auth_code': queryParams['code']},
      );
      accessToken = _stringOrNull(tokenJson['access_token']);
      refreshToken ??= _stringOrNull(tokenJson['refresh_token']);
    }

    if (accessToken == null || accessToken.isEmpty) {
      throw const SupabaseAuthException(
        'Sign-in did not complete. Please try again.',
      );
    }

    return fetchUser(accessToken: accessToken, refreshToken: refreshToken);
  }

  /// Fetches the authenticated user's profile from `/auth/v1/user`.
  Future<SupabaseAuthResult> fetchUser({
    required String accessToken,
    String? refreshToken,
  }) async {
    _ensureConfigured();
    final uri = Uri.parse('$_baseUrl/auth/v1/user');
    final userJson = await _getJson(uri, bearerToken: accessToken);
    final email = _stringOrNull(userJson['email']) ?? '';
    return SupabaseAuthResult(
      userId: _stringOrNull(userJson['id']) ?? '',
      email: email,
      fullName: _extractFullName(userJson, fallbackEmail: email),
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
  }

  /// Refreshes an existing Supabase session using [refreshToken].
  Future<SupabaseAuthResult?> refreshSession(String refreshToken) async {
    if (!isConfigured || refreshToken.isEmpty) return null;
    try {
      final uri = Uri.parse('$_baseUrl/auth/v1/token')
          .replace(queryParameters: const {'grant_type': 'refresh_token'});
      final json = await _postJson(
        uri,
        body: {'refresh_token': refreshToken},
      );
      return _parseSessionResult(json);
    } catch (_) {
      return null;
    }
  }

  /// Best-effort display name update via `PUT /auth/v1/user`.
  Future<void> updateUserDisplayName({
    required String accessToken,
    required String fullName,
  }) async {
    if (!isConfigured || accessToken.isEmpty || fullName.trim().isEmpty) return;
    try {
      final uri = Uri.parse('$_baseUrl/auth/v1/user');
      await _client
          .put(
            uri,
            headers: _authHeaders(bearerToken: accessToken),
            body: jsonEncode({
              'data': {'full_name': fullName.trim()},
            }),
          )
          .timeout(_syncTimeout);
    } catch (_) {
      // Non-fatal offline update.
    }
  }

  /// Best-effort profile upsert into `public.profiles`. Never throws on network errors.
  Future<void> upsertProfile({
    required String accessToken,
    required String userId,
    required String email,
    required String fullName,
    String currency = 'PKR',
  }) async {
    if (!isConfigured || accessToken.isEmpty || userId.isEmpty) return;
    try {
      final uri = Uri.parse('$_baseUrl/rest/v1/profiles')
          .replace(queryParameters: const {'on_conflict': 'id'});
      await _client
          .post(
            uri,
            headers: {
              ..._authHeaders(bearerToken: accessToken),
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            },
            body: jsonEncode({
              'id': userId,
              'email': email,
              'name': fullName,
              'currency': currency,
            }),
          )
          .timeout(_syncTimeout);
    } catch (_) {
      // Best-effort sync; local ledger stays authoritative offline.
    }
  }

  /// Loads the user's cloud accounts, balances, categories, and transactions,
  /// or seeds a clean starter Cash + Bank account if none exist yet.
  Future<SyncedLedgerSnapshot?> fetchOrSeedStarterData({
    required String accessToken,
    required String userId,
    double startingCash = 0,
  }) async {
    if (!isConfigured || accessToken.isEmpty || userId.isEmpty) return null;
    try {
      final headers = _authHeaders(bearerToken: accessToken);

      var accountRows = await _restSelect(
        'accounts',
        query: {'user_id': 'eq.$userId', 'select': '*', 'order': 'created_at.asc'},
        headers: headers,
      );

      if (accountRows == null) return null;

      if (accountRows.isEmpty) {
        final cashRow = await _restInsertSingle(
          'accounts',
          body: {
            'user_id': userId,
            'name': 'Cash Wallet',
            'type': 'cash',
            'currency': 'PKR',
            'is_default': true,
          },
          headers: headers,
        );
        final bankRow = await _restInsertSingle(
          'accounts',
          body: {
            'user_id': userId,
            'name': 'Bank Account',
            'type': 'bank',
            'currency': 'PKR',
            'is_default': false,
          },
          headers: headers,
        );
        if (cashRow != null && startingCash > 0) {
          await _restInsertSingle(
            'balance_entries',
            body: {
              'user_id': userId,
              'account_id': cashRow['id'],
              'delta': startingCash,
              'reason': 'top_up',
            },
            headers: headers,
          );
        }
        accountRows = [
          ?cashRow,
          ?bankRow,
        ];
      }
      _cacheAccountRows(userId, accountRows);

      var categoryRows = await _restSelect(
        'categories',
        query: {'user_id': 'eq.$userId', 'select': '*'},
        headers: headers,
      );
      if (categoryRows != null && categoryRows.isEmpty) {
        for (final name in const ['Groceries', 'Dining Out', 'Transport']) {
          await _restInsertSingle(
            'categories',
            body: {
              'user_id': userId,
              'name': name,
              'is_default': true,
            },
            headers: headers,
          );
        }
        categoryRows = await _restSelect(
          'categories',
          query: {'user_id': 'eq.$userId', 'select': '*'},
          headers: headers,
        );
      }

      final balanceRows = await _restSelect(
            'balance_entries',
            query: {'user_id': 'eq.$userId', 'select': 'account_id,delta'},
            headers: headers,
          ) ??
          const [];
      final balanceByAccount = <String, double>{};
      for (final row in balanceRows) {
        final accId = _stringOrNull(row['account_id']);
        final delta = _toDouble(row['delta']);
        if (accId != null) {
          balanceByAccount[accId] = (balanceByAccount[accId] ?? 0.0) + delta;
        }
      }

      final categoryNameById = <String, String>{};
      for (final row in categoryRows ?? const <Map<String, dynamic>>[]) {
        final id = _stringOrNull(row['id']);
        final name = _stringOrNull(row['name']);
        if (id != null && name != null) {
          categoryNameById[id] = name;
        }
      }

      final txRows = await _restSelect(
            'transactions',
            query: {
              'user_id': 'eq.$userId',
              'status': 'neq.cancelled',
              'select': '*',
              'order': 'date.desc',
            },
            headers: headers,
          ) ??
          const [];

      final entries = <LedgerEntry>[];
      for (final row in txRows) {
        final id = _stringOrNull(row['id']);
        final accountId = _stringOrNull(row['account_id']);
        if (id == null || accountId == null) continue;
        final typeStr = _stringOrNull(row['type']) ?? 'expense';
        final type = switch (typeStr) {
          'income' => EntryType.income,
          'transfer' => EntryType.transfer,
          _ => EntryType.expense,
        };
        final catId = _stringOrNull(row['category_id']);
        final categoryName =
            (catId != null ? categoryNameById[catId] : null) ??
                (type == EntryType.income ? 'Income' : 'General');
        final title = _stringOrNull(row['description']) ?? categoryName;
        final dateStr = _stringOrNull(row['date']);
        entries.add(
          LedgerEntry(
            id: id,
            type: type,
            amount: _toDouble(row['amount']),
            title: title,
            category: categoryName,
            accountId: accountId,
            toAccountId: _stringOrNull(row['transfer_account_id']),
            timestamp: DateTime.tryParse(dateStr ?? '') ?? DateTime.now(),
          ),
        );
      }

      final accounts = <Account>[];
      for (final row in accountRows) {
        final id = _stringOrNull(row['id']);
        if (id == null) continue;
        final typeRaw = _stringOrNull(row['type']) ?? 'cash';
        accounts.add(
          Account(
            id: id,
            name: _stringOrNull(row['name']) ?? 'Account',
            kind: _humanAccountKind(typeRaw),
            balance: balanceByAccount[id] ?? 0.0,
            isPrimary: row['is_default'] == true,
          ),
        );
      }

      final budgetRows = await _restSelect(
            'budgets',
            query: {'user_id': 'eq.$userId', 'select': '*'},
            headers: headers,
          ) ??
          const [];

      final budgets = <BudgetCategory>[];
      for (final row in budgetRows) {
        final id = _stringOrNull(row['id']);
        if (id == null) continue;
        final catId = _stringOrNull(row['category_id']);
        final name = _stringOrNull(row['name']) ??
            (catId != null ? categoryNameById[catId] : null) ??
            'Budget';
        final spent = entries
            .where(
              (e) =>
                  e.type == EntryType.expense &&
                  e.category.toLowerCase() == name.toLowerCase(),
            )
            .fold(0.0, (sum, e) => sum + e.amount);
        budgets.add(
          BudgetCategory(
            id: id,
            name: name,
            spent: spent,
            limit: _toDouble(row['amount']),
          ),
        );
      }

      return SyncedLedgerSnapshot(
        accounts: accounts,
        entries: entries,
        budgets: budgets,
      );
    } catch (_) {
      return null;
    }
  }

  /// Best-effort sync of a newly added transaction to `public.transactions`.
  /// Returns `true` when acknowledged by Supabase, or `false` when offline/failed.
  Future<bool> syncNewTransaction({
    required String accessToken,
    required String userId,
    required LedgerEntry entry,
  }) async {
    if (!isConfigured || accessToken.isEmpty || userId.isEmpty) return false;
    try {
      final headers = _authHeaders(bearerToken: accessToken);
      final remoteAccountId = await _resolveRemoteAccountId(
        userId: userId,
        localAccountId: entry.accountId,
        headers: headers,
      );
      if (remoteAccountId == null) return false;

      String? remoteTransferId;
      if (entry.toAccountId != null) {
        remoteTransferId = await _resolveRemoteAccountId(
          userId: userId,
          localAccountId: entry.toAccountId!,
          headers: headers,
        );
        if (entry.type == EntryType.transfer && remoteTransferId == null) {
          return false;
        }
      }

      final inserted = await _restInsertSingle(
        'transactions',
        body: {
          'user_id': userId,
          'account_id': remoteAccountId,
          'type': entry.type.name,
          'amount': entry.amount,
          'description': entry.title,
          'date': entry.timestamp.toUtc().toIso8601String(),
          'status': 'completed',
          'transfer_account_id': ?remoteTransferId,
        },
        headers: headers,
      );
      return inserted != null;
    } catch (_) {
      return false;
    }
  }

  /// Best-effort sync of a newly created account to `public.accounts`.
  Future<bool> syncNewAccount({
    required String accessToken,
    required String userId,
    required Account account,
  }) async {
    if (!isConfigured || accessToken.isEmpty || userId.isEmpty) return false;
    try {
      final headers = _authHeaders(bearerToken: accessToken);
      final existing = await _restSelect(
        'accounts',
        query: {
          'user_id': 'eq.$userId',
          'select': 'id,name,type,is_default',
          'order': 'created_at.asc',
        },
        headers: headers,
      );
      if (existing == null) return false;

      _cacheAccountRows(userId, existing);
      final map = _accountIdMaps.putIfAbsent(userId, () => {});
      final existingId = map['name:${account.name.trim().toLowerCase()}'];
      if (existingId != null) {
        map[account.id] = existingId;
        return true;
      }

      final inserted = await _restInsertSingle(
        'accounts',
        body: {
          'user_id': userId,
          'name': account.name,
          'type': _dbAccountType(account.kind),
          'currency': 'PKR',
          'is_default': account.isPrimary,
        },
        headers: headers,
      );
      if (inserted == null) return false;
      final serverId = _stringOrNull(inserted['id']);
      if (serverId != null) {
        map[account.id] = serverId;
        map['name:${account.name.trim().toLowerCase()}'] = serverId;
      }
      if (account.balance != 0) {
        await _restInsertSingle(
          'balance_entries',
          body: {
            'user_id': userId,
            'account_id': inserted['id'],
            'delta': account.balance,
            'reason': 'top_up',
          },
          headers: headers,
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _cacheAccountRows(String userId, List<Map<String, dynamic>> rows) {
    final map = _accountIdMaps.putIfAbsent(userId, () => {});
    for (final row in rows) {
      final id = _stringOrNull(row['id']);
      if (id == null) continue;
      map[id] = id;
      map.putIfAbsent('__first__', () => id);
      if (row['is_default'] == true) {
        map['__default__'] = id;
      }
      final name = _stringOrNull(row['name']);
      if (name != null) {
        map['name:${name.trim().toLowerCase()}'] = id;
      }
      final type = _stringOrNull(row['type']);
      if (type == 'cash') map.putIfAbsent('acc-cash', () => id);
      if (type == 'bank') map.putIfAbsent('acc-checking', () => id);
    }
  }

  Future<String?> _resolveRemoteAccountId({
    required String userId,
    required String localAccountId,
    required Map<String, String> headers,
  }) async {
    if (_uuidPattern.hasMatch(localAccountId)) return localAccountId;
    final cached = _accountIdMaps[userId]?[localAccountId];
    if (cached != null) return cached;

    var rows = await _restSelect(
      'accounts',
      query: {
        'user_id': 'eq.$userId',
        'select': 'id,name,type,is_default',
        'order': 'created_at.asc',
      },
      headers: headers,
    );
    if (rows == null) return null;

    if (rows.isEmpty) {
      final created = await _restInsertSingle(
        'accounts',
        body: {
          'user_id': userId,
          'name': localAccountId == 'acc-checking'
              ? 'Bank Account'
              : 'Cash Wallet',
          'type': localAccountId == 'acc-checking' ? 'bank' : 'cash',
          'currency': 'PKR',
          'is_default': true,
        },
        headers: headers,
      );
      if (created == null) return null;
      rows = [created];
    }

    _cacheAccountRows(userId, rows);
    final map = _accountIdMaps[userId];
    final resolved = map?[localAccountId] ?? map?['__default__'] ?? map?['__first__'];
    if (resolved != null && map != null) {
      map[localAccountId] = resolved;
    }
    return resolved;
  }

  /// Reverses a synced cloud transaction via `public.reverse_transaction_atomic`
  /// so `balance_entries` append-only immutability is preserved.
  Future<bool> reverseTransactionAtomic({
    required String accessToken,
    required String transactionId,
  }) async {
    if (!isConfigured || accessToken.isEmpty || transactionId.isEmpty) {
      return false;
    }
    if (transactionId.startsWith('entry-')) return true;
    try {
      final uri = Uri.parse('$_baseUrl/rest/v1/rpc/reverse_transaction_atomic');
      final res = await _client
          .post(
            uri,
            headers: _authHeaders(bearerToken: accessToken),
            body: jsonEncode({'p_transaction_id': transactionId}),
          )
          .timeout(_syncTimeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  void _ensureConfigured() {
    if (!isConfigured) {
      throw const SupabaseAuthException(
        'Supabase is not configured. Run with --dart-define-from-file=.env.json.',
      );
    }
  }

  Future<Map<String, dynamic>> _postJson(
    Uri uri, {
    required Map<String, dynamic> body,
    String? bearerToken,
  }) async {
    try {
      final response = await _client
          .post(
            uri,
            headers: _authHeaders(bearerToken: bearerToken),
            body: jsonEncode(body),
          )
          .timeout(_authTimeout);
      return _decodeResponse(response);
    } on SupabaseAuthException {
      rethrow;
    } on TimeoutException {
      throw SupabaseAuthException(
        'Auth server (${uri.host}) timed out. Check your connection or continue as Guest.',
      );
    } on http.ClientException {
      throw SupabaseAuthException(
        'Cannot reach auth server (${uri.host}). Verify the Supabase project URL or continue as Guest.',
      );
    } catch (e) {
      if (isSocketException(e)) {
        throw SupabaseAuthException(
          'Cannot reach auth server (${uri.host}). Verify the Supabase project URL or continue as Guest.',
        );
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _getJson(
    Uri uri, {
    String? bearerToken,
  }) async {
    try {
      final response = await _client
          .get(uri, headers: _authHeaders(bearerToken: bearerToken))
          .timeout(_authTimeout);
      return _decodeResponse(response);
    } on SupabaseAuthException {
      rethrow;
    } on TimeoutException {
      throw SupabaseAuthException(
        'Auth server (${uri.host}) timed out. Check your connection or continue as Guest.',
      );
    } on http.ClientException {
      throw SupabaseAuthException(
        'Cannot reach auth server (${uri.host}). Verify the Supabase project URL or continue as Guest.',
      );
    } catch (e) {
      if (isSocketException(e)) {
        throw SupabaseAuthException(
          'Cannot reach auth server (${uri.host}). Verify the Supabase project URL or continue as Guest.',
        );
      }
      rethrow;
    }
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    Map<String, dynamic> decoded = {};
    if (response.body.isNotEmpty) {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    final rawMsg = _stringOrNull(decoded['error_description']) ??
        _stringOrNull(decoded['msg']) ??
        _stringOrNull(decoded['message']) ??
        _stringOrNull(decoded['error']) ??
        _stringOrNull(decoded['error_code']) ??
        'Authentication failed (HTTP ${response.statusCode}).';

    throw SupabaseAuthException(
      _translateErrorMessage(rawMsg, statusCode: response.statusCode),
      statusCode: response.statusCode,
    );
  }

  Future<List<Map<String, dynamic>>?> _restSelect(
    String table, {
    required Map<String, String> query,
    required Map<String, String> headers,
  }) async {
    final uri =
        Uri.parse('$_baseUrl/rest/v1/$table').replace(queryParameters: query);
    final res = await _client.get(uri, headers: headers).timeout(_syncTimeout);
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    final raw = jsonDecode(res.body);
    if (raw is! List) return null;
    return raw.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>?> _restInsertSingle(
    String table, {
    required Map<String, dynamic> body,
    required Map<String, String> headers,
  }) async {
    final uri = Uri.parse('$_baseUrl/rest/v1/$table');
    final res = await _client
        .post(
          uri,
          headers: {...headers, 'Prefer': 'return=representation'},
          body: jsonEncode(body),
        )
        .timeout(_syncTimeout);
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    final raw = jsonDecode(res.body);
    if (raw is List && raw.isNotEmpty && raw.first is Map<String, dynamic>) {
      return raw.first as Map<String, dynamic>;
    }
    if (raw is Map<String, dynamic>) return raw;
    return null;
  }

  SupabaseAuthResult _parseSessionResult(
    Map<String, dynamic> json, {
    String fallbackEmail = '',
    String? fallbackName,
  }) {
    final sessionMap = _asMap(json['session']);
    final userMap = _asMap(json['user']) ?? json;
    final accessToken = _stringOrNull(json['access_token']) ??
        _stringOrNull(sessionMap?['access_token']);
    final refreshToken = _stringOrNull(json['refresh_token']) ??
        _stringOrNull(sessionMap?['refresh_token']);
    final resolvedEmail = _stringOrNull(userMap['email']) ?? fallbackEmail;
    final fullName = _extractFullName(
      userMap,
      fallbackEmail: resolvedEmail,
      fallbackName: fallbackName,
    );

    return SupabaseAuthResult(
      userId: _stringOrNull(userMap['id']) ?? '',
      email: resolvedEmail,
      fullName: fullName,
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
  }

  static String _extractFullName(
    Map<String, dynamic> userMap, {
    required String fallbackEmail,
    String? fallbackName,
  }) {
    final meta = _asMap(userMap['user_metadata']);
    final candidate = _stringOrNull(meta?['full_name']) ??
        _stringOrNull(meta?['name']) ??
        fallbackName;
    if (candidate != null && candidate.trim().isNotEmpty) {
      return candidate.trim();
    }
    return deriveNameFromEmail(fallbackEmail);
  }

  /// Derives a readable display name from the local part of an email address.
  static String deriveNameFromEmail(String email) {
    final local = email.split('@').first;
    final parts = local
        .split(RegExp(r'[._-]+'))
        .where((part) => part.isNotEmpty)
        .map((part) => part[0].toUpperCase() + part.substring(1))
        .toList();
    return parts.isEmpty ? 'Saldo User' : parts.join(' ');
  }

  static String _translateErrorMessage(String raw, {int? statusCode}) {
    final lower = raw.toLowerCase();
    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid_credentials')) {
      return 'Incorrect email or password.';
    }
    if (lower.contains('email not confirmed') ||
        lower.contains('email_not_confirmed')) {
      return 'Please verify your email address before signing in.';
    }
    if (lower.contains('already registered') ||
        lower.contains('user_already_exists') ||
        lower.contains('already exists')) {
      return 'An account with this email already exists. Try signing in instead.';
    }
    if (lower.contains('provider is not enabled') ||
        lower.contains('unsupported provider') ||
        lower.contains('provider_not_enabled')) {
      return 'Google sign-in is not enabled in Supabase Auth yet. Enable Google under Authentication → Providers.';
    }
    if (statusCode == 429 ||
        lower.contains('rate limit') ||
        lower.contains('over_email_send_rate_limit') ||
        lower.contains('too many requests')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    if (lower.contains('expired') ||
        lower.contains('otp_expired') ||
        lower.contains('invalid token')) {
      return 'That code is invalid or has expired. Request a new one.';
    }
    if (lower.contains('weak_password') || lower.contains('at least 6')) {
      return 'Use a stronger password (at least 6 characters).';
    }
    return raw;
  }

  static String _dbAccountType(String kind) {
    final lower = kind.trim().toLowerCase();
    return switch (lower) {
      'cash' => 'cash',
      'checking' || 'bank' => 'bank',
      'vault' || 'savings' => 'savings',
      'card' || 'credit' || 'credit_card' => 'credit_card',
      _ => 'wallet',
    };
  }

  static String _humanAccountKind(String dbType) => switch (dbType) {
        'cash' => 'Cash',
        'bank' => 'Bank',
        'savings' => 'Vault',
        'credit_card' => 'Card',
        _ => 'Wallet',
      };

  static Map<String, dynamic>? _asMap(Object? value) =>
      value is Map<String, dynamic> ? value : null;

  static String? _stringOrNull(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static double _toDouble(Object? value) => switch (value) {
        num n => n.toDouble(),
        String s => double.tryParse(s) ?? 0.0,
        _ => 0.0,
      };
}
