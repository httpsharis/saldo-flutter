/// Immutable pure-Dart domain models for Saldo's double-entry ledger.
library;

/// Five accounting classes plus person-to-person sub-ledgers.
enum AccountClass { asset, liability, counterparty, income, expense, equity }

/// Supported modes for dividing a shared bill across participants.
enum SplitMode { equal, exact, percentage, shares }

/// Lifecycle state of an append-only ledger entry.
enum EntryStatus { posted, voided }

T _enumByName<T extends Enum>(List<T> values, Object? raw, T fallback) =>
    values.firstWhere((v) => v.name == raw?.toString(), orElse: () => fallback);

int _asInt(Object? raw, [int fallback = 0]) => switch (raw) {
      int v => v,
      num v => v.round(),
      String v => int.tryParse(v) ?? fallback,
      _ => fallback,
    };

Map<String, int> _asIntMap(Object? raw) => raw is Map
    ? Map.unmodifiable({for (final e in raw.entries) e.key.toString(): _asInt(e.value)})
    : const {};

Map<String, String> _asStringMap(Object? raw) => raw is Map
    ? Map.unmodifiable({for (final e in raw.entries) e.key.toString(): e.value.toString()})
    : const {};

List<String> _asStringList(Object? raw) =>
    raw is List ? List.unmodifiable(raw.map((e) => e.toString())) : const [];

DateTime _asDate(Object? raw) =>
    DateTime.tryParse(raw?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

/// Wallet, card, loan, or ledger account with materialized minor-unit balance.
class LedgerAccount {
  const LedgerAccount({
    required this.id,
    required this.name,
    required this.accountClass,
    this.subtype = 'cash',
    this.currency = 'PKR',
    this.balanceMinor = 0,
    this.isPrimary = false,
    this.includeInTotal = true,
    this.colorValue = 0xFF15803D,
  });

  final String id, name, subtype, currency;
  final AccountClass accountClass;
  final int balanceMinor, colorValue;
  final bool isPrimary, includeInTotal;

  LedgerAccount copyWith({
    String? name, AccountClass? accountClass, String? subtype, String? currency,
    int? balanceMinor, bool? isPrimary, bool? includeInTotal, int? colorValue,
  }) => LedgerAccount(
        id: id, name: name ?? this.name, accountClass: accountClass ?? this.accountClass,
        subtype: subtype ?? this.subtype, currency: currency ?? this.currency,
        balanceMinor: balanceMinor ?? this.balanceMinor, isPrimary: isPrimary ?? this.isPrimary,
        includeInTotal: includeInTotal ?? this.includeInTotal, colorValue: colorValue ?? this.colorValue,
      );

  Map<String, Object?> toJson() => {
        'id': id, 'name': name, 'accountClass': accountClass.name, 'subtype': subtype,
        'currency': currency, 'balanceMinor': balanceMinor, 'isPrimary': isPrimary,
        'includeInTotal': includeInTotal, 'colorValue': colorValue,
      };

  factory LedgerAccount.fromJson(Map<String, Object?> j) => LedgerAccount(
        id: j['id']?.toString() ?? '', name: j['name']?.toString() ?? '',
        accountClass: _enumByName(AccountClass.values, j['accountClass'], AccountClass.asset),
        subtype: j['subtype']?.toString() ?? 'cash', currency: j['currency']?.toString() ?? 'PKR',
        balanceMinor: _asInt(j['balanceMinor']), isPrimary: j['isPrimary'] == true,
        includeInTotal: j['includeInTotal'] != false, colorValue: _asInt(j['colorValue'], 0xFF15803D),
      );
}

/// 1-on-1 person tab (`balanceMinor > 0` owes you, `< 0` you owe them).
class Counterparty {
  const Counterparty({
    required this.id,
    required this.name,
    this.linkedUid,
    this.sharedTabId,
    this.currency = 'PKR',
    this.balanceMinor = 0,
    this.note = '',
  });

  final String id, name, currency, note;
  final String? linkedUid, sharedTabId;
  final int balanceMinor;

  Counterparty copyWith({
    String? name, String? linkedUid, String? sharedTabId, String? currency,
    int? balanceMinor, String? note,
  }) => Counterparty(
        id: id, name: name ?? this.name, linkedUid: linkedUid ?? this.linkedUid,
        sharedTabId: sharedTabId ?? this.sharedTabId, currency: currency ?? this.currency,
        balanceMinor: balanceMinor ?? this.balanceMinor, note: note ?? this.note,
      );

  Map<String, Object?> toJson() => {
        'id': id, 'name': name, 'linkedUid': linkedUid, 'sharedTabId': sharedTabId,
        'currency': currency, 'balanceMinor': balanceMinor, 'note': note,
      };

  factory Counterparty.fromJson(Map<String, Object?> j) => Counterparty(
        id: j['id']?.toString() ?? '', name: j['name']?.toString() ?? '',
        linkedUid: j['linkedUid']?.toString(), sharedTabId: j['sharedTabId']?.toString(),
        currency: j['currency']?.toString() ?? 'PKR', balanceMinor: _asInt(j['balanceMinor']),
        note: j['note']?.toString() ?? '',
      );
}

/// Splitwise-style group supporting local or live shared members.
class SharedGroup {
  SharedGroup({
    required this.id,
    required this.name,
    required List<String> memberIds,
    Map<String, String> memberNames = const {},
    this.currency = 'PKR',
    this.isSharedLive = false,
  })  : memberIds = List.unmodifiable(memberIds),
        memberNames = Map.unmodifiable(memberNames);

  final String id, name, currency;
  final List<String> memberIds;
  final Map<String, String> memberNames;
  final bool isSharedLive;

  SharedGroup copyWith({
    String? name, List<String>? memberIds, Map<String, String>? memberNames,
    String? currency, bool? isSharedLive,
  }) => SharedGroup(
        id: id, name: name ?? this.name, memberIds: memberIds ?? this.memberIds,
        memberNames: memberNames ?? this.memberNames, currency: currency ?? this.currency,
        isSharedLive: isSharedLive ?? this.isSharedLive,
      );

  Map<String, Object?> toJson() => {
        'id': id, 'name': name, 'memberIds': memberIds,
        'memberNames': memberNames, 'currency': currency, 'isSharedLive': isSharedLive,
      };

  factory SharedGroup.fromJson(Map<String, Object?> j) => SharedGroup(
        id: j['id']?.toString() ?? '', name: j['name']?.toString() ?? '',
        memberIds: _asStringList(j['memberIds']), memberNames: _asStringMap(j['memberNames']),
        currency: j['currency']?.toString() ?? 'PKR', isSharedLive: j['isSharedLive'] == true,
      );
}

/// Single signed leg of a balanced double-entry [JournalEntry].
class Posting {
  Posting({
    required this.accountId,
    required this.accountClass,
    required this.amountMinor,
    required this.currency,
    int? baseAmountMinor,
    this.fxRate = 1.0,
    this.counterpartyId,
  }) : baseAmountMinor = baseAmountMinor ?? amountMinor;

  final String accountId, currency;
  final AccountClass accountClass;
  final int amountMinor, baseAmountMinor;
  final double fxRate;
  final String? counterpartyId;

  /// Returns an equal-and-opposite leg used when reversing an entry.
  Posting negated() => Posting(
        accountId: accountId, accountClass: accountClass, amountMinor: -amountMinor,
        currency: currency, baseAmountMinor: -baseAmountMinor, fxRate: fxRate,
        counterpartyId: counterpartyId,
      );

  Map<String, Object?> toJson() => {
        'accountId': accountId, 'accountClass': accountClass.name, 'amountMinor': amountMinor,
        'currency': currency, 'baseAmountMinor': baseAmountMinor, 'fxRate': fxRate,
        'counterpartyId': counterpartyId,
      };

  factory Posting.fromJson(Map<String, Object?> j) => Posting(
        accountId: j['accountId']?.toString() ?? '',
        accountClass: _enumByName(AccountClass.values, j['accountClass'], AccountClass.expense),
        amountMinor: _asInt(j['amountMinor']), currency: j['currency']?.toString() ?? 'PKR',
        baseAmountMinor: j['baseAmountMinor'] == null ? null : _asInt(j['baseAmountMinor']),
        fxRate: (j['fxRate'] as num?)?.toDouble() ?? 1.0, counterpartyId: j['counterpartyId']?.toString(),
      );
}

/// Append-only balanced ledger transaction (`sum(postings) == 0`).
class JournalEntry {
  JournalEntry({
    required this.id,
    required this.occurredAt,
    required this.memo,
    required this.category,
    required List<Posting> postings,
    this.status = EntryStatus.posted,
    this.groupId,
    this.sharedTabId,
    this.reversesEntryId,
    this.createdByUid,
  }) : postings = List.unmodifiable(postings);

  final String id, memo, category;
  final DateTime occurredAt;
  final List<Posting> postings;
  final EntryStatus status;
  final String? groupId, sharedTabId, reversesEntryId, createdByUid;

  bool get isReversal => reversesEntryId != null && reversesEntryId!.isNotEmpty;

  JournalEntry copyWith({
    DateTime? occurredAt, String? memo, String? category, List<Posting>? postings,
    EntryStatus? status, String? groupId, String? sharedTabId, String? reversesEntryId,
    String? createdByUid,
  }) => JournalEntry(
        id: id, occurredAt: occurredAt ?? this.occurredAt, memo: memo ?? this.memo,
        category: category ?? this.category, postings: postings ?? this.postings,
        status: status ?? this.status, groupId: groupId ?? this.groupId,
        sharedTabId: sharedTabId ?? this.sharedTabId,
        reversesEntryId: reversesEntryId ?? this.reversesEntryId,
        createdByUid: createdByUid ?? this.createdByUid,
      );

  Map<String, Object?> toJson() => {
        'id': id, 'occurredAt': occurredAt.toUtc().toIso8601String(), 'memo': memo,
        'category': category, 'postings': postings.map((p) => p.toJson()).toList(),
        'status': status.name, 'groupId': groupId, 'sharedTabId': sharedTabId,
        'reversesEntryId': reversesEntryId, 'createdByUid': createdByUid,
      };

  factory JournalEntry.fromJson(Map<String, Object?> j) => JournalEntry(
        id: j['id']?.toString() ?? '', occurredAt: _asDate(j['occurredAt']),
        memo: j['memo']?.toString() ?? '', category: j['category']?.toString() ?? 'General',
        postings: j['postings'] is List
            ? (j['postings'] as List).whereType<Map>()
                .map((m) => Posting.fromJson(Map<String, Object?>.from(m))).toList()
            : const [],
        status: _enumByName(EntryStatus.values, j['status'], EntryStatus.posted),
        groupId: j['groupId']?.toString(), sharedTabId: j['sharedTabId']?.toString(),
        reversesEntryId: j['reversesEntryId']?.toString(), createdByUid: j['createdByUid']?.toString(),
      );
}

/// Spending cap for a category over a billing period.
class BudgetLimit {
  const BudgetLimit({
    required this.id, required this.category, required this.limitMinor,
    this.currency = 'PKR', this.period = 'monthly',
  });

  final String id, category, currency, period;
  final int limitMinor;

  BudgetLimit copyWith({String? category, int? limitMinor, String? currency, String? period}) =>
      BudgetLimit(
        id: id, category: category ?? this.category, limitMinor: limitMinor ?? this.limitMinor,
        currency: currency ?? this.currency, period: period ?? this.period,
      );

  Map<String, Object?> toJson() =>
      {'id': id, 'category': category, 'limitMinor': limitMinor, 'currency': currency, 'period': period};

  factory BudgetLimit.fromJson(Map<String, Object?> j) => BudgetLimit(
        id: j['id']?.toString() ?? '', category: j['category']?.toString() ?? '',
        limitMinor: _asInt(j['limitMinor']), currency: j['currency']?.toString() ?? 'PKR',
        period: j['period']?.toString() ?? 'monthly',
      );
}

/// Recurring package or subscription schedule.
class RecurringPlan {
  const RecurringPlan({
    required this.id, required this.name, required this.amountMinor, required this.nextDueAt,
    this.currency = 'PKR', this.category = 'Subscriptions', this.cycleDays = 30,
    this.walletId, this.active = true,
  });

  final String id, name, currency, category;
  final int amountMinor, cycleDays;
  final DateTime nextDueAt;
  final String? walletId;
  final bool active;

  RecurringPlan copyWith({
    String? name, int? amountMinor, String? currency, String? category,
    int? cycleDays, DateTime? nextDueAt, String? walletId, bool? active,
  }) => RecurringPlan(
        id: id, name: name ?? this.name, amountMinor: amountMinor ?? this.amountMinor,
        currency: currency ?? this.currency, category: category ?? this.category,
        cycleDays: cycleDays ?? this.cycleDays, nextDueAt: nextDueAt ?? this.nextDueAt,
        walletId: walletId ?? this.walletId, active: active ?? this.active,
      );

  Map<String, Object?> toJson() => {
        'id': id, 'name': name, 'amountMinor': amountMinor, 'currency': currency,
        'category': category, 'cycleDays': cycleDays,
        'nextDueAt': nextDueAt.toUtc().toIso8601String(), 'walletId': walletId, 'active': active,
      };

  factory RecurringPlan.fromJson(Map<String, Object?> j) => RecurringPlan(
        id: j['id']?.toString() ?? '', name: j['name']?.toString() ?? '',
        amountMinor: _asInt(j['amountMinor']), currency: j['currency']?.toString() ?? 'PKR',
        category: j['category']?.toString() ?? 'Subscriptions', cycleDays: _asInt(j['cycleDays'], 30),
        nextDueAt: _asDate(j['nextDueAt']), walletId: j['walletId']?.toString(), active: j['active'] != false,
      );
}

/// Materialized monthly spending and income rollup for Spark-tier reads.
class MonthlyRollup {
  MonthlyRollup({
    required this.monthKey, required this.incomeMinor, required this.expenseMinor,
    Map<String, int> byCategoryMinor = const {}, this.entryCount = 0,
  }) : byCategoryMinor = Map.unmodifiable(byCategoryMinor);

  final String monthKey;
  final int incomeMinor, expenseMinor, entryCount;
  final Map<String, int> byCategoryMinor;

  int get netFlowMinor => incomeMinor - expenseMinor;

  Map<String, Object?> toJson() => {
        'monthKey': monthKey, 'incomeMinor': incomeMinor, 'expenseMinor': expenseMinor,
        'byCategoryMinor': byCategoryMinor, 'entryCount': entryCount,
      };

  factory MonthlyRollup.fromJson(Map<String, Object?> j) => MonthlyRollup(
        monthKey: j['monthKey']?.toString() ?? '', incomeMinor: _asInt(j['incomeMinor']),
        expenseMinor: _asInt(j['expenseMinor']), byCategoryMinor: _asIntMap(j['byCategoryMinor']),
        entryCount: _asInt(j['entryCount']),
      );
}

/// Suggested transfer emitted by the group debt simplifier.
class SettlementTransfer {
  const SettlementTransfer({required this.fromId, required this.toId, required this.amountMinor});

  final String fromId, toId;
  final int amountMinor;

  Map<String, Object?> toJson() => {'fromId': fromId, 'toId': toId, 'amountMinor': amountMinor};

  factory SettlementTransfer.fromJson(Map<String, Object?> j) => SettlementTransfer(
        fromId: j['fromId']?.toString() ?? '', toId: j['toId']?.toString() ?? '',
        amountMinor: _asInt(j['amountMinor']),
      );

  @override
  bool operator ==(Object other) =>
      other is SettlementTransfer && other.fromId == fromId && other.toId == toId && other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(fromId, toId, amountMinor);

  @override
  String toString() => 'SettlementTransfer($fromId -> $toId: $amountMinor)';
}
