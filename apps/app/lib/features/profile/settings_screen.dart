/// Minimalist Fold × Saldo° Settings screen with preferences, reminders, backups, updates, and account.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../core/config.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/local_store.dart';
import '../../data/services/app_updater_service.dart';
import '../../data/services/notification_service.dart';
import '../../state/app_scope.dart';
import '../../state/auth_controller.dart';
import '../../state/ledger_controller.dart';
import '../../state/people_controller.dart';
import '../auth/auth_forms.dart';
import '../home/entry_sheets.dart';

/// Essentials-only Settings screen pushed from [ProfileScreen].
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key, this.notificationService, this.httpClient, this.localStore, this.updaterService,
    this.currentVersion = AppConfig.appVersion, this.currentBuildNumber = AppConfig.appBuildNumber,
  });

  static const String updateCheckUrl = AppUpdaterService.manifestUrl;
  static const List<String> supportedCurrencies = ['PKR', 'USD', 'EUR', 'GBP', 'AED', 'SAR', 'INR', 'CAD'];

  final NotificationService? notificationService;
  final http.Client? httpClient;
  final LocalStore? localStore;
  final AppUpdaterService? updaterService;
  final String currentVersion;
  final int currentBuildNumber;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final NotificationService _notifications = widget.notificationService ?? NotificationService();
  late final AppUpdaterService _updater = widget.updaterService ?? AppUpdaterService(httpClient: widget.httpClient);
  ReminderSettings _reminders = const ReminderSettings();
  bool _checkingUpdate = false, _installingUpdate = false, _needsInstallPermission = false;
  double? _downloadProgress;
  String? _updateStatus;
  AppUpdateInfo? _availableUpdate;

  @override
  void initState() { super.initState(); _loadReminders(); }

  Future<void> _loadReminders() async {
    final loaded = await _notifications.loadSettings();
    if (mounted) setState(() => _reminders = loaded);
  }

  Future<void> _savePreferences(LedgerController ledger, {String? currency, int? monthStartDay, String? weekStartDay}) {
    final st = ledger.state;
    return ledger.completeOnboarding(
      currency: currency ?? st.currency, monthStartDay: (monthStartDay ?? st.monthStartDay).clamp(1, 28),
      weekStartDay: weekStartDay ?? st.weekStartDay, wallets: st.accounts, initialBudgets: st.budgets,
    );
  }

  Future<void> _openCurrencySheet(LedgerController ledger) => showSaldoSheet<void>(
        context: context, title: 'Choose currency',
        builder: (ctx) => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final code in SettingsScreen.supportedCurrencies)
            saldoPill('${Money.symbolFor(code)} · $code', active: ledger.state.currency == code, onTap: () async {
              Navigator.of(ctx).pop();
              await _savePreferences(ledger, currency: code);
            }),
        ]),
      );

  Future<void> _pickReminderTime({required bool isEvening}) async {
    final initial = TimeOfDay(hour: isEvening ? _reminders.eveningHour : _reminders.morningHour, minute: isEvening ? _reminders.eveningMinute : _reminders.morningMinute);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    final next = isEvening
        ? _reminders.copyWith(eveningHour: picked.hour, eveningMinute: picked.minute, enabled: true)
        : _reminders.copyWith(morningHour: picked.hour, morningMinute: picked.minute, enabled: true);
    final ok = await _notifications.saveAndApply(next);
    if (!mounted) return;
    setState(() => _reminders = next);
    if (!ok) _snack('Allow notifications in system settings to keep reminders active.');
  }

  Future<void> _exportJson(LedgerController ledger) async {
    final raw = await ledger.exportJson();
    await Clipboard.setData(ClipboardData(text: raw));
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: SaldoColors.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      scrollable: true, title: const Text('JSON backup copied'),
      content: SizedBox(width: 360, child: SelectableText(raw.length > 900 ? '${raw.substring(0, 900)}\n...' : raw, style: const TextStyle(fontSize: 12, fontFamily: 'monospace', color: SaldoColors.inkMuted))),
      actions: [
        TextButton(onPressed: () async { await Clipboard.setData(ClipboardData(text: raw)); if (ctx.mounted) Navigator.of(ctx).pop(); }, child: const Text('Copy again')),
        FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Done')),
      ],
    ));
  }

  Future<void> _importJson(AuthController auth, LedgerController ledger, PeopleController people) async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _ImportJsonDialog(store: widget.localStore ?? LocalStore(), auth: auth, ledger: ledger, people: people));
    if (ok == true && mounted) _snack('Backup restored');
  }

  Future<void> _exportCsv(LedgerController ledger) async {
    await Clipboard.setData(ClipboardData(text: await ledger.exportCsv()));
    if (mounted) _snack('CSV copied to clipboard');
  }

  Future<void> _checkUpdates() async {
    if (_checkingUpdate || _installingUpdate) return;
    setState(() { _checkingUpdate = true; _updateStatus = null; _availableUpdate = null; _needsInstallPermission = false; _downloadProgress = null; });
    try {
      final info = await _updater.checkForUpdate(currentVersion: widget.currentVersion, currentBuildNumber: widget.currentBuildNumber);
      if (!mounted) return;
      setState(() {
        _checkingUpdate = false;
        _availableUpdate = info.isNewer ? info : null;
        _updateStatus = info.isNewer ? 'Update available (v${info.version})' : 'Up to date';
      });
    } catch (_) {
      if (mounted) setState(() { _checkingUpdate = false; _updateStatus = 'Could not check for updates'; });
    }
  }

  Future<void> _installUpdate() async {
    final info = _availableUpdate;
    if (info == null || _installingUpdate) return;
    setState(() { _installingUpdate = true; _downloadProgress = _needsInstallPermission ? 1.0 : 0.0; });
    final res = _needsInstallPermission
        ? await _updater.installDownloaded(info)
        : await _updater.downloadAndInstall(info, onProgress: (p) { if (mounted) setState(() => _downloadProgress = p >= 0 ? p : null); });
    if (!mounted) return;
    setState(() {
      _installingUpdate = false;
      _needsInstallPermission = res.status == UpdateInstallStatus.needsPermission;
      if (res.status == UpdateInstallStatus.launched) { _updateStatus = 'Installer opened — tap Update to finish'; }
      else if (res.message != null) { _updateStatus = res.message; }
    });
  }

  Future<void> _confirmSignOut(AuthController auth) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: SaldoColors.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text('Sign out?'),
      content: const Text('You can sign back in anytime. Local offline entries stay on this device.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: SaldoColors.terracotta), onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Sign out')),
      ],
    ));
    if (ok != true || !mounted) return;
    await auth.signOut();
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  void _snack(String msg) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.authOf(context), ledger = AppScope.ledgerOf(context), people = AppScope.peopleOf(context);
    return Scaffold(
      backgroundColor: SaldoColors.canvas,
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListenableBuilder(listenable: Listenable.merge([auth, ledger]), builder: (_, _) {
          final st = ledger.state, a = auth.state;
          return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
            children: [
              _section('Preferences', [
                _rowTile(icon: Icons.payments_outlined, title: 'Currency', subtitle: '${Money.symbolFor(st.currency)} · ${st.currency}', onTap: () => _openCurrencySheet(ledger)),
                const Divider(height: 16),
                Row(children: [
                  const Expanded(child: Text('Billing cycle start', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
                  IconButton(tooltip: 'Decrease start day', onPressed: st.monthStartDay > 1 ? () => _savePreferences(ledger, monthStartDay: st.monthStartDay - 1) : null, icon: const Icon(Icons.remove_circle_outline, size: 20)),
                  Text('Day ${st.monthStartDay}', style: SaldoText.numeral(const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: SaldoColors.ink))),
                  IconButton(tooltip: 'Increase start day', onPressed: st.monthStartDay < 28 ? () => _savePreferences(ledger, monthStartDay: st.monthStartDay + 1) : null, icon: const Icon(Icons.add_circle_outline, size: 20)),
                ]),
                const Divider(height: 16),
                const Text('Week starts', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted)),
                const SizedBox(height: 8),
                SaldoSlidingTabs(labels: const ['Monday', 'Sunday'], selectedIndex: st.weekStartDay.toLowerCase() == 'sunday' ? 1 : 0, onChanged: (i) => _savePreferences(ledger, weekStartDay: i == 1 ? 'Sunday' : 'Monday')),
              ]),
              _section('Always-on daily reminders', [
                Row(children: [
                  const Expanded(child: Text('Morning & evening check-ins', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: SaldoColors.emeraldSoft, borderRadius: BorderRadius.circular(999)), child: const Text('Always On', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: SaldoColors.emerald))),
                ]),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  saldoPill('Morning ${formatReminderTime(_reminders.morningHour, _reminders.morningMinute)}', active: false, icon: Icons.wb_sunny_outlined, onTap: () => _pickReminderTime(isEvening: false)),
                  saldoPill('Evening ${formatReminderTime(_reminders.eveningHour, _reminders.eveningMinute)}', active: false, icon: Icons.nightlight_round_outlined, onTap: () => _pickReminderTime(isEvening: true)),
                  saldoPill('Send test', active: true, icon: Icons.notifications_active_outlined, onTap: () async { await _notifications.sendTestReminder(isEvening: true); if (mounted) _snack('Test reminder sent'); }),
                ]),
              ]),
              _section('Data & backups', [
                _rowTile(icon: Icons.data_object_rounded, title: 'Export JSON backup', subtitle: 'Copy full snapshot to clipboard', onTap: () => _exportJson(ledger)),
                const Divider(height: 12),
                _rowTile(icon: Icons.upload_file_outlined, title: 'Import JSON backup', subtitle: 'Restore wallets, entries & contacts', onTap: () => _importJson(auth, ledger, people)),
                const Divider(height: 12),
                _rowTile(icon: Icons.table_chart_outlined, title: 'Export CSV', subtitle: 'Copy all transactions as CSV', onTap: () => _exportCsv(ledger)),
                const Divider(height: 12),
                Row(children: [
                  const Icon(Icons.cloud_done_outlined, size: 20, color: SaldoColors.inkMuted), const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Cloud sync', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
                    Text(st.isSyncing ? 'Syncing...' : (st.pendingSyncCount > 0 ? '${st.pendingSyncCount} pending' : 'All synced'), style: SaldoText.numeral(const TextStyle(fontSize: 12, color: SaldoColors.inkMuted))),
                  ])),
                  saldoPill('Sync now', active: st.pendingSyncCount > 0, onTap: st.isSyncing ? null : () => ledger.flushPendingSync()),
                ]),
              ]),
              _section('App updates', [
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Saldo v${widget.currentVersion}', style: SaldoText.numeral(const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
                    const SizedBox(height: 2),
                    if (_checkingUpdate) const SaldoSkeleton(width: 120, height: 14, radius: 8)
                    else Semantics(liveRegion: true, child: Text(_updateStatus ?? 'Checks automatically on launch', style: TextStyle(fontSize: 12.5, fontWeight: _availableUpdate != null ? FontWeight.w600 : FontWeight.w400, color: _availableUpdate != null ? SaldoColors.emerald : SaldoColors.inkMuted))),
                  ])),
                  saldoPill('Check', active: false, onTap: (_checkingUpdate || _installingUpdate) ? null : _checkUpdates),
                ]),
                if (_installingUpdate) ...[
                  const SizedBox(height: 12),
                  ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: _downloadProgress, minHeight: 6, backgroundColor: SaldoColors.surfaceMuted, valueColor: const AlwaysStoppedAnimation(SaldoColors.emerald))),
                  const SizedBox(height: 6),
                  Text(_downloadProgress != null ? 'Downloading verified update (${(_downloadProgress! * 100).round()}%)...' : 'Downloading verified update...', style: SaldoText.numeral(const TextStyle(fontSize: 12, color: SaldoColors.inkMuted))),
                ],
                if (_availableUpdate != null && !_installingUpdate) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _installUpdate,
                    icon: const Icon(Icons.system_update_rounded, size: 18),
                    label: Text(_needsInstallPermission ? 'Install downloaded update' : (_updater.supportsInAppInstall ? 'Update now' : 'Download update')),
                  ),
                ],
              ]),
              _section('Account', [
                if (a.isGuest) ...[
                  FilledButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AuthFormsScreen())), child: const Text('Sign in or create account')),
                  const SizedBox(height: 10),
                ],
                OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: SaldoColors.terracotta), onPressed: () => _confirmSignOut(auth), child: const Text('Sign out')),
              ], bottomSpace: 0),
            ],
          )));
        }),
      ),
    );
  }

  Widget _section(String title, List<Widget> children, {double bottomSpace = 18}) => Padding(
        padding: EdgeInsets.only(bottom: bottomSpace),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted))),
          SaldoCard(padding: const EdgeInsets.all(16), radius: 20, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
        ]),
      );

  Widget _rowTile({required IconData icon, required String title, required String subtitle, required VoidCallback onTap}) => SaldoPressable(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(icon, size: 20, color: SaldoColors.ink), const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
              Text(subtitle, style: const TextStyle(fontSize: 12, color: SaldoColors.inkMuted)),
            ])),
            const Icon(Icons.chevron_right_rounded, size: 18, color: SaldoColors.inkWhisper),
          ]),
        ),
      );
}

class _ImportJsonDialog extends StatefulWidget {
  const _ImportJsonDialog({required this.store, required this.auth, required this.ledger, required this.people});
  final LocalStore store;
  final AuthController auth;
  final LedgerController ledger;
  final PeopleController people;
  @override
  State<_ImportJsonDialog> createState() => _ImportJsonDialogState();
}

class _ImportJsonDialogState extends State<_ImportJsonDialog> {
  final _ctrl = TextEditingController();
  String? _err;
  bool _busy = false;

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() { _busy = true; _err = null; });
    try {
      final snap = widget.store.importJson(_ctrl.text.trim()).snapshot, scope = widget.ledger.state.scope;
      await widget.store.saveSnapshot(scope, snap);
      await widget.ledger.hydrate(scope, snapshotOverride: snap);
      await widget.people.hydrate(scope, snapshotOverride: snap);
      if (!widget.auth.state.isGuest) {
        final now = DateTime.now().toUtc();
        await widget.store.enqueue(scope, PendingMutation(id: 'prof_$scope', kind: 'upsertProfile', payload: {'currency': snap.currency, 'monthStartDay': snap.monthStartDay, 'weekStartDay': snap.weekStartDay, 'onboardingCompleted': snap.onboardingCompleted}, createdAt: now));
        for (final a in snap.accounts) { await widget.store.enqueue(scope, PendingMutation(id: 'acc_${a.id}', kind: 'upsertAccount', payload: a.toJson(), createdAt: now)); }
        for (final b in snap.budgets) { await widget.store.enqueue(scope, PendingMutation(id: 'bud_${b.id}', kind: 'upsertBudget', payload: b.toJson(), createdAt: now)); }
        for (final s in snap.subscriptions) { await widget.store.enqueue(scope, PendingMutation(id: 'sub_${s.id}', kind: 'upsertSubscription', payload: s.toJson(), createdAt: now)); }
        for (final c in snap.counterparties) { await widget.store.enqueue(scope, PendingMutation(id: 'cp_${c.id}', kind: 'upsertContact', payload: c.toJson(), createdAt: now)); }
        for (final g in snap.groups) { await widget.store.enqueue(scope, PendingMutation(id: 'grp_${g.id}', kind: 'upsertGroup', payload: g.toJson(), createdAt: now)); }
        for (final e in snap.entries) { await widget.store.enqueue(scope, PendingMutation(id: 'journal_${e.id}', kind: 'journalBatch', payload: {'entry': e.toJson(), 'accountDeltasMinor': const <String, int>{}, 'counterpartyDeltasMinor': const <String, int>{}, 'rollupDelta': null}, createdAt: now)); }
        await widget.ledger.refreshPendingCount();
        await widget.ledger.flushPendingSync();
      }
      if (mounted) Navigator.of(context).pop(true);
    } on FormatException catch (e) { if (mounted) setState(() { _busy = false; _err = e.message; }); }
    catch (_) { if (mounted) setState(() { _busy = false; _err = 'Could not restore this backup.'; }); }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: SaldoColors.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        scrollable: true, title: const Text('Import JSON backup'),
        content: SizedBox(width: 360, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _ctrl, maxLines: 5, decoration: const InputDecoration(hintText: 'Paste exported Saldo JSON backup')),
          if (_err != null) ...[const SizedBox(height: 8), Semantics(liveRegion: true, child: Text(_err!, style: const TextStyle(fontSize: 12.5, color: SaldoColors.terracotta)))],
        ])),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: _busy ? null : _restore, child: const Text('Restore')),
        ],
      );
}
