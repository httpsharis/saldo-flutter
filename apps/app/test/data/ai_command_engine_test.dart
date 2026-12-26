import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saldo/data/ai_command_engine.dart';
import 'package:saldo/data/backend_gateway.dart';
import 'package:saldo/data/local_store.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/data/services/media_picker_service.dart';
import 'package:saldo/domain/models.dart';
import 'package:saldo/state/ledger_controller.dart';
import 'package:saldo/state/people_controller.dart';

class _FakeBackend implements BackendGateway {
  final _authCtrl = StreamController<AuthSession?>.broadcast();

  @override
  AuthSession? get currentSession => null;
  @override
  Stream<AuthSession?> get authChanges => _authCtrl.stream;
  @override
  Future<AuthSession> signInWithEmail(String email, String password) => throw UnimplementedError();
  @override
  Future<AuthSession> signUpWithEmail({required String email, required String password, String? displayName}) =>
      throw UnimplementedError();
  @override
  Future<AuthSession> signInWithGoogle() => throw UnimplementedError();
  @override
  Future<void> sendEmailSignInLink(String email) async {}
  @override
  Future<AuthSession?> refreshSession() async => null;
  @override
  void restoreSession(AuthSession session) {}
  @override
  Future<void> signOut() async {}
  @override
  Future<PersonalSnapshot> fetchPersonalSnapshot(String uid) async => const PersonalSnapshot.empty();
  @override
  Future<void> commitJournalBatch({
    required String uid,
    required JournalEntry entry,
    required Map<String, int> accountDeltasMinor,
    required MonthlyRollup? rollupDelta,
    String? voidEntryId,
    Map<String, int> counterpartyDeltasMinor = const {},
  }) async {}
  @override
  Future<void> upsertAccount(String uid, LedgerAccount account) async {}
  @override
  Future<void> upsertBudget(String uid, BudgetLimit budget) async {}
  @override
  Future<void> upsertSubscription(String uid, RecurringPlan plan) async {}
  @override
  Future<void> upsertContact(String uid, Counterparty contact) async {}
  @override
  Future<void> upsertGroup(String uid, SharedGroup group) async {}
  @override
  Future<void> upsertProfile(
    String uid, {
    required String currency,
    required int monthStartDay,
    required String weekStartDay,
    required bool onboardingCompleted,
    String? displayName,
  }) async {}
  @override
  Future<SharedRecord> createSharedTab({required String name, required String currency, String? id}) =>
      throw UnimplementedError();
  @override
  Future<SharedRecord> createSharedGroup({required String name, required String currency, String? id}) =>
      throw UnimplementedError();
  @override
  Future<InviteRecord> createInvite({required String kind, required String targetId, String? code}) =>
      throw UnimplementedError();
  @override
  Future<SharedRecord> acceptInvite(String code) => throw UnimplementedError();
  @override
  Stream<List<SharedRecord>> watchSharedTabs(String uid) => Stream.value(const []);
  @override
  Stream<List<SharedRecord>> watchSharedGroups(String uid) => Stream.value(const []);
  @override
  Stream<List<JournalEntry>> watchSharedEntries({required String kind, required String targetId}) =>
      Stream.value(const []);
  @override
  Future<void> appendSharedEntry({required String kind, required String targetId, required JournalEntry entry}) async {}
  @override
  void dispose() => unawaited(_authCtrl.close());
}

Future<({LedgerController ledger, PeopleController people, _FakeBackend gateway})> _seedControllers() async {
  final prefs = LocalPrefs();
  final store = LocalStore(prefs: prefs);
  final gateway = _FakeBackend();
  final ledger = LedgerController(gateway: gateway, store: store);
  final people = PeopleController(gateway: gateway, store: store, ledger: ledger);
  await ledger.hydrate('offline');
  await people.hydrate('offline');
  await ledger.completeOnboarding(
    currency: 'PKR',
    monthStartDay: 1,
    weekStartDay: 'Monday',
    wallets: const [
      LedgerAccount(
        id: 'w_meezan',
        name: 'Meezan',
        accountClass: AccountClass.asset,
        subtype: 'bank',
        balanceMinor: 5000000,
        isPrimary: true,
      ),
      LedgerAccount(
        id: 'w_cash',
        name: 'Cash',
        accountClass: AccountClass.asset,
        subtype: 'cash',
        balanceMinor: 1000000,
      ),
    ],
    initialBudgets: const [
      BudgetLimit(id: 'b_food', category: 'Food', limitMinor: 1500000),
    ],
  );
  await ledger.upsertSubscription(RecurringPlan(
    id: 'p_spotify',
    name: 'Spotify',
    amountMinor: 50000,
    nextDueAt: DateTime.utc(2026, 4, 1),
  ));
  await ledger.addExpense(
    amountMinor: 30000,
    category: 'Food',
    memo: 'Coffee',
    walletId: 'w_cash',
    occurredAt: DateTime.utc(2026, 3, 14, 10, 0),
  );
  await ledger.addExpense(
    amountMinor: 120000,
    category: 'Food',
    memo: 'Last month groceries',
    walletId: 'w_meezan',
    occurredAt: DateTime.utc(2026, 2, 18, 12, 0),
  );
  await people.addContact(id: 'c_ali', name: 'Ali');
  await people.addContact(id: 'c_sara', name: 'Sara');
  await people.createLocalGroup(
    id: 'g_friends',
    name: 'Friends',
    memberIds: const ['self', 'c_ali', 'c_sara'],
    memberNames: const {'self': 'You', 'c_ali': 'Ali', 'c_sara': 'Sara'},
  );
  return (ledger: ledger, people: people, gateway: gateway);
}

void main() {
  final now = DateTime.utc(2026, 3, 15, 12, 0);

  test('buildLedgerContext injects real IDs and month summaries', () async {
    final env = await _seedControllers();
    addTearDown(() {
      env.gateway.dispose();
      env.ledger.dispose();
      env.people.dispose();
    });

    final ctx = AiCommandEngine.buildLedgerContext(env.ledger.state, env.people.state, now: now);
    expect(ctx['today'], '2026-03-15');
    expect(ctx['currency'], 'PKR');
    final wallets = ctx['wallets'] as List;
    expect(wallets.map((w) => (w as Map)['id']), containsAll(['w_meezan', 'w_cash']));
    final contacts = ctx['contacts'] as List;
    expect(contacts.map((c) => (c as Map)['id']), containsAll(['c_ali', 'c_sara']));
    final groups = ctx['groups'] as List;
    expect(groups.map((g) => (g as Map)['id']), contains('g_friends'));
    final budgets = ctx['budgets'] as List;
    expect((budgets.first as Map)['id'], 'b_food');
    final packages = ctx['packages'] as List;
    expect((packages.first as Map)['id'], 'p_spotify');
    final recent = ctx['recentEntries'] as List;
    expect(recent.length, 2);
    final summary = ctx['summary'] as Map;
    expect(summary['thisMonthExpenseMinor'], 30000);
    expect(summary['lastMonthExpenseMinor'], 120000);
  });

  test('analyze NEVER mutates LedgerController or PeopleController before confirm', () async {
    final env = await _seedControllers();
    addTearDown(() {
      env.gateway.dispose();
      env.ledger.dispose();
      env.people.dispose();
    });
    final engine = AiCommandEngine(apiKey: '');
    final beforeEntries = env.ledger.state.entries.length;
    final beforeCash = env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor;
    final beforeAli = env.people.tabBalanceMinor('c_ali');

    final p1 = await engine.analyze(
      prompt: 'spent 850 on groceries from cash',
      ledger: env.ledger.state,
      people: env.people.state,
      now: now,
    );
    final p2 = await engine.analyze(
      prompt: 'Ali paid 600 for my lunch',
      ledger: env.ledger.state,
      people: env.people.state,
      now: now,
    );
    final p3 = await engine.analyze(
      prompt: 'split 3000 dinner with Ali and Sara',
      ledger: env.ledger.state,
      people: env.people.state,
      now: now,
    );

    expect(p1, isA<AiConfirmProposal>());
    expect(p2, isA<AiConfirmProposal>());
    expect(p3, isA<AiConfirmProposal>());
    expect(env.ledger.state.entries.length, beforeEntries);
    expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, beforeCash);
    expect(env.people.tabBalanceMinor('c_ali'), beforeAli);
  });

  group('Splits, exact/percentage math, and live preview toggles', () {
    test('equal 3-way split self paid vs Ali paid + toggling keepSeparate recalculates preview', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      final engine = AiCommandEngine(apiKey: '');

      final selfPaid = await engine.analyze(
        prompt: 'split 3000 dinner with Ali and Sara',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(selfPaid.draft.type, AiActionType.addGroupBill);
      expect(selfPaid.draft.amountMinor, 300000);
      expect(selfPaid.draft.paidBySelf, isTrue);
      expect(selfPaid.preview.touchesWallet, isTrue);
      expect(selfPaid.preview.lines.any((l) => l.label.contains('Ali') && l.value.contains('1,000')), isTrue);
      expect(selfPaid.preview.lines.any((l) => l.label.contains('Sara') && l.value.contains('1,000')), isTrue);

      final toggledSeparate = engine.rebuildPreview(
        selfPaid.draft.copyWith(keepSeparate: true),
        env.ledger.state,
        env.people.state,
      );
      expect(toggledSeparate.touchesWallet, isFalse);
      expect(toggledSeparate.lines.any((l) => l.value == 'Untouched'), isTrue);

      final aliPaid = await engine.analyze(
        prompt: 'split 3000 dinner with Ali and Sara, Ali paid',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(aliPaid.draft.paidBySelf, isFalse);
      expect(aliPaid.draft.paidById, 'c_ali');
      expect(aliPaid.preview.touchesWallet, isFalse);
      expect(aliPaid.preview.lines.any((l) => l.label.contains('You owe Ali') && l.value.contains('1,000')), isTrue);
    });

    test('percentage split, exact split, and invalid split math warning', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      final engine = AiCommandEngine(apiKey: '');

      final pct = await engine.analyze(
        prompt: 'split 1000 lunch with Ali 60% 40%',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(pct.draft.splitMode, SplitMode.percentage);
      expect(pct.preview.warning, isNull);
      expect(pct.preview.lines.any((l) => l.label.contains('Your share') && l.value.contains('600')), isTrue);
      expect(pct.preview.lines.any((l) => l.label.contains('Ali') && l.value.contains('400')), isTrue);

      final exact = await engine.analyze(
        prompt: 'split 1000 lunch with Ali exact 700 300',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(exact.draft.splitMode, SplitMode.exact);
      expect(exact.preview.warning, isNull);
      expect(exact.preview.lines.any((l) => l.label.contains('Ali') && l.value.contains('300')), isTrue);

      final broken = engine.rebuildPreview(
        pct.draft.copyWith(splitWeights: const {'self': 50, 'c_ali': 30}),
        env.ledger.state,
        env.people.state,
      );
      expect(broken.warning, isNotNull);
      expect(broken.warning!.toLowerCase(), contains('100%'));
    });
  });

  group('Disambiguation AiClarifyProposal', () {
    test('clarifies duplicate contact names (Ali Khan vs Ali Raza)', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      await env.people.addContact(id: 'c_ali_k', name: 'Ali Khan');
      await env.people.addContact(id: 'c_ali_r', name: 'Ali Raza');
      // Use a clean PeopleState containing both Alis (no bare "Ali").
      final dupPeople = env.people.state.copyWith(
        contacts: const [
          Counterparty(id: 'c_ali_k', name: 'Ali Khan'),
          Counterparty(id: 'c_ali_r', name: 'Ali Raza'),
        ],
      );
      final engine = AiCommandEngine(apiKey: '');
      final res = await engine.analyze(
        prompt: 'Ali paid 600 for my lunch',
        ledger: env.ledger.state,
        people: dupPeople,
        now: now,
      );
      expect(res, isA<AiClarifyProposal>());
      final clarify = res as AiClarifyProposal;
      expect(clarify.options.length, 2);
      expect(clarify.options.map((o) => o.label), containsAll(['Ali Khan', 'Ali Raza']));
    });

    test('clarifies settle vs new loan when paying someone you already owe', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      // Record that Ali paid 800 for you -> Ali balance = -80000 (you owe Ali).
      await env.people.recordTabCharge(counterpartyId: 'c_ali', amountMinor: 80000, youPaid: false, memo: 'Dinner');
      expect(env.people.tabBalanceMinor('c_ali'), -80000);

      final engine = AiCommandEngine(apiKey: '');
      final res = await engine.analyze(
        prompt: 'paid Ali 500',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      );
      expect(res, isA<AiClarifyProposal>());
      final clarify = res as AiClarifyProposal;
      expect(clarify.options.length, 2);
      expect(clarify.options.first.label.toLowerCase(), contains('settle'));
      expect(clarify.options.last.label.toLowerCase(), contains('loan'));

      // Picking the settle option immediately produces a settlePerson Confirm Card.
      final settled = await engine.analyze(
        prompt: clarify.options.first.resolvedPrompt,
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      );
      expect(settled, isA<AiConfirmProposal>());
      expect((settled as AiConfirmProposal).draft.type, AiActionType.settlePerson);
    });
  });

  group('Edit, Void, ExecuteConfirmed, and 1-tap Undo', () {
    test('edit and void resolve exact targetEntryId and undo restores exact original balances', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      final engine = AiCommandEngine(apiKey: '');
      final cashBeforeEdit = env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor;

      final editProposal = await engine.analyze(
        prompt: 'change last coffee to 450',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(editProposal.draft.type, AiActionType.editEntry);
      expect(editProposal.draft.amountMinor, 45000);
      expect(editProposal.draft.targetEntryId, isNotNull);

      final editRes = await engine.executeConfirmed(
        draft: editProposal.draft,
        ledger: env.ledger,
        people: env.people,
      );
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, cashBeforeEdit - 15000);

      // 1-tap Undo restores exact original cash balance!
      await editRes.undo!();
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, cashBeforeEdit);

      // Now delete/void last coffee and undo.
      final voidProposal = await engine.analyze(
        prompt: 'delete last coffee',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(voidProposal.draft.type, AiActionType.voidEntry);

      final voidRes = await engine.executeConfirmed(
        draft: voidProposal.draft,
        ledger: env.ledger,
        people: env.people,
      );
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, cashBeforeEdit + 30000);

      await voidRes.undo!();
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, cashBeforeEdit);
    });

    test('executes budget and package drafts cleanly', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      final engine = AiCommandEngine(apiKey: '');

      final budgetProp = await engine.analyze(
        prompt: 'set food budget to 20000',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(budgetProp.draft.type, AiActionType.upsertBudget);
      await engine.executeConfirmed(draft: budgetProp.draft, ledger: env.ledger, people: env.people);
      expect(env.ledger.state.budgets.firstWhere((b) => b.category == 'Food').limitMinor, 2000000);

      final pkgProp = await engine.analyze(
        prompt: 'add netflix package 1100 every 30 days',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(pkgProp.draft.type, AiActionType.upsertPackage);
      await engine.executeConfirmed(draft: pkgProp.draft, ledger: env.ledger, people: env.people);
      expect(env.ledger.state.subscriptions.any((s) => s.name.toLowerCase() == 'netflix' && s.amountMinor == 110000), isTrue);
    });

    test('handles income, transfer, shares split, tab charge without wallet impact, and yesterday void', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      final engine = AiCommandEngine(apiKey: '');
      final meezanStart = env.ledger.state.accounts.firstWhere((a) => a.id == 'w_meezan').balanceMinor;
      final cashStart = env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor;

      final incProp = await engine.analyze(
        prompt: 'received 50000 salary in meezan',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(incProp.draft.type, AiActionType.addIncome);
      expect(incProp.draft.walletId, 'w_meezan');
      await engine.executeConfirmed(draft: incProp.draft, ledger: env.ledger, people: env.people);
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_meezan').balanceMinor, meezanStart + 5000000);

      final trfProp = await engine.analyze(
        prompt: 'transfer 5000 from meezan to cash',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(trfProp.draft.type, AiActionType.transfer);
      final trfRes = await engine.executeConfirmed(draft: trfProp.draft, ledger: env.ledger, people: env.people);
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, cashStart + 500000);
      await trfRes.undo!();
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, cashStart);

      final tabProp = await engine.analyze(
        prompt: 'Ali paid 600 for my lunch',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(tabProp.draft.type, AiActionType.addTabCharge);
      expect(tabProp.draft.keepSeparate, isTrue);
      expect(tabProp.preview.touchesWallet, isFalse);
      final tabRes = await engine.executeConfirmed(draft: tabProp.draft, ledger: env.ledger, people: env.people);
      expect(env.people.tabBalanceMinor('c_ali'), -60000);
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_cash').balanceMinor, cashStart);
      await tabRes.undo!();
      expect(env.people.tabBalanceMinor('c_ali'), 0);

      final sharesProp = await engine.analyze(
        prompt: 'split 1200 pizza with Ali and Sara shares 2 1 1',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(sharesProp.draft.splitMode, SplitMode.shares);
      expect(sharesProp.preview.warning, isNull);
      expect(sharesProp.preview.lines.any((l) => l.label.contains('Your share') && l.value.contains('600')), isTrue);

      final yestVoid = await engine.analyze(
        prompt: "void yesterday's coffee",
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(yestVoid.draft.type, AiActionType.voidEntry);
      expect(yestVoid.draft.memo, 'Coffee');
    });
  });

  group('Queries and Mocked Gemini HTTP integration', () {
    test('answers food spending last month and who owes me accurately', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      await env.people.recordTabCharge(counterpartyId: 'c_ali', amountMinor: 95000, youPaid: true, memo: 'Ticket');
      final engine = AiCommandEngine(apiKey: '');

      final foodAns = await engine.analyze(
        prompt: 'how much did I spend on food last month',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiAnswerProposal;
      expect(foodAns.message, contains('1,200'));

      final owesAns = await engine.analyze(
        prompt: 'who owes me',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiAnswerProposal;
      expect(owesAns.message, contains('Ali'));
      expect(owesAns.message, contains('950'));
    });

    test('parses live Gemini confirm JSON, clarify JSON, receipt multimodal payload, and falls back on bad JSON', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });

      // 1. Valid confirm + multimodal receipt payload verification.
      Map<String, dynamic>? capturedBody;
      final confirmClient = MockClient((req) async {
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'kind': 'confirm',
                        'message': 'Scanned receipt from Gloria Jeans.',
                        'draft': {
                          'type': 'addExpense',
                          'amountMinor': 145000,
                          'currency': 'PKR',
                          'category': 'Food',
                          'memo': 'Gloria Jeans',
                          'walletId': 'w_meezan',
                        },
                      }),
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });
      final liveEngine = AiCommandEngine(httpClient: confirmClient, apiKey: 'test-key');
      final receipt = PickedReceiptImage(
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        mimeType: 'image/jpeg',
        name: 'receipt.jpg',
      );
      final confirmRes = await liveEngine.analyze(
        prompt: 'log this receipt',
        ledger: env.ledger.state,
        people: env.people.state,
        receipt: receipt,
        now: now,
      ) as AiConfirmProposal;
      expect(confirmRes.usedLiveGemini, isTrue);
      expect(confirmRes.draft.amountMinor, 145000);
      expect(confirmRes.draft.walletId, 'w_meezan');
      final userParts = ((capturedBody!['contents'] as List).last as Map)['parts'] as List;
      expect(userParts.any((p) => (p as Map).containsKey('inline_data')), isTrue);

      // 2. Clarify JSON from Gemini.
      final clarifyClient = MockClient((_) async => http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'kind': 'clarify',
                          'question': 'Which wallet did you use?',
                          'options': [
                            {'label': 'Meezan', 'resolvedPrompt': 'spent 500 on snacks from Meezan'},
                            {'label': 'Cash', 'resolvedPrompt': 'spent 500 on snacks from Cash'},
                          ],
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          ));
      final clarifyEngine = AiCommandEngine(httpClient: clarifyClient, apiKey: 'test-key');
      final clarifyRes = await clarifyEngine.analyze(
        prompt: 'spent 500 on snacks',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiClarifyProposal;
      expect(clarifyRes.usedLiveGemini, isTrue);
      expect(clarifyRes.options.length, 2);

      // 3. Malformed JSON gracefully falls back to local parser.
      final brokenClient = MockClient((_) async => http.Response('not-json-at-all', 200));
      final fallbackEngine = AiCommandEngine(httpClient: brokenClient, apiKey: 'test-key');
      final fallbackRes = await fallbackEngine.analyze(
        prompt: 'spent 850 on groceries from cash',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(fallbackRes.usedLiveGemini, isFalse);
      expect(fallbackRes.draft.amountMinor, 85000);
      expect(fallbackRes.draft.walletId, 'w_cash');
    });
  });

  group('Task 5 hardening regressions', () {
    test('split and tab undo via people.voidPeopleEntry reverses BOTH wallet cash and PeopleController balances cleanly', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      final engine = AiCommandEngine(apiKey: '');
      final meezanBefore = env.ledger.state.accounts.firstWhere((a) => a.id == 'w_meezan').balanceMinor;

      // 1. Wallet-funded split + Undo reverses BOTH Meezan cash AND groupNetBalancesMinor.
      final splitProp = await engine.analyze(
        prompt: 'split 3000 dinner with Ali and Sara',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      final splitRes = await engine.executeConfirmed(draft: splitProp.draft, ledger: env.ledger, people: env.people);
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_meezan').balanceMinor, meezanBefore - 300000);
      expect(env.people.groupNetBalancesMinor('g_friends'), {'self': 200000, 'c_ali': -100000, 'c_sara': -100000});

      await splitRes.undo!();
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_meezan').balanceMinor, meezanBefore);
      expect(env.people.groupNetBalancesMinor('g_friends'), isEmpty);

      // 2. Wallet-funded 1-on-1 tab charge + Undo reverses BOTH wallet AND contact balance.
      final tabProp = await engine.analyze(
        prompt: 'lent 500 to Ali from Meezan',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      final tabRes = await engine.executeConfirmed(draft: tabProp.draft, ledger: env.ledger, people: env.people);
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_meezan').balanceMinor, meezanBefore - 50000);
      expect(env.people.tabBalanceMinor('c_ali'), 50000);

      await tabRes.undo!();
      expect(env.ledger.state.accounts.firstWhere((a) => a.id == 'w_meezan').balanceMinor, meezanBefore);
      expect(env.people.tabBalanceMinor('c_ali'), 0);

      // 3. Outside-wallet split + Undo reverses groupNetBalancesMinor with zero ghost balance.
      final outsideSplit = await engine.analyze(
        prompt: 'split 3000 dinner with Ali and Sara, Ali paid',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      final outRes = await engine.executeConfirmed(draft: outsideSplit.draft, ledger: env.ledger, people: env.people);
      expect(env.people.groupNetBalancesMinor('g_friends'), isNotEmpty);
      await outRes.undo!();
      expect(env.people.groupNetBalancesMinor('g_friends'), isEmpty);
    });

    test('AiPreviewBuilder warns on empty wallets and rejects editing splits/tabs', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      final emptyLedger = env.ledger.state.copyWith(accounts: const []);
      final expPreview = AiCommandEngine.buildPreview(
        AiActionDraft(type: AiActionType.addExpense, amountMinor: 50000, currency: 'PKR', occurredAt: now, category: 'Food', memo: 'Tea'),
        emptyLedger,
        env.people.state,
      );
      expect(expPreview.warning, contains('Add a wallet first'));

      final incPreview = AiCommandEngine.buildPreview(
        AiActionDraft(type: AiActionType.addIncome, amountMinor: 50000, currency: 'PKR', occurredAt: now, category: 'Salary', memo: 'Bonus'),
        emptyLedger,
        env.people.state,
      );
      expect(incPreview.warning, contains('Add a wallet first'));

      final trfPreview = AiCommandEngine.buildPreview(
        AiActionDraft(type: AiActionType.transfer, amountMinor: 50000, currency: 'PKR', occurredAt: now, memo: 'Move'),
        emptyLedger,
        env.people.state,
      );
      expect(trfPreview.warning, contains('Add a wallet first'));

      // Split entry cannot be edited directly.
      final splitEntry = await env.people.addGroupBill(
        groupId: 'g_friends',
        selfId: 'self',
        paidByMemberId: 'self',
        totalMinor: 300000,
        currency: 'PKR',
        category: 'Food',
        memo: 'Group Dinner',
        participantIds: const ['self', 'c_ali', 'c_sara'],
        mode: SplitMode.equal,
        walletId: 'w_meezan',
        occurredAt: now,
      );
      final editSplitPreview = AiCommandEngine.buildPreview(
        AiActionDraft(type: AiActionType.editEntry, amountMinor: 250000, currency: 'PKR', occurredAt: now, targetEntryId: splitEntry.id),
        env.ledger.state,
        env.people.state,
      );
      expect(editSplitPreview.warning, contains('Splits and person tabs'));

      final engine = AiCommandEngine(apiKey: '');
      final ans = await engine.analyze(
        prompt: 'change Group Dinner to 2500',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      );
      expect(ans, isA<AiAnswerProposal>());
      expect((ans as AiAnswerProposal).message, contains('Splits and person tabs'));

      await expectLater(
        engine.executeConfirmed(
          draft: AiActionDraft(type: AiActionType.editEntry, amountMinor: 250000, currency: 'PKR', occurredAt: now, targetEntryId: splitEntry.id),
          ledger: env.ledger,
          people: env.people,
        ),
        throwsStateError,
      );
    });

    test('live Gemini preserves accountClass liability, explicit counterpartyId beats name, and unknown payer Sara is never misattributed to Ali', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });

      // 1. Live Gemini accountClass: 'liability' preserved.
      final cardClient = MockClient((_) async => http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'kind': 'confirm',
                          'message': 'Confirm credit card wallet.',
                          'draft': {
                            'type': 'upsertWallet',
                            'amountMinor': 0,
                            'currency': 'PKR',
                            'memo': 'Visa Platinum',
                            'accountClass': 'liability',
                          },
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          ));
      final cardEngine = AiCommandEngine(httpClient: cardClient, apiKey: 'test-key');
      final cardProp = await cardEngine.analyze(
        prompt: 'add card Visa Platinum',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(cardProp.draft.accountClass, AccountClass.liability);
      await cardEngine.executeConfirmed(draft: cardProp.draft, ledger: env.ledger, people: env.people);
      expect(env.ledger.state.accounts.firstWhere((a) => a.name == 'Visa Platinum').accountClass, AccountClass.liability);

      // 2. Explicit counterpartyId takes precedence over name match even with duplicate names.
      await env.people.addContact(id: 'c_ali_2', name: 'Ali');
      final engine = AiCommandEngine(apiKey: '');
      await engine.executeConfirmed(
        draft: AiActionDraft(
          type: AiActionType.addTabCharge,
          amountMinor: 40000,
          currency: 'PKR',
          occurredAt: now,
          counterpartyId: 'c_ali_2',
          counterpartyName: 'Ali',
          paidBySelf: true,
          keepSeparate: true,
          memo: 'Tickets',
        ),
        ledger: env.ledger,
        people: env.people,
      );
      expect(env.people.tabBalanceMinor('c_ali_2'), 40000);
      expect(env.people.tabBalanceMinor('c_ali'), 0);

      // 3. Unknown payer "Sara paid" when Sara is NOT an existing contact never falls back to Ali.
      final onlyAliPeople = env.people.state.copyWith(
        contacts: const [Counterparty(id: 'c_ali', name: 'Ali')],
        groups: const [],
      );
      final saraPaid = await engine.analyze(
        prompt: 'split 3000 dinner with Ali, Sara paid',
        ledger: env.ledger.state,
        people: onlyAliPeople,
        now: now,
      ) as AiConfirmProposal;
      expect(saraPaid.draft.paidBySelf, isFalse);
      expect(saraPaid.draft.paidById, 'new:sara');
      expect(saraPaid.draft.participantIds, containsAll(['self', 'c_ali', 'new:sara']));
      expect(saraPaid.draft.participantNames['new:sara'], 'Sara');
      expect(saraPaid.preview.lines.any((l) => l.label == 'Paid by' && l.value == 'Sara'), isTrue);
    });

    test('foreign-currency JPY wallet uses target wallet minor scale and spending queries include split expense shares', () async {
      final env = await _seedControllers();
      addTearDown(() {
        env.gateway.dispose();
        env.ledger.dispose();
        env.people.dispose();
      });
      await env.ledger.upsertAccount(const LedgerAccount(
        id: 'w_jpy',
        name: 'Tokyo Yen',
        accountClass: AccountClass.asset,
        currency: 'JPY',
        balanceMinor: 10000,
      ));
      final engine = AiCommandEngine(apiKey: '');

      final jpyProp = await engine.analyze(
        prompt: 'spent 500 on ramen from Tokyo Yen',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiConfirmProposal;
      expect(jpyProp.draft.currency, 'JPY');
      expect(jpyProp.draft.amountMinor, 500);

      // Add a 3-way 3,000 PKR Food split (personal expense share = 1,000 PKR = 100,000 minor).
      await env.people.addGroupBill(
        groupId: 'g_friends',
        selfId: 'self',
        paidByMemberId: 'self',
        totalMinor: 300000,
        currency: 'PKR',
        category: 'Food',
        memo: 'Split Biryani',
        participantIds: const ['self', 'c_ali', 'c_sara'],
        mode: SplitMode.equal,
        walletId: 'w_meezan',
        occurredAt: now,
      );
      // This month Food spend = 300 (Coffee) + 1,000 (Split Biryani share) = 1,300 PKR.
      final foodSpend = await engine.analyze(
        prompt: 'how much did I spend on food this month',
        ledger: env.ledger.state,
        people: env.people.state,
        now: now,
      ) as AiAnswerProposal;
      expect(foodSpend.message, contains('1,300'));
    });
  });
}
