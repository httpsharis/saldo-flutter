/// Tactile calculator-keypad & AI quick-fill add/edit sheet for Saldo.
library;

import 'package:flutter/material.dart';

import '../../core/format/money_format.dart';
import '../../core/math/expression_evaluator.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';
import '../splits/split_composer.dart';

/// Presents the Add or Edit transaction bottom sheet.
Future<void> showQuickAddSheet(
  BuildContext context, {
  EntryType initialType = EntryType.expense,
  LedgerEntry? existingEntry,
  bool openAiScanner = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: SaldoColors.stone,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _QuickAddSheet(
      initialType: initialType,
      existingEntry: existingEntry,
      openAiScanner: openAiScanner,
    ),
  );
}

class _QuickAddSheet extends StatefulWidget {
  const _QuickAddSheet({
    required this.initialType,
    this.existingEntry,
    this.openAiScanner = false,
  });

  final EntryType initialType;
  final LedgerEntry? existingEntry;
  final bool openAiScanner;

  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  static const List<String> _defaultExpenseCategories = [
    'Food & Dining',
    'Groceries',
    'Transport',
    'Bills',
    'Shopping',
  ];

  static const List<String> _incomeCategories = [
    'Income',
    'Freelance',
    'Refund',
    'Other',
  ];

  late EntryType _type;
  late String _category;
  String _expression = '';
  String? _accountId;
  String? _toAccountId;
  bool _splitEnabled = false;
  bool _separateFromWallet = false;
  SplitDraft _splitDraft = const SplitDraft(affectWallet: false);
  bool _showCalc = false;
  late bool _showAiFill;
  String? _aiError;
  String? _payableError;

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _aiPromptController = TextEditingController();
  final TextEditingController _payablePersonController =
      TextEditingController();

  bool get _isEditing => widget.existingEntry != null;

  @override
  void initState() {
    super.initState();
    _showAiFill = widget.openAiScanner;

    final existing = widget.existingEntry;
    if (existing != null) {
      _type = existing.type;
      _category = existing.category;
      _expression = _formatNumberForExpression(existing.amount);
      _accountId = existing.accountId;
      _toAccountId = existing.toAccountId;
      _splitEnabled = existing.isSplit;
      final parsedFriends = (existing.splitWith ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      _splitDraft = SplitDraft(
        friends: parsedFriends,
        affectWallet: true,
      );
      _titleController.text = existing.title;
    } else {
      _type = widget.initialType;
      _category = switch (_type) {
        EntryType.expense => 'Food & Dining',
        EntryType.income => 'Income',
        EntryType.transfer => 'Transfer',
      };
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final accounts = SaldoScope.ledgerOf(context).state.accounts;
    if (accounts.isEmpty) return;

    _accountId ??= accounts
        .firstWhere((a) => a.isPrimary, orElse: () => accounts.first)
        .id;

    if (_toAccountId == null && accounts.length > 1) {
      _toAccountId = accounts
          .firstWhere(
            (a) => a.id != _accountId,
            orElse: () => accounts.first,
          )
          .id;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _aiPromptController.dispose();
    _payablePersonController.dispose();
    super.dispose();
  }

  double? get _evaluatedAmount => ExpressionEvaluator.evaluate(_expression);

  static String _formatNumberForExpression(double value) {
    if (value == value.roundToDouble()) {
      return value.round().toString();
    }
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  List<String> _buildCategories(LedgerState state) {
    if (_type == EntryType.income) {
      final list = [..._incomeCategories];
      if (!list.any((c) => c.toLowerCase() == _category.toLowerCase())) {
        list.insert(0, _category);
      }
      return list;
    }

    final seen = <String>{};
    final result = <String>[];
    void addUnique(String value) {
      final key = value.trim().toLowerCase();
      if (key.isEmpty || seen.contains(key)) return;
      seen.add(key);
      result.add(value.trim());
    }

    for (final cat in _defaultExpenseCategories) {
      addUnique(cat);
    }
    for (final budget in state.budgets) {
      addUnique(budget.name);
    }
    if (_type == EntryType.expense) {
      addUnique(_category);
    }
    return result;
  }

  void _selectType(EntryType next) {
    if (_type == next) return;
    setState(() {
      _type = next;
      _category = switch (next) {
        EntryType.expense => 'Food & Dining',
        EntryType.income => 'Income',
        EntryType.transfer => 'Transfer',
      };
      if (next != EntryType.expense) {
        _splitEnabled = false;
      }
    });
  }

  void _appendToken(String token) {
    setState(() {
      const operators = {'+', '-', '×', '÷'};
      if (operators.contains(token)) {
        if (_expression.isEmpty) return;
        final last = _expression[_expression.length - 1];
        if (operators.contains(last)) {
          _expression =
              '${_expression.substring(0, _expression.length - 1)}$token';
          return;
        }
        _expression += token;
        return;
      }

      if (token == '.') {
        final currentSegment = _expression.split(RegExp(r'[+\-×÷]')).last;
        if (currentSegment.contains('.')) return;
        _expression += currentSegment.isEmpty ? '0.' : '.';
        return;
      }

      if (_expression == '0') {
        _expression = token;
      } else {
        _expression += token;
      }
    });
  }

  void _backspace() {
    if (_expression.isEmpty) return;
    setState(() {
      _expression = _expression.substring(0, _expression.length - 1);
    });
  }

  void _evaluateEquals() {
    final result = _evaluatedAmount;
    if (result == null) return;
    setState(() {
      _expression = _formatNumberForExpression(result);
    });
  }

  void _applySampleReceipt() {
    setState(() {
      _type = EntryType.expense;
      _expression = '8940';
      _category = 'Groceries';
      _titleController.text = 'Esajee Supermarket';
      _splitEnabled = false;
      _splitDraft = const SplitDraft(affectWallet: true);
      _aiError = null;
      _showAiFill = false;
    });
  }

  void _applyNaturalPrompt() {
    final raw = _aiPromptController.text.trim();
    if (raw.isEmpty) {
      setState(() => _aiError = 'Type e.g. "350 coffee" or "4800 dinner with Ali & Hamza".');
      return;
    }

    final numberMatch =
        RegExp(r'(\d+(?:,\d{3})*(?:\.\d+)?)').firstMatch(raw);
    if (numberMatch == null) {
      setState(() => _aiError = 'Include an amount, e.g. "350 coffee".');
      return;
    }

    final amount = double.tryParse(numberMatch.group(1)!.replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      setState(() => _aiError = 'Enter an amount greater than 0.');
      return;
    }

    final lower = raw.toLowerCase();
    final isIncome = RegExp(
      r'\b(received|salary|freelance|income|refund|bonus)\b',
    ).hasMatch(lower);

    var parsedPeople = const <String>[];
    var splitEnabled = false;

    final withMatch =
        RegExp(r'\bwith\s+([a-zA-Z0-9\s,&]+)$', caseSensitive: false)
            .firstMatch(raw);
    if (!isIncome && withMatch != null) {
      final people = withMatch
          .group(1)!
          .split(RegExp(r',|&|\band\b', caseSensitive: false))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .map(_titleCase)
          .toList();
      if (people.isNotEmpty) {
        splitEnabled = true;
        parsedPeople = people;
      }
    }

    final category = isIncome ? 'Income' : _inferCategory(lower);
    final title = _extractTitle(
      raw,
      numberMatch: numberMatch,
      withMatch: withMatch,
      fallback: category,
    );

    setState(() {
      _type = isIncome ? EntryType.income : EntryType.expense;
      _expression = _formatNumberForExpression(amount);
      _category = category;
      _titleController.text = title;
      _splitEnabled = splitEnabled;
      _splitDraft = SplitDraft(
        friends: parsedPeople,
        affectWallet: true,
      );
      _aiPromptController.clear();
      _aiError = null;
      _showAiFill = false;
    });
  }

  static String _inferCategory(String lower) {
    if (RegExp(r'\b(grocer|grocery|groceries|mart|supermarket|milk|bread|fruit)\b')
        .hasMatch(lower)) {
      return 'Groceries';
    }
    if (RegExp(r'\b(fuel|petrol|uber|careem|indrive|metro|bus|ride|taxi)\b')
        .hasMatch(lower)) {
      return 'Transport';
    }
    if (RegExp(r'\b(bill|bills|electric|electricity|gas|water|internet|wifi|phone)\b')
        .hasMatch(lower)) {
      return 'Bills';
    }
    if (RegExp(r'\b(shop|shopping|clothes|shoes|amazon|order)\b')
        .hasMatch(lower)) {
      return 'Shopping';
    }
    if (RegExp(
            r'\b(lunch|dinner|breakfast|coffee|tea|cafe|food|biryani|pizza|burger|meal)\b')
        .hasMatch(lower)) {
      return 'Food & Dining';
    }
    return 'Food & Dining';
  }

  static String _extractTitle(
    String input, {
    required RegExpMatch numberMatch,
    required RegExpMatch? withMatch,
    required String fallback,
  }) {
    var cleaned = input;
    if (withMatch != null) {
      cleaned = cleaned.substring(0, withMatch.start);
    }
    cleaned = cleaned.replaceFirst(numberMatch.group(0)!, ' ');
    cleaned = cleaned.replaceAll(
      RegExp(
        r'\b(paid|spent|logged|bought|received|got|split|for|on|at|rs|pkr)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    cleaned = cleaned.replaceAll(RegExp(r'[^a-zA-Z0-9\s\x27-]'), ' ');
    final words =
        cleaned.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return fallback;
    return words.map(_titleCase).join(' ');
  }

  static String _titleCase(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return trimmed;
    return trimmed
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
        .join(' ');
  }

  Future<void> _pickAccount(
    List<Account> accounts,
    String currencySymbol, {
    bool isDestination = false,
  }) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: SaldoColors.stone,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final selectedId = isDestination ? _toAccountId : _accountId;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isDestination ? 'Destination account' : 'Source account',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                ...accounts.map((account) {
                  final active = account.id == selectedId;
                  return ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    tileColor: active ? SaldoColors.paper : Colors.transparent,
                    title: Text(
                      account.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(account.kind),
                    trailing: Text(
                      formatCompactCurrency(
                        account.balance,
                        symbol: currencySymbol,
                      ),
                      style: SaldoTheme.numericStyle(fontSize: 13),
                    ),
                    onTap: () => Navigator.of(ctx).pop(account.id),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );

    if (picked == null || !mounted) return;
    setState(() {
      if (isDestination) {
        _toAccountId = picked;
      } else {
        _accountId = picked;
      }
    });
  }

  void _deleteExisting(LedgerController ledger) {
    final existing = widget.existingEntry;
    if (existing == null) return;
    ledger.deleteEntry(existing.id);
    Navigator.of(context).pop();
  }

  void _submit() {
    final amount = _evaluatedAmount ?? 0.0;
    if (amount <= 0) return;

    final ledger = SaldoScope.ledgerOf(context);
    final accounts = ledger.state.accounts;
    final sourceId =
        _accountId ?? (accounts.isNotEmpty ? accounts.first.id : 'acc-checking');

    String? destinationId;
    if (_type == EntryType.transfer) {
      destinationId = _toAccountId;
      if (destinationId == sourceId && accounts.length > 1) {
        destinationId = accounts
            .firstWhere((a) => a.id != sourceId, orElse: () => accounts.first)
            .id;
      }
    }

    final resolvedCategory =
        _type == EntryType.transfer ? 'Transfer' : _category;
    final title = _titleController.text.trim().isNotEmpty
        ? _titleController.text.trim()
        : (_type == EntryType.transfer
            ? 'Account Transfer'
            : resolvedCategory);
    final isSplit = _type == EntryType.expense &&
        _splitEnabled &&
        _splitDraft.friends.isNotEmpty;
    final splitWithText = _splitDraft.friends.join(', ');
    final splitWays = isSplit ? (_splitDraft.friends.length + 1) : 1;

    if (_separateFromWallet && _type == EntryType.expense && !_isEditing) {
      final person = _payablePersonController.text.trim();
      if (person.isEmpty) {
        setState(() {
          _payableError = 'Enter who you owe (e.g. Ali) to keep separate.';
        });
        return;
      }
      ledger.addObligation(
        personName: person,
        note: _titleController.text.trim().isEmpty
            ? resolvedCategory
            : _titleController.text.trim(),
        amount: amount,
        owesYou: false,
        paidBy: person,
        participantCount: 1,
        syncedToWallet: false,
      );
      Navigator.of(context).pop();
      return;
    }

    final existing = widget.existingEntry;
    if (existing != null) {
      ledger.updateEntry(
        LedgerEntry(
          id: existing.id,
          type: _type,
          amount: amount,
          title: title,
          category: resolvedCategory,
          accountId: sourceId,
          toAccountId: destinationId,
          note: existing.note,
          timestamp: existing.timestamp,
          isSplit: isSplit,
          splitWays: splitWays,
          splitWith: isSplit && splitWithText.isNotEmpty ? splitWithText : null,
        ),
      );
    } else if (isSplit) {
      ledger.createSplitBill(
        totalAmount: amount,
        title: title,
        friends: _splitDraft.friends,
        paidBy: _splitDraft.paidBy,
        splitEqually: _splitDraft.splitEqually,
        customShares: _splitDraft.customShares,
        affectWallet: _splitDraft.affectWallet,
        accountId: sourceId,
        category: resolvedCategory,
        groupName: _splitDraft.groupName,
        saveGroupName: _splitDraft.saveGroupName,
      );
    } else {
      ledger.addEntry(
        type: _type,
        amount: amount,
        title: title,
        category: resolvedCategory,
        accountId: sourceId,
        toAccountId: destinationId,
      );
    }

    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);
    final state = ledger.state;
    final accounts = state.accounts;
    final amount = _evaluatedAmount ?? 0.0;
    final canSubmit = amount > 0;
    final categories = _buildCategories(state);

    final sourceAccount = accounts.firstWhere(
      (a) => a.id == _accountId,
      orElse: () => accounts.first,
    );
    final destAccount = accounts.firstWhere(
      (a) => a.id == _toAccountId,
      orElse: () => accounts.last,
    );

    final hasExpressionOps = _expression.contains(RegExp(r'[+\-×÷]'));

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        physics: SaldoTheme.smoothScrollPhysics,
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          MediaQuery.paddingOf(context).bottom + 14,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: SaldoColors.hairline,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isEditing ? 'Edit entry' : 'New entry',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (_isEditing)
                  IconButton(
                    tooltip: 'Delete entry',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    onPressed: () => _deleteExisting(ledger),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: SaldoColors.coralInk,
                      size: 21,
                    ),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    foregroundColor: SaldoColors.muted,
                  ),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _AiQuickFillCard(
              expanded: _showAiFill,
              controller: _aiPromptController,
              errorText: _aiError,
              onToggle: () => setState(() {
                _showAiFill = !_showAiFill;
                _aiError = null;
              }),
              onChanged: () {
                if (_aiError != null) setState(() => _aiError = null);
              },
              onSampleReceipt: _applySampleReceipt,
              onApply: _applyNaturalPrompt,
            ),
            const SizedBox(height: 8),
            _TypeSegmentSwitch(
              selected: _type,
              onChanged: _selectType,
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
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
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (hasExpressionOps || _expression.isNotEmpty)
                              Text(
                                hasExpressionOps
                                    ? _expression
                                    : 'Amount',
                                style: SaldoTheme.numericStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: SaldoColors.muted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            DimmedAmountText(
                              amount: amount,
                              symbol: state.currencySymbol,
                              style: SaldoTheme.numericStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.8,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_expression.isNotEmpty)
                        Semantics(
                          button: true,
                          label: 'Clear amount',
                          child: InkWell(
                            onTap: () => setState(() => _expression = ''),
                            borderRadius: BorderRadius.circular(999),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              child: const Center(
                                child: Text(
                                  'Clear',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: SaldoColors.muted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 4),
                      Semantics(
                        button: true,
                        selected: _showCalc,
                        label: 'Toggle calculator operators',
                        child: InkWell(
                          onTap: () => setState(() => _showCalc = !_showCalc),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: _showCalc
                                  ? SaldoColors.obsidian
                                  : SaldoColors.stone,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: _showCalc
                                    ? SaldoColors.obsidian
                                    : SaldoColors.hairline,
                              ),
                            ),
                            child: Text(
                              'Calc',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _showCalc
                                    ? SaldoColors.paper
                                    : SaldoColors.obsidian,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _titleController,
                    textInputAction: TextInputAction.done,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: SaldoColors.obsidian,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: SaldoColors.stone,
                      hintText: 'Note or merchant (optional)',
                      hintStyle: TextStyle(
                        color: SaldoColors.muted,
                        fontSize: 13,
                      ),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_type != EntryType.transfer) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < categories.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      _CategoryChip(
                        label: categories[i],
                        selected: categories[i].toLowerCase() ==
                            _category.toLowerCase(),
                        onTap: () => setState(() => _category = categories[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _SelectionChip(
                  icon: Icons.account_balance_wallet_outlined,
                  label: sourceAccount.name,
                  semanticLabel: 'Account: ${sourceAccount.name}',
                  onTap: () => _pickAccount(accounts, state.currencySymbol),
                ),
                if (_type == EntryType.transfer)
                  _SelectionChip(
                    icon: Icons.arrow_forward_rounded,
                    label: 'To: ${destAccount.name}',
                    semanticLabel: 'Destination account: ${destAccount.name}',
                    onTap: () => _pickAccount(
                      accounts,
                      state.currencySymbol,
                      isDestination: true,
                    ),
                  ),
                if (_type == EntryType.expense) ...[
                  _SelectionChip(
                    icon: Icons.call_split_rounded,
                    label: _splitEnabled && _splitDraft.friends.isNotEmpty
                        ? 'Split (${_splitDraft.friends.length + 1} people)'
                        : '+ Split',
                    semanticLabel: 'Toggle split expense',
                    backgroundColor:
                        _splitEnabled ? SaldoColors.goldSoft : SaldoColors.paper,
                    borderColor: SaldoColors.gold,
                    foregroundColor: SaldoColors.obsidian,
                    iconColor: SaldoColors.goldInk,
                    onTap: () => setState(() {
                      _splitEnabled = !_splitEnabled;
                      if (_splitEnabled) {
                        _separateFromWallet = false;
                        _payableError = null;
                      }
                    }),
                  ),
                  if (!_isEditing)
                    _SelectionChip(
                      icon: Icons.account_balance_wallet_outlined,
                      label: _separateFromWallet
                          ? 'Payable · Separate'
                          : 'Keep separate',
                      semanticLabel: 'Separate payable from main balance',
                      backgroundColor: _separateFromWallet
                          ? SaldoColors.emeraldSoft
                          : SaldoColors.paper,
                      borderColor: _separateFromWallet
                          ? SaldoColors.emerald
                          : SaldoColors.hairline,
                      foregroundColor: _separateFromWallet
                          ? SaldoColors.emeraldInk
                          : SaldoColors.obsidian,
                      iconColor: _separateFromWallet
                          ? SaldoColors.emeraldInk
                          : SaldoColors.muted,
                      onTap: () => setState(() {
                        _separateFromWallet = !_separateFromWallet;
                        _payableError = null;
                        if (_separateFromWallet) {
                          _splitEnabled = false;
                          if (_payablePersonController.text.trim().isEmpty &&
                              _titleController.text.trim().isNotEmpty) {
                            _payablePersonController.text =
                                _titleController.text.trim();
                          }
                        }
                      }),
                    ),
                ],
              ],
            ),
            if (_type == EntryType.expense &&
                !_isEditing &&
                _separateFromWallet) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: ShapeDecoration(
                  color: SaldoColors.paper,
                  shape: SaldoTheme.squircle(
                    18,
                    const BorderSide(color: SaldoColors.emerald),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Payable · Separate from main balance',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: SaldoColors.obsidian,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Saved under Splits → You owe without deducting from your main wallet.',
                      style: TextStyle(fontSize: 11, color: SaldoColors.muted),
                    ),
                    const SizedBox(height: 8),
                    if (state.knownFriends.isNotEmpty) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: state.knownFriends.map((friend) {
                          final active =
                              _payablePersonController.text.trim().toLowerCase() ==
                                  friend.toLowerCase();
                          return ChoiceChip(
                            label: Text(friend),
                            selected: active,
                            selectedColor: SaldoColors.obsidian,
                            backgroundColor: SaldoColors.stone,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: active
                                  ? SaldoColors.paper
                                  : SaldoColors.obsidian,
                            ),
                            onSelected: (_) => setState(() {
                              _payablePersonController.text = friend;
                              _payableError = null;
                            }),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      controller: _payablePersonController,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) {
                        if (_payableError != null) {
                          setState(() => _payableError = null);
                        }
                      },
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Who do you owe?',
                        hintText: 'e.g. Ali',
                      ),
                    ),
                    if (_payableError != null) ...[
                      const SizedBox(height: 6),
                      Semantics(
                        container: true,
                        liveRegion: true,
                        child: Text(
                          _payableError!,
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
            ],
            if (_type == EntryType.expense && _splitEnabled) ...[
              const SizedBox(height: 8),
              SplitComposerPanel(
                totalAmount: amount,
                currencySymbol: state.currencySymbol,
                knownFriends: state.knownFriends,
                groups: state.splitGroups,
                draft: _splitDraft,
                onChanged: (next) => setState(() => _splitDraft = next),
              ),
            ],
            const SizedBox(height: 8),
            _CompactKeypad(
              showCalc: _showCalc,
              onToken: _appendToken,
              onBackspace: _backspace,
              onEquals: _evaluateEquals,
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: canSubmit ? _submit : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: SaldoColors.emerald,
                disabledBackgroundColor: SaldoColors.track,
                foregroundColor: SaldoColors.obsidian,
                disabledForegroundColor: SaldoColors.muted,
                minimumSize: const Size(double.infinity, 48),
                shape: const StadiumBorder(),
                elevation: 0,
              ),
              child: Text(
                _isEditing
                    ? 'Save Changes · ${formatCompactCurrency(amount, symbol: state.currencySymbol)}'
                    : (_separateFromWallet && _type == EntryType.expense)
                        ? 'Save Payable · ${formatCompactCurrency(amount, symbol: state.currencySymbol)}'
                        : 'Save · ${formatCompactCurrency(amount, symbol: state.currencySymbol)}',
                style: SaldoTheme.numericStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: canSubmit ? SaldoColors.obsidian : SaldoColors.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiQuickFillCard extends StatelessWidget {
  const _AiQuickFillCard({
    required this.expanded,
    required this.controller,
    required this.errorText,
    required this.onToggle,
    required this.onChanged,
    required this.onSampleReceipt,
    required this.onApply,
  });

  final bool expanded;
  final TextEditingController controller;
  final String? errorText;
  final VoidCallback onToggle;
  final VoidCallback onChanged;
  final VoidCallback onSampleReceipt;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: ShapeDecoration(
        color: SaldoColors.paper,
        shape: SaldoTheme.squircle(
          18,
          const BorderSide(color: SaldoColors.hairline),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            label: 'AI or Scan Receipt quick-fill',
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_outlined,
                        size: 16,
                        color: SaldoColors.emeraldInk,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'AI / Scan Receipt',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: SaldoColors.obsidian,
                          ),
                        ),
                      ),
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: SaldoColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1, indent: 12, endIndent: 12),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) => onChanged(),
                          onSubmitted: (_) => onApply(),
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor: SaldoColors.stone,
                            hintText: '"350 coffee" or "4800 dinner with Ali"',
                            hintStyle: TextStyle(
                              fontSize: 12,
                              color: SaldoColors.muted,
                            ),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: onApply,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: SaldoColors.obsidian,
                          foregroundColor: SaldoColors.paper,
                          minimumSize: const Size(68, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: const StadiumBorder(),
                        ),
                        child: const Text(
                          'Apply',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: onSampleReceipt,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        backgroundColor: SaldoColors.stone,
                        foregroundColor: SaldoColors.obsidian,
                        side: const BorderSide(color: SaldoColors.hairline),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(
                        Icons.document_scanner_outlined,
                        size: 15,
                      ),
                      label: const Text(
                        'Sample Receipt (Esajee Rs 8,940)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 6),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Text(
                        errorText!,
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
          ],
        ],
      ),
    );
  }
}

class _TypeSegmentSwitch extends StatelessWidget {
  const _TypeSegmentSwitch({
    required this.selected,
    required this.onChanged,
  });

  final EntryType selected;
  final ValueChanged<EntryType> onChanged;

  @override
  Widget build(BuildContext context) {
    const items = [
      (EntryType.expense, 'Expense'),
      (EntryType.income, 'Income'),
      (EntryType.transfer, 'Transfer'),
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: SaldoColors.well,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: items.map((item) {
          final isSelected = item.$1 == selected;
          return Expanded(
            child: Semantics(
              button: true,
              selected: isSelected,
              label: '${item.$2} entry type',
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => onChanged(item.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? SaldoColors.obsidian
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    item.$2,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isSelected ? SaldoColors.paper : SaldoColors.muted,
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

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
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
      label: 'Category $label',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? SaldoColors.obsidian : SaldoColors.paper,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? SaldoColors.obsidian : SaldoColors.hairline,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? SaldoColors.paper : SaldoColors.obsidian,
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectionChip extends StatelessWidget {
  const _SelectionChip({
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.backgroundColor = SaldoColors.paper,
    this.borderColor = SaldoColors.hairline,
    this.foregroundColor = SaldoColors.obsidian,
    this.iconColor = SaldoColors.muted,
  });

  final IconData icon;
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: foregroundColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactKeypad extends StatelessWidget {
  const _CompactKeypad({
    required this.showCalc,
    required this.onToken,
    required this.onBackspace,
    required this.onEquals,
  });

  final bool showCalc;
  final ValueChanged<String> onToken;
  final VoidCallback onBackspace;
  final VoidCallback onEquals;

  @override
  Widget build(BuildContext context) {
    const numberRows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', 'BACKSPACE'],
    ];
    const operators = ['+', '-', '×', '÷', '='];

    return Column(
      children: [
        if (showCalc) ...[
          Row(
            children: [
              for (var i = 0; i < operators.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _KeypadTile(
                    semanticLabel:
                        operators[i] == '=' ? 'Evaluate' : operators[i],
                    isOperator: true,
                    onTap: operators[i] == '='
                        ? onEquals
                        : () => onToken(operators[i]),
                    child: Text(
                      operators[i],
                      style: SaldoTheme.numericStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: SaldoColors.paper,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
        ],
        for (var r = 0; r < numberRows.length; r++) ...[
          if (r > 0) const SizedBox(height: 6),
          Row(
            children: [
              for (var c = 0; c < numberRows[r].length; c++) ...[
                if (c > 0) const SizedBox(width: 6),
                Expanded(
                  child: _buildNumberKey(numberRows[r][c]),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildNumberKey(String token) {
    if (token == 'BACKSPACE') {
      return _KeypadTile(
        key: const Key('keypad_backspace'),
        semanticLabel: 'Backspace',
        isOperator: false,
        onTap: onBackspace,
        child: const Icon(
          Icons.backspace_outlined,
          size: 18,
          color: SaldoColors.obsidian,
        ),
      );
    }

    return _KeypadTile(
      semanticLabel: token == '.' ? 'Decimal point' : token,
      isOperator: false,
      onTap: () => onToken(token),
      child: Text(
        token,
        style: SaldoTheme.numericStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: SaldoColors.obsidian,
        ),
      ),
    );
  }
}

class _KeypadTile extends StatelessWidget {
  const _KeypadTile({
    super.key,
    required this.semanticLabel,
    required this.isOperator,
    required this.onTap,
    required this.child,
  });

  final String semanticLabel;
  final bool isOperator;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: isOperator ? SaldoColors.obsidian : SaldoColors.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: isOperator
              ? BorderSide.none
              : const BorderSide(color: SaldoColors.hairline),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 44,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
