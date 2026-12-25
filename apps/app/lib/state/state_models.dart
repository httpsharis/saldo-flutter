/// Immutable view-state models for Saldo v3 modular controllers.
library;

import 'dart:math';

import '../data/backend_gateway.dart';
import '../domain/accounting_engine.dart';
import '../domain/analytics_engine.dart';
import '../domain/models.dart';

/// Immutable UI authentication snapshot.
class AuthState {
  const AuthState({
    required this.signedIn,
    required this.isGuest,
    required this.uid,
    required this.email,
    required this.displayName,
    this.lastAuthMethod,
    this.isBusy = false,
    this.errorMessage,
    this.infoMessage,
  });

  const AuthState.signedOut({
    this.lastAuthMethod,
    this.errorMessage,
    this.infoMessage,
  })  : signedIn = false,
        isGuest = false,
        uid = '',
        email = '',
        displayName = '',
        isBusy = false;

  final bool signedIn, isGuest, isBusy;
  final String uid, email, displayName;
  final String? lastAuthMethod, errorMessage, infoMessage;

  AuthState copyWith({
    bool? signedIn, bool? isGuest, String? uid, String? email, String? displayName,
    String? lastAuthMethod, bool? isBusy, String? errorMessage, bool clearError = false,
    String? infoMessage, bool clearInfo = false,
  }) => AuthState(
        signedIn: signedIn ?? this.signedIn, isGuest: isGuest ?? this.isGuest,
        uid: uid ?? this.uid, email: email ?? this.email,
        displayName: displayName ?? this.displayName,
        lastAuthMethod: lastAuthMethod ?? this.lastAuthMethod, isBusy: isBusy ?? this.isBusy,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      );
}

/// Immutable personal ledger view state with derived analytics helpers.
class LedgerViewState {
  const LedgerViewState({
    this.scope = 'offline', this.accounts = const [], this.entries = const [],
    this.budgets = const [], this.subscriptions = const [], this.rollups = const {},
    this.currency = 'PKR', this.monthStartDay = 1, this.weekStartDay = 'Monday',
    this.onboardingCompleted = false, this.pendingSyncCount = 0,
    this.isSyncing = false, this.syncError,
  });

  final String scope, currency, weekStartDay;
  final List<LedgerAccount> accounts;
  final List<JournalEntry> entries;
  final List<BudgetLimit> budgets;
  final List<RecurringPlan> subscriptions;
  final Map<String, MonthlyRollup> rollups;
  final int monthStartDay, pendingSyncCount;
  final bool onboardingCompleted, isSyncing;
  final String? syncError;

  ({int availableMinor, int receivablesMinor, int payablesMinor, int netWorthMinor})
      get summary => AccountingEngine.computeSummary(accounts: accounts, baseCurrency: currency);

  MonthlyRollup rollupForCycle(DateTime start, DateTime end) =>
      AnalyticsEngine.computeMonthlyRollup(entries, start, end);

  ({int incomeMinor, int expenseMinor, Map<String, int> byCategoryMinor, List<int> dailyExpenseMinor})
      weeklySummary(DateTime weekStart) => AnalyticsEngine.computeWeeklySummary(entries, weekStart);

  LedgerViewState copyWith({
    String? scope, List<LedgerAccount>? accounts, List<JournalEntry>? entries,
    List<BudgetLimit>? budgets, List<RecurringPlan>? subscriptions,
    Map<String, MonthlyRollup>? rollups, String? currency, int? monthStartDay,
    String? weekStartDay, bool? onboardingCompleted, int? pendingSyncCount,
    bool? isSyncing, String? syncError, bool clearError = false,
  }) => LedgerViewState(
        scope: scope ?? this.scope, accounts: accounts ?? this.accounts,
        entries: entries ?? this.entries, budgets: budgets ?? this.budgets,
        subscriptions: subscriptions ?? this.subscriptions, rollups: rollups ?? this.rollups,
        currency: currency ?? this.currency, monthStartDay: monthStartDay ?? this.monthStartDay,
        weekStartDay: weekStartDay ?? this.weekStartDay,
        onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
        pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
        isSyncing: isSyncing ?? this.isSyncing,
        syncError: clearError ? null : (syncError ?? this.syncError),
      );
}

/// Immutable snapshot of people tabs, local groups, and live shared streams.
class PeopleState {
  const PeopleState({
    this.scope = 'offline', this.contacts = const [], this.groups = const [],
    this.tabEntries = const [], this.groupEntries = const [],
    this.sharedTabs = const [], this.sharedGroups = const [],
    this.sharedEntriesByKey = const {}, this.lastError,
  });

  final String scope;
  final List<Counterparty> contacts;
  final List<SharedGroup> groups;
  final List<JournalEntry> tabEntries, groupEntries;
  final List<SharedRecord> sharedTabs, sharedGroups;
  final Map<String, List<JournalEntry>> sharedEntriesByKey;
  final String? lastError;

  PeopleState copyWith({
    String? scope, List<Counterparty>? contacts, List<SharedGroup>? groups,
    List<JournalEntry>? tabEntries, List<JournalEntry>? groupEntries,
    List<SharedRecord>? sharedTabs, List<SharedRecord>? sharedGroups,
    Map<String, List<JournalEntry>>? sharedEntriesByKey,
    String? lastError, bool clearError = false,
  }) => PeopleState(
        scope: scope ?? this.scope, contacts: contacts ?? this.contacts,
        groups: groups ?? this.groups, tabEntries: tabEntries ?? this.tabEntries,
        groupEntries: groupEntries ?? this.groupEntries,
        sharedTabs: sharedTabs ?? this.sharedTabs, sharedGroups: sharedGroups ?? this.sharedGroups,
        sharedEntriesByKey: sharedEntriesByKey ?? this.sharedEntriesByKey,
        lastError: clearError ? null : (lastError ?? this.lastError),
      );
}

/// Shared pure helpers used by modular v3 controllers.
List<T> upsertById<T>(List<T> items, T item, String Function(T) idOf) {
  final id = idOf(item), idx = items.indexWhere((x) => idOf(x) == id);
  return idx == -1 ? [...items, item] : (List<T>.from(items)..[idx] = item);
}

Map<String, int> parseIntMap(Object? raw) =>
    (raw as Map? ?? const {}).map((k, v) => MapEntry(k.toString(), (v as num).round()));

String newScopedId(String prefix) {
  final r = Random.secure();
  return '${prefix}_${List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join()}';
}

MonthlyRollup? rollupDeltaForEntry(JournalEntry entry, {DateTime? monthAnchor}) {
  var inc = 0, exp = 0;
  final cats = <String, int>{};
  for (final p in entry.postings) {
    if (p.accountClass == AccountClass.expense) {
      exp += p.baseAmountMinor;
      cats.update(entry.category, (v) => v + p.baseAmountMinor, ifAbsent: () => p.baseAmountMinor);
    } else if (p.accountClass == AccountClass.income) {
      inc += -p.baseAmountMinor;
    }
  }
  if (inc == 0 && exp == 0) return null;
  final at = (monthAnchor ?? entry.occurredAt).toUtc();
  return MonthlyRollup(
    monthKey: '${at.year.toString().padLeft(4, '0')}-${at.month.toString().padLeft(2, '0')}',
    incomeMinor: inc, expenseMinor: exp, byCategoryMinor: cats, entryCount: entry.isReversal ? -1 : 1,
  );
}

Map<String, MonthlyRollup> applyRollupDelta(Map<String, MonthlyRollup> current, MonthlyRollup delta) {
  final prev = current[delta.monthKey];
  final cats = Map<String, int>.from(prev?.byCategoryMinor ?? const {});
  for (final c in delta.byCategoryMinor.entries) {
    cats.update(c.key, (v) => v + c.value, ifAbsent: () => c.value);
  }
  return {
    ...current,
    delta.monthKey: MonthlyRollup(
      monthKey: delta.monthKey, incomeMinor: (prev?.incomeMinor ?? 0) + delta.incomeMinor,
      expenseMinor: (prev?.expenseMinor ?? 0) + delta.expenseMinor,
      byCategoryMinor: cats, entryCount: (prev?.entryCount ?? 0) + delta.entryCount,
    ),
  };
}
