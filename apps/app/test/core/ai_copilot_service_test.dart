import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/data/services/ai_copilot_service.dart';
import 'package:saldo/data/services/media_picker_service.dart';
import 'package:saldo/data/state/ledger_notifier.dart';

void main() {
  test('AiCopilotService adds, edits, deletes transactions and supports Undo', () async {
    final ledger = LedgerController();
    final service = AiCopilotService(apiKey: '');
    final startingBalance = ledger.state.totalBalance;

    final addReply = await service.sendMessage(
      prompt: 'Log Rs 450 coffee via Cash',
      ledger: ledger,
      history: const [],
    );
    expect(addReply.actions, hasLength(1));
    expect(addReply.actions.first.kind, AiActionKind.added);
    expect(ledger.state.totalBalance, startingBalance - 450);

    final editReply = await service.sendMessage(
      prompt: 'Change coffee to 600',
      ledger: ledger,
      history: [addReply],
    );
    expect(editReply.actions, hasLength(1));
    expect(editReply.actions.first.kind, AiActionKind.edited);
    expect(ledger.state.totalBalance, startingBalance - 600);

    final deleteReply = await service.sendMessage(
      prompt: 'Delete my last transaction',
      ledger: ledger,
      history: [addReply, editReply],
    );
    expect(deleteReply.actions, hasLength(1));
    expect(deleteReply.actions.first.kind, AiActionKind.deleted);
    expect(ledger.state.totalBalance, startingBalance);

    // Undo deletion restores the 600 coffee entry and balance
    deleteReply.actions.first.onUndo?.call();
    expect(ledger.state.totalBalance, startingBalance - 600);
  });

  test('AiCopilotService updates budgets and processes uploaded receipt images', () async {
    final ledger = LedgerController();
    final service = AiCopilotService(apiKey: '');
    final startingBalance = ledger.state.totalBalance;

    final budgetReply = await service.sendMessage(
      prompt: 'Set Dining budget to 25000',
      ledger: ledger,
      history: const [],
    );
    expect(budgetReply.actions.first.kind, AiActionKind.budget);
    expect(
      ledger.state.budgets.firstWhere((b) => b.name == 'Dining').limit,
      25000,
    );

    final receiptReply = await service.sendMessage(
      prompt: 'Total 1450 at Cafe',
      ledger: ledger,
      history: [budgetReply],
      receiptImage: PickedReceiptImage(
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        mimeType: 'image/png',
        name: 'cafe_receipt_sample.png',
      ),
    );
    expect(receiptReply.actions.first.kind, AiActionKind.added);
    expect(ledger.state.totalBalance, startingBalance - 1450);
  });
}
