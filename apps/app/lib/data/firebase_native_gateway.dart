/// FlutterFire Auth + Firestore gateway with Web-safe Google Sign-In.
library;

import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/config.dart';
import '../domain/accounting_engine.dart';
import '../domain/models.dart';
import 'backend_gateway.dart';

/// Injectable adapter wrapping `google_sign_in` 7.2.0 for native platforms.
abstract class GoogleSignInAdapter {
  Future<void> initialize({String? serverClientId});
  Future<String?> authenticateForIdToken();
  Future<void> signOut();
}

class _DefaultGoogleSignInAdapter implements GoogleSignInAdapter {
  bool _initialized = false;

  @override
  Future<void> initialize({String? serverClientId}) async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: (serverClientId != null && serverClientId.isNotEmpty)
          ? serverClientId
          : null,
    );
    _initialized = true;
  }

  @override
  Future<String?> authenticateForIdToken() async {
    await initialize(serverClientId: AppConfig.googleWebClientId);
    final account = await GoogleSignIn.instance.authenticate();
    return account.authentication.idToken;
  }

  @override
  Future<void> signOut() async {
    if (!_initialized) return;
    await GoogleSignIn.instance.signOut();
  }
}

/// Injectable bridge over `FirebaseAuth` so unit tests stay plugin-free.
abstract class NativeAuthClient {
  AuthSession? get currentSession;
  Stream<AuthSession?> get authChanges;

  Future<AuthSession> signInWithEmail(String email, String password);
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  });
  Future<AuthSession> signInWithGooglePopup();
  Future<AuthSession> signInWithGoogleIdToken(String idToken);
  Future<void> sendEmailSignInLink(String email, {required bool isWeb});
  Future<AuthSession?> refreshSession();
  Future<void> signOut();
  void dispose() {}
}

class _DefaultFirebaseAuthClient implements NativeAuthClient {
  _DefaultFirebaseAuthClient() {
    _sub = _auth.idTokenChanges().listen((user) {
      if (user == null) {
        _cached = null;
        _changes.add(null);
      } else {
        unawaited(_emitSession(user));
      }
    });
  }

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final _changes = StreamController<AuthSession?>.broadcast();
  StreamSubscription<User?>? _sub;
  AuthSession? _cached;
  int _sessionGen = 0;

  Future<AuthSession?> _toSession(
    User user, {
    bool forceRefresh = false,
    int? expectedGen,
  }) async {
    final gen = expectedGen ?? _sessionGen;
    final tokenResult = await user.getIdTokenResult(forceRefresh);
    if (gen != _sessionGen || _auth.currentUser?.uid != user.uid) return null;
    final email = user.email ?? '';
    final session = AuthSession(
      uid: user.uid,
      email: email,
      displayName: (user.displayName != null && user.displayName!.trim().isNotEmpty)
          ? user.displayName!.trim()
          : deriveDisplayName(email),
      idToken: tokenResult.token ?? '',
      expiresAt: tokenResult.expirationTime?.toUtc() ??
          DateTime.now().toUtc().add(const Duration(minutes: 55)),
      provider: tokenResult.signInProvider ?? 'email',
    );
    _cached = session;
    return session;
  }

  Future<void> _emitSession(User user) async {
    final gen = _sessionGen;
    try {
      final session = await _toSession(user, expectedGen: gen);
      if (session != null && !_changes.isClosed) _changes.add(session);
    } catch (_) {
      // Keep last known session on transient token lookup error.
    }
  }

  @override
  AuthSession? get currentSession => _cached;

  @override
  Stream<AuthSession?> get authChanges => _changes.stream;

  @override
  Future<AuthSession> signInWithEmail(String email, String password) async {
    final gen = ++_sessionGen;
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = cred.user;
      if (user == null) throw const BackendException('Could not sign you in.');
      final session = await _toSession(user, expectedGen: gen);
      if (session == null) {
        throw const BackendException('Sign-in was cancelled.', isAuthError: true);
      }
      return session;
    } on FirebaseAuthException catch (e) {
      throw BackendException(
        friendlyBackendError(e.code, e.message),
        code: e.code,
        isAuthError: true,
      );
    }
  }

  @override
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final gen = ++_sessionGen;
    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = cred.user;
      if (user == null) throw const BackendException('Could not create your account.');
      if (displayName != null && displayName.trim().isNotEmpty) {
        await user.updateDisplayName(displayName.trim());
        await user.reload();
      }
      final session = await _toSession(
        _auth.currentUser ?? user,
        forceRefresh: true,
        expectedGen: gen,
      );
      if (session == null) {
        throw const BackendException('Sign-up was cancelled.', isAuthError: true);
      }
      return session;
    } on FirebaseAuthException catch (e) {
      throw BackendException(
        friendlyBackendError(e.code, e.message),
        code: e.code,
        isAuthError: true,
      );
    }
  }

  @override
  Future<AuthSession> signInWithGooglePopup() async {
    final gen = ++_sessionGen;
    try {
      final cred = await _auth.signInWithPopup(GoogleAuthProvider());
      final user = cred.user;
      if (user == null) throw const BackendException('Google sign-in did not finish.');
      final session = await _toSession(user, expectedGen: gen);
      if (session == null) {
        throw const BackendException('Google sign-in was cancelled.', isAuthError: true);
      }
      return session;
    } on FirebaseAuthException catch (e) {
      throw BackendException(
        friendlyBackendError(e.code, e.message),
        code: e.code,
        isAuthError: true,
      );
    }
  }

  @override
  Future<AuthSession> signInWithGoogleIdToken(String idToken) async {
    final gen = ++_sessionGen;
    try {
      final cred = await _auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
      final user = cred.user;
      if (user == null) throw const BackendException('Google sign-in did not finish.');
      final session = await _toSession(user, expectedGen: gen);
      if (session == null) {
        throw const BackendException('Google sign-in was cancelled.', isAuthError: true);
      }
      return session;
    } on FirebaseAuthException catch (e) {
      throw BackendException(
        friendlyBackendError(e.code, e.message),
        code: e.code,
        isAuthError: true,
      );
    }
  }

  @override
  Future<void> sendEmailSignInLink(String email, {required bool isWeb}) async {
    try {
      await _auth.sendSignInLinkToEmail(
        email: email.trim(),
        actionCodeSettings: ActionCodeSettings(
          url: AppConfig.authRedirectUri(isWeb: isWeb),
          handleCodeInApp: true,
        ),
      );
    } on FirebaseAuthException catch (e) {
      throw BackendException(
        friendlyBackendError(e.code, e.message),
        code: e.code,
        isAuthError: true,
      );
    }
  }

  @override
  Future<AuthSession?> refreshSession() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    final gen = _sessionGen;
    return _toSession(user, forceRefresh: true, expectedGen: gen);
  }

  @override
  Future<void> signOut() async {
    _sessionGen += 1;
    _cached = null;
    await _auth.signOut();
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_changes.close());
  }
}

/// Native FlutterFire implementation for Android, iOS, macOS, and Web.
class FirebaseNativeGateway implements BackendGateway {
  FirebaseNativeGateway({
    this.isWeb = kIsWeb,
    NativeAuthClient? authClient,
    GoogleSignInAdapter? googleAdapter,
    this._firestore,
  })  : _auth = authClient ?? _DefaultFirebaseAuthClient(),
        _google = googleAdapter ?? _DefaultGoogleSignInAdapter();

  final bool isWeb;
  final NativeAuthClient _auth;
  final GoogleSignInAdapter _google;
  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  AuthSession? get currentSession => _auth.currentSession;

  @override
  Stream<AuthSession?> get authChanges => _auth.authChanges;

  AuthSession _requireSession() {
    final s = currentSession;
    if (s == null || s.uid.isEmpty) {
      throw const BackendException(
        'Sign in to sync your shared lists.',
        isAuthError: true,
      );
    }
    return s;
  }

  @override
  Future<AuthSession> signInWithEmail(String email, String password) =>
      _auth.signInWithEmail(email, password);

  @override
  Future<AuthSession> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) =>
      _auth.signUpWithEmail(
        email: email,
        password: password,
        displayName: displayName,
      );

  @override
  Future<AuthSession> signInWithGoogle() async {
    if (isWeb) {
      // Never invoke GoogleSignIn.instance on Web (7.2.0 popup safety).
      return _auth.signInWithGooglePopup();
    }
    try {
      await _google.initialize(serverClientId: AppConfig.googleWebClientId);
      final idToken = await _google.authenticateForIdToken();
      if (idToken == null || idToken.isEmpty) {
        throw const BackendException(
          'Google sign-in was cancelled.',
          isAuthError: true,
        );
      }
      return await _auth.signInWithGoogleIdToken(idToken);
    } on BackendException {
      rethrow;
    } catch (e) {
      throw BackendException(friendlyBackendError(null, e.toString()), isAuthError: true);
    }
  }

  @override
  Future<void> sendEmailSignInLink(String email) =>
      _auth.sendEmailSignInLink(email, isWeb: isWeb);

  @override
  Future<AuthSession?> refreshSession() => _auth.refreshSession();

  @override
  void restoreSession(AuthSession session) {}

  @override
  Future<void> signOut() async {
    try {
      if (!isWeb) {
        await _google.signOut();
      }
    } finally {
      await _auth.signOut();
    }
  }

  DocumentReference<Map<String, Object?>> _userDoc(String uid) =>
      _db.collection('users').doc(uid);

  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async {
    try {
      final root = _userDoc(uid);
      final results = await Future.wait([
        root.get(),
        root.collection('accounts').get(),
        root.collection('contacts').get(),
        root.collection('journal').get(),
        root.collection('budgets').get(),
        root.collection('subscriptions').get(),
        root.collection('groups').get(),
        root.collection('rollups').get(),
      ]);

      final profile = (results[0] as DocumentSnapshot<Map<String, Object?>>).data() ?? const {};
      List<T> mapCol<T>(int i, T Function(Map<String, Object?>) parse) =>
          (results[i] as QuerySnapshot<Map<String, Object?>>)
              .docs
              .map((d) => parse({'id': d.id, ...d.data()}))
              .toList();

      final rollupDocs = (results[7] as QuerySnapshot<Map<String, Object?>>).docs;
      return PersonalSnapshot(
        accounts: mapCol(1, LedgerAccount.fromJson),
        counterparties: mapCol(2, Counterparty.fromJson),
        entries: mapCol(3, JournalEntry.fromJson),
        budgets: mapCol(4, BudgetLimit.fromJson),
        subscriptions: mapCol(5, RecurringPlan.fromJson),
        groups: mapCol(6, SharedGroup.fromJson),
        rollups: {
          for (final d in rollupDocs)
            d.id: MonthlyRollup.fromJson({'monthKey': d.id, ...d.data()}),
        },
        currency: profile['currency']?.toString() ?? 'PKR',
        monthStartDay: ((profile['monthStartDay'] as num?)?.toInt() ?? 1).clamp(1, 28),
        weekStartDay: profile['weekStartDay']?.toString() ?? 'Monday',
        onboardingCompleted: profile['onboardingCompleted'] == true,
      );
    } on FirebaseException catch (e) {
      throw BackendException(
        friendlyBackendError(e.code, e.message),
        code: e.code,
        isNetworkError: e.code == 'unavailable',
      );
    }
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
    try {
      final root = _userDoc(uid);
      final journalRef = root.collection('journal').doc(entry.id);
      await _db.runTransaction((tx) async {
        // Idempotent retry: skip all increments when this entry is already committed.
        final existing = await tx.get(journalRef);
        if (existing.exists) return;

        tx.set(journalRef, entry.toJson());
        if (voidEntryId != null && voidEntryId.isNotEmpty) {
          tx.update(root.collection('journal').doc(voidEntryId), const {'status': 'voided'});
        }
        for (final d in accountDeltasMinor.entries) {
          if (d.value == 0) continue;
          tx.set(
            root.collection('accounts').doc(d.key),
            {'balanceMinor': FieldValue.increment(d.value)},
            SetOptions(merge: true),
          );
        }
        for (final d in counterpartyDeltasMinor.entries) {
          if (d.value == 0) continue;
          tx.set(
            root.collection('contacts').doc(d.key),
            {'balanceMinor': FieldValue.increment(d.value)},
            SetOptions(merge: true),
          );
        }
        if (rollupDelta != null) {
          final rollupRef = root.collection('rollups').doc(rollupDelta.monthKey);
          final catIncrements = {
            for (final c in rollupDelta.byCategoryMinor.entries)
              if (c.value != 0) c.key: FieldValue.increment(c.value),
          };
          tx.set(
            rollupRef,
            {
              'monthKey': rollupDelta.monthKey,
              'incomeMinor': FieldValue.increment(rollupDelta.incomeMinor),
              'expenseMinor': FieldValue.increment(rollupDelta.expenseMinor),
              'entryCount': FieldValue.increment(rollupDelta.entryCount),
              if (catIncrements.isNotEmpty) 'byCategoryMinor': catIncrements,
            },
            SetOptions(merge: true),
          );
        }
      });
    } on FirebaseException catch (e) {
      throw BackendException(
        friendlyBackendError(e.code, e.message),
        code: e.code,
        isNetworkError: e.code == 'unavailable',
      );
    }
  }

  Future<void> _setUserDoc(String uid, String col, String id, Map<String, Object?> data) async {
    try {
      await _userDoc(uid).collection(col).doc(id).set(data, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      throw BackendException(friendlyBackendError(e.code, e.message), code: e.code);
    }
  }

  @override
  Future<void> upsertAccount(String uid, LedgerAccount account) =>
      _setUserDoc(uid, 'accounts', account.id, account.toJson());

  @override
  Future<void> upsertBudget(String uid, BudgetLimit budget) =>
      _setUserDoc(uid, 'budgets', budget.id, budget.toJson());

  @override
  Future<void> upsertSubscription(String uid, RecurringPlan plan) =>
      _setUserDoc(uid, 'subscriptions', plan.id, plan.toJson());

  @override
  Future<void> upsertContact(String uid, Counterparty contact) =>
      _setUserDoc(uid, 'contacts', contact.id, contact.toJson());

  @override
  Future<void> upsertGroup(String uid, SharedGroup group) =>
      _setUserDoc(uid, 'groups', group.id, group.toJson());

  @override
  Future<void> upsertProfile(
    String uid, {
    required String currency,
    required int monthStartDay,
    required String weekStartDay,
    required bool onboardingCompleted,
    String? displayName,
  }) async {
    try {
      await _userDoc(uid).set(
        {
          'currency': currency,
          'monthStartDay': monthStartDay,
          'weekStartDay': weekStartDay,
          'onboardingCompleted': onboardingCompleted,
          'displayName': ?displayName,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        },
        SetOptions(merge: true),
      );
    } on FirebaseException catch (e) {
      throw BackendException(friendlyBackendError(e.code, e.message), code: e.code);
    }
  }

  Future<SharedRecord> _createShared(String kind, String name, String currency, String? id) async {
    final s = _requireSession();
    final docId = id ?? _randomId(kind);
    final now = DateTime.now().toUtc();
    final rec = SharedRecord(
      id: docId,
      kind: kind,
      name: name.trim(),
      currency: currency.trim().toUpperCase(),
      memberUids: [s.uid],
      memberNames: {s.uid: s.displayName.isEmpty ? deriveDisplayName(s.email) : s.displayName},
      createdByUid: s.uid,
      ownerUid: s.uid,
      updatedAt: now,
    );
    try {
      await _db.collection(sharedCollectionForKind(kind)).doc(docId).set(rec.toJson());
      return rec;
    } on FirebaseException catch (e) {
      throw BackendException(friendlyBackendError(e.code, e.message), code: e.code);
    }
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
    final s = _requireSession();
    sharedCollectionForKind(kind);
    final inviteCode = code ?? _randomCode(8);
    final invite = InviteRecord(
      code: inviteCode,
      kind: kind,
      targetId: targetId,
      createdByUid: s.uid,
      createdAt: DateTime.now().toUtc(),
    );
    try {
      await _db.collection('invites').doc(inviteCode).set(invite.toJson());
      return invite;
    } on FirebaseException catch (e) {
      throw BackendException(friendlyBackendError(e.code, e.message), code: e.code);
    }
  }

  @override
  Future<SharedRecord> acceptInvite(String code) async {
    final s = _requireSession();
    final trimmed = code.trim();
    if (trimmed.isEmpty || trimmed.contains('/')) {
      throw const BackendException('Enter a valid invite code.');
    }
    try {
      final inviteRef = _db.collection('invites').doc(trimmed);
      final inviteSnap = await inviteRef.get();
      final data = inviteSnap.data();
      if (!inviteSnap.exists || data == null) {
        throw const BackendException('Invite link was not found or expired.');
      }
      final invite = InviteRecord.fromJson(data, code: trimmed);
      if (invite.claimedByUid != null) {
        throw const BackendException('This invite link has already been used.');
      }
      final targetRef = _db.collection(sharedCollectionForKind(invite.kind)).doc(invite.targetId);
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final displayName = s.displayName.isEmpty ? deriveDisplayName(s.email) : s.displayName;

      // Read-free atomic batch: never read targetRef before membership is committed.
      final batch = _db.batch();
      batch.update(targetRef, {
        'memberUids': FieldValue.arrayUnion([s.uid]),
        FieldPath(['memberNames', s.uid]): displayName,
        'lastInviteCode': trimmed,
        'updatedAt': nowIso,
      });
      batch.update(inviteRef, {
        'claimedByUid': s.uid,
        'claimedAt': nowIso,
      });
      await batch.commit();

      final joinedSnap = await targetRef.get();
      final joinedData = joinedSnap.data() ?? const {};
      return SharedRecord.fromJson(
        joinedData,
        idOverride: invite.targetId,
        kindOverride: invite.kind,
      );
    } on BackendException {
      rethrow;
    } on FirebaseException catch (e) {
      throw BackendException(friendlyBackendError(e.code, e.message), code: e.code);
    }
  }

  Stream<List<SharedRecord>> _watchShared(String kind, String uid) => _db
      .collection(sharedCollectionForKind(kind))
      .where('memberUids', arrayContains: uid)
      .orderBy('updatedAt', descending: true)
      .snapshots()
      .map(
        (snap) => snap.docs
            .map((d) => SharedRecord.fromJson(d.data(), idOverride: d.id, kindOverride: kind))
            .toList(),
      );

  @override
  Stream<List<SharedRecord>> watchSharedTabs(String uid) => _watchShared('tab', uid);

  @override
  Stream<List<SharedRecord>> watchSharedGroups(String uid) => _watchShared('group', uid);

  @override
  Stream<List<JournalEntry>> watchSharedEntries({
    required String kind,
    required String targetId,
  }) =>
      _db
          .collection(sharedCollectionForKind(kind))
          .doc(targetId)
          .collection('entries')
          .orderBy('occurredAt')
          .snapshots()
          .map(
            (snap) => snap.docs
                .map((d) => JournalEntry.fromJson({'id': d.id, ...d.data()}))
                .toList(),
          );

  @override
  Future<void> appendSharedEntry({
    required String kind,
    required String targetId,
    required JournalEntry entry,
  }) async {
    final s = _requireSession();
    AccountingEngine.assertBalanced(entry.postings);
    final stamped = entry.createdByUid == s.uid ? entry : entry.copyWith(createdByUid: s.uid);
    final targetRef = _db.collection(sharedCollectionForKind(kind)).doc(targetId);
    try {
      final batch = _db.batch();
      batch.set(targetRef.collection('entries').doc(stamped.id), stamped.toJson());
      batch.update(targetRef, {'updatedAt': DateTime.now().toUtc().toIso8601String()});
      await batch.commit();
    } on FirebaseException catch (e) {
      throw BackendException(
        friendlyBackendError(e.code, e.message),
        code: e.code,
        isNetworkError: e.code == 'unavailable',
      );
    }
  }

  @override
  void dispose() => _auth.dispose();
}

String _randomId(String prefix) {
  final r = Random.secure();
  final hex = List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${prefix}_$hex';
}

String _randomCode(int len) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(len, (_) => chars[r.nextInt(chars.length)]).join();
}
