/// Responsive 4-tab Saldo° v3 shell with mobile center Quick Add & desktop rail.
library;

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../state/app_scope.dart';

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
    this.planBuilder, this.profileBuilder, this.onQuickAdd,
  });

  final int initialIndex;
  final WidgetBuilder? homeBuilder, peopleBuilder, planBuilder, profileBuilder;
  final VoidCallback? onQuickAdd;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with SingleTickerProviderStateMixin {
  late int _index = widget.initialIndex.clamp(0, _tabs.length - 1);
  late final AnimationController _anim = AnimationController(vsync: this, duration: SaldoMotion.fast, value: 1.0);
  late final Animation<double> _fade = Tween(begin: 0.72, end: 1.0).animate(CurvedAnimation(parent: _anim, curve: SaldoMotion.curve));
  late final Animation<Offset> _slide = Tween(begin: const Offset(0, 0.015), end: Offset.zero).animate(CurvedAnimation(parent: _anim, curve: SaldoMotion.curve));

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

  void _handleQuickAdd() {
    if (widget.onQuickAdd != null) return widget.onQuickAdd!();
    showSaldoSheet<void>(
      context: context, title: 'Quick add',
      builder: (_) => const SaldoEmptyState(
        icon: Icons.bolt_rounded, title: 'Quick entry ready',
        subtitle: 'Record expenses, income, transfers, or split tabs in seconds.',
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final pages = [
      widget.homeBuilder?.call(context) ?? const _TabPlaceholder(title: 'Home', icon: Icons.account_balance_wallet_outlined, emptyTitle: 'Your money at a glance', emptySubtitle: 'Recent activity, wallets, and smart search appear here.'),
      widget.peopleBuilder?.call(context) ?? const _TabPlaceholder(title: 'People', icon: Icons.people_outline_rounded, emptyTitle: 'Shared tabs and groups', emptySubtitle: 'Track 1-on-1 tabs and group bills without cluttering your wallets.'),
      widget.planBuilder?.call(context) ?? const _TabPlaceholder(title: 'Plan', icon: Icons.pie_chart_outline_rounded, emptyTitle: 'Budgets and recurring plans', emptySubtitle: 'Set calm monthly spending caps and keep recurring bills on schedule.'),
      widget.profileBuilder?.call(context) ?? const _TabPlaceholder(title: 'Profile', icon: Icons.person_outline_rounded, emptyTitle: 'Insights and preferences', emptySubtitle: 'Review monthly recaps, sync status, and account settings.'),
    ];
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: IndexedStack(index: _index, children: pages)),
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

class _TabPlaceholder extends StatelessWidget {
  const _TabPlaceholder({required this.title, required this.icon, required this.emptyTitle, required this.emptySubtitle});
  final String title, emptyTitle, emptySubtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ledger = AppScope.ledgerOf(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: ledger,
        builder: (context, _) {
          final st = ledger.state;
          final bal = Money.formatCompactMinor(st.summary.availableMinor, currency: st.currency);
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(title, style: Theme.of(context).textTheme.headlineMedium),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(999)),
                    child: Text(bal, style: SaldoText.numeral(const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SaldoCard(child: SaldoEmptyState(icon: icon, title: emptyTitle, subtitle: emptySubtitle)),
            ],
          );
        },
      ),
    );
  }
}
