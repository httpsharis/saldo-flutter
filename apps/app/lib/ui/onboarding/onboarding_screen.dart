/// Minimal 4-step Onboarding Wizard:
/// 1) Currency, 2) Billing cycle, 3) Primary wallet, 4) Optional Monthly budget.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';

/// Metadata for global currencies selectable during onboarding and in Settings.
@immutable
class CurrencyOption {
  const CurrencyOption({
    required this.code,
    required this.symbol,
    required this.name,
  });

  final String code;
  final String symbol;
  final String name;
}

/// Shared multi-currency catalog used across Onboarding and Settings.
const List<CurrencyOption> kSupportedCurrencies = [
  CurrencyOption(code: 'PKR', symbol: 'Rs', name: 'Pakistani Rupee'),
  CurrencyOption(code: 'USD', symbol: '\$', name: 'US Dollar'),
  CurrencyOption(code: 'EUR', symbol: '€', name: 'Euro'),
  CurrencyOption(code: 'GBP', symbol: '£', name: 'British Pound'),
  CurrencyOption(code: 'AED', symbol: 'AED', name: 'UAE Dirham'),
  CurrencyOption(code: 'SAR', symbol: 'SAR', name: 'Saudi Riyal'),
  CurrencyOption(code: 'INR', symbol: '₹', name: 'Indian Rupee'),
  CurrencyOption(code: 'CAD', symbol: 'C\$', name: 'Canadian Dollar'),
  CurrencyOption(code: 'AUD', symbol: 'A\$', name: 'Australian Dollar'),
  CurrencyOption(code: 'JPY', symbol: '¥', name: 'Japanese Yen'),
];

class _StarterBudgetDraft {
  _StarterBudgetDraft({
    required this.id,
    required this.name,
    required this.enabled,
    required double limit,
  }) : controller = TextEditingController(text: limit.round().toString());

  final String id;
  final String name;
  bool enabled;
  final TextEditingController controller;
}

/// Minimalist 4-page first-run setup flow gated before entering [AppShell].
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  final TextEditingController _currencySearchController = TextEditingController();
  final TextEditingController _walletNameController =
      TextEditingController(text: 'Cash Wallet');
  final TextEditingController _walletBalanceController =
      TextEditingController(text: '0');

  int _step = 0;
  String _selectedSymbol = 'Rs';
  int _monthStartDay = 1;
  String _weekStartDay = 'Monday';

  String _walletKind = 'Cash';
  int _walletColor = SaldoColors.walletPalette.first;

  late final List<_StarterBudgetDraft> _budgetDrafts;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _budgetDrafts = [
      _StarterBudgetDraft(id: 'groceries', name: 'Groceries', enabled: true, limit: 10000),
      _StarterBudgetDraft(id: 'dining-out', name: 'Food & Dining', enabled: true, limit: 6000),
      _StarterBudgetDraft(id: 'transport', name: 'Transport', enabled: true, limit: 5000),
      _StarterBudgetDraft(id: 'bills', name: 'Bills & Utilities', enabled: false, limit: 8000),
      _StarterBudgetDraft(id: 'shopping', name: 'Shopping', enabled: false, limit: 5000),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final state = SaldoScope.ledgerOf(context).state;
    _selectedSymbol = state.currencySymbol;
    _monthStartDay = state.monthStartDay;
    _weekStartDay = state.weekStartDay;
  }

  @override
  void dispose() {
    _pageController.dispose();
    _currencySearchController.dispose();
    _walletNameController.dispose();
    _walletBalanceController.dispose();
    for (final d in _budgetDrafts) {
      d.controller.dispose();
    }
    super.dispose();
  }

  double _parseAmount(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '')) ?? 0.0;

  void _finish({bool skipBudgets = false}) {
    final name = _walletNameController.text.trim();
    final primary = Account(
      id: 'acc-cash',
      name: name.isEmpty ? 'Cash Wallet' : name,
      kind: _walletKind,
      balance: _parseAmount(_walletBalanceController.text),
      isPrimary: true,
      colorValue: _walletColor,
    );

    List<BudgetCategory>? budgets;
    if (!skipBudgets) {
      final enabled = [
        for (final d in _budgetDrafts)
          if (d.enabled && _parseAmount(d.controller.text) > 0)
            BudgetCategory(
              id: d.id,
              name: d.name,
              spent: 0.0,
              limit: _parseAmount(d.controller.text),
            ),
      ];
      if (enabled.isNotEmpty) budgets = enabled;
    }

    SaldoScope.ledgerOf(context).completeOnboarding(
      currencySymbol: _selectedSymbol,
      monthStartDay: _monthStartDay,
      weekStartDay: _weekStartDay,
      wallets: [primary],
      budgets: budgets,
    );
  }

  void _goToStep(int target) {
    HapticFeedback.selectionClick();
    setState(() => _step = target.clamp(0, 3));
    _pageController.animateToPage(
      _step,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SaldoColors.stone,
      body: SafeArea(
        child: SaldoResponsiveFrame(
          maxWidth: 520,
          child: Column(
            children: [
              _buildTopBar(),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _buildCurrencyPage(),
                    _buildCyclePage(),
                    _buildWalletPage(),
                    _buildBudgetPage(),
                  ],
                ),
              ),
              _buildBottomBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: _step > 0
                ? IconButton(
                    tooltip: 'Back',
                    onPressed: () => _goToStep(_step - 1),
                    icon: const Icon(Icons.arrow_back_rounded, size: 21),
                  )
                : const Center(child: SaldoLogoMark(size: 28)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ExcludeSemantics(
              child: Container(
                height: 5,
                decoration: BoxDecoration(
                  color: SaldoColors.hairline,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: (_step + 1) / 4,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: SaldoColors.obsidian,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          TextButton(
            onPressed: () => _finish(skipBudgets: true),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              foregroundColor: SaldoColors.muted,
            ),
            child: const Text(
              'Skip',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontSize: 27,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.9,
                color: SaldoColors.obsidian,
              ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: const TextStyle(
            fontSize: 14,
            height: 1.35,
            color: SaldoColors.muted,
          ),
        ),
      ],
    );
  }

  Widget _minimalSurface({required Widget child, EdgeInsetsGeometry? padding}) {
    return Container(
      padding: padding ?? const EdgeInsets.all(18),
      decoration: ShapeDecoration(
        color: SaldoColors.paper,
        shape: SaldoTheme.squircle(
          24,
          const BorderSide(color: SaldoColors.hairline),
        ),
      ),
      child: child,
    );
  }

  Widget _buildCurrencyPage() {
    final q = _currencySearchController.text.trim().toLowerCase();
    final filtered = kSupportedCurrencies.where((c) {
      if (q.isEmpty) return true;
      return c.code.toLowerCase().contains(q) ||
          c.symbol.toLowerCase().contains(q) ||
          c.name.toLowerCase().contains(q);
    }).toList();

    return ListView(
      physics: SaldoTheme.smoothScrollPhysics,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        _buildHeader(
          'Preferred currency',
          'Used across wallets, budgets, and monthly stats.',
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _currencySearchController,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded, size: 18),
            hintText: 'Search (PKR, USD, EUR...)',
            filled: true,
            fillColor: SaldoColors.paper,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: SaldoColors.hairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: SaldoColors.hairline),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _minimalSurface(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (var i = 0; i < filtered.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, indent: 18, endIndent: 18),
                InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedSymbol = filtered[i].symbol);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _selectedSymbol == filtered[i].symbol
                                ? SaldoColors.obsidian
                                : SaldoColors.stone,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            filtered[i].symbol,
                            style: SaldoTheme.numericStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _selectedSymbol == filtered[i].symbol
                                  ? SaldoColors.paper
                                  : SaldoColors.obsidian,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                filtered[i].code,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: SaldoColors.obsidian,
                                ),
                              ),
                              Text(
                                filtered[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: SaldoColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_selectedSymbol == filtered[i].symbol)
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: SaldoColors.emeraldInk,
                          )
                        else
                          const Icon(
                            Icons.circle_outlined,
                            size: 20,
                            color: SaldoColors.hairline,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCyclePage() {
    return ListView(
      physics: SaldoTheme.smoothScrollPhysics,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        _buildHeader(
          'Billing cycle',
          'Choose when your monthly allowance and weekly stats reset.',
        ),
        const SizedBox(height: 20),
        _minimalSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Monthly reset day',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: SaldoColors.muted,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    'Day $_monthStartDay',
                    style: SaldoTheme.numericStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: SaldoColors.obsidian,
                    ),
                  ),
                  const Spacer(),
                  IconButton.filledTonal(
                    tooltip: 'Previous day',
                    onPressed: _monthStartDay > 1
                        ? () => setState(() => _monthStartDay--)
                        : null,
                    style: IconButton.styleFrom(
                      backgroundColor: SaldoColors.stone,
                      foregroundColor: SaldoColors.obsidian,
                    ),
                    icon: const Icon(Icons.remove_rounded, size: 19),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Next day',
                    onPressed: _monthStartDay < 28
                        ? () => setState(() => _monthStartDay++)
                        : null,
                    style: IconButton.styleFrom(
                      backgroundColor: SaldoColors.stone,
                      foregroundColor: SaldoColors.obsidian,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 19),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [1, 5, 10, 15, 25].map((day) {
                  final active = _monthStartDay == day;
                  return ChoiceChip(
                    label: Text(day == 1 ? '1st' : '${day}th'),
                    selected: active,
                    showCheckmark: false,
                    selectedColor: SaldoColors.obsidian,
                    backgroundColor: SaldoColors.stone,
                    side: BorderSide.none,
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: active ? SaldoColors.paper : SaldoColors.obsidian,
                    ),
                    onSelected: (_) => setState(() => _monthStartDay = day),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _minimalSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Week starts on',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: SaldoColors.muted,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: SaldoColors.stone,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: ['Monday', 'Sunday', 'Saturday'].map((day) {
                    final active = _weekStartDay == day;
                    return Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _weekStartDay = day);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color:
                                active ? SaldoColors.obsidian : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(
                            day.substring(0, 3),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: active
                                  ? SaldoColors.paper
                                  : SaldoColors.obsidian,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWalletPage() {
    return ListView(
      physics: SaldoTheme.smoothScrollPhysics,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        _buildHeader(
          'Create your wallet',
          'Start with one main wallet. You can add others anytime.',
        ),
        const SizedBox(height: 18),
        Row(
          children: ['Cash', 'Bank', 'Vault', 'Card'].map((kind) {
            final active = _walletKind == kind;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: kind == 'Card' ? 0 : 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _walletKind = kind;
                      if (_walletNameController.text.trim() == 'Cash Wallet' ||
                          _walletNameController.text.trim() == 'Bank Account' ||
                          _walletNameController.text.trim() == 'Savings Vault' ||
                          _walletNameController.text.trim() == 'Main Card') {
                        _walletNameController.text = switch (kind) {
                          'Bank' => 'Bank Account',
                          'Vault' => 'Savings Vault',
                          'Card' => 'Main Card',
                          _ => 'Cash Wallet',
                        };
                      }
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? SaldoColors.obsidian : SaldoColors.paper,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color:
                            active ? SaldoColors.obsidian : SaldoColors.hairline,
                      ),
                    ),
                    child: Text(
                      kind,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: active ? SaldoColors.paper : SaldoColors.obsidian,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        _minimalSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Wallet name',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: SaldoColors.muted,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _walletNameController,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
                decoration: const InputDecoration(
                  hintText: 'e.g. Cash Wallet',
                  filled: true,
                  fillColor: SaldoColors.stone,
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Current balance',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: SaldoColors.muted,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _walletBalanceController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                style: SaldoTheme.numericStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: SaldoColors.obsidian,
                ),
                decoration: InputDecoration(
                  prefixText: '$_selectedSymbol ',
                  prefixStyle: SaldoTheme.numericStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: SaldoColors.muted,
                  ),
                  hintText: '0',
                  filled: true,
                  fillColor: SaldoColors.stone,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 10,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [0, 5000, 25000].map((preset) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            label: Text(
                              preset == 0 ? '0' : '+${preset ~/ 1000}k',
                              style: SaldoTheme.numericStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            backgroundColor: SaldoColors.stone,
                            side: BorderSide.none,
                            onPressed: () {
                              final cur =
                                  _parseAmount(_walletBalanceController.text);
                              final next = preset == 0 ? 0.0 : cur + preset;
                              setState(() {
                                _walletBalanceController.text =
                                    next.round().toString();
                              });
                            },
                          ),
                        );
                      }).toList(),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: SaldoColors.walletPalette.take(4).map((hex) {
                        final active = _walletColor == hex;
                        return GestureDetector(
                          onTap: () => setState(() => _walletColor = hex),
                          child: Container(
                            width: 22,
                            height: 22,
                            margin: const EdgeInsets.only(left: 6),
                            decoration: BoxDecoration(
                              color: Color(hex),
                              shape: BoxShape.circle,
                              border: active
                                  ? Border.all(
                                      color: SaldoColors.obsidian,
                                      width: 2,
                                    )
                                  : null,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBudgetPage() {
    final totalPlanned = _budgetDrafts.fold<double>(
      0.0,
      (sum, d) => sum + (d.enabled ? _parseAmount(d.controller.text) : 0.0),
    );

    return ListView(
      physics: SaldoTheme.smoothScrollPhysics,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        _buildHeader(
          'Monthly budget',
          'Optional starter limits to track each month.',
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: ShapeDecoration(
            color: SaldoColors.emeraldSoft,
            shape: SaldoTheme.squircle(18),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Monthly target',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: SaldoColors.emeraldInk,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatCompactCurrency(totalPlanned, symbol: _selectedSymbol),
                    style: SaldoTheme.numericStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: SaldoColors.emeraldInk,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _minimalSurface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            children: [
              for (var i = 0; i < _budgetDrafts.length; i++) ...[
                if (i > 0) const Divider(height: 12),
                Row(
                  children: [
                    Checkbox(
                      value: _budgetDrafts[i].enabled,
                      activeColor: SaldoColors.obsidian,
                      checkColor: SaldoColors.paper,
                      onChanged: (v) => setState(
                        () => _budgetDrafts[i].enabled = v ?? false,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        _budgetDrafts[i].name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: SaldoColors.obsidian,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 108,
                      child: TextField(
                        controller: _budgetDrafts[i].controller,
                        enabled: _budgetDrafts[i].enabled,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        style: SaldoTheme.numericStyle(fontSize: 13),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: SaldoColors.stone,
                          prefixText: '$_selectedSymbol ',
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar() {
    final isLast = _step == 3;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: SaldoColors.obsidian,
                foregroundColor: SaldoColors.paper,
                shape: const StadiumBorder(),
              ),
              onPressed: () {
                if (isLast) {
                  _finish(skipBudgets: false);
                } else {
                  _goToStep(_step + 1);
                }
              },
              child: Text(
                isLast ? 'Finish & Start Tracking' : 'Continue',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (isLast) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => _finish(skipBudgets: true),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                foregroundColor: SaldoColors.muted,
              ),
              child: const Text(
                'Skip budget for now',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
