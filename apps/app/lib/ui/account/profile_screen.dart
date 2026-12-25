/// Profile & Personal Analytics hub featuring the Obsidian account card
/// (with integrated Settings button) and live Weekly/Monthly stats underneath.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';
import '../auth/auth_screen.dart';
import '../plan/dot_matrix_chart.dart';
import 'settings_screen.dart';
import 'subscriptions_screen.dart';

/// Computes compact 1–2 letter avatar initials, preserving `MH` for Haris/Demo.
String avatarInitials(String rawName) {
  final cleaned = rawName.replaceAll('(Demo)', '').trim();
  if (cleaned.isEmpty || cleaned.toLowerCase() == 'haris') {
    return 'MH';
  }
  final parts = cleaned.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.length == 1) {
    return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
  }
  return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
}

enum _AnalyticsPeriod { monthly, weekly }

/// Dedicated Profile & Monthly/Weekly Analytics hub opened from the Home avatar.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final TextEditingController _nameController = TextEditingController();
  bool _syncedInitial = false;
  bool _editingName = false;
  String? _nameError;
  _AnalyticsPeriod _period = _AnalyticsPeriod.monthly;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_syncedInitial) return;
    _syncedInitial = true;
    final auth = SaldoScope.authOf(context);
    _nameController.text = auth.state.userName;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  String _authBadgeLabel(AuthState state) {
    if (state.isDemo) return 'Signed in with Demo';
    if (state.userId == 'offline') return 'Guest on this device';
    return switch (state.lastUsedMethod) {
      AuthMethod.google => 'Signed in with Google',
      AuthMethod.magicLink => 'Signed in with Magic Link',
      AuthMethod.password || null => 'Signed in with Password',
    };
  }

  Future<void> _saveName(AuthController auth) async {
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _nameError = 'Display name cannot be empty.');
      return;
    }
    setState(() {
      _nameError = null;
      _editingName = false;
    });
    await auth.updateDisplayName(trimmed);
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Display name updated')),
    );
  }

  List<String> _weekDayLabels(String weekStartDay) {
    return switch (weekStartDay) {
      'Sunday' => const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
      'Saturday' => const ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
      _ => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    };
  }

  @override
  Widget build(BuildContext context) {
    final auth = SaldoScope.authOf(context);
    final ledger = SaldoScope.ledgerOf(context);
    final authState = auth.state;
    final state = ledger.state;
    final symbol = state.currencySymbol;
    final isGuest = authState.userId == 'offline';
    final displayName =
        authState.userName.isEmpty ? 'Haris' : authState.userName;
    final email = authState.email.isEmpty ? 'guest@saldo.local' : authState.email;

    final isMonthly = _period == _AnalyticsPeriod.monthly;
    final periodExpense = isMonthly ? state.cycleExpense : state.weekExpense;
    final periodIncome = isMonthly ? state.cycleIncome : state.weekIncome;
    final periodNet = periodIncome - periodExpense;
    final categoryMap =
        isMonthly ? state.cycleSpendByCategory : state.weekSpendByCategory;
    final weekly = state.weeklySpend;
    final avgDaily = weekly.isEmpty
        ? 0.0
        : weekly.fold<double>(0.0, (sum, v) => sum + v) / weekly.length;

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      appBar: AppBar(
        title: const Text('Profile & Stats'),
        actions: [
          IconButton(
            tooltip: 'App Settings',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(),
                ),
              );
            },
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: SaldoTheme.smoothScrollPhysics,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: SaldoResponsiveFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            // 1. Personal Details & Settings Profile Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: ShapeDecoration(
                color: SaldoColors.obsidian,
                shape: SaldoTheme.squircle(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: const BoxDecoration(
                          color: SaldoColors.emerald,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          avatarInitials(displayName),
                          style: SaldoTheme.numericStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: SaldoColors.obsidian,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                color: SaldoColors.paper,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              email,
                              style: const TextStyle(
                                color: SaldoColors.whisper,
                                fontSize: 12,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: _editingName ? 'Close edit' : 'Edit name',
                        onPressed: () =>
                            setState(() => _editingName = !_editingName),
                        icon: Icon(
                          _editingName
                              ? Icons.close_rounded
                              : Icons.edit_outlined,
                          size: 18,
                          color: SaldoColors.whisper,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Settings',
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const SettingsScreen(),
                            ),
                          );
                        },
                        icon: const Icon(
                          Icons.tune_rounded,
                          size: 19,
                          color: SaldoColors.paper,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _ObsidianBadgePill(
                        dotColor: SaldoColors.emerald,
                        label: _authBadgeLabel(authState),
                      ),
                      if (isGuest)
                        const _ObsidianBadgePill(
                          dotColor: SaldoColors.gold,
                          label: 'Local offline mode',
                        )
                      else if (!authState.isDemo)
                        _ObsidianBadgePill(
                          dotColor: ledger.pendingSyncCount > 0
                              ? SaldoColors.gold
                              : SaldoColors.emerald,
                          label: ledger.pendingSyncCount > 0
                              ? '${ledger.pendingSyncCount} queued sync'
                              : 'Cloud synced',
                        ),
                    ],
                  ),
                  if (_editingName) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _nameController,
                            textCapitalization: TextCapitalization.words,
                            style: const TextStyle(
                              color: SaldoColors.paper,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                            onChanged: (_) {
                              if (_nameError != null) {
                                setState(() => _nameError = null);
                              }
                            },
                            onSubmitted: (_) => _saveName(auth),
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: SaldoColors.obsidianSurface,
                              hintText: 'Your name',
                              hintStyle: const TextStyle(
                                color: SaldoColors.whisper,
                                fontSize: 13,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color:
                                      SaldoColors.paper.withValues(alpha: 0.14),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () => _saveName(auth),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: SaldoColors.emerald,
                            foregroundColor: SaldoColors.obsidian,
                            minimumSize: const Size(84, 44),
                            shape: const StadiumBorder(),
                          ),
                          child: const Text(
                            'Save',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_nameError != null) ...[
                      const SizedBox(height: 6),
                      Semantics(
                        container: true,
                        liveRegion: true,
                        child: Text(
                          _nameError!,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: SaldoColors.coral,
                          ),
                        ),
                      ),
                    ],
                  ],
                  if (isGuest) ...[
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AuthScreen(),
                          ),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SaldoColors.emerald,
                        foregroundColor: SaldoColors.obsidian,
                        minimumSize: const Size(double.infinity, 44),
                        shape: const StadiumBorder(),
                        elevation: 0,
                      ),
                      child: const Text(
                        'Link Account to Back Up & Sync',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ] else if (!authState.isDemo &&
                      ledger.pendingSyncCount > 0) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: ledger.isSyncing
                          ? null
                          : () async {
                              final left = await ledger.flushPendingSync();
                              if (!context.mounted) return;
                              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    left == 0
                                        ? 'All queued changes synced'
                                        : '$left change(s) waiting for network',
                                  ),
                                ),
                              );
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SaldoColors.paper,
                        side: BorderSide(
                          color: SaldoColors.paper.withValues(alpha: 0.25),
                        ),
                        minimumSize: const Size(double.infinity, 40),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.sync_rounded, size: 16),
                      label: Text(
                        ledger.isSyncing ? 'Syncing...' : 'Sync pending edits',
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 20),

            // 2. Analytics Header + Monthly / Weekly Switcher
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Analytics',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: SaldoColors.paper,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: SaldoColors.hairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _PeriodChip(
                        label: 'Monthly',
                        selected: isMonthly,
                        onTap: () => setState(
                          () => _period = _AnalyticsPeriod.monthly,
                        ),
                      ),
                      _PeriodChip(
                        label: 'Weekly',
                        selected: !isMonthly,
                        onTap: () => setState(
                          () => _period = _AnalyticsPeriod.weekly,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // 3. Period Summary Card (Income, Spent, Net)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: ShapeDecoration(
                color: SaldoColors.paper,
                shape: SaldoTheme.squircle(
                  20,
                  const BorderSide(color: SaldoColors.hairline),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          isMonthly ? 'This month spending' : 'This week spending',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: SaldoColors.muted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          isMonthly
                              ? 'Day ${state.monthStartDay} cycle'
                              : '${state.weekStartDay} week',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: SaldoColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatCompactCurrency(periodExpense, symbol: symbol),
                    style: SaldoTheme.numericStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.9,
                      color: SaldoColors.obsidian,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _MiniStatTile(
                          label: 'Income',
                          value: formatCompactCurrency(
                            periodIncome,
                            symbol: symbol,
                          ),
                          valueColor: SaldoColors.emeraldInk,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MiniStatTile(
                          label: isMonthly ? 'Net saved' : 'Avg / day',
                          value: formatCompactCurrency(
                            isMonthly ? periodNet : avgDaily,
                            symbol: symbol,
                          ),
                          valueColor: isMonthly && periodNet < 0
                              ? SaldoColors.coralInk
                              : SaldoColors.obsidian,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MiniStatTile(
                          label: 'Main balance',
                          value: formatCompactCurrency(
                            state.totalBalance,
                            symbol: symbol,
                          ),
                          valueColor: SaldoColors.obsidian,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            if (!isMonthly) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: ShapeDecoration(
                  color: SaldoColors.paper,
                  shape: SaldoTheme.squircle(
                    20,
                    const BorderSide(color: SaldoColors.hairline),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            '7-day spend velocity',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: SaldoColors.obsidian,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '${formatCompactCurrency(avgDaily, symbol: symbol)} avg',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: SaldoColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DotMatrixChart(
                      values: weekly,
                      labels: _weekDayLabels(state.weekStartDay),
                      symbol: symbol,
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 12),

            // 4. Category Spend Breakdown
            Container(
              padding: const EdgeInsets.all(16),
              decoration: ShapeDecoration(
                color: SaldoColors.paper,
                shape: SaldoTheme.squircle(
                  20,
                  const BorderSide(color: SaldoColors.hairline),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isMonthly ? 'Monthly spend by category' : 'Weekly spend by category',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: SaldoColors.obsidian,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (categoryMap.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'No expenses logged in this period yet.',
                        style: TextStyle(fontSize: 13, color: SaldoColors.muted),
                      ),
                    )
                  else
                    for (final entry in categoryMap.entries.take(5)) ...[
                      _CategorySpendBar(
                        category: entry.key,
                        amount: entry.value,
                        total: periodExpense <= 0 ? 1 : periodExpense,
                        symbol: symbol,
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 5. Packages, Wallets & Splits Account Overview
            Container(
              padding: const EdgeInsets.all(16),
              decoration: ShapeDecoration(
                color: SaldoColors.paper,
                shape: SaldoTheme.squircle(
                  20,
                  const BorderSide(color: SaldoColors.hairline),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Account details & recurring',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: SaldoColors.obsidian,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const SubscriptionsScreen(),
                            ),
                          );
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: SaldoColors.emeraldInk,
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text(
                          'Packages →',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _SummaryDetailRow(
                    label: 'Wallets (${state.accounts.length})',
                    value: formatCompactCurrency(
                      state.totalBalance,
                      symbol: symbol,
                    ),
                  ),
                  const Divider(height: 14),
                  _SummaryDetailRow(
                    label: 'Packages & subscriptions (${state.subscriptions.length})',
                    value:
                        '${formatCompactCurrency(state.monthlySubscriptionsTotal, symbol: symbol)}/mo',
                  ),
                  const Divider(height: 14),
                  _SummaryDetailRow(
                    label: 'Budget caps (${state.budgets.length})',
                    value: formatCompactCurrency(
                      state.monthlyBudgetLimit,
                      symbol: symbol,
                    ),
                  ),
                  const Divider(height: 14),
                  _SummaryDetailRow(
                    label: 'Net splits position',
                    value: state.netOwed >= 0
                        ? '+${formatCompactCurrency(state.netOwed, symbol: symbol)} owed to you'
                        : '-${formatCompactCurrency(state.netOwed.abs(), symbol: symbol)} you owe',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 6. Export Backup & Sign Out
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final json = ledger.exportJsonBackup();
                      await Clipboard.setData(ClipboardData(text: json));
                      if (!context.mounted) return;
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text('Full JSON backup copied to clipboard'),
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      backgroundColor: SaldoColors.paper,
                      foregroundColor: SaldoColors.obsidian,
                      side: const BorderSide(color: SaldoColors.hairline),
                      minimumSize: const Size(0, 48),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                    label: const Text(
                      'Export JSON',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      await auth.signOut();
                      if (!context.mounted) return;
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    },
                    style: OutlinedButton.styleFrom(
                      backgroundColor: SaldoColors.coralSoft,
                      foregroundColor: SaldoColors.coralInk,
                      side: BorderSide(
                        color: SaldoColors.coral.withValues(alpha: 0.35),
                      ),
                      minimumSize: const Size(0, 48),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Sign Out',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
            ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ObsidianBadgePill extends StatelessWidget {
  const _ObsidianBadgePill({required this.dotColor, required this.label});

  final Color dotColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: SaldoColors.obsidianSurface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: SaldoColors.paper.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: SaldoColors.paper,
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$label stats view',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? SaldoColors.obsidian : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? SaldoColors.paper : SaldoColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniStatTile extends StatelessWidget {
  const _MiniStatTile({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: SaldoColors.stone,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: SaldoColors.muted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: SaldoTheme.numericStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategorySpendBar extends StatelessWidget {
  const _CategorySpendBar({
    required this.category,
    required this.amount,
    required this.total,
    required this.symbol,
  });

  final String category;
  final double amount;
  final double total;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final share = (amount / total).clamp(0.0, 1.0);
    final pct = (share * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                category,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: SaldoColors.obsidian,
                ),
              ),
            ),
            Text(
              '$pct% · ${formatCompactCurrency(amount, symbol: symbol)}',
              style: SaldoTheme.numericStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: SaldoColors.obsidian,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: share,
            minHeight: 5,
            backgroundColor: SaldoColors.well,
            valueColor: const AlwaysStoppedAnimation<Color>(SaldoColors.emerald),
          ),
        ),
      ],
    );
  }
}

class _SummaryDetailRow extends StatelessWidget {
  const _SummaryDetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: SaldoColors.muted,
            ),
          ),
        ),
        Text(
          value,
          style: SaldoTheme.numericStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: SaldoColors.obsidian,
          ),
        ),
      ],
    );
  }
}
