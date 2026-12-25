/// Shared backend DTOs and abstract gateway contract for Saldo v3.
library;

import '../domain/models.dart';

/// User-safe error raised by Firebase native or REST backend adapters.
class BackendException implements Exception {
  const BackendException(
    this.message, {
    this.code,
    this.isAuthError = false,
    this.isNetworkError = false,
  });

  final String message;
  final String? code;
  final bool isAuthError;
  final bool isNetworkError;

  @override
  String toString() => message;
}

/// Authenticated Firebase user session snapshot.
class AuthSession {
  const AuthSession({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.idToken,
    required this.expiresAt,
    required this.provider,
    this.refreshToken,
  });

  final String uid;
  final String email;
  final String displayName;
  final String idToken;
  final String? refreshToken;
  final DateTime expiresAt;
  final String provider;

  /// Returns `true` when the ID token is expired or within [buffer] of expiry.
  bool isExpired({DateTime? now, Duration buffer = const Duration(seconds: 60)}) =>
      !(now ?? DateTime.now().toUtc()).isBefore(expiresAt.toUtc().subtract(buffer));

  AuthSession copyWith({
    String? displayName,
    String? idToken,
    String? refreshToken,
    DateTime? expiresAt,
    String? provider,
  }) =>
      AuthSession(
        uid: uid,
        email: email,
        displayName: displayName ?? this.displayName,
        idToken: idToken ?? this.idToken,
        refreshToken: refreshToken ?? this.refreshToken,
        expiresAt: expiresAt ?? this.expiresAt,
        provider: provider ?? this.provider,
      );

  Map<String, Object?> toJson() => {
        'uid': uid,
        'email': email,
        'displayName': displayName,
        'idToken': idToken,
        'refreshToken': refreshToken,
        'expiresAt': expiresAt.toUtc().toIso8601String(),
        'provider': provider,
      };

  factory AuthSession.fromJson(Map<String, Object?> j) => AuthSession(
        uid: j['uid']?.toString() ?? '',
        email: j['email']?.toString() ?? '',
        displayName: j['displayName']?.toString() ?? '',
        idToken: j['idToken']?.toString() ?? '',
        refreshToken: j['refreshToken']?.toString(),
        expiresAt: DateTime.tryParse(j['expiresAt']?.toString() ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        provider: j['provider']?.toString() ?? 'email',
      );
}

/// Complete personal ledger snapshot cached locally and fetched from Firestore.
class PersonalSnapshot {
  const PersonalSnapshot({
    this.accounts = const [],
    this.counterparties = const [],
    this.entries = const [],
    this.budgets = const [],
    this.subscriptions = const [],
    this.groups = const [],
    this.rollups = const {},
    this.currency = 'PKR',
    this.monthStartDay = 1,
    this.weekStartDay = 'Monday',
    this.onboardingCompleted = false,
  });

  const PersonalSnapshot.empty({
    this.currency = 'PKR',
    this.monthStartDay = 1,
    this.weekStartDay = 'Monday',
    this.onboardingCompleted = false,
  })  : accounts = const [],
        counterparties = const [],
        entries = const [],
        budgets = const [],
        subscriptions = const [],
        groups = const [],
        rollups = const {};

  final List<LedgerAccount> accounts;
  final List<Counterparty> counterparties;
  final List<JournalEntry> entries;
  final List<BudgetLimit> budgets;
  final List<RecurringPlan> subscriptions;
  final List<SharedGroup> groups;
  final Map<String, MonthlyRollup> rollups;
  final String currency;
  final int monthStartDay;
  final String weekStartDay;
  final bool onboardingCompleted;

  bool get isEmpty =>
      accounts.isEmpty &&
      counterparties.isEmpty &&
      entries.isEmpty &&
      budgets.isEmpty &&
      subscriptions.isEmpty &&
      groups.isEmpty;

  PersonalSnapshot copyWith({
    List<LedgerAccount>? accounts,
    List<Counterparty>? counterparties,
    List<JournalEntry>? entries,
    List<BudgetLimit>? budgets,
    List<RecurringPlan>? subscriptions,
    List<SharedGroup>? groups,
    Map<String, MonthlyRollup>? rollups,
    String? currency,
    int? monthStartDay,
    String? weekStartDay,
    bool? onboardingCompleted,
  }) =>
      PersonalSnapshot(
        accounts: accounts ?? this.accounts,
        counterparties: counterparties ?? this.counterparties,
        entries: entries ?? this.entries,
        budgets: budgets ?? this.budgets,
        subscriptions: subscriptions ?? this.subscriptions,
        groups: groups ?? this.groups,
        rollups: rollups ?? this.rollups,
        currency: currency ?? this.currency,
        monthStartDay: monthStartDay ?? this.monthStartDay,
        weekStartDay: weekStartDay ?? this.weekStartDay,
        onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      );

  Map<String, Object?> toJson() => {
        'accounts': accounts.map((a) => a.toJson()).toList(),
        'counterparties': counterparties.map((c) => c.toJson()).toList(),
        'entries': entries.map((e) => e.toJson()).toList(),
        'budgets': budgets.map((b) => b.toJson()).toList(),
        'subscriptions': subscriptions.map((s) => s.toJson()).toList(),
        'groups': groups.map((g) => g.toJson()).toList(),
        'rollups': {for (final e in rollups.entries) e.key: e.value.toJson()},
        'currency': currency,
        'monthStartDay': monthStartDay,
        'weekStartDay': weekStartDay,
        'onboardingCompleted': onboardingCompleted,
      };

  factory PersonalSnapshot.fromJson(Map<String, Object?> j) {
    List<T> parseList<T>(String key, T Function(Map<String, Object?>) mapper) {
      final raw = j[key];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((m) => mapper(Map<String, Object?>.from(m)))
          .toList();
    }

    final rawRollups = j['rollups'];
    final rollups = <String, MonthlyRollup>{};
    if (rawRollups is Map) {
      for (final e in rawRollups.entries) {
        if (e.value is Map) {
          rollups[e.key.toString()] =
              MonthlyRollup.fromJson(Map<String, Object?>.from(e.value as Map));
        }
      }
    }

    return PersonalSnapshot(
      accounts: parseList('accounts', LedgerAccount.fromJson),
      counterparties: parseList('counterparties', Counterparty.fromJson),
      entries: parseList('entries', JournalEntry.fromJson),
      budgets: parseList('budgets', BudgetLimit.fromJson),
      subscriptions: parseList('subscriptions', RecurringPlan.fromJson),
      groups: parseList('groups', SharedGroup.fromJson),
      rollups: rollups,
      currency: j['currency']?.toString() ?? 'PKR',
      monthStartDay: ((j['monthStartDay'] as num?)?.toInt() ?? 1).clamp(1, 28),
      weekStartDay: j['weekStartDay']?.toString() ?? 'Monday',
      onboardingCompleted: j['onboardingCompleted'] == true,
    );
  }
}

/// Live multi-user `shared_tabs/{id}` or `shared_groups/{id}` header record.
class SharedRecord {
  SharedRecord({
    required this.id,
    required this.kind,
    required this.name,
    required this.currency,
    required List<String> memberUids,
    required Map<String, String> memberNames,
    required this.createdByUid,
    required this.ownerUid,
    required this.updatedAt,
    this.lastInviteCode,
  })  : memberUids = List.unmodifiable(memberUids),
        memberNames = Map.unmodifiable(memberNames);

  final String id;
  final String kind; // 'tab' or 'group'
  final String name;
  final String currency;
  final List<String> memberUids;
  final Map<String, String> memberNames;
  final String createdByUid;
  final String ownerUid;
  final DateTime updatedAt;
  final String? lastInviteCode;

  SharedRecord copyWith({
    String? name,
    String? currency,
    List<String>? memberUids,
    Map<String, String>? memberNames,
    DateTime? updatedAt,
    String? lastInviteCode,
  }) =>
      SharedRecord(
        id: id,
        kind: kind,
        name: name ?? this.name,
        currency: currency ?? this.currency,
        memberUids: memberUids ?? this.memberUids,
        memberNames: memberNames ?? this.memberNames,
        createdByUid: createdByUid,
        ownerUid: ownerUid,
        updatedAt: updatedAt ?? this.updatedAt,
        lastInviteCode: lastInviteCode ?? this.lastInviteCode,
      );

  /// Serializes fields matching `firestore.rules` creator/membership checks.
  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind,
        'name': name,
        'currency': currency,
        'memberUids': memberUids,
        'memberNames': memberNames,
        'createdByUid': createdByUid,
        'ownerUid': ownerUid,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        if (lastInviteCode != null) 'lastInviteCode': lastInviteCode,
      };

  factory SharedRecord.fromJson(
    Map<String, Object?> j, {
    String? idOverride,
    String? kindOverride,
  }) =>
      SharedRecord(
        id: idOverride ?? j['id']?.toString() ?? '',
        kind: kindOverride ?? j['kind']?.toString() ?? 'tab',
        name: j['name']?.toString() ?? 'Shared',
        currency: j['currency']?.toString() ?? 'PKR',
        memberUids: j['memberUids'] is List
            ? (j['memberUids'] as List).map((e) => e.toString()).toList()
            : const [],
        memberNames: j['memberNames'] is Map
            ? {
                for (final e in (j['memberNames'] as Map).entries)
                  e.key.toString(): e.value.toString(),
              }
            : const {},
        createdByUid: j['createdByUid']?.toString() ?? '',
        ownerUid: j['ownerUid']?.toString() ?? j['createdByUid']?.toString() ?? '',
        updatedAt: DateTime.tryParse(j['updatedAt']?.toString() ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        lastInviteCode: j['lastInviteCode']?.toString(),
      );
}

/// Single-use invite document stored at `invites/{code}`.
class InviteRecord {
  const InviteRecord({
    required this.code,
    required this.kind,
    required this.targetId,
    required this.createdByUid,
    required this.createdAt,
    this.claimedByUid,
    this.claimedAt,
  });

  final String code;
  final String kind; // 'tab' or 'group'
  final String targetId;
  final String createdByUid;
  final String? claimedByUid;
  final DateTime createdAt;
  final DateTime? claimedAt;

  InviteRecord copyWith({
    String? claimedByUid,
    DateTime? claimedAt,
  }) =>
      InviteRecord(
        code: code,
        kind: kind,
        targetId: targetId,
        createdByUid: createdByUid,
        claimedByUid: claimedByUid ?? this.claimedByUid,
        createdAt: createdAt,
        claimedAt: claimedAt ?? this.claimedAt,
      );

  Map<String, Object?> toJson() => {
        'kind': kind,
        'targetId': targetId,
        'createdByUid': createdByUid,
        'claimedByUid': claimedByUid,
        'createdAt': createdAt.toUtc().toIso8601String(),
        if (claimedAt != null) 'claimedAt': claimedAt!.toUtc().toIso8601String(),
      };

  factory InviteRecord.fromJson(
    Map<String, Object?> j, {
    required String code,
  }) =>
      InviteRecord(
        code: code,
        kind: j['kind']?.toString() ?? 'tab',
        targetId: j['targetId']?.toString() ?? '',
        createdByUid: j['createdByUid']?.toString() ?? '',
        claimedByUid: j['claimedByUid']?.toString(),
        createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        claimedAt: j['claimedAt'] == null
            ? null
            : DateTime.tryParse(j['claimedAt'].toString())?.toUtc(),
      );
}

/// Unified Auth + Personal Ledger + Live Multi-User Sharing gateway.
abstract class BackendGateway {
  AuthSession? get currentSession;
  Stream<AuthSession?> get authChanges;

  Future<AuthSession> signInWithEmail(String email, String password);
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  });
  Future<AuthSession> signInWithGoogle();
  Future<void> sendEmailSignInLink(String email);
  Future<AuthSession?> refreshSession();
  /// Restores a previously persisted session into stateless gateways (e.g. REST).
  void restoreSession(AuthSession session) {}
  Future<void> signOut();

  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid);
  Future<void> commitJournalBatch({
    required String uid,
    required JournalEntry entry,
    required Map<String, int> accountDeltasMinor,
    required MonthlyRollup? rollupDelta,
    String? voidEntryId,
    Map<String, int> counterpartyDeltasMinor = const {},
  });
  Future<void> upsertAccount(String uid, LedgerAccount account);
  Future<void> upsertBudget(String uid, BudgetLimit budget);
  Future<void> upsertSubscription(String uid, RecurringPlan plan);
  Future<void> upsertContact(String uid, Counterparty contact);
  Future<void> upsertGroup(String uid, SharedGroup group);
  Future<void> upsertProfile(
    String uid, {
    required String currency,
    required int monthStartDay,
    required String weekStartDay,
    required bool onboardingCompleted,
    String? displayName,
  });

  Future<SharedRecord> createSharedTab({
    required String name,
    required String currency,
    String? id,
  });
  Future<SharedRecord> createSharedGroup({
    required String name,
    required String currency,
    String? id,
  });
  Future<InviteRecord> createInvite({
    required String kind,
    required String targetId,
    String? code,
  });
  Future<SharedRecord> acceptInvite(String code);
  Stream<List<SharedRecord>> watchSharedTabs(String uid);
  Stream<List<SharedRecord>> watchSharedGroups(String uid);
  Stream<List<JournalEntry>> watchSharedEntries({
    required String kind,
    required String targetId,
  });
  Future<void> appendSharedEntry({
    required String kind,
    required String targetId,
    required JournalEntry entry,
  });

  void dispose() {}
}

/// Returns the Firestore collection name for shared `'tab'` or `'group'` kinds.
String sharedCollectionForKind(String kind) => switch (kind) {
      'tab' => 'shared_tabs',
      'group' => 'shared_groups',
      _ => throw const BackendException('Unsupported shared list type.'),
    };

/// Derives a friendly fallback display name from an email address.
String deriveDisplayName(String email) {
  final local = email.split('@').first.trim();
  if (local.isEmpty) return 'Saldo User';
  return local
      .split(RegExp(r'[._\-+]+'))
      .where((p) => p.isNotEmpty)
      .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
      .join(' ');
}

/// Translates Firebase Auth/Firestore error codes into plain-English copy.
String friendlyBackendError(String? rawCode, String? rawMessage) {
  final code = (rawCode ?? rawMessage ?? '').toUpperCase();
  if (code.contains('INVALID_LOGIN_CREDENTIALS') ||
      code.contains('WRONG-PASSWORD') ||
      code.contains('INVALID_PASSWORD') ||
      code.contains('USER-NOT-FOUND') ||
      code.contains('EMAIL_NOT_FOUND')) {
    return 'Email or password did not match. Please try again.';
  }
  if (code.contains('EMAIL_EXISTS') || code.contains('EMAIL-ALREADY-IN-USE')) {
    return 'An account with this email already exists. Try signing in instead.';
  }
  if (code.contains('WEAK_PASSWORD') || code.contains('WEAK-PASSWORD')) {
    return 'Choose a stronger password with at least 6 characters.';
  }
  if (code.contains('INVALID_EMAIL') || code.contains('INVALID-EMAIL')) {
    return 'Enter a valid email address.';
  }
  if (code.contains('TOO_MANY_ATTEMPTS') || code.contains('TOO-MANY-REQUESTS')) {
    return 'Too many attempts. Wait a moment and try again.';
  }
  if (code.contains('USER_DISABLED') || code.contains('USER-DISABLED')) {
    return 'This account has been disabled.';
  }
  if (code.contains('PERMISSION_DENIED') || code.contains('PERMISSION-DENIED')) {
    return 'You do not have access to this shared list right now.';
  }
  if (code.contains('UNAVAILABLE') || code.contains('NETWORK')) {
    return 'You appear to be offline. Changes are saved on this device.';
  }
  return rawMessage != null && rawMessage.trim().isNotEmpty
      ? rawMessage.trim()
      : 'Something went wrong. Please try again.';
}
