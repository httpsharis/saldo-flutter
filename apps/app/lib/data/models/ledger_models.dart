/// Immutable domain models for the Saldo ledger, budgets, splits, and AI proposals.
library;

/// Transaction direction within the ledger.
enum EntryType { expense, income, transfer }

/// Supported authentication methods for "Last used" memory across launches.
enum AuthMethod { google, password, magicLink }

/// Time window filter for ledger search and history views.
enum DateFilterRange { all, today, thisWeek, thisMonth }

/// A cash, checking, or vault account holding a current balance.
class Account {
  const Account({
    required this.id,
    required this.name,
    required this.kind,
    required this.balance,
    this.isPrimary = false,
    this.includeInTotal = true,
    this.colorValue,
  });

  final String id;
  final String name;
  final String kind;
  final double balance;
  final bool isPrimary;
  final bool includeInTotal;
  final int? colorValue;

  Account copyWith({
    String? id,
    String? name,
    String? kind,
    double? balance,
    bool? isPrimary,
    bool? includeInTotal,
    int? colorValue,
  }) {
    return Account(
      id: id ?? this.id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      balance: balance ?? this.balance,
      isPrimary: isPrimary ?? this.isPrimary,
      includeInTotal: includeInTotal ?? this.includeInTotal,
      colorValue: colorValue ?? this.colorValue,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        'balance': balance,
        'isPrimary': isPrimary,
        'includeInTotal': includeInTotal,
        if (colorValue != null) 'colorValue': colorValue,
      };

  factory Account.fromJson(Map<String, dynamic> json) => Account(
        id: json['id'] as String? ?? 'acc',
        name: json['name'] as String? ?? 'Account',
        kind: json['kind'] as String? ?? 'Cash',
        balance: (json['balance'] as num?)?.toDouble() ?? 0.0,
        isPrimary: json['isPrimary'] == true,
        includeInTotal: json['includeInTotal'] != false,
        colorValue: (json['colorValue'] as num?)?.toInt(),
      );
}

/// An immutable ledger transaction record.
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.type,
    required this.amount,
    required this.title,
    required this.category,
    required this.accountId,
    required this.timestamp,
    this.toAccountId,
    this.note,
    this.isSplit = false,
    this.splitWays = 1,
    this.splitWith,
  });

  final String id;
  final EntryType type;
  final double amount;
  final String title;
  final String category;
  final String accountId;
  final DateTime timestamp;
  final String? toAccountId;
  final String? note;
  final bool isSplit;
  final int splitWays;
  final String? splitWith;

  /// Signed cash-flow impact (`+` for income, `-` for expense, `0` for transfer).
  double get signedAmount => switch (type) {
        EntryType.income => amount,
        EntryType.expense => -amount,
        EntryType.transfer => 0.0,
      };

  LedgerEntry copyWith({
    String? id,
    EntryType? type,
    double? amount,
    String? title,
    String? category,
    String? accountId,
    DateTime? timestamp,
    String? toAccountId,
    String? note,
    bool? isSplit,
    int? splitWays,
    String? splitWith,
  }) {
    return LedgerEntry(
      id: id ?? this.id,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      title: title ?? this.title,
      category: category ?? this.category,
      accountId: accountId ?? this.accountId,
      timestamp: timestamp ?? this.timestamp,
      toAccountId: toAccountId ?? this.toAccountId,
      note: note ?? this.note,
      isSplit: isSplit ?? this.isSplit,
      splitWays: splitWays ?? this.splitWays,
      splitWith: splitWith ?? this.splitWith,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'type': type.name,
        'amount': amount,
        'title': title,
        'category': category,
        'accountId': accountId,
        'timestamp': timestamp.toIso8601String(),
        if (toAccountId != null) 'toAccountId': toAccountId,
        if (note != null) 'note': note,
        'isSplit': isSplit,
        'splitWays': splitWays,
        if (splitWith != null) 'splitWith': splitWith,
      };

  factory LedgerEntry.fromJson(Map<String, dynamic> json) => LedgerEntry(
        id: json['id'] as String? ?? 'entry',
        type: EntryType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => EntryType.expense,
        ),
        amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
        title: json['title'] as String? ?? 'Entry',
        category: json['category'] as String? ?? 'General',
        accountId: json['accountId'] as String? ?? 'acc-cash',
        timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
            DateTime.now(),
        toAccountId: json['toAccountId'] as String?,
        note: json['note'] as String?,
        isSplit: json['isSplit'] == true,
        splitWays: (json['splitWays'] as num?)?.toInt() ?? 1,
        splitWith: json['splitWith'] as String?,
      );
}

/// Monthly spending category cap and progress.
class BudgetCategory {
  const BudgetCategory({
    required this.id,
    required this.name,
    required this.spent,
    required this.limit,
  });

  final String id;
  final String name;
  final double spent;
  final double limit;

  double get remaining => limit - spent;

  double get ratio => limit <= 0 ? 0.0 : spent / limit;

  bool get isOverBudget => spent > limit;

  BudgetCategory copyWith({
    String? id,
    String? name,
    double? spent,
    double? limit,
  }) {
    return BudgetCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      spent: spent ?? this.spent,
      limit: limit ?? this.limit,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'spent': spent,
        'limit': limit,
      };

  factory BudgetCategory.fromJson(Map<String, dynamic> json) => BudgetCategory(
        id: json['id'] as String? ?? 'cat',
        name: json['name'] as String? ?? 'Category',
        spent: (json['spent'] as num?)?.toDouble() ?? 0.0,
        limit: (json['limit'] as num?)?.toDouble() ?? 0.0,
      );
}

/// Solo-first casual split or IOU obligation.
class SplitObligation {
  const SplitObligation({
    required this.id,
    required this.personName,
    required this.note,
    required this.amount,
    required this.owesYou,
    this.settled = false,
    this.groupName,
    this.paidBy = 'You',
    this.totalBillAmount,
    this.participantCount = 2,
    this.createdAt,
    this.syncedToWallet = false,
    this.paidAmount = 0.0,
  });

  final String id;
  final String personName;
  final String note;
  final double amount;
  final bool owesYou;
  final bool settled;
  final String? groupName;
  final String paidBy;
  final double? totalBillAmount;
  final int participantCount;
  final DateTime? createdAt;
  final bool syncedToWallet;
  final double paidAmount;

  double get signedAmount => owesYou ? amount : -amount;

  SplitObligation copyWith({
    String? id,
    String? personName,
    String? note,
    double? amount,
    bool? owesYou,
    bool? settled,
    String? groupName,
    bool clearGroupName = false,
    String? paidBy,
    double? totalBillAmount,
    int? participantCount,
    DateTime? createdAt,
    bool? syncedToWallet,
    double? paidAmount,
  }) {
    return SplitObligation(
      id: id ?? this.id,
      personName: personName ?? this.personName,
      note: note ?? this.note,
      amount: amount ?? this.amount,
      owesYou: owesYou ?? this.owesYou,
      settled: settled ?? this.settled,
      groupName: clearGroupName ? null : (groupName ?? this.groupName),
      paidBy: paidBy ?? this.paidBy,
      totalBillAmount: totalBillAmount ?? this.totalBillAmount,
      participantCount: participantCount ?? this.participantCount,
      createdAt: createdAt ?? this.createdAt,
      syncedToWallet: syncedToWallet ?? this.syncedToWallet,
      paidAmount: paidAmount ?? this.paidAmount,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'personName': personName,
        'note': note,
        'amount': amount,
        'owesYou': owesYou,
        'settled': settled,
        if (groupName != null) 'groupName': groupName,
        'paidBy': paidBy,
        if (totalBillAmount != null) 'totalBillAmount': totalBillAmount,
        'participantCount': participantCount,
        if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
        'syncedToWallet': syncedToWallet,
        if (paidAmount > 0) 'paidAmount': paidAmount,
      };

  factory SplitObligation.fromJson(Map<String, dynamic> json) =>
      SplitObligation(
        id: json['id'] as String? ?? 'obl',
        personName: json['personName'] as String? ?? 'Friend',
        note: json['note'] as String? ?? '',
        amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
        owesYou: json['owesYou'] != false,
        settled: json['settled'] == true,
        groupName: json['groupName'] as String?,
        paidBy: json['paidBy'] as String? ?? 'You',
        totalBillAmount: (json['totalBillAmount'] as num?)?.toDouble(),
        participantCount: (json['participantCount'] as num?)?.toInt() ?? 2,
        createdAt: json['createdAt'] is String
            ? DateTime.tryParse(json['createdAt'] as String)
            : null,
        syncedToWallet: json['syncedToWallet'] == true,
        paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0.0,
      );
}

/// Reusable friend group for quick bill splitting (e.g. Roommates, Trip Crew).
class SplitGroup {
  const SplitGroup({
    required this.id,
    required this.name,
    required this.members,
  });

  final String id;
  final String name;
  final List<String> members;

  SplitGroup copyWith({
    String? id,
    String? name,
    List<String>? members,
  }) {
    return SplitGroup(
      id: id ?? this.id,
      name: name ?? this.name,
      members: members ?? this.members,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'members': members,
      };

  factory SplitGroup.fromJson(Map<String, dynamic> json) => SplitGroup(
        id: json['id'] as String? ?? 'grp',
        name: json['name'] as String? ?? 'Group',
        members: (json['members'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .where((e) => e.trim().isNotEmpty)
            .toList(),
      );
}

/// Structured AI-parsed transaction proposal awaiting user confirmation.
class AiProposal {
  const AiProposal({
    required this.id,
    required this.title,
    required this.category,
    required this.totalAmount,
    required this.accountId,
    this.type = EntryType.expense,
    this.splitEvenly = false,
    this.splitWays = 1,
    this.splitWith,
    this.confirmed = false,
    this.rationale,
  });

  final String id;
  final String title;
  final String category;
  final double totalAmount;
  final String accountId;
  final EntryType type;
  final bool splitEvenly;
  final int splitWays;
  final String? splitWith;
  final bool confirmed;
  final String? rationale;

  AiProposal copyWith({
    String? id,
    String? title,
    String? category,
    double? totalAmount,
    String? accountId,
    EntryType? type,
    bool? splitEvenly,
    int? splitWays,
    String? splitWith,
    bool? confirmed,
    String? rationale,
  }) {
    return AiProposal(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      totalAmount: totalAmount ?? this.totalAmount,
      accountId: accountId ?? this.accountId,
      type: type ?? this.type,
      splitEvenly: splitEvenly ?? this.splitEvenly,
      splitWays: splitWays ?? this.splitWays,
      splitWith: splitWith ?? this.splitWith,
      confirmed: confirmed ?? this.confirmed,
      rationale: rationale ?? this.rationale,
    );
  }
}

/// Scheduled recurring bill, mobile/internet package, or subscription tracked alongside the ledger.
class RecurringBill {
  const RecurringBill({
    required this.id,
    required this.name,
    required this.amount,
    required this.cycle,
    required this.nextDueDate,
    this.category = 'Subscription',
    this.autoRemind = true,
  });

  final String id;
  final String name;
  final double amount;
  final String cycle;
  final DateTime nextDueDate;
  final String category;
  final bool autoRemind;

  /// Normalizes Weekly/Biweekly/Monthly/Yearly packages to an estimated monthly cost.
  double get monthlyEquivalent {
    return switch (cycle.trim().toLowerCase()) {
      'weekly' => (amount * 52.0) / 12.0,
      'biweekly' || '15 days' => amount * 2.0,
      'yearly' || 'annual' => amount / 12.0,
      _ => amount,
    };
  }

  /// Advances [from] by one billing period matching [cycle].
  DateTime computeNextDueDate(DateTime from) {
    return switch (cycle.trim().toLowerCase()) {
      'weekly' => from.add(const Duration(days: 7)),
      'biweekly' || '15 days' => from.add(const Duration(days: 15)),
      'yearly' || 'annual' => DateTime(from.year + 1, from.month, from.day),
      _ => DateTime(from.year, from.month + 1, from.day),
    };
  }

  RecurringBill copyWith({
    String? id,
    String? name,
    double? amount,
    String? cycle,
    DateTime? nextDueDate,
    String? category,
    bool? autoRemind,
  }) {
    return RecurringBill(
      id: id ?? this.id,
      name: name ?? this.name,
      amount: amount ?? this.amount,
      cycle: cycle ?? this.cycle,
      nextDueDate: nextDueDate ?? this.nextDueDate,
      category: category ?? this.category,
      autoRemind: autoRemind ?? this.autoRemind,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'amount': amount,
        'cycle': cycle,
        'nextDueDate': nextDueDate.toIso8601String(),
        'category': category,
        'autoRemind': autoRemind,
      };

  factory RecurringBill.fromJson(Map<String, dynamic> json) => RecurringBill(
        id: json['id'] as String? ?? 'bill',
        name: json['name'] as String? ?? 'Bill',
        amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
        cycle: json['cycle'] as String? ?? 'Monthly',
        nextDueDate: DateTime.tryParse(json['nextDueDate'] as String? ?? '') ??
            DateTime.now(),
        category: json['category'] as String? ?? 'Subscription',
        autoRemind: json['autoRemind'] != false,
      );
}
