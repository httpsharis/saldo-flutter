/// Unified, plain-English Person & Group Split composer used across both
/// Quick Add and the dedicated Splits screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';

/// Live split configuration state produced by [SplitComposerPanel].
@immutable
class SplitDraft {
  const SplitDraft({
    this.friends = const [],
    this.paidBy = 'You',
    this.splitEqually = true,
    this.customShares = const {},
    this.affectWallet = true,
    this.groupName,
    this.saveGroupName,
  });

  final List<String> friends;
  final String paidBy;
  final bool splitEqually;
  final Map<String, double> customShares;
  final bool affectWallet;
  final String? groupName;
  final String? saveGroupName;

  bool get isValid => friends.isNotEmpty;

  SplitDraft copyWith({
    List<String>? friends,
    String? paidBy,
    bool? splitEqually,
    Map<String, double>? customShares,
    bool? affectWallet,
    String? groupName,
    bool clearGroupName = false,
    String? saveGroupName,
    bool clearSaveGroupName = false,
  }) {
    return SplitDraft(
      friends: friends ?? this.friends,
      paidBy: paidBy ?? this.paidBy,
      splitEqually: splitEqually ?? this.splitEqually,
      customShares: customShares ?? this.customShares,
      affectWallet: affectWallet ?? this.affectWallet,
      groupName: clearGroupName ? null : (groupName ?? this.groupName),
      saveGroupName:
          clearSaveGroupName ? null : (saveGroupName ?? this.saveGroupName),
    );
  }
}

/// Presents a streamlined New Split sheet from the Splits screen.
Future<void> showSplitBillSheet(
  BuildContext context, {
  SplitGroup? initialGroup,
  String? initialFriend,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: SaldoColors.stone,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _NewSplitSheet(
      initialGroup: initialGroup,
      initialFriend: initialFriend,
    ),
  );
}

class _NewSplitSheet extends StatefulWidget {
  const _NewSplitSheet({
    this.initialGroup,
    this.initialFriend,
  });

  final SplitGroup? initialGroup;
  final String? initialFriend;

  @override
  State<_NewSplitSheet> createState() => _NewSplitSheetState();
}

class _NewSplitSheetState extends State<_NewSplitSheet> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _directPersonController = TextEditingController();
  late SplitDraft _draft;
  bool _directIouMode = false;
  bool _directOwesYou = false;
  bool _directKeepSeparate = true;
  String? _selectedAccountId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initialFriends = widget.initialGroup != null
        ? List<String>.from(widget.initialGroup!.members)
        : (widget.initialFriend != null && widget.initialFriend!.trim().isNotEmpty)
            ? [widget.initialFriend!.trim()]
            : const <String>[];
    if (widget.initialFriend != null &&
        widget.initialFriend!.trim().isNotEmpty) {
      _directPersonController.text = widget.initialFriend!.trim();
    }
    _draft = SplitDraft(
      friends: initialFriends,
      groupName: widget.initialGroup?.name,
      affectWallet: false,
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _titleController.dispose();
    _directPersonController.dispose();
    super.dispose();
  }

  void _save(LedgerController ledger) {
    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter amount above 0.');
      return;
    }

    if (_directIouMode) {
      final person = _directPersonController.text.trim();
      if (person.isEmpty) {
        setState(() => _error = 'Enter friend name (e.g. Ali).');
        return;
      }
      final note = _titleController.text.trim().isEmpty
          ? (_directOwesYou ? 'Receivable' : 'Payable')
          : _titleController.text.trim();
      final deductOrRecord = !_directKeepSeparate;
      ledger.addObligation(
        personName: person,
        note: note,
        amount: amount,
        owesYou: _directOwesYou,
        paidBy: _directOwesYou ? 'You' : person,
        totalBillAmount: amount,
        participantCount: 1,
        syncedToWallet: deductOrRecord,
      );
      if (deductOrRecord) {
        final targetId = _selectedAccountId ??
            (ledger.state.accounts.isNotEmpty
                ? ledger.state.accounts.first.id
                : 'acc-cash');
        ledger.addEntry(
          type: _directOwesYou ? EntryType.expense : EntryType.income,
          amount: amount,
          title: '$note ($person)',
          category: 'Split',
          accountId: targetId,
          splitEvenly: true,
          splitWays: 1,
          splitWith: person,
          recordSplitObligation: false,
        );
      }
      Navigator.of(context).pop();
      return;
    }

    if (_draft.friends.isEmpty) {
      setState(() => _error = 'Pick or add at least one friend or group.');
      return;
    }

    ledger.createSplitBill(
      totalAmount: amount,
      title: _titleController.text.trim().isEmpty
          ? 'Shared bill'
          : _titleController.text.trim(),
      friends: _draft.friends,
      paidBy: _draft.paidBy,
      splitEqually: _draft.splitEqually,
      customShares: _draft.customShares,
      affectWallet: _draft.affectWallet,
      accountId: _selectedAccountId,
      groupName: _draft.groupName,
      saveGroupName: _draft.saveGroupName,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = SaldoScope.ledgerOf(context);
    final state = ledger.state;
    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '')) ??
            0.0;
    final accounts = state.accounts;
    final selectedAccount = accounts.firstWhere(
      (a) => a.id == _selectedAccountId,
      orElse: () => accounts.first,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        physics: SaldoTheme.smoothScrollPhysics,
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.paddingOf(context).bottom + 18,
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
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'New Split',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: SaldoColors.well,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Split Bill',
                      selected: !_directIouMode,
                      onTap: () => setState(() {
                        _directIouMode = false;
                        _error = null;
                      }),
                    ),
                  ),
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Direct IOU',
                      selected: _directIouMode,
                      onTap: () => setState(() {
                        _directIouMode = true;
                        _error = null;
                      }),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(
                color: SaldoColors.paper,
                shape: SaldoTheme.squircle(
                  20,
                  const BorderSide(color: SaldoColors.hairline),
                ),
              ),
              child: Column(
                children: [
                  TextField(
                    controller: _amountController,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() => _error = null),
                    style: SaldoTheme.numericStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                    decoration: InputDecoration(
                      prefixText: '${state.currencySymbol} ',
                      prefixStyle: SaldoTheme.numericStyle(
                        fontSize: 22,
                        color: SaldoColors.muted,
                      ),
                      hintText: '0',
                      labelText: 'Total bill amount',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                    ),
                  ),
                  const Divider(height: 12),
                  TextField(
                    controller: _titleController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'What was this for? (e.g. Dinner, Cab, Snacks)',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_directIouMode) ...[
              Container(
                padding: const EdgeInsets.all(14),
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
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('You owe (Payable)')),
                            selected: !_directOwesYou,
                            selectedColor: SaldoColors.obsidian,
                            backgroundColor: SaldoColors.stone,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: !_directOwesYou
                                  ? SaldoColors.paper
                                  : SaldoColors.obsidian,
                            ),
                            onSelected: (_) =>
                                setState(() => _directOwesYou = false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Owes you')),
                            selected: _directOwesYou,
                            selectedColor: SaldoColors.obsidian,
                            backgroundColor: SaldoColors.stone,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _directOwesYou
                                  ? SaldoColors.paper
                                  : SaldoColors.obsidian,
                            ),
                            onSelected: (_) =>
                                setState(() => _directOwesYou = true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (state.knownFriends.isNotEmpty) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: state.knownFriends.map((friend) {
                          final selected = _directPersonController.text
                                  .trim()
                                  .toLowerCase() ==
                              friend.toLowerCase();
                          return ChoiceChip(
                            label: Text(friend),
                            selected: selected,
                            selectedColor: SaldoColors.obsidian,
                            backgroundColor: SaldoColors.stone,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: selected
                                  ? SaldoColors.paper
                                  : SaldoColors.obsidian,
                            ),
                            onSelected: (_) => setState(() {
                              _directPersonController.text = friend;
                              _error = null;
                            }),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      controller: _directPersonController,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setState(() => _error = null),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: _directOwesYou
                            ? 'Who owes you?'
                            : 'Who do you owe?',
                        hintText: 'e.g. Ali',
                      ),
                    ),
                    const Divider(height: 18),
                    InkWell(
                      onTap: () => setState(
                        () => _directKeepSeparate = !_directKeepSeparate,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Keep separate from main wallet',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _directKeepSeparate
                                        ? 'Tracked on Splits only — main balance stays untouched'
                                        : 'Also updates your selected wallet balance',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: SaldoColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Switch.adaptive(
                              value: _directKeepSeparate,
                              activeTrackColor: SaldoColors.emerald,
                              onChanged: (v) =>
                                  setState(() => _directKeepSeparate = v),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else
              SplitComposerPanel(
                totalAmount: amount,
                currencySymbol: state.currencySymbol,
                knownFriends: state.knownFriends,
                groups: state.splitGroups,
                draft: _draft,
                onChanged: (next) => setState(() {
                  _draft = next;
                  _error = null;
                }),
              ),
            if (((_directIouMode && !_directKeepSeparate) ||
                    (!_directIouMode && _draft.affectWallet)) &&
                accounts.isNotEmpty) ...[
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: accounts.map((acc) {
                    final selected = acc.id == selectedAccount.id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(acc.name),
                        selected: selected,
                        selectedColor: SaldoColors.obsidian,
                        backgroundColor: SaldoColors.paper,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? SaldoColors.paper
                              : SaldoColors.obsidian,
                        ),
                        onSelected: (_) =>
                            setState(() => _selectedAccountId = acc.id),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: SaldoColors.coralInk,
                ),
              ),
            ],
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: () => _save(ledger),
              style: ElevatedButton.styleFrom(
                backgroundColor: SaldoColors.emerald,
                foregroundColor: SaldoColors.obsidian,
                minimumSize: const Size(double.infinity, 48),
                shape: const StadiumBorder(),
                elevation: 0,
              ),
              child: const Text(
                'Save',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Intuitive inline Split builder with 1-tap Friends/Groups, Who Paid pills,
/// Equal vs Custom toggle, and explicit main-wallet toggle.
class SplitComposerPanel extends StatefulWidget {
  const SplitComposerPanel({
    super.key,
    required this.totalAmount,
    required this.currencySymbol,
    required this.knownFriends,
    required this.groups,
    required this.draft,
    required this.onChanged,
  });

  final double totalAmount;
  final String currencySymbol;
  final List<String> knownFriends;
  final List<SplitGroup> groups;
  final SplitDraft draft;
  final ValueChanged<SplitDraft> onChanged;

  @override
  State<SplitComposerPanel> createState() => _SplitComposerPanelState();
}

class _SplitComposerPanelState extends State<SplitComposerPanel> {
  final TextEditingController _friendController = TextEditingController();
  final TextEditingController _groupNameController = TextEditingController();
  final Map<String, TextEditingController> _shareControllers = {};
  bool _saveAsGroup = false;

  @override
  void dispose() {
    _friendController.dispose();
    _groupNameController.dispose();
    for (final c in _shareControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(String person, double defaultShare) {
    return _shareControllers.putIfAbsent(
      person,
      () => TextEditingController(
        text: defaultShare <= 0
            ? ''
            : defaultShare == defaultShare.roundToDouble()
                ? defaultShare.round().toString()
                : defaultShare.toStringAsFixed(2),
      ),
    );
  }

  void _addFriend(String raw) {
    final name = raw.trim();
    if (name.isEmpty || name.toLowerCase() == 'you') return;
    final exists = widget.draft.friends
        .any((f) => f.toLowerCase() == name.toLowerCase());
    _friendController.clear();
    if (exists) return;
    widget.onChanged(
      widget.draft.copyWith(
        friends: [...widget.draft.friends, name],
        clearGroupName: true,
      ),
    );
  }

  void _toggleFriend(String name) {
    final exists = widget.draft.friends
        .any((f) => f.toLowerCase() == name.toLowerCase());
    final nextFriends = exists
        ? widget.draft.friends
            .where((f) => f.toLowerCase() != name.toLowerCase())
            .toList()
        : [...widget.draft.friends, name];
    final paidStillValid = widget.draft.paidBy == 'You' ||
        nextFriends.any((f) => f == widget.draft.paidBy);
    widget.onChanged(
      widget.draft.copyWith(
        friends: nextFriends,
        paidBy: paidStillValid ? widget.draft.paidBy : 'You',
        clearGroupName: true,
      ),
    );
  }

  void _selectGroup(SplitGroup group) {
    final already = widget.draft.groupName == group.name;
    if (already) {
      widget.onChanged(
        widget.draft.copyWith(
          friends: const [],
          paidBy: 'You',
          clearGroupName: true,
        ),
      );
      return;
    }
    widget.onChanged(
      widget.draft.copyWith(
        friends: List<String>.from(group.members),
        paidBy: 'You',
        groupName: group.name,
      ),
    );
  }

  void _syncCustomShare(String person, String raw) {
    final val = double.tryParse(raw.trim().replaceAll(',', '')) ?? 0.0;
    final next = Map<String, double>.from(widget.draft.customShares)
      ..[person] = val;
    widget.onChanged(widget.draft.copyWith(customShares: next));
  }

  @override
  Widget build(BuildContext context) {
    final friends = widget.draft.friends;
    final participants = ['You', ...friends];
    final count = participants.length;
    final perPerson =
        (widget.totalAmount > 0 && count > 1) ? widget.totalAmount / count : 0.0;

    return Container(
      padding: const EdgeInsets.all(14),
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
          const Text(
            'Split with friend or group',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: SaldoColors.obsidian,
            ),
          ),
          const SizedBox(height: 8),
          if (widget.groups.isNotEmpty || widget.knownFriends.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final group in widget.groups) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        avatar: const Icon(Icons.groups_2_outlined, size: 15),
                        label: Text('${group.name} (${group.members.length})'),
                        selected: widget.draft.groupName == group.name,
                        selectedColor: SaldoColors.emeraldSoft,
                        checkmarkColor: SaldoColors.emeraldInk,
                        backgroundColor: SaldoColors.stone,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: widget.draft.groupName == group.name
                              ? SaldoColors.emeraldInk
                              : SaldoColors.obsidian,
                        ),
                        onSelected: (_) => _selectGroup(group),
                      ),
                    ),
                  ],
                  for (final friend in widget.knownFriends) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(friend),
                        selected: friends.any(
                          (f) => f.toLowerCase() == friend.toLowerCase(),
                        ),
                        selectedColor: SaldoColors.obsidian,
                        checkmarkColor: SaldoColors.emerald,
                        backgroundColor: SaldoColors.stone,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: friends.any(
                            (f) => f.toLowerCase() == friend.toLowerCase(),
                          )
                              ? SaldoColors.paper
                              : SaldoColors.obsidian,
                        ),
                        onSelected: (_) => _toggleFriend(friend),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _friendController,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _addFriend,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Add friend name (e.g. Bilal)',
                    hintStyle: TextStyle(fontSize: 13, color: SaldoColors.muted),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () => _addFriend(_friendController.text),
                style: ElevatedButton.styleFrom(
                  backgroundColor: SaldoColors.obsidian,
                  foregroundColor: SaldoColors.paper,
                  minimumSize: const Size(64, 44),
                  shape: const StadiumBorder(),
                  elevation: 0,
                ),
                child: const Text(
                  'Add',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (friends.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: SaldoColors.goldSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                widget.draft.splitEqually
                    ? '${participants.join(' + ')} ($count people) · ${formatCompactCurrency(perPerson, symbol: widget.currencySymbol)} each'
                    : '${participants.join(' + ')} ($count people) · Custom split',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: SaldoColors.goldInk,
                ),
              ),
            ),
            if (friends.length >= 2 && widget.draft.groupName == null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Switch.adaptive(
                    value: _saveAsGroup,
                    activeTrackColor: SaldoColors.emerald,
                    onChanged: (val) {
                      setState(() => _saveAsGroup = val);
                      if (!val) {
                        widget.onChanged(
                          widget.draft.copyWith(clearSaveGroupName: true),
                        );
                      }
                    },
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Save as group',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  if (_saveAsGroup) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _groupNameController,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (v) => widget.onChanged(
                          widget.draft.copyWith(saveGroupName: v),
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Group name',
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Who paid?',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: SaldoColors.muted,
              ),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: participants.map((p) {
                  final selected = widget.draft.paidBy == p;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(p),
                      selected: selected,
                      selectedColor: SaldoColors.obsidian,
                      backgroundColor: SaldoColors.stone,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color:
                            selected ? SaldoColors.paper : SaldoColors.obsidian,
                      ),
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        widget.onChanged(
                          widget.draft.copyWith(
                            paidBy: p,
                            affectWallet: p == 'You' ? widget.draft.affectWallet : false,
                          ),
                        );
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: SaldoColors.well,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Equal',
                      selected: widget.draft.splitEqually,
                      onTap: () => widget.onChanged(
                        widget.draft.copyWith(splitEqually: true),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Custom',
                      selected: !widget.draft.splitEqually,
                      onTap: () {
                        final seeded = <String, double>{
                          for (final p in participants) p: perPerson,
                        };
                        widget.onChanged(
                          widget.draft.copyWith(
                            splitEqually: false,
                            customShares: seeded,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (!widget.draft.splitEqually) ...[
              const SizedBox(height: 8),
              for (final p in participants)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          p,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: SaldoColors.obsidian,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _controllerFor(
                            p,
                            widget.draft.customShares[p] ?? perPerson,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (v) => _syncCustomShare(p, v),
                          style: SaldoTheme.numericStyle(fontSize: 13),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixText: '${widget.currencySymbol} ',
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const Divider(height: 18),
            InkWell(
              onTap: () => widget.onChanged(
                widget.draft.copyWith(affectWallet: !widget.draft.affectWallet),
              ),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.draft.paidBy == 'You'
                                ? 'Deduct from my main wallet'
                                : 'Add my share to expenses',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: SaldoColors.obsidian,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.draft.affectWallet
                                ? 'Updates your wallet balance and activity feed'
                                : 'Tracked on Splits tab only — wallet balance stays untouched',
                            style: const TextStyle(
                              fontSize: 11,
                              color: SaldoColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch.adaptive(
                      value: widget.draft.affectWallet,
                      activeTrackColor: SaldoColors.emerald,
                      onChanged: (val) => widget.onChanged(
                        widget.draft.copyWith(affectWallet: val),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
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
    );
  }
}
