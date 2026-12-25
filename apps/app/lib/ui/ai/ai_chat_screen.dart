/// Dedicated multi-turn Saldo AI Copilot screen with receipt image upload
/// and complete natural-language CRUD control over transactions, budgets & splits.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/saldo_theme.dart';
import '../../data/services/ai_copilot_service.dart';
import '../../data/services/media_picker_service.dart';
import '../../data/state/ledger_notifier.dart';
import '../add/quick_add_sheet.dart';

/// Controller allowing external screens (like Home Scan CTA) to focus AI chat
/// or launch the receipt picker directly.
class AiChatTrigger extends ChangeNotifier {
  int _receiptPickerRequests = 0;
  int get receiptPickerRequests => _receiptPickerRequests;

  void requestReceiptUpload() {
    _receiptPickerRequests++;
    notifyListeners();
  }
}

/// Full-screen conversational AI ledger assistant.
class AiChatScreen extends StatefulWidget {
  const AiChatScreen({
    super.key,
    this.copilot,
    this.mediaPicker,
    this.trigger,
  });

  final AiCopilotService? copilot;
  final MediaPickerService? mediaPicker;
  final AiChatTrigger? trigger;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  late final AiCopilotService _copilot;
  late final MediaPickerService _mediaPicker;
  final List<AiChatMessage> _messages = <AiChatMessage>[];

  PickedReceiptImage? _pendingReceipt;
  bool _sending = false;
  int _handledTriggerCount = 0;

  @override
  void initState() {
    super.initState();
    _copilot = widget.copilot ?? AiCopilotService();
    _mediaPicker = widget.mediaPicker ?? MediaPickerService();
    _handledTriggerCount = widget.trigger?.receiptPickerRequests ?? 0;
    widget.trigger?.addListener(_onTrigger);
  }

  @override
  void didUpdateWidget(covariant AiChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger) {
      oldWidget.trigger?.removeListener(_onTrigger);
      _handledTriggerCount = widget.trigger?.receiptPickerRequests ?? 0;
      widget.trigger?.addListener(_onTrigger);
    }
  }

  @override
  void dispose() {
    widget.trigger?.removeListener(_onTrigger);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onTrigger() {
    final nextCount = widget.trigger?.receiptPickerRequests ?? 0;
    if (nextCount > _handledTriggerCount && mounted) {
      _handledTriggerCount = nextCount;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showReceiptSourceSheet();
      });
    }
  }

  Future<void> _send([String? overridePrompt]) async {
    if (_sending) return;
    final text = (overridePrompt ?? _inputController.text).trim();
    final image = _pendingReceipt;
    if (text.isEmpty && image == null) return;

    final ledger = SaldoScope.ledgerOf(context);
    final userTurn = AiChatMessage(
      id: 'user_${DateTime.now().microsecondsSinceEpoch}',
      isUser: true,
      text: text.isEmpty ? 'Scan this receipt (${image!.name})' : text,
      timestamp: DateTime.now(),
      image: image,
    );

    if (overridePrompt == null) _inputController.clear();
    setState(() {
      _pendingReceipt = null;
      _messages.add(userTurn);
      _sending = true;
    });
    _scrollToBottom();

    final reply = await _copilot.sendMessage(
      prompt: text,
      ledger: ledger,
      history: _messages,
      receiptImage: image,
    );

    if (!mounted) return;
    setState(() {
      _messages.add(reply);
      _sending = false;
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _showReceiptSourceSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: SaldoColors.paper,
      shape: SaldoTheme.squircle(24),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                const SizedBox(height: 14),
                Text(
                  'Upload receipt or bill',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                const Text(
                  'Saldo AI reads items, totals, and categories automatically.',
                  style: TextStyle(fontSize: 13, color: SaldoColors.muted),
                ),
                const SizedBox(height: 14),
                _ReceiptSourceTile(
                  icon: Icons.photo_library_outlined,
                  title: 'Choose from Photos',
                  subtitle: 'Pick a saved receipt screenshot or bill photo',
                  accent: SaldoColors.emerald,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    final picked = await _mediaPicker.pickReceiptFromGallery();
                    if (!mounted || picked == null) return;
                    setState(() => _pendingReceipt = picked);
                  },
                ),
                const SizedBox(height: 8),
                _ReceiptSourceTile(
                  icon: Icons.camera_alt_outlined,
                  title: 'Snap with Camera',
                  subtitle: 'Take a photo of a paper receipt right now',
                  accent: SaldoColors.obsidian,
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    final snapped = await _mediaPicker.captureReceiptPhoto();
                    if (!mounted || snapped == null) return;
                    setState(() => _pendingReceipt = snapped);
                  },
                ),
                const SizedBox(height: 8),
                _ReceiptSourceTile(
                  icon: Icons.auto_awesome_outlined,
                  title: 'Try sample cafe receipt',
                  subtitle: 'Attach an example Rs 1,450 cafe bill to test AI parsing',
                  accent: SaldoColors.gold,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    // Tiny 1x1 transparent PNG placeholder for safe in-app demo attachment
                    final bytes = base64Decode(
                      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
                    );
                    setState(() {
                      _pendingReceipt = PickedReceiptImage(
                        bytes: bytes,
                        mimeType: 'image/png',
                        name: 'cafe_receipt_sample.png',
                      );
                    });
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomDockClearance = MediaQuery.paddingOf(context).bottom + 92;
    final ledger = SaldoScope.ledgerOf(context);

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      body: SafeArea(
        bottom: false,
        child: SaldoResponsiveFrame(
          maxWidth: 680,
          child: Column(
            children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  const SaldoLogoMark(size: 32),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Saldo AI',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: SaldoColors.obsidian,
                          ),
                        ),
                        Text(
                          'Add, edit, delete & scan receipts',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: SaldoColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _copilot.hasLiveAi
                          ? SaldoColors.emeraldSoft
                          : SaldoColors.well,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: _copilot.hasLiveAi
                                ? SaldoColors.emeraldInk
                                : SaldoColors.muted,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _copilot.hasLiveAi ? 'Live AI' : 'Smart Local',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _copilot.hasLiveAi
                                ? SaldoColors.emeraldInk
                                : SaldoColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_messages.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Semantics(
                      button: true,
                      label: 'Clear AI chat',
                      child: IconButton(
                        onPressed: () => setState(() => _messages.clear()),
                        tooltip: 'Clear chat',
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: SaldoColors.muted,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: _messages.isEmpty
                  ? SingleChildScrollView(
                      physics: SaldoTheme.smoothScrollPhysics,
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                      child: _EmptyCopilotHero(
                        onUploadReceipt: _showReceiptSourceSheet,
                        onPickSuggestion: _send,
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      physics: SaldoTheme.smoothScrollPhysics,
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                      itemCount: _messages.length + (_sending ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (_sending && index == _messages.length) {
                          return const _ThinkingBubble();
                        }
                        final msg = _messages[index];
                        return _ChatBubble(
                          message: msg,
                          onUndoAction: (action) {
                            action.onUndo?.call();
                            setState(() => action.undone = true);
                          },
                          onInspectEntry: (entryId) {
                            final match = ledger.state.entries
                                .where((e) => e.id == entryId)
                                .firstOrNull;
                            if (match != null) {
                              showQuickAddSheet(context, existingEntry: match);
                            }
                          },
                        );
                      },
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(14, 4, 14, bottomDockClearance),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_pendingReceipt != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: ShapeDecoration(
                        color: SaldoColors.paper,
                        shape: SaldoTheme.squircle(
                          16,
                          const BorderSide(color: SaldoColors.hairline),
                        ),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.memory(
                              _pendingReceipt!.bytes,
                              width: 40,
                              height: 40,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _pendingReceipt!.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: SaldoColors.obsidian,
                                  ),
                                ),
                                const Text(
                                  'Receipt ready — tap Send or add instructions',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: SaldoColors.emeraldInk,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () =>
                                setState(() => _pendingReceipt = null),
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: SaldoColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_messages.isNotEmpty) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: SaldoTheme.smoothScrollPhysics,
                      child: Row(
                        children: [
                          _MiniPromptChip(
                            label: 'Scan receipt',
                            icon: Icons.document_scanner_outlined,
                            onTap: _showReceiptSourceSheet,
                          ),
                          const SizedBox(width: 6),
                          _MiniPromptChip(
                            label: 'Spend summary',
                            onTap: () => _send('How much did I spend this month?'),
                          ),
                          const SizedBox(width: 6),
                          _MiniPromptChip(
                            label: 'Delete last',
                            onTap: () => _send('Delete my last transaction'),
                          ),
                          const SizedBox(width: 6),
                          _MiniPromptChip(
                            label: 'Change last to 500',
                            onTap: () => _send('Change last expense to 500'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Container(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                    decoration: ShapeDecoration(
                      color: SaldoColors.paper,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                        side: const BorderSide(color: SaldoColors.hairline),
                      ),
                      shadows: [
                        BoxShadow(
                          color: SaldoColors.obsidian.withValues(alpha: 0.06),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Semantics(
                          button: true,
                          label: 'Upload receipt photo',
                          child: InkWell(
                            onTap: _showReceiptSourceSheet,
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                color: SaldoColors.well,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.add_a_photo_outlined,
                                size: 20,
                                color: SaldoColors.obsidian,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            textInputAction: TextInputAction.send,
                            minLines: 1,
                            maxLines: 3,
                            onSubmitted: (_) => _send(),
                            decoration: const InputDecoration(
                              hintText: 'Ask AI, upload receipt, edit or delete…',
                              hintStyle: TextStyle(
                                color: SaldoColors.muted,
                                fontSize: 14,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Semantics(
                          button: true,
                          enabled: !_sending,
                          label: 'Send message',
                          excludeSemantics: true,
                          child: TactileScaleTap(
                            onTap: _sending ? null : _send,
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                color: SaldoColors.emerald,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _sending
                                    ? Icons.hourglass_top_rounded
                                    : Icons.arrow_upward_rounded,
                                color: SaldoColors.obsidian,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }
}

class _EmptyCopilotHero extends StatelessWidget {
  const _EmptyCopilotHero({
    required this.onUploadReceipt,
    required this.onPickSuggestion,
  });

  final VoidCallback onUploadReceipt;
  final ValueChanged<String> onPickSuggestion;

  @override
  Widget build(BuildContext context) {
    final starters = [
      ('Log Rs 450 coffee', Icons.local_cafe_outlined),
      ('Change last expense to 600', Icons.edit_outlined),
      ('Delete my last transaction', Icons.delete_outline_rounded),
      ('How much did I spend this week?', Icons.insights_rounded),
      ('Split 2400 dinner with Ali', Icons.call_split_rounded),
      ('Set Dining budget to 15000', Icons.pie_chart_outline_rounded),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: ShapeDecoration(
            gradient: SaldoTheme.vaultGradient,
            shape: SaldoTheme.squircle(
              24,
              const BorderSide(color: SaldoColors.obsidianEdge),
            ),
            shadows: [
              BoxShadow(
                color: SaldoColors.obsidian.withValues(alpha: 0.16),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: SaldoColors.emerald.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'COPILOT LEDGER',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: SaldoColors.emerald,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Talk to your money.',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  color: SaldoColors.paper,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Drop a receipt photo or tell Saldo AI to add, edit, delete, budget, or split any transaction.',
                style: TextStyle(
                  fontSize: 13,
                  color: SaldoColors.whisper,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                button: true,
                label: 'Upload Receipt Photo',
                child: TactileScaleTap(
                  onTap: onUploadReceipt,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: SaldoColors.emerald,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.document_scanner_outlined,
                          color: SaldoColors.obsidian,
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Upload Receipt Photo',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: SaldoColors.obsidian,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Padding(
          padding: EdgeInsets.only(left: 2, bottom: 8),
          child: Text(
            'Try asking',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: SaldoColors.muted,
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: starters.map((item) {
            return Semantics(
              button: true,
              label: item.$1,
              child: TactileScaleTap(
                onTap: () => onPickSuggestion(item.$1),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: ShapeDecoration(
                    color: SaldoColors.paper,
                    shape: SaldoTheme.squircle(
                      16,
                      const BorderSide(color: SaldoColors.hairline),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(item.$2, size: 16, color: SaldoColors.emeraldInk),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          item.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: SaldoColors.obsidian,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    required this.onUndoAction,
    required this.onInspectEntry,
  });

  final AiChatMessage message;
  final ValueChanged<AiAppliedAction> onUndoAction;
  final ValueChanged<String> onInspectEntry;

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.80, 520),
          ),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(
            color: SaldoColors.obsidian,
            shape: SaldoTheme.squircle(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (message.image != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    message.image!.bytes,
                    height: 150,
                    width: 220,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                message.text,
                style: const TextStyle(
                  color: SaldoColors.paper,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.88, 560),
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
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
                const SaldoLogoMark(size: 20),
                const SizedBox(width: 6),
                const Text(
                  'Saldo AI',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: SaldoColors.obsidian,
                  ),
                ),
                if (message.usedLiveGemini) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: SaldoColors.emeraldSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Gemini',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: SaldoColors.emeraldInk,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              message.text,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: SaldoColors.obsidian,
                height: 1.4,
              ),
            ),
            if (message.actions.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (var i = 0; i < message.actions.length; i++) ...[
                if (i > 0) const SizedBox(height: 6),
                _AppliedActionTile(
                  action: message.actions[i],
                  onUndo: () => onUndoAction(message.actions[i]),
                  onTapEntry: message.actions[i].entryId == null
                      ? null
                      : () => onInspectEntry(message.actions[i].entryId!),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _AppliedActionTile extends StatelessWidget {
  const _AppliedActionTile({
    required this.action,
    required this.onUndo,
    this.onTapEntry,
  });

  final AiAppliedAction action;
  final VoidCallback onUndo;
  final VoidCallback? onTapEntry;

  @override
  Widget build(BuildContext context) {
    final (badgeColor, iconColor, icon) = switch (action.kind) {
      AiActionKind.added => (
        SaldoColors.emeraldSoft,
        SaldoColors.emeraldInk,
        Icons.add_circle_outline_rounded,
      ),
      AiActionKind.edited => (
        SaldoColors.goldSoft,
        SaldoColors.goldInk,
        Icons.edit_rounded,
      ),
      AiActionKind.deleted => (
        SaldoColors.coralSoft,
        SaldoColors.coralInk,
        Icons.delete_outline_rounded,
      ),
      AiActionKind.budget => (
        SaldoColors.well,
        SaldoColors.obsidian,
        Icons.pie_chart_outline_rounded,
      ),
      AiActionKind.split => (
        SaldoColors.emeraldSoft,
        SaldoColors.emeraldInk,
        Icons.call_split_rounded,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: ShapeDecoration(
        color: SaldoColors.stone,
        shape: SaldoTheme.squircle(
          14,
          const BorderSide(color: SaldoColors.hairline),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: action.undone ? null : onTapEntry,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    action.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      decoration:
                          action.undone ? TextDecoration.lineThrough : null,
                      color: action.undone
                          ? SaldoColors.muted
                          : SaldoColors.obsidian,
                    ),
                  ),
                  Text(
                    action.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: SaldoColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (action.onUndo != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: action.undone ? null : onUndo,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: SaldoColors.obsidian,
                backgroundColor: SaldoColors.paper,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: const BorderSide(color: SaldoColors.hairline),
                ),
              ),
              child: Text(
                action.undone ? 'Undone' : 'Undo',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThinkingBubble extends StatelessWidget {
  const _ThinkingBubble();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: 'Reading ledger',
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: ShapeDecoration(
            color: SaldoColors.paper,
            shape: SaldoTheme.squircle(
              18,
              const BorderSide(color: SaldoColors.hairline),
            ),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SaldoLogoMark(size: 18),
              SizedBox(width: 8),
              Text(
                'Reading ledger…',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: SaldoColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniPromptChip extends StatelessWidget {
  const _MiniPromptChip({
    required this.label,
    required this.onTap,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: SaldoColors.paper,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: SaldoColors.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: SaldoColors.emeraldInk),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: SaldoColors.obsidian,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptSourceTile extends StatelessWidget {
  const _ReceiptSourceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TactileScaleTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: ShapeDecoration(
          color: SaldoColors.stone,
          shape: SaldoTheme.squircle(
            18,
            const BorderSide(color: SaldoColors.hairline),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: SaldoColors.obsidian, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: SaldoColors.obsidian,
                    ),
                  ),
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
            const Icon(Icons.chevron_right_rounded, color: SaldoColors.muted),
          ],
        ),
      ),
    );
  }
}
