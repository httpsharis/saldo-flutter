/// Top-level Cash App-grade navigation shell with Floating Obsidian Pill Dock
/// hosting Transactions, Budgets, Quick Add (+), Splits, and AI Copilot Chat.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../add/quick_add_sheet.dart';
import '../ai/ai_chat_screen.dart';
import '../ledger/ledger_screen.dart';
import '../plan/budgets_screen.dart';
import '../splits/splits_screen.dart';

/// Main authenticated application shell hosting Feed, Budgets, Splits, and AI Chat.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tabIndex = 0;
  final AiChatTrigger _aiTrigger = AiChatTrigger();

  @override
  void dispose() {
    _aiTrigger.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    if (_tabIndex == index) return;
    HapticFeedback.selectionClick();
    setState(() => _tabIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      extendBody: true,
      body: Stack(
        children: [
          IndexedStack(
            index: _tabIndex,
            children: [
              LedgerScreen(
                onOpenSplits: () => _selectTab(2),
                onOpenScan: () {
                  _selectTab(3);
                  _aiTrigger.requestReceiptUpload();
                },
                onOpenTransfer: () => showQuickAddSheet(
                  context,
                  initialType: EntryType.transfer,
                ),
              ),
              const BudgetsScreen(),
              const SplitsScreen(),
              AiChatScreen(trigger: _aiTrigger),
            ],
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: bottomInset + 12,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: _FloatingObsidianDock(
                  activeIndex: _tabIndex,
                  onSelectTab: _selectTab,
                  onQuickAdd: () => showQuickAddSheet(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatingObsidianDock extends StatelessWidget {
  const _FloatingObsidianDock({
    required this.activeIndex,
    required this.onSelectTab,
    required this.onQuickAdd,
  });

  final int activeIndex;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        gradient: SaldoTheme.vaultGradient,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: SaldoColors.obsidianEdge),
        boxShadow: [
          BoxShadow(
            color: SaldoColors.obsidian.withValues(alpha: 0.22),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _DockTabItem(
              icon: Icons.receipt_long_rounded,
              label: 'Feed',
              semanticLabel: 'Transactions tab',
              selected: activeIndex == 0,
              onTap: () => onSelectTab(0),
            ),
          ),
          Expanded(
            child: _DockTabItem(
              icon: Icons.pie_chart_outline_rounded,
              label: 'Budgets',
              semanticLabel: 'Budgets tab',
              selected: activeIndex == 1,
              onTap: () => onSelectTab(1),
            ),
          ),
          const SizedBox(width: 4),
          TactileScaleTap(
            onTap: onQuickAdd,
            child: Semantics(
              label: 'Quick add entry',
              button: true,
              child: Container(
                key: const Key('dock_quick_add'),
                width: 48,
                height: 44,
                decoration: BoxDecoration(
                  color: SaldoColors.emerald,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: SaldoColors.emerald.withValues(alpha: 0.35),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: SaldoColors.obsidian,
                  size: 26,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _DockTabItem(
              icon: Icons.call_split_rounded,
              label: 'Splits',
              semanticLabel: 'Splits tab',
              selected: activeIndex == 2,
              onTap: () => onSelectTab(2),
            ),
          ),
          Expanded(
            child: _DockTabItem(
              icon: Icons.auto_awesome_rounded,
              label: 'AI',
              semanticLabel: 'AI Chat tab',
              selected: activeIndex == 3,
              onTap: () => onSelectTab(3),
            ),
          ),
        ],
      ),
    );
  }
}

class _DockTabItem extends StatelessWidget {
  const _DockTabItem({
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? SaldoColors.obsidianSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? SaldoColors.emerald : SaldoColors.whisper,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? SaldoColors.paper : SaldoColors.whisper,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
