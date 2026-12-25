/// Minimized, hardware-minimalist Settings hub for Preferences, Wallets &
/// Packages, compulsory Notifications, and portable Data backups.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/services/notification_service.dart';
import '../../data/state/ledger_notifier.dart';
import '../onboarding/onboarding_screen.dart';
import 'subscriptions_screen.dart';

/// Opens a compact Add or Edit Account dialog wired to [LedgerController].
Future<void> showAccountEditorDialog(
  BuildContext context, {
  Account? existing,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _AccountEditorDialog(existing: existing),
  );
}

/// Compact Settings page accessible from the [ProfileScreen] header.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _openCurrencySheet(
    BuildContext context,
    LedgerController ledger,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: SaldoColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final current = ledger.state.currencySymbol;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Choose currency',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: kSupportedCurrencies.map((item) {
                        final selected = current == item.symbol;
                        return ChoiceChip(
                          label: Text('${item.symbol} · ${item.code}'),
                          selected: selected,
                          selectedColor: SaldoColors.obsidian,
                          backgroundColor: SaldoColors.stone,
                          labelStyle: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? SaldoColors.paper
                                : SaldoColors.obsidian,
                          ),
                          onSelected: (_) {
                            ledger.setCurrencySymbol(item.symbol);
                            Navigator.of(ctx).pop();
                          },
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openCycleSheet(
    BuildContext context,
    LedgerController ledger,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: SaldoColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final state = ledger.state;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Billing & calendar cycle',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Month starts on day',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: state.monthStartDay > 1
                            ? () {
                                ledger.setCycleSettings(
                                  monthStartDay: state.monthStartDay - 1,
                                );
                                setSheetState(() {});
                              }
                            : null,
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                      ),
                      Text(
                        '${state.monthStartDay}',
                        style: SaldoTheme.numericStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        onPressed: state.monthStartDay < 28
                            ? () {
                                ledger.setCycleSettings(
                                  monthStartDay: state.monthStartDay + 1,
                                );
                                setSheetState(() {});
                              }
                            : null,
                        icon: const Icon(Icons.add_circle_outline, size: 20),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Week starts',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      for (final day in ['Monday', 'Sunday', 'Saturday'])
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            label: Text(day.substring(0, 3)),
                            selected: state.weekStartDay == day,
                            selectedColor: SaldoColors.obsidian,
                            backgroundColor: SaldoColors.stone,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: state.weekStartDay == day
                                  ? SaldoColors.paper
                                  : SaldoColors.obsidian,
                            ),
                            onSelected: (_) {
                              ledger.setCycleSettings(weekStartDay: day);
                              setSheetState(() {});
                            },
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      ledger.reopenOnboarding();
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 44),
                      foregroundColor: SaldoColors.obsidian,
                      side: const BorderSide(color: SaldoColors.hairline),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 17),
                    label: const Text('Re-run setup wizard'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openWalletsSheet(
    BuildContext context,
    LedgerController ledger,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: SaldoColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final state = ledger.state;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Wallets & Accounts',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        showAccountEditorDialog(context);
                      },
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Account'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: state.accounts.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final acc = state.accounts[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: Color(
                              acc.colorValue ?? SaldoColors.walletPalette.first,
                            ),
                            shape: BoxShape.circle,
                          ),
                        ),
                        title: Text(
                          acc.name,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          acc.isPrimary
                              ? '${acc.kind} · Primary'
                              : acc.includeInTotal
                                  ? acc.kind
                                  : '${acc.kind} · Excluded from total',
                          style: const TextStyle(
                            fontSize: 12,
                            color: SaldoColors.muted,
                          ),
                        ),
                        trailing: Text(
                          formatCompactCurrency(
                            acc.balance,
                            symbol: state.currencySymbol,
                          ),
                          style: SaldoTheme.numericStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          showAccountEditorDialog(context, existing: acc);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmClearLocalData(
    BuildContext context,
    LedgerController ledger,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: SaldoColors.paper,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Clear local data?'),
        content: const Text(
          'This resets all local transactions, budgets, and splits to a fresh empty ledger.',
          style: TextStyle(color: SaldoColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              foregroundColor: SaldoColors.muted,
            ),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: SaldoColors.coralInk,
              foregroundColor: SaldoColors.paper,
              minimumSize: const Size(88, 44),
            ),
            child: const Text('Clear Data'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    ledger.resetForFreshUser();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Local ledger cleared')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);
    final state = ledger.state;
    final symbol = state.currencySymbol;
    final textTheme = Theme.of(context).textTheme;
    final currentCurrency = kSupportedCurrencies.firstWhere(
      (c) => c.symbol == symbol,
      orElse: () => CurrencyOption(code: symbol, symbol: symbol, name: symbol),
    );

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: SaldoTheme.smoothScrollPhysics,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: SaldoResponsiveFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            Text('Preferences', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            _SectionCard(
              children: [
                _ActionListRow(
                  icon: Icons.payments_outlined,
                  label: 'Currency',
                  subtitle: '${currentCurrency.symbol} · ${currentCurrency.code}',
                  onTap: () => _openCurrencySheet(context, ledger),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                _ActionListRow(
                  icon: Icons.event_repeat_outlined,
                  label: 'Billing & week cycle',
                  subtitle:
                      'Day ${state.monthStartDay} start · ${state.weekStartDay} week',
                  onTap: () => _openCycleSheet(context, ledger),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text('Wallets & packages', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            _SectionCard(
              children: [
                _ActionListRow(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Wallets & Accounts',
                  subtitle:
                      '${state.accounts.length} active · ${formatCompactCurrency(state.totalBalance, symbol: symbol)}',
                  onTap: () => _openWalletsSheet(context, ledger),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                _ActionListRow(
                  icon: Icons.autorenew_rounded,
                  label: 'Packages & Subscriptions',
                  subtitle: state.subscriptions.isEmpty
                      ? 'Add weekly SIM, Wi-Fi, or Netflix plans'
                      : '${state.subscriptions.length} plans · ${formatCompactCurrency(state.monthlySubscriptionsTotal, symbol: symbol)}/mo',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SubscriptionsScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text('Notifications', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            const _RemindersSection(),
            const SizedBox(height: 18),
            Text('Data & backup', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            _SectionCard(
              children: [
                _ActionListRow(
                  icon: Icons.download_rounded,
                  label: 'Export CSV',
                  subtitle: 'Copy all entries to clipboard',
                  onTap: () async {
                    final csv = ledger.exportCsv();
                    await Clipboard.setData(ClipboardData(text: csv));
                    if (!context.mounted) return;
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text('Ledger CSV copied to clipboard'),
                      ),
                    );
                  },
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                _ActionListRow(
                  icon: Icons.data_object_rounded,
                  label: 'Export Full Backup (JSON)',
                  subtitle: 'Wallets, entries, budgets, splits & packages',
                  onTap: () async {
                    final json = ledger.exportJsonBackup();
                    await Clipboard.setData(ClipboardData(text: json));
                    if (!context.mounted) return;
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text('Full JSON backup copied to clipboard'),
                      ),
                    );
                  },
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                _ActionListRow(
                  icon: Icons.delete_sweep_outlined,
                  label: 'Clear Local Data',
                  subtitle: 'Reset local ledger to start fresh',
                  color: SaldoColors.coralInk,
                  onTap: () => _confirmClearLocalData(context, ledger),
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

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: ShapeDecoration(
        color: SaldoColors.paper,
        shape: SaldoTheme.squircle(
          20,
          const BorderSide(color: SaldoColors.hairline),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _RemindersSection extends StatefulWidget {
  const _RemindersSection();

  @override
  State<_RemindersSection> createState() => _RemindersSectionState();
}

class _RemindersSectionState extends State<_RemindersSection> {
  final NotificationService _service = NotificationService();
  ReminderSettings _settings = const ReminderSettings(enabled: true);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await _service.loadSettings();
    if (!mounted) return;
    setState(() => _settings = loaded);
  }

  Future<void> _apply(ReminderSettings next) async {
    final forced = next.copyWith(enabled: true);
    final ok = await _service.saveAndApply(forced);
    if (!mounted) return;
    setState(() => _settings = forced);
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Notifications are compulsory — allow notifications in Android settings',
          ),
        ),
      );
    }
  }

  Future<void> _pickTime({required bool isEvening}) async {
    final initial = TimeOfDay(
      hour: isEvening ? _settings.eveningHour : _settings.morningHour,
      minute: isEvening ? _settings.eveningMinute : _settings.morningMinute,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;

    final next = isEvening
        ? _settings.copyWith(
            eveningHour: picked.hour,
            eveningMinute: picked.minute,
          )
        : _settings.copyWith(
            morningHour: picked.hour,
            morningMinute: picked.minute,
          );
    await _apply(next);
  }

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              const Icon(
                Icons.notifications_active_outlined,
                size: 20,
                color: SaldoColors.obsidian,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Daily check-ins & renewal alerts',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: SaldoColors.obsidian,
                      ),
                    ),
                    Text(
                      'Always active so you never miss logging or package dues',
                      style: TextStyle(fontSize: 12, color: SaldoColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: SaldoColors.emeraldSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'Always On',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: SaldoColors.emeraldInk,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickTime(isEvening: false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: SaldoColors.obsidian,
                    side: const BorderSide(color: SaldoColors.hairline),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.wb_sunny_outlined, size: 15),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatReminderTime(
                        _settings.morningHour,
                        _settings.morningMinute,
                      ),
                      style: SaldoTheme.numericStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickTime(isEvening: true),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: SaldoColors.obsidian,
                    side: const BorderSide(color: SaldoColors.hairline),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.nightlight_round_outlined, size: 15),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatReminderTime(
                        _settings.eveningHour,
                        _settings.eveningMinute,
                      ),
                      style: SaldoTheme.numericStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Send test notification',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: () async {
                  await _service.sendTestReminder(isEvening: true);
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(content: Text('Test notification sent')),
                  );
                },
                icon: const Icon(
                  Icons.mark_chat_read_outlined,
                  color: SaldoColors.emeraldInk,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActionListRow extends StatelessWidget {
  const _ActionListRow({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
    this.color = SaldoColors.obsidian,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12,
                          color: SaldoColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: SaldoColors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountEditorDialog extends StatefulWidget {
  const _AccountEditorDialog({this.existing});

  final Account? existing;

  @override
  State<_AccountEditorDialog> createState() => _AccountEditorDialogState();
}

class _AccountEditorDialogState extends State<_AccountEditorDialog> {
  static const List<String> _kinds = [
    'Cash',
    'Checking',
    'Bank',
    'Vault',
    'Card',
  ];

  late final TextEditingController _nameController;
  late final TextEditingController _balanceController;
  late String _kind;
  late int _colorValue;
  late bool _includeInTotal;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _balanceController = TextEditingController(
      text: existing == null
          ? '0'
          : existing.balance == existing.balance.roundToDouble()
              ? existing.balance.round().toString()
              : existing.balance.toStringAsFixed(2),
    );
    _kind = existing != null && _kinds.contains(existing.kind)
        ? existing.kind
        : 'Cash';
    _colorValue = existing?.colorValue ?? SaldoColors.walletPalette.first;
    _includeInTotal = existing?.includeInTotal ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  void _save(LedgerController ledger) {
    final name = _nameController.text.trim();
    final balance = double.tryParse(
      _balanceController.text.trim().replaceAll(',', ''),
    );
    if (name.isEmpty) {
      setState(() => _error = 'Enter an account name.');
      return;
    }
    if (balance == null) {
      setState(() => _error = 'Enter a valid numeric balance.');
      return;
    }

    final existing = widget.existing;
    if (existing == null) {
      ledger.addAccount(
        name: name,
        kind: _kind,
        initialBalance: balance,
        includeInTotal: _includeInTotal,
        colorValue: _colorValue,
      );
    } else {
      ledger.updateAccount(
        id: existing.id,
        name: name,
        kind: _kind,
        balance: balance,
        includeInTotal: _includeInTotal,
        colorValue: _colorValue,
      );
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);
    final existing = widget.existing;
    final canDelete = existing != null && ledger.state.accounts.length > 1;

    return AlertDialog(
      backgroundColor: SaldoColors.paper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(existing == null ? 'Add account' : 'Edit account'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Account name',
                hintText: 'e.g. Cash Wallet',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _kinds.map((k) {
                final selected = k == _kind;
                return ChoiceChip(
                  label: Text(k),
                  selected: selected,
                  selectedColor: SaldoColors.obsidian,
                  backgroundColor: SaldoColors.stone,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: selected ? SaldoColors.paper : SaldoColors.obsidian,
                  ),
                  onSelected: (_) => setState(() => _kind = k),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _balanceController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Balance (${ledger.state.currencySymbol})',
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 12),
            const Text(
              'Wallet color',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: SaldoColors.muted,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 0; i < SaldoColors.walletPalette.length; i++)
                  Semantics(
                    button: true,
                    selected: SaldoColors.walletPalette[i] == _colorValue,
                    label: 'Wallet color ${i + 1}',
                    child: InkWell(
                      onTap: () => setState(
                        () => _colorValue = SaldoColors.walletPalette[i],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Color(SaldoColors.walletPalette[i]),
                              shape: BoxShape.circle,
                              border: SaldoColors.walletPalette[i] ==
                                      _colorValue
                                  ? Border.all(
                                      color: SaldoColors.obsidian,
                                      width: 2.5,
                                    )
                                  : null,
                            ),
                            child: SaldoColors.walletPalette[i] == _colorValue
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                    color: SaldoColors.paper,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _includeInTotal,
              activeTrackColor: SaldoColors.emerald,
              title: const Text(
                'Include in total balance',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              onChanged: (val) => setState(() => _includeInTotal = val),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: SaldoColors.coralInk,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (canDelete)
          TextButton(
            onPressed: () {
              ledger.deleteAccount(existing.id);
              Navigator.of(context).pop();
            },
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              foregroundColor: SaldoColors.coralInk,
            ),
            child: const Text('Delete'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            foregroundColor: SaldoColors.muted,
          ),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => _save(ledger),
          style: ElevatedButton.styleFrom(
            backgroundColor: SaldoColors.obsidian,
            foregroundColor: SaldoColors.paper,
            minimumSize: const Size(76, 44),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
