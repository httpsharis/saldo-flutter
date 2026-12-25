/// Refined Home ledger screen featuring dark segmented period switcher,
/// topographic Obsidian wave balance card, dual cashflow shortcuts,
/// and elevated day-grouped transaction cards.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';
import '../account/profile_screen.dart';
import '../account/settings_screen.dart';
import '../add/quick_add_sheet.dart';

/// Home ledger view inspired by clean card-first finance architecture
/// executed in Saldo° Warm Stone, Obsidian, and Emerald tokens.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({
    super.key,
    this.onOpenSplits,
    this.onOpenScan,
    this.onOpenTransfer,
  });

  final VoidCallback? onOpenSplits;
  final VoidCallback? onOpenScan;
  final VoidCallback? onOpenTransfer;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _searchExpanded = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String _dayBadgeText(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    if (day == today) return 'TDY';
    if (day == yesterday) return 'YST';
    return DateFormat('EEE').format(day).toUpperCase();
  }

  String _dayDateLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    if (day == today) return 'Today';
    if (day == yesterday) return 'Yesterday';
    return DateFormat('MMM d, y').format(day);
  }

  List<({DateTime day, List<LedgerEntry> items})> _groupByDate(
    List<LedgerEntry> entries,
  ) {
    final sorted = [...entries]
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final groups = <DateTime, List<LedgerEntry>>{};
    for (final entry in sorted) {
      final ts = entry.timestamp;
      final day = DateTime(ts.year, ts.month, ts.day);
      groups.putIfAbsent(day, () => <LedgerEntry>[]).add(entry);
    }
    return groups.entries
        .map((e) => (day: e.key, items: e.value))
        .toList();
  }

  double _groupNetTotal(List<LedgerEntry> items) {
    var net = 0.0;
    for (final e in items) {
      if (e.type == EntryType.expense) {
        net -= e.amount;
      } else if (e.type == EntryType.income) {
        net += e.amount;
      }
    }
    return net;
  }

  @override
  Widget build(BuildContext context) {
    final auth = SaldoScope.authOf(context);
    final ledger = SaldoScope.ledgerOf(context);
    final state = ledger.state;

    Account? selectedAccount;
    if (state.accountFilterId != null) {
      for (final account in state.accounts) {
        if (account.id == state.accountFilterId) {
          selectedAccount = account;
          break;
        }
      }
    }

    final displayName =
        auth.state.userName.isEmpty ? 'Haris' : auth.state.userName;
    final displayBalance = selectedAccount?.balance ?? state.totalBalance;
    final filteredEntries = state.filteredEntries;
    final dateGroups = _groupByDate(filteredEntries);
    final hasActiveFilter = state.accountFilterId != null ||
        state.searchQuery.trim().isNotEmpty ||
        state.dateRange != DateFilterRange.all;

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          physics: SaldoTheme.smoothScrollPhysics,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 108),
          child: SaldoResponsiveFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Editorial Greeting + Search + Profile Pill
                Row(
                  children: [
                    const SaldoLogoMark(size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _greeting(),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: SaldoColors.muted,
                            ),
                          ),
                          Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.7,
                              height: 1.08,
                              color: SaldoColors.obsidian,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip:
                          _searchExpanded ? 'Close search' : 'Search entries',
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      onPressed: () {
                        setState(() {
                          _searchExpanded = !_searchExpanded;
                          if (!_searchExpanded) {
                            _searchController.clear();
                            ledger.setSearchQuery('');
                          }
                        });
                      },
                      icon: Icon(
                        _searchExpanded
                            ? Icons.close_rounded
                            : Icons.search_rounded,
                        size: 21,
                        color: SaldoColors.obsidian,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Semantics(
                      label: 'Open profile',
                      button: true,
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ProfileScreen(),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: SaldoColors.obsidian,
                            shape: BoxShape.circle,
                            border: Border.all(color: SaldoColors.hairline),
                          ),
                          child: Text(
                            avatarInitials(displayName),
                            style: SaldoTheme.numericStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: SaldoColors.paper,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_searchExpanded) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchController,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: ledger.setSearchQuery,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search merchant, category, or note...',
                      hintStyle: const TextStyle(
                        fontSize: 13,
                        color: SaldoColors.muted,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: SaldoColors.muted,
                      ),
                      suffixIcon: state.searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                ledger.setSearchQuery('');
                              },
                              icon: const Icon(
                                Icons.clear_rounded,
                                size: 18,
                                color: SaldoColors.muted,
                              ),
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // 2. Dark Segmented Period Switcher Bar
                _PeriodSegmentedTrack(
                  current: state.dateRange,
                  onSelected: ledger.setDateRange,
                ),
                const SizedBox(height: 12),

                // 3. Obsidian Topographic Wave Hero Card
                _SaldoWaveHeroCard(
                  balance: displayBalance,
                  currencySymbol: state.currencySymbol,
                  subtitle: selectedAccount?.name ?? 'Total balance',
                  monthlyBudget: state.monthlyBudgetLimit,
                  monthlySpent: state.monthlySpent,
                ),
                const SizedBox(height: 12),

                // 4. Compact Cashflow Quick-Log Pair
                Row(
                  children: [
                    Expanded(
                      child: _CashFlowStatCard(
                        label: 'Income',
                        amount: state.monthInflow,
                        currencySymbol: state.currencySymbol,
                        isIncome: true,
                        onTap: () => showQuickAddSheet(
                          context,
                          initialType: EntryType.income,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _CashFlowStatCard(
                        label: 'Expenses',
                        amount: state.monthOutflow,
                        currencySymbol: state.currencySymbol,
                        isIncome: false,
                        onTap: () => showQuickAddSheet(
                          context,
                          initialType: EntryType.expense,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 5. Wallet Chips Strip
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: SaldoTheme.smoothScrollPhysics,
                  child: Row(
                    children: [
                      _WalletFilterPill(
                        label: 'All wallets',
                        selected: state.accountFilterId == null,
                        dotColor: SaldoColors.emerald,
                        onTap: () => ledger.setAccountFilter(null),
                      ),
                      for (var i = 0; i < state.accounts.length; i++) ...[
                        const SizedBox(width: 8),
                        _WalletFilterPill(
                          label:
                              '${state.accounts[i].name} · ${formatCompactCurrency(state.accounts[i].balance, symbol: state.currencySymbol)}',
                          selected:
                              state.accountFilterId == state.accounts[i].id,
                          dotColor: SaldoColors.walletColorFor(
                            state.accounts[i].colorValue,
                            i,
                          ),
                          excluded: !state.accounts[i].includeInTotal,
                          onTap: () => ledger.setAccountFilter(
                            state.accountFilterId == state.accounts[i].id
                                ? null
                                : state.accounts[i].id,
                          ),
                          onLongPress: () => showAccountEditorDialog(
                            context,
                            existing: state.accounts[i],
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      _AddAccountChip(
                        onTap: () => showAccountEditorDialog(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // 6. Quick Actions Row (Split, Scan, Transfer)
                Row(
                  children: [
                    Expanded(
                      child: _QuickActionPill(
                        icon: Icons.call_split_rounded,
                        label: 'Split',
                        onTap: widget.onOpenSplits ?? () {},
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _QuickActionPill(
                        icon: Icons.document_scanner_outlined,
                        label: 'Scan',
                        highlight: true,
                        onTap: widget.onOpenScan ??
                            () => showQuickAddSheet(
                                  context,
                                  openAiScanner: true,
                                ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _QuickActionPill(
                        icon: Icons.swap_horiz_rounded,
                        label: 'Transfer',
                        onTap: widget.onOpenTransfer ??
                            () => showQuickAddSheet(
                                  context,
                                  initialType: EntryType.transfer,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // 7. Day-Grouped Elevated Transaction Cards
                if (dateGroups.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 26,
                    ),
                    decoration: ShapeDecoration(
                      color: SaldoColors.paper,
                      shape: SaldoTheme.squircle(
                        20,
                        const BorderSide(color: SaldoColors.hairline),
                      ),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'No transactions yet — tap + to add your first one',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: SaldoColors.muted,
                          ),
                        ),
                        if (hasActiveFilter) ...[
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () {
                              _searchController.clear();
                              ledger.clearFilters();
                            },
                            style: TextButton.styleFrom(
                              minimumSize: const Size(44, 44),
                              foregroundColor: SaldoColors.obsidian,
                            ),
                            child: const Text('Clear filters'),
                          ),
                        ],
                      ],
                    ),
                  )
                else
                  for (var g = 0; g < dateGroups.length; g++) ...[
                    if (g > 0) const SizedBox(height: 14),
                    _DaySectionHeader(
                      badge: _dayBadgeText(dateGroups[g].day),
                      dateLabel: _dayDateLabel(dateGroups[g].day),
                      dayNet: _groupNetTotal(dateGroups[g].items),
                      currencySymbol: state.currencySymbol,
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < dateGroups[g].items.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _TransactionCard(
                        entry: dateGroups[g].items[i],
                        accounts: state.accounts,
                        currencySymbol: state.currencySymbol,
                        onTap: () => showQuickAddSheet(
                          context,
                          existingEntry: dateGroups[g].items[i],
                        ),
                      ),
                    ],
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PeriodSegmentedTrack extends StatelessWidget {
  const _PeriodSegmentedTrack({
    required this.current,
    required this.onSelected,
  });

  final DateFilterRange current;
  final ValueChanged<DateFilterRange> onSelected;

  @override
  Widget build(BuildContext context) {
    const items = <(DateFilterRange, String)>[
      (DateFilterRange.all, 'All'),
      (DateFilterRange.today, 'Today'),
      (DateFilterRange.thisWeek, 'Week'),
      (DateFilterRange.thisMonth, 'Month'),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: SaldoColors.obsidian,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: items.map((item) {
          final selected = current == item.$1;
          return Expanded(
            child: Semantics(
              button: true,
              selected: selected,
              label: 'Filter ${item.$2}',
              excludeSemantics: true,
              child: InkWell(
                onTap: () => onSelected(item.$1),
                borderRadius: BorderRadius.circular(999),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  constraints: const BoxConstraints(minHeight: 40),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? SaldoColors.emerald : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    item.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? SaldoColors.obsidian
                          : SaldoColors.whisper,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _SaldoWaveHeroCard extends StatefulWidget {
  const _SaldoWaveHeroCard({
    required this.balance,
    required this.currencySymbol,
    required this.subtitle,
    required this.monthlyBudget,
    required this.monthlySpent,
  });

  final double balance;
  final String currencySymbol;
  final String subtitle;
  final double monthlyBudget;
  final double monthlySpent;

  @override
  State<_SaldoWaveHeroCard> createState() => _SaldoWaveHeroCardState();
}

class _SaldoWaveHeroCardState extends State<_SaldoWaveHeroCard> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: ShapeDecoration(
          gradient: SaldoTheme.vaultGradient,
          shape: SaldoTheme.squircle(
            24,
            const BorderSide(color: SaldoColors.obsidianEdge),
          ),
        ),
        child: CustomPaint(
          painter: const _HeroWavePainter(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: SaldoColors.emerald,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SaldoColors.whisper,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Semantics(
                      button: true,
                      label: _hidden ? 'Show balance' : 'Hide balance',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () => setState(() => _hidden = !_hidden),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: SaldoColors.obsidianSurface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: SaldoColors.paper.withValues(alpha: 0.10),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _hidden
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 14,
                                color: SaldoColors.whisper,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _hidden ? 'Show' : 'Hide',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: SaldoColors.paper,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _hidden
                      ? Align(
                          key: const ValueKey('masked'),
                          alignment: Alignment.centerLeft,
                          child: Semantics(
                            label: 'Balance hidden',
                            excludeSemantics: true,
                            child: Text(
                              '${widget.currencySymbol} ••••••',
                              style: SaldoTheme.numericStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                color: SaldoColors.paper,
                              ),
                            ),
                          ),
                        )
                      : Align(
                          key: const ValueKey('visible'),
                          alignment: Alignment.centerLeft,
                          child: AnimatedBalanceText(
                            amount: widget.balance,
                            symbol: widget.currencySymbol,
                            wholeColor: SaldoColors.paper,
                            decimalColor: SaldoColors.whisper,
                            style: SaldoTheme.numericStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1.3,
                            ),
                          ),
                        ),
                ),
                if (widget.monthlyBudget > 0) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(
                        Icons.track_changes_rounded,
                        size: 14,
                        color: SaldoColors.emerald,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Monthly budget ${formatCompactCurrency(widget.monthlyBudget, symbol: widget.currencySymbol)} · Spent ${formatCompactCurrency(widget.monthlySpent, symbol: widget.currencySymbol)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: SaldoColors.whisper,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroWavePainter extends CustomPainter {
  const _HeroWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final wavePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = SaldoColors.emerald.withValues(alpha: 0.14);

    for (var i = 0; i < 4; i++) {
      final offset = i * 16.0;
      final path = Path()
        ..moveTo(size.width * 0.28, size.height + offset)
        ..cubicTo(
          size.width * 0.48,
          size.height * 0.45 + offset,
          size.width * 0.72,
          size.height * 0.78 - offset,
          size.width + 12,
          size.height * 0.12 + offset,
        );
      canvas.drawPath(path, wavePaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DaySectionHeader extends StatelessWidget {
  const _DaySectionHeader({
    required this.badge,
    required this.dateLabel,
    required this.dayNet,
    required this.currencySymbol,
  });

  final String badge;
  final String dateLabel;
  final double dayNet;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final totalText = dayNet == 0
        ? ''
        : formatCompactCurrency(
            dayNet,
            symbol: currencySymbol,
            signed: true,
          );

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: SaldoColors.obsidian,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            badge,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: SaldoColors.paper,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            dateLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: SaldoColors.muted,
            ),
          ),
        ),
        if (totalText.isNotEmpty)
          Text(
            totalText,
            style: SaldoTheme.numericStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: dayNet > 0 ? SaldoColors.emeraldInk : SaldoColors.muted,
            ),
          ),
      ],
    );
  }
}

class _TransactionCard extends StatelessWidget {
  const _TransactionCard({
    required this.entry,
    required this.accounts,
    required this.currencySymbol,
    required this.onTap,
  });

  final LedgerEntry entry;
  final List<Account> accounts;
  final String currencySymbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accountName = accounts
        .firstWhere(
          (a) => a.id == entry.accountId,
          orElse: () => Account(
            id: entry.accountId,
            name: entry.accountId,
            kind: '',
            balance: 0,
          ),
        )
        .name;

    final iconData = switch (entry.type) {
      EntryType.income => Icons.south_west_rounded,
      EntryType.transfer => Icons.swap_horiz_rounded,
      EntryType.expense => _categoryIcon(entry.category),
    };

    final catStyle = SaldoColors.categoryStyle(entry.category);
    final squircleColor = switch (entry.type) {
      EntryType.income => SaldoColors.emeraldSoft,
      EntryType.transfer => SaldoColors.indigoSoft,
      EntryType.expense => entry.isSplit ? SaldoColors.goldSoft : catStyle.bg,
    };
    final iconColor = switch (entry.type) {
      EntryType.income => SaldoColors.emeraldInk,
      EntryType.transfer => SaldoColors.indigoInk,
      EntryType.expense => entry.isSplit ? SaldoColors.goldInk : catStyle.ink,
    };

    final amountText = entry.type == EntryType.transfer
        ? formatCompactCurrency(entry.amount, symbol: currencySymbol)
        : formatCompactCurrency(
            entry.signedAmount,
            symbol: currencySymbol,
            signed: true,
          );

    final amountColor = switch (entry.type) {
      EntryType.income => SaldoColors.emeraldInk,
      EntryType.transfer => SaldoColors.muted,
      EntryType.expense => SaldoColors.obsidian,
    };

    final noteText = (entry.note ?? '').trim();
    final metaLine = entry.isSplit
        ? '$accountName | ${entry.category} | Split ${entry.splitWays}x'
        : '$accountName | ${entry.category}';

    return Semantics(
      button: true,
      excludeSemantics: true,
      label:
          '${entry.title}, ${entry.category}, $accountName, $amountText. Tap to edit',
      child: Material(
        color: SaldoColors.paper,
        shape: SaldoTheme.squircle(
          20,
          const BorderSide(color: SaldoColors.hairline),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: squircleColor,
                      shape: SaldoTheme.squircle(14),
                    ),
                    child: Icon(iconData, size: 20, color: iconColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                entry.title,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: SaldoColors.obsidian,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              amountText,
                              style: SaldoTheme.numericStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: amountColor,
                              ),
                            ),
                          ],
                        ),
                        if (noteText.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            noteText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: SaldoColors.obsidian,
                            ),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          metaLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: entry.isSplit
                                ? SaldoColors.goldInk
                                : SaldoColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static IconData _categoryIcon(String category) {
    return switch (category.toLowerCase()) {
      'food & dining' || 'dining out' || 'dining' => Icons.local_cafe_outlined,
      'groceries' => Icons.shopping_bag_outlined,
      'transport' => Icons.directions_car_outlined,
      'bills' || 'utilities' => Icons.bolt_outlined,
      'shopping' => Icons.shopping_cart_outlined,
      'mobile package' => Icons.sim_card_outlined,
      'internet & wi-fi' => Icons.wifi_rounded,
      'streaming' => Icons.live_tv_rounded,
      'settlement' => Icons.handshake_outlined,
      _ => Icons.receipt_outlined,
    };
  }
}

class _QuickActionPill extends StatelessWidget {
  const _QuickActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: TactileScaleTap(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: highlight ? SaldoColors.emeraldSoft : SaldoColors.paper,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: highlight
                  ? SaldoColors.emerald.withValues(alpha: 0.45)
                  : SaldoColors.hairline,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color: highlight
                    ? SaldoColors.emeraldInk
                    : SaldoColors.obsidian,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: highlight
                        ? SaldoColors.emeraldInk
                        : SaldoColors.obsidian,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CashFlowStatCard extends StatelessWidget {
  const _CashFlowStatCard({
    required this.label,
    required this.amount,
    required this.currencySymbol,
    required this.isIncome,
    required this.onTap,
  });

  final String label;
  final double amount;
  final String currencySymbol;
  final bool isIncome;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final decoration = isIncome
        ? ShapeDecoration(
            color: SaldoColors.emeraldInk,
            shape: SaldoTheme.squircle(20),
          )
        : ShapeDecoration(
            color: SaldoColors.paper,
            shape: SaldoTheme.squircle(
              20,
              const BorderSide(color: SaldoColors.hairline),
            ),
          );

    return Semantics(
      button: true,
      label: 'Log $label',
      excludeSemantics: true,
      child: TactileScaleTap(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: decoration,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color:
                            isIncome ? SaldoColors.paper : SaldoColors.muted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: isIncome
                          ? SaldoColors.paper.withValues(alpha: 0.20)
                          : SaldoColors.coralSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isIncome
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      size: 13,
                      color: isIncome ? SaldoColors.paper : SaldoColors.coralInk,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                formatCompactCurrency(amount, symbol: currencySymbol),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SaldoTheme.numericStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: isIncome ? SaldoColors.paper : SaldoColors.obsidian,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletFilterPill extends StatelessWidget {
  const _WalletFilterPill({
    required this.label,
    required this.selected,
    required this.dotColor,
    required this.onTap,
    this.excluded = false,
    this.onLongPress,
  });

  final String label;
  final bool selected;
  final Color dotColor;
  final bool excluded;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Filter account $label',
      excludeSemantics: true,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: TactileScaleTap(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? SaldoColors.obsidian : SaldoColors.paper,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected ? SaldoColors.obsidian : SaldoColors.hairline,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: SaldoTheme.numericStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? SaldoColors.paper : SaldoColors.obsidian,
                  ),
                ),
                if (excluded) ...[
                  const SizedBox(width: 6),
                  Text(
                    'EXCL',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: selected ? SaldoColors.whisper : SaldoColors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddAccountChip extends StatelessWidget {
  const _AddAccountChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Add account',
      excludeSemantics: true,
      child: TactileScaleTap(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: SaldoColors.well,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: SaldoColors.hairline),
          ),
          child: const Text(
            '+ Wallet',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: SaldoColors.obsidian,
            ),
          ),
        ),
      ),
    );
  }
}
