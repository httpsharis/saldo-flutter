/// Responsive 4-tab Saldo° v3 shell with mobile center Quick Add & desktop rail.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/services/app_updater_service.dart';
import '../../state/app_scope.dart';
import '../home/home_screen.dart';
import '../people/people_screen.dart';
import '../people/split_composer_sheet.dart';
import '../planning/plan_screen.dart';
import '../profile/profile_screen.dart';
import '../quick_add/quick_add_sheet.dart';

const _tabs = [
  (label: 'Home', icon: Icons.home_outlined, active: Icons.home_rounded),
  (label: 'People', icon: Icons.people_outline_rounded, active: Icons.people_rounded),
  (label: 'Plan', icon: Icons.pie_chart_outline_rounded, active: Icons.pie_chart_rounded),
  (label: 'Profile', icon: Icons.person_outline_rounded, active: Icons.person_rounded),
];

/// Root navigation shell adapting smoothly between mobile bottom bar and desktop rail.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key, this.initialIndex = 0, this.homeBuilder, this.peopleBuilder,
    this.planBuilder, this.profileBuilder, this.onQuickAdd, this.updaterService,
  });

  final int initialIndex;
  final WidgetBuilder? homeBuilder, peopleBuilder, planBuilder, profileBuilder;
  final VoidCallback? onQuickAdd;
  final AppUpdaterService? updaterService;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with SingleTickerProviderStateMixin {
  late int _index = widget.initialIndex.clamp(0, _tabs.length - 1);
  late final AnimationController _anim = AnimationController(vsync: this, duration: SaldoMotion.fast, value: 1.0);
  late final Animation<double> _fade = Tween(begin: 0.72, end: 1.0).animate(CurvedAnimation(parent: _anim, curve: SaldoMotion.curve));
  late final Animation<Offset> _slide = Tween(begin: const Offset(0, 0.015), end: Offset.zero).animate(CurvedAnimation(parent: _anim, curve: SaldoMotion.curve));
  static bool _checkedUpdateThisSession = false;

  @override
  void initState() {
    super.initState();
    final updater = widget.updaterService ?? AppUpdaterService();
    if ((widget.updaterService != null || (!_checkedUpdateThisSession && updater.supportsInAppInstall))) {
      _checkedUpdateThisSession = true;
      unawaited(_checkAutoUpdate(updater));
    }
  }

  Future<void> _checkAutoUpdate(AppUpdaterService updater) async {
    try {
      final info = await updater.checkForUpdate();
      if (!mounted || !info.isNewer || info.downloadUri == null) return;
      await showSaldoSheet<void>(
        context: context,
        title: 'Saldo v${info.version} is ready',
        builder: (_) => _AutoUpdateSheetBody(updater: updater, info: info),
      );
    } catch (_) {
      // Stay silent offline.
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _selectTab(int next) {
    if (_index == next) return;
    setState(() => _index = next);
    if (MediaQuery.disableAnimationsOf(context)) {
      _anim.value = 1.0;
    } else {
      _anim.forward(from: 0);
    }
  }

  void _handleQuickAdd([QuickAddMode mode = QuickAddMode.expense]) {
    if (widget.onQuickAdd != null && mode == QuickAddMode.expense) return widget.onQuickAdd!();
    showQuickAddSheet(context, initialMode: mode);
  }

  Widget _buildContent(BuildContext context) {
    final pages = [
      widget.homeBuilder?.call(context) ?? HomeScreen(onOpenPeople: () => _selectTab(1), onOpenSplit: () => showSplitComposerSheet(context)),
      widget.peopleBuilder?.call(context) ?? const PeopleScreen(),
      widget.planBuilder?.call(context) ?? const PlanScreen(),
      widget.profileBuilder?.call(context) ?? const ProfileScreen(),
    ];
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: IndexedStack(index: _index, sizing: StackFit.expand, children: pages)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    if (isWide) {
      return Scaffold(
        backgroundColor: SaldoColors.canvas,
        body: Row(children: [
          _DesktopRail(selectedIndex: _index, onSelect: _selectTab, onQuickAdd: _handleQuickAdd),
          Expanded(child: _buildContent(context)),
        ]),
      );
    }
    return Scaffold(
      backgroundColor: SaldoColors.canvas,
      body: _buildContent(context),
      bottomNavigationBar: _MobileBottomBar(selectedIndex: _index, onSelect: _selectTab, onQuickAdd: _handleQuickAdd),
    );
  }
}

class _MobileBottomBar extends StatelessWidget {
  const _MobileBottomBar({required this.selectedIndex, required this.onSelect, required this.onQuickAdd});
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          color: SaldoColors.surface,
          border: Border(top: BorderSide(color: SaldoColors.hairline)),
          boxShadow: [BoxShadow(color: SaldoColors.shadow, blurRadius: 16, offset: Offset(0, -4))],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(children: [
              _mobileItem(0),
              _mobileItem(1),
              Expanded(
                child: Center(
                  heightFactor: 1,
                  child: SaldoPressable(
                    onTap: onQuickAdd, semanticLabel: 'Quick add', excludeSemantics: true,
                    child: Container(
                      width: 48, height: 48,
                      decoration: const BoxDecoration(
                        color: SaldoColors.emerald, shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: SaldoColors.shadow, blurRadius: 12, offset: Offset(0, 4))],
                      ),
                      child: const Icon(Icons.add_rounded, color: SaldoColors.surface, size: 26),
                    ),
                  ),
                ),
              ),
              _mobileItem(2),
              _mobileItem(3),
            ]),
          ),
        ),
      );

  Widget _mobileItem(int i) {
    final tab = _tabs[i];
    final active = selectedIndex == i;
    final color = active ? SaldoColors.emerald : SaldoColors.inkMuted;
    return Expanded(
      child: SaldoPressable(
        selected: active, onTap: () => onSelect(i),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(active ? tab.active : tab.icon, color: color, size: 22),
              const SizedBox(height: 3),
              Text(tab.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: active ? FontWeight.w600 : FontWeight.w500, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopRail extends StatelessWidget {
  const _DesktopRail({required this.selectedIndex, required this.onSelect, required this.onQuickAdd});
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.authOf(context);
    return Container(
      width: 220,
      decoration: const BoxDecoration(
        color: SaldoColors.surface,
        border: Border(right: BorderSide(color: SaldoColors.hairline)),
      ),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (_, c) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: (c.maxHeight - 44).clamp(0.0, double.infinity)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: SaldoWordmark(fontSize: 24)),
                      const SizedBox(height: 24),
                      SaldoPressable(
                        onTap: onQuickAdd, semanticLabel: 'Quick add', excludeSemantics: true,
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(color: SaldoColors.emerald, borderRadius: BorderRadius.circular(999)),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_rounded, color: SaldoColors.surface, size: 20),
                              SizedBox(width: 8),
                              Text('Quick add', style: TextStyle(color: SaldoColors.surface, fontSize: 14, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      for (var i = 0; i < _tabs.length; i++) ...[
                        _railItem(i),
                        const SizedBox(height: 6),
                      ],
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: ListenableBuilder(
                      listenable: auth,
                      builder: (_, _) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(14)),
                        child: Text(
                          auth.state.isGuest ? 'Guest · Offline' : (auth.state.displayName.isEmpty ? 'Signed in' : auth.state.displayName),
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: SaldoColors.inkMuted),
                        ),
                      ),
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

  Widget _railItem(int i) {
    final tab = _tabs[i];
    final active = selectedIndex == i;
    return SaldoPressable(
      selected: active, onTap: () => onSelect(i),
      child: AnimatedContainer(
        duration: SaldoMotion.fast, curve: SaldoMotion.curve,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: active ? SaldoColors.emeraldSoft : Colors.transparent, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(active ? tab.active : tab.icon, size: 20, color: active ? SaldoColors.emerald : SaldoColors.inkMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tab.label, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, fontWeight: active ? FontWeight.w600 : FontWeight.w500, color: active ? SaldoColors.emerald : SaldoColors.ink),
            ),
          ),
        ]),
      ),
    );
  }
}

class _AutoUpdateSheetBody extends StatefulWidget {
  const _AutoUpdateSheetBody({required this.updater, required this.info});
  final AppUpdaterService updater;
  final AppUpdateInfo info;
  @override
  State<_AutoUpdateSheetBody> createState() => _AutoUpdateSheetBodyState();
}

class _AutoUpdateSheetBodyState extends State<_AutoUpdateSheetBody> {
  bool _busy = false, _needsPerm = false;
  double? _progress;
  String? _status;

  Future<void> _run() async {
    if (_busy) return;
    setState(() { _busy = true; _progress = _needsPerm ? 1.0 : 0.0; _status = null; });
    final res = _needsPerm
        ? await widget.updater.installDownloaded(widget.info)
        : await widget.updater.downloadAndInstall(widget.info, onProgress: (p) { if (mounted) setState(() => _progress = p >= 0 ? p : null); });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _needsPerm = res.status == UpdateInstallStatus.needsPermission;
      _status = res.status == UpdateInstallStatus.launched ? 'Installer opened — tap Update to finish.' : res.message;
    });
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Downloads and verifies the latest build inside Saldo with your data intact.', style: Theme.of(context).textTheme.bodyMedium),
        if (_busy) ...[
          const SizedBox(height: 14),
          ClipRRect(borderRadius: BorderRadius.circular(999), child: LinearProgressIndicator(value: _progress, minHeight: 6, backgroundColor: SaldoColors.surfaceMuted, valueColor: const AlwaysStoppedAnimation(SaldoColors.emerald))),
          const SizedBox(height: 6),
          Text(_progress != null ? 'Downloading (${(_progress! * 100).round()}%)...' : 'Downloading...', style: SaldoText.numeral(const TextStyle(fontSize: 12, color: SaldoColors.inkMuted))),
        ],
        if (_status != null) ...[
          const SizedBox(height: 10),
          Semantics(liveRegion: true, child: Text(_status!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: SaldoColors.emerald))),
        ],
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Later'))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(onPressed: _busy ? null : _run, child: Text(_needsPerm ? 'Install update' : 'Update now'))),
        ]),
      ]);
}
