/// Scoped local cache, pending sync queue, guest merge, and export/import.
library;

import 'dart:async';
import 'dart:convert';

import '../core/money.dart';
import '../domain/accounting_engine.dart';
import '../domain/models.dart';
import 'backend_gateway.dart';
import 'services/local_prefs.dart';

/// Ordered offline mutation waiting to flush to Firestore.
class PendingMutation {
  const PendingMutation({
    required this.id,
    required this.kind,
    required this.payload,
    required this.createdAt,
  });

  final String id;
  final String kind;
  final Map<String, Object?> payload;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind,
        'payload': payload,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  factory PendingMutation.fromJson(Map<String, Object?> j) => PendingMutation(
        id: j['id']?.toString() ?? '',
        kind: j['kind']?.toString() ?? '',
        payload: j['payload'] is Map
            ? Map<String, Object?>.from(j['payload'] as Map)
            : const {},
        createdAt: DateTime.tryParse(j['createdAt']?.toString() ?? '')?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
}

/// Persists v3 scoped snapshots, offline queues, and handles JSON/CSV portability.
class LocalStore {
  LocalStore({LocalPrefs? prefs}) : _prefs = prefs ?? LocalPrefs();

  final LocalPrefs _prefs;
  final Map<String, Future<void>> _queueLocks = {};
  final Map<String, Future<void>> _snapshotLocks = {};

  Future<T> _withLock<T>(
    Map<String, Future<void>> locks,
    String key,
    Future<T> Function() action,
  ) {
    final prev = locks[key] ?? Future<void>.value();
    final completer = Completer<T>();
    final next = prev.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    locks[key] = next;
    return completer.future;
  }

  static const String _sessionKey = 'v3_auth_session';
  static const String _guestModeKey = 'v3_guest_mode';
  static const String _snapshotPrefix = 'v3_snapshot_';
  static const String _queuePrefix = 'v3_queue_';
  static const String _sharedPrefix = 'v3_shared_';

  Future<AuthSession?> loadSession() async {
    final raw = await _prefs.getString(_sessionKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? AuthSession.fromJson(Map<String, Object?>.from(decoded)) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession(AuthSession? session) => session == null
      ? _prefs.remove(_sessionKey)
      : _prefs.setString(_sessionKey, jsonEncode(session.toJson()));

  Future<bool> loadGuestMode() async => await _prefs.getString(_guestModeKey) == 'true';

  Future<void> saveGuestMode(bool active) =>
      active ? _prefs.setString(_guestModeKey, 'true') : _prefs.remove(_guestModeKey);

  /// Loads a v3 snapshot for [scope], falling back to legacy v2 migration once.
  Future<PersonalSnapshot?> loadSnapshot(String scope) async {
    final raw = await _prefs.getString('$_snapshotPrefix$scope');
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return PersonalSnapshot.fromJson(Map<String, Object?>.from(decoded));
        }
      } catch (_) {
        // Ignore corrupt cache cleanly.
      }
    }
    final legacyRaw = await _prefs.getString('${LocalPrefsKeys.ledgerSnapshotPrefix}$scope');
    if (legacyRaw == null || legacyRaw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(legacyRaw);
      if (decoded is Map) {
        return migrateLegacyV2Snapshot(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // Ignore corrupt legacy cache cleanly.
    }
    return null;
  }

  Future<void> saveSnapshot(String scope, PersonalSnapshot snapshot) =>
      _withLock(_snapshotLocks, scope, () => _writeSnapshotRaw(scope, snapshot));

  /// Atomically reads, transforms, and persists the snapshot for [scope].
  Future<PersonalSnapshot> updateSnapshot(
    String scope,
    PersonalSnapshot Function(PersonalSnapshot current) transform,
  ) =>
      _withLock(_snapshotLocks, scope, () async {
        final current = await loadSnapshot(scope) ?? const PersonalSnapshot.empty();
        final next = transform(current);
        await _writeSnapshotRaw(scope, next);
        return next;
      });

  Future<void> _writeSnapshotRaw(String scope, PersonalSnapshot snapshot) =>
      _prefs.setString('$_snapshotPrefix$scope', jsonEncode(snapshot.toJson()));

  Future<void> clearSnapshot(String scope) =>
      _withLock(_snapshotLocks, scope, () => _prefs.remove('$_snapshotPrefix$scope'));

  Future<List<PendingMutation>> loadQueue(String scope) async {
    final raw = await _prefs.getString('$_queuePrefix$scope');
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => PendingMutation.fromJson(Map<String, Object?>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveQueue(String scope, List<PendingMutation> queue) =>
      _withLock(_queueLocks, scope, () => _writeQueueRaw(scope, queue));

  Future<void> _writeQueueRaw(String scope, List<PendingMutation> queue) => queue.isEmpty
      ? _prefs.remove('$_queuePrefix$scope')
      : _prefs.setString('$_queuePrefix$scope', jsonEncode(queue.map((m) => m.toJson()).toList()));

  Future<void> enqueue(String scope, PendingMutation mutation) =>
      _withLock(_queueLocks, scope, () async {
        final current = List<PendingMutation>.from(await loadQueue(scope));
        current.removeWhere((m) => m.id == mutation.id);
        current.add(mutation);
        await _writeQueueRaw(scope, current);
      });

  /// Removes only [acknowledgedIds] from [scope]'s queue under lock.
  Future<List<PendingMutation>> acknowledgeMutations(
    String scope,
    Set<String> acknowledgedIds,
  ) =>
      _withLock(_queueLocks, scope, () async {
        final current = await loadQueue(scope);
        if (acknowledgedIds.isEmpty) return current;
        final remaining =
            current.where((m) => !acknowledgedIds.contains(m.id)).toList();
        await _writeQueueRaw(scope, remaining);
        return remaining;
      });

  Future<void> clearQueue(String scope) =>
      _withLock(_queueLocks, scope, () => _prefs.remove('$_queuePrefix$scope'));

  Future<List<JournalEntry>> loadSharedEntries(String scope, String kind, String targetId) async {
    final raw = await _prefs.getString('$_sharedPrefix${scope}_${kind}_$targetId');
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => JournalEntry.fromJson(Map<String, Object?>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveSharedEntries(
    String scope,
    String kind,
    String targetId,
    List<JournalEntry> entries,
  ) =>
      _prefs.setString(
        '$_sharedPrefix${scope}_${kind}_$targetId',
        jsonEncode(entries.map((e) => e.toJson()).toList()),
      );

  /// Merges offline guest ledger + queue into [uid] once and clears guest storage.
  Future<({PersonalSnapshot snapshot, List<PendingMutation> queue})?> mergeGuestIntoUser(
    String uid, {
    PersonalSnapshot? baseUserSnapshot,
  }) {
    if (uid.trim().isEmpty || uid == 'offline') return Future.value(null);
    final first = 'offline'.compareTo(uid) <= 0 ? 'offline' : uid;
    final second = first == 'offline' ? uid : 'offline';
    return _withLock(
      _snapshotLocks,
      first,
      () => _withLock(
        _snapshotLocks,
        second,
        () => _withLock(
          _queueLocks,
          first,
          () => _withLock(_queueLocks, second, () async {
            final guestSnap = await loadSnapshot('offline');
            final guestQueue = await loadQueue('offline');
            if (guestSnap == null && guestQueue.isEmpty) return null;

            final userSnap =
                baseUserSnapshot ?? await loadSnapshot(uid) ?? const PersonalSnapshot.empty();
            final mergedSnap = guestSnap == null
                ? userSnap
                : PersonalSnapshot(
                    accounts: _mergeById(userSnap.accounts, guestSnap.accounts, (a) => a.id),
                    counterparties: _mergeById(
                      userSnap.counterparties,
                      guestSnap.counterparties,
                      (c) => c.id,
                    ),
                    entries: _mergeById(userSnap.entries, guestSnap.entries, (e) => e.id),
                    budgets: _mergeById(userSnap.budgets, guestSnap.budgets, (b) => b.id),
                    subscriptions: _mergeById(
                      userSnap.subscriptions,
                      guestSnap.subscriptions,
                      (s) => s.id,
                    ),
                    groups: _mergeById(userSnap.groups, guestSnap.groups, (g) => g.id),
                    rollups: _sumRollups(userSnap.rollups, guestSnap.rollups),
                    currency:
                        userSnap.onboardingCompleted ? userSnap.currency : guestSnap.currency,
                    monthStartDay: userSnap.onboardingCompleted
                        ? userSnap.monthStartDay
                        : guestSnap.monthStartDay,
                    weekStartDay: userSnap.onboardingCompleted
                        ? userSnap.weekStartDay
                        : guestSnap.weekStartDay,
                    onboardingCompleted:
                        userSnap.onboardingCompleted || guestSnap.onboardingCompleted,
                  );

            final userQueue = await loadQueue(uid);
            final synthetic = guestSnap == null
                ? const <PendingMutation>[]
                : _synthesizeMissingMigrations(guestSnap, [...userQueue, ...guestQueue]);
            final mergedQueue = _mergeById(
              userQueue,
              [...synthetic, ...guestQueue],
              (m) => m.id,
            );
            await _writeSnapshotRaw(uid, mergedSnap);
            await _writeQueueRaw(uid, mergedQueue);
            await _prefs.remove('${_snapshotPrefix}offline');
            await _prefs.remove('${_queuePrefix}offline');
            await _prefs.remove('${LocalPrefsKeys.ledgerSnapshotPrefix}offline');
            return (snapshot: mergedSnap, queue: mergedQueue);
          }),
        ),
      ),
    );
  }

  /// Applies unacknowledged local mutations onto [base] so offline changes survive remote refresh.
  static PersonalSnapshot reconcileSnapshotWithQueue(
    PersonalSnapshot base,
    List<PendingMutation> queue,
  ) {
    if (queue.isEmpty) return base;
    var accounts = List<LedgerAccount>.from(base.accounts);
    var counterparties = List<Counterparty>.from(base.counterparties);
    var entries = List<JournalEntry>.from(base.entries);
    var budgets = List<BudgetLimit>.from(base.budgets);
    var subscriptions = List<RecurringPlan>.from(base.subscriptions);
    var groups = List<SharedGroup>.from(base.groups);
    var rollups = Map<String, MonthlyRollup>.from(base.rollups);
    var currency = base.currency;
    var monthStartDay = base.monthStartDay;
    var weekStartDay = base.weekStartDay;
    var onboardingCompleted = base.onboardingCompleted;

    final appliedAccountIds = <String>{
      for (final e in base.entries)
        for (final p in e.postings)
          if (p.accountClass == AccountClass.asset || p.accountClass == AccountClass.liability)
            p.accountId,
    };
    final appliedContactIds = <String>{
      for (final e in base.entries)
        for (final p in e.postings)
          if (p.accountClass == AccountClass.counterparty)
            p.counterpartyId ?? p.accountId.replaceFirst('person:', ''),
    };

    for (final m in queue) {
      final p = m.payload;
      switch (m.kind) {
        case 'upsertAccount':
          final incoming = LedgerAccount.fromJson(p);
          final idx = accounts.indexWhere((a) => a.id == incoming.id);
          final keepBalance = idx != -1 && appliedAccountIds.contains(incoming.id);
          accounts = _upsertModel(
            accounts,
            keepBalance ? incoming.copyWith(balanceMinor: accounts[idx].balanceMinor) : incoming,
            (a) => a.id,
          );
        case 'upsertBudget':
          budgets = _upsertModel(budgets, BudgetLimit.fromJson(p), (b) => b.id);
        case 'upsertSubscription':
          subscriptions = _upsertModel(subscriptions, RecurringPlan.fromJson(p), (s) => s.id);
        case 'upsertContact':
          final incoming = Counterparty.fromJson(p);
          final idx = counterparties.indexWhere((c) => c.id == incoming.id);
          final keepBalance = idx != -1 && appliedContactIds.contains(incoming.id);
          counterparties = _upsertModel(
            counterparties,
            keepBalance
                ? incoming.copyWith(balanceMinor: counterparties[idx].balanceMinor)
                : incoming,
            (c) => c.id,
          );
        case 'upsertGroup':
          groups = _upsertModel(groups, SharedGroup.fromJson(p), (g) => g.id);
        case 'upsertProfile':
          currency = p['currency']?.toString() ?? currency;
          monthStartDay = ((p['monthStartDay'] as num?)?.toInt() ?? monthStartDay).clamp(1, 28);
          weekStartDay = p['weekStartDay']?.toString() ?? weekStartDay;
          onboardingCompleted = p['onboardingCompleted'] == true || onboardingCompleted;
        case 'journalBatch':
          final rawEntry = p['entry'];
          if (rawEntry is! Map) break;
          final entry = JournalEntry.fromJson(Map<String, Object?>.from(rawEntry));
          if (entries.any((e) => e.id == entry.id)) break;
          final voidId = p['voidEntryId']?.toString();
          entries = [
            for (final e in entries)
              if (e.id == voidId) e.copyWith(status: EntryStatus.voided) else e,
            entry,
          ];
          final accDeltas = p['accountDeltasMinor'];
          if (accDeltas is Map) {
            accounts = accounts.map((a) {
              final d = (accDeltas[a.id] as num?)?.round();
              return d == null ? a : a.copyWith(balanceMinor: a.balanceMinor + d);
            }).toList();
          }
          final cpDeltas = p['counterpartyDeltasMinor'];
          if (cpDeltas is Map) {
            counterparties = counterparties.map((c) {
              final d = (cpDeltas[c.id] as num?)?.round();
              return d == null ? c : c.copyWith(balanceMinor: c.balanceMinor + d);
            }).toList();
          }
          final rawRollup = p['rollupDelta'];
          if (rawRollup is Map) {
            final delta = MonthlyRollup.fromJson(Map<String, Object?>.from(rawRollup));
            rollups = _sumRollups(rollups, {delta.monthKey: delta});
          }
      }
    }

    return PersonalSnapshot(
      accounts: accounts,
      counterparties: counterparties,
      entries: entries,
      budgets: budgets,
      subscriptions: subscriptions,
      groups: groups,
      rollups: rollups,
      currency: currency,
      monthStartDay: monthStartDay,
      weekStartDay: weekStartDay,
      onboardingCompleted: onboardingCompleted,
    );
  }

  /// Set-union CRDT-style merge for concurrent offline shared tab/group entries.
  static List<JournalEntry> mergeSharedEntries(
    List<JournalEntry> local,
    List<JournalEntry> remote,
  ) {
    final byId = <String, JournalEntry>{};
    for (final entry in [...local, ...remote]) {
      final prev = byId[entry.id];
      if (prev == null || (prev.status == EntryStatus.posted && entry.status == EntryStatus.voided)) {
        byId[entry.id] = entry;
      }
    }
    return byId.values.toList()
      ..sort((a, b) {
        final cmp = a.occurredAt.toUtc().compareTo(b.occurredAt.toUtc());
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
  }

  /// Exports a versioned v3 JSON backup preserving exact minor units and contacts.
  String exportJson(
    PersonalSnapshot snapshot, {
    List<SharedRecord> sharedTabs = const [],
    List<JournalEntry> sharedEntries = const [],
  }) =>
      const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': 3,
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'snapshot': snapshot.toJson(),
        'sharedTabs': sharedTabs.map((t) => t.toJson()).toList(),
        'sharedEntries': sharedEntries.map((e) => e.toJson()).toList(),
      });

  /// Restores a v3 JSON backup (or migrates a legacy v2 snapshot payload).
  ({
    PersonalSnapshot snapshot,
    List<SharedRecord> sharedTabs,
    List<JournalEntry> sharedEntries,
  }) importJson(String rawJson) {
    Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      throw const FormatException('Backup file is not valid JSON.');
    }
    if (decoded is! Map) {
      throw const FormatException('Backup file format was not recognized.');
    }
    final map = Map<String, dynamic>.from(decoded);
    if (map['schemaVersion'] == 3 && map['snapshot'] is Map) {
      final snap = PersonalSnapshot.fromJson(Map<String, Object?>.from(map['snapshot'] as Map));
      final tabs = (map['sharedTabs'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => SharedRecord.fromJson(Map<String, Object?>.from(m)))
          .toList();
      final shared = (map['sharedEntries'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => JournalEntry.fromJson(Map<String, Object?>.from(m)))
          .toList();
      return (snapshot: snap, sharedTabs: tabs, sharedEntries: shared);
    }
    final legacy = migrateLegacyV2Snapshot(map);
    if (legacy != null) {
      return (snapshot: legacy, sharedTabs: const [], sharedEntries: const []);
    }
    throw const FormatException('Unsupported backup version.');
  }

  /// Emits RFC-4180 CSV rows for every ledger entry.
  String exportCsv(PersonalSnapshot snapshot) {
    final buf = StringBuffer()
      ..writeln(
        'id,date,status,category,memo,amount_minor,currency,formatted_amount,wallet_or_person,group_id,shared_tab_id,reverses_entry_id',
      );
    for (final entry in snapshot.entries) {
      final primary = entry.postings.firstWhere(
        (p) => p.accountClass == AccountClass.expense || p.accountClass == AccountClass.income,
        orElse: () => entry.postings.first,
      );
      final target = entry.postings.firstWhere(
        (p) => p.accountClass != AccountClass.expense && p.accountClass != AccountClass.income,
        orElse: () => entry.postings.first,
      );
      final amt = primary.amountMinor.abs();
      final formatted = Money.formatMinor(amt, currency: primary.currency);
      buf.writeln([
        entry.id,
        entry.occurredAt.toUtc().toIso8601String(),
        entry.status.name,
        entry.category,
        entry.memo,
        amt.toString(),
        primary.currency,
        formatted,
        target.accountId,
        entry.groupId ?? '',
        entry.sharedTabId ?? '',
        entry.reversesEntryId ?? '',
      ].map(_csvCell).join(','));
    }
    return buf.toString();
  }

  /// Converts a legacy v2 double-based snapshot map into exact minor-unit v3 models.
  static PersonalSnapshot? migrateLegacyV2Snapshot(Map<String, dynamic> raw) {
    if (!raw.containsKey('accounts') && !raw.containsKey('entries')) return null;
    final ccy = _currencyFromSymbol(raw['currencySymbol']?.toString() ?? 'Rs');
    int toMinor(Object? v) {
      if (v is int) return v * Money.minorScale(ccy);
      if (v is num) return (v * Money.minorScale(ccy)).round();
      return Money.parseToMinor(v?.toString() ?? '', currency: ccy) ?? 0;
    }

    final accounts = (raw['accounts'] as List? ?? const []).whereType<Map>().map((a) {
      final kind = (a['kind']?.toString() ?? 'Cash').toLowerCase();
      final cls = kind.contains('card') || kind.contains('loan')
          ? AccountClass.liability
          : AccountClass.asset;
      return LedgerAccount(
        id: a['id']?.toString() ?? 'acc',
        name: a['name']?.toString() ?? 'Wallet',
        accountClass: cls,
        subtype: kind,
        currency: ccy,
        balanceMinor: toMinor(a['balance']),
        isPrimary: a['isPrimary'] == true,
        includeInTotal: a['includeInTotal'] != false,
        colorValue: (a['colorValue'] as num?)?.toInt() ?? 0xFF15803D,
      );
    }).toList();

    final entries = <JournalEntry>[];
    for (final e in (raw['entries'] as List? ?? const []).whereType<Map>()) {
      final amt = toMinor(e['amount']).abs();
      if (amt <= 0) continue;
      final at = DateTime.tryParse(e['timestamp']?.toString() ?? '')?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final id = e['id']?.toString() ?? 'legacy_${entries.length}';
      final memo = e['title']?.toString() ?? '';
      final cat = e['category']?.toString() ?? 'General';
      final accId = e['accountId']?.toString() ?? (accounts.isNotEmpty ? accounts.first.id : 'cash');
      final type = e['type']?.toString() ?? 'expense';
      if (type == 'income') {
        entries.add(AccountingEngine.buildIncome(
          id: id, amountMinor: amt, currency: ccy, category: cat, memo: memo, occurredAt: at, walletId: accId,
        ));
      } else if (type == 'transfer' && e['toAccountId'] != null) {
        entries.add(AccountingEngine.buildTransfer(
          id: id, amountMinor: amt, currency: ccy, fromWalletId: accId,
          toWalletId: e['toAccountId'].toString(), memo: memo, occurredAt: at,
        ));
      } else {
        entries.add(AccountingEngine.buildExpense(
          id: id, amountMinor: amt, currency: ccy, category: cat, memo: memo, occurredAt: at, walletId: accId,
        ));
      }
    }

    final contacts = <String, Counterparty>{};
    for (final o in (raw['obligations'] as List? ?? const []).whereType<Map>()) {
      if (o['settled'] == true) continue;
      final person = o['person']?.toString().trim() ?? 'Friend';
      final id = _stableContactId(person);
      final remaining = toMinor(o['amount']) - toMinor(o['paidAmount']);
      final signed = (o['direction']?.toString() == 'youOwe') ? -remaining : remaining;
      final prev = contacts[id];
      contacts[id] = Counterparty(
        id: id, name: person, currency: ccy, balanceMinor: (prev?.balanceMinor ?? 0) + signed,
      );
    }

    final budgets = (raw['budgets'] as List? ?? const []).whereType<Map>().map((b) => BudgetLimit(
          id: b['id']?.toString() ?? b['category']?.toString() ?? 'budget',
          category: b['category']?.toString() ?? 'General',
          limitMinor: toMinor(b['limit']),
          currency: ccy,
        )).toList();

    final subs = (raw['subscriptions'] as List? ?? const []).whereType<Map>().map((s) => RecurringPlan(
          id: s['id']?.toString() ?? 'sub',
          name: s['title']?.toString() ?? s['name']?.toString() ?? 'Plan',
          amountMinor: toMinor(s['amount']),
          currency: ccy,
          category: s['category']?.toString() ?? 'Subscriptions',
          cycleDays: (s['cycleDays'] as num?)?.toInt() ?? 30,
          nextDueAt: DateTime.tryParse(s['nextDueAt']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
          active: s['active'] != false,
        )).toList();

    final groups = (raw['splitGroups'] as List? ?? const []).whereType<Map>().map((g) {
      final members = (g['members'] as List? ?? const []).map((m) => m.toString()).toList();
      return SharedGroup(
        id: g['id']?.toString() ?? 'grp',
        name: g['name']?.toString() ?? 'Group',
        memberIds: members,
        memberNames: {for (final m in members) m: m},
        currency: ccy,
      );
    }).toList();

    return PersonalSnapshot(
      accounts: accounts,
      counterparties: contacts.values.toList(),
      entries: entries,
      budgets: budgets,
      subscriptions: subs,
      groups: groups,
      currency: ccy,
      monthStartDay: ((raw['monthStartDay'] as num?)?.toInt() ?? 1).clamp(1, 28),
      weekStartDay: raw['weekStartDay']?.toString() ?? 'Monday',
      onboardingCompleted: raw['onboardingCompleted'] == true,
    );
  }
}

List<T> _mergeById<T>(List<T> primary, List<T> secondary, String Function(T) idOf) {
  final seen = <String>{for (final item in primary) idOf(item)};
  return [
    ...primary,
    for (final item in secondary)
      if (seen.add(idOf(item))) item,
  ];
}

String _csvCell(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n') || value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

String _currencyFromSymbol(String symbol) => switch (symbol.trim()) {
      'Rs' || 'Rs.' || 'PKR' => 'PKR',
      r'$' || 'USD' => 'USD',
      '€' || 'EUR' => 'EUR',
      '£' || 'GBP' => 'GBP',
      'AED' => 'AED',
      'SAR' => 'SAR',
      '₹' || 'INR' => 'INR',
      '¥' || 'JPY' => 'JPY',
      _ => symbol.trim().length == 3 ? symbol.trim().toUpperCase() : 'PKR',
    };

String _stableContactId(String name) {
  final norm = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final ascii = norm.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(norm)) {
    hash = ((hash ^ byte) * 0x01000193) & 0xFFFFFFFF;
  }
  final hex = hash.toRadixString(16).padLeft(8, '0');
  return ascii.isEmpty ? 'cp_$hex' : 'cp_${ascii}_$hex';
}

Map<String, MonthlyRollup> _sumRollups(
  Map<String, MonthlyRollup> base,
  Map<String, MonthlyRollup> delta,
) {
  final out = Map<String, MonthlyRollup>.from(base);
  for (final e in delta.entries) {
    final prev = out[e.key];
    if (prev == null) {
      out[e.key] = e.value;
      continue;
    }
    final cats = Map<String, int>.from(prev.byCategoryMinor);
    for (final c in e.value.byCategoryMinor.entries) {
      cats.update(c.key, (v) => v + c.value, ifAbsent: () => c.value);
    }
    out[e.key] = MonthlyRollup(
      monthKey: e.key,
      incomeMinor: prev.incomeMinor + e.value.incomeMinor,
      expenseMinor: prev.expenseMinor + e.value.expenseMinor,
      byCategoryMinor: cats,
      entryCount: prev.entryCount + e.value.entryCount,
    );
  }
  return out;
}

List<T> _upsertModel<T>(List<T> items, T item, String Function(T) idOf) {
  final id = idOf(item);
  final idx = items.indexWhere((x) => idOf(x) == id);
  if (idx == -1) return [...items, item];
  return List<T>.from(items)..[idx] = item;
}

List<PendingMutation> _synthesizeMissingMigrations(
  PersonalSnapshot guest,
  List<PendingMutation> existingQueue,
) {
  final queuedAccIds = <String>{};
  final queuedContactIds = <String>{};
  final queuedBudgetIds = <String>{};
  final queuedSubIds = <String>{};
  final queuedGroupIds = <String>{};
  final queuedEntryIds = <String>{};
  for (final m in existingQueue) {
    final id = m.payload['id']?.toString();
    switch (m.kind) {
      case 'upsertAccount':
        if (id != null) queuedAccIds.add(id);
      case 'upsertContact':
        if (id != null) queuedContactIds.add(id);
      case 'upsertBudget':
        if (id != null) queuedBudgetIds.add(id);
      case 'upsertSubscription':
        if (id != null) queuedSubIds.add(id);
      case 'upsertGroup':
        if (id != null) queuedGroupIds.add(id);
      case 'journalBatch':
        final entry = m.payload['entry'];
        if (entry is Map && entry['id'] != null) queuedEntryIds.add(entry['id'].toString());
    }
  }
  final now = DateTime.now().toUtc();
  return [
    for (final a in guest.accounts)
      if (!queuedAccIds.contains(a.id))
        PendingMutation(id: 'acc_${a.id}', kind: 'upsertAccount', payload: a.toJson(), createdAt: now),
    for (final c in guest.counterparties)
      if (!queuedContactIds.contains(c.id))
        PendingMutation(id: 'cp_${c.id}', kind: 'upsertContact', payload: c.toJson(), createdAt: now),
    for (final b in guest.budgets)
      if (!queuedBudgetIds.contains(b.id))
        PendingMutation(id: 'bud_${b.id}', kind: 'upsertBudget', payload: b.toJson(), createdAt: now),
    for (final s in guest.subscriptions)
      if (!queuedSubIds.contains(s.id))
        PendingMutation(id: 'sub_${s.id}', kind: 'upsertSubscription', payload: s.toJson(), createdAt: now),
    for (final g in guest.groups)
      if (!queuedGroupIds.contains(g.id))
        PendingMutation(id: 'grp_${g.id}', kind: 'upsertGroup', payload: g.toJson(), createdAt: now),
    for (final e in guest.entries)
      if (!queuedEntryIds.contains(e.id))
        PendingMutation(
          id: 'journal_${e.id}',
          kind: 'journalBatch',
          payload: {'entry': e.toJson(), 'accountDeltasMinor': const <String, int>{}, 'rollupDelta': null},
          createdAt: now,
        ),
  ];
}
