import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saldo/data/models/ledger_models.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/data/services/supabase_service.dart';
import 'package:saldo/data/state/ledger_notifier.dart';

void main() {
  group('LedgerController', () {
    late LedgerController controller;

    setUp(() {
      controller = LedgerController();
    });

    tearDown(() {
      controller.dispose();
    });

    test('seeds initial balance, obligations, and weekly spend', () {
      final state = controller.state;

      expect(state.totalBalance, 148250.0);
      expect(state.netOwed, 5200.0);
      expect(state.owedToYou, 6400.0);
      expect(state.youOwe, 1200.0);
      expect(state.weeklySpend.length, 7);
      expect(state.weeklySpend[3], 4250.0);
    });

    test('addEntry expense decreases balance, updates budget, and notifies', () {
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.addEntry(
        type: EntryType.expense,
        amount: 500.0,
        title: 'Fresh Mart',
        category: 'Groceries',
        accountId: 'acc-cash',
      );

      final state = controller.state;
      expect(notifications, 1);
      expect(state.totalBalance, 147750.0);
      expect(state.entries.first.title, 'Fresh Mart');
      final groceries = state.budgets.firstWhere((b) => b.id == 'groceries');
      expect(groceries.spent, 7300.0);
    });

    test('addEntry income increases balance', () {
      controller.addEntry(
        type: EntryType.income,
        amount: 12000.0,
        title: 'Consulting Retainer',
        category: 'Income',
        accountId: 'acc-checking',
      );

      final state = controller.state;
      expect(state.totalBalance, 160250.0);
      expect(state.entries.first.title, 'Consulting Retainer');
    });

    test('settleObligation settles obligation and updates netOwed', () {
      controller.settleObligation('obl-1');

      final state = controller.state;
      expect(state.netOwed, 3600.0);
      expect(state.totalBalance, 149850.0);
      expect(state.entries.first.title, 'Settled: Hamza');
    });

    test('confirmAiProposal posts entry, updates balance and obligations', () {
      const proposal = AiProposal(
        id: 'ai-test',
        title: 'Padel Court',
        category: 'Dining Out',
        totalAmount: 4000.0,
        accountId: 'acc-checking',
        splitEvenly: true,
        splitWays: 2,
        splitWith: 'Zain',
      );

      controller.confirmAiProposal(proposal);

      final state = controller.state;
      expect(state.totalBalance, 144250.0);
      expect(state.netOwed, 7200.0);
      expect(state.entries.first.title, 'Padel Court');
      expect(state.obligations.first.personName, 'Zain');
      expect(state.obligations.first.amount, 2000.0);
    });

    test('exportCsv includes header and entry titles', () {
      final csv = controller.exportCsv();

      expect(csv, contains('id,date,type,title,category,accountId,amount'));
      expect(csv, contains('Third Wave Coffee'));
      expect(csv, contains('December Salary'));
      expect(csv, contains('Carrefour Groceries'));
      expect(csv, contains('Metro Fuel Station'));
    });

    test('resetForFreshUser starts cleanly at zero and loadDemoData restores', () {
      controller.resetForFreshUser(startingCash: 2500.0);

      var state = controller.state;
      expect(state.isDemoData, isFalse);
      expect(state.totalBalance, 2500.0);
      expect(state.accounts.length, 2);
      expect(state.entries, isEmpty);
      expect(state.obligations, isEmpty);
      expect(state.weeklySpend.every((v) => v == 0.0), isTrue);

      controller.loadDemoData();
      state = controller.state;
      expect(state.isDemoData, isTrue);
      expect(state.totalBalance, 148250.0);
      expect(state.entries, isNotEmpty);
    });

    test('searchQuery and dateRange filter entries cleanly', () {
      controller.resetForFreshUser(startingCash: 10000.0);
      final now = DateTime.now();
      controller.addEntry(
        type: EntryType.expense,
        amount: 350.0,
        title: 'Morning Espresso',
        category: 'Dining Out',
        accountId: 'acc-cash',
        note: 'Client catchup',
        timestamp: now,
      );
      controller.addEntry(
        type: EntryType.expense,
        amount: 1200.0,
        title: 'Old Metro Card',
        category: 'Transport',
        accountId: 'acc-cash',
        timestamp: now.subtract(const Duration(days: 40)),
      );

      controller.setSearchQuery('catchup');
      expect(controller.state.filteredEntries.length, 1);
      expect(controller.state.filteredEntries.first.title, 'Morning Espresso');

      controller.setSearchQuery('');
      controller.setDateRange(DateFilterRange.today);
      expect(controller.state.filteredEntries.length, 1);
      expect(controller.state.filteredEntries.first.title, 'Morning Espresso');

      controller.clearFilters();
      expect(controller.state.filteredEntries.length, 2);
    });

    test('updateEntry and deleteEntry reverse and reapply balance & budget', () {
      controller.resetForFreshUser(startingCash: 5000.0);
      controller.addEntry(
        type: EntryType.expense,
        amount: 1000.0,
        title: 'Grocery Run',
        category: 'Groceries',
        accountId: 'acc-cash',
      );
      expect(controller.state.totalBalance, 4000.0);
      expect(
        controller.state.budgets
            .firstWhere((b) => b.name == 'Groceries')
            .spent,
        1000.0,
      );

      final created = controller.state.entries.first;
      controller.updateEntry(
        created.copyWith(amount: 1500.0, category: 'Dining Out'),
      );

      expect(controller.state.totalBalance, 3500.0);
      expect(
        controller.state.budgets
            .firstWhere((b) => b.name == 'Groceries')
            .spent,
        0.0,
      );
      expect(
        controller.state.budgets
            .firstWhere((b) => b.name == 'Dining Out')
            .spent,
        1500.0,
      );

      controller.deleteEntry(created.id);
      expect(controller.state.totalBalance, 5000.0);
      expect(controller.state.entries, isEmpty);
      expect(
        controller.state.budgets
            .firstWhere((b) => b.name == 'Dining Out')
            .spent,
        0.0,
      );
    });

    test('custom accounts and budget categories CRUD', () {
      controller.resetForFreshUser();
      controller.addEntry(
        type: EntryType.expense,
        amount: 700.0,
        title: 'Pharmacy',
        category: 'Health',
        accountId: 'acc-cash',
      );

      controller.addAccount(
        name: 'SadaPay',
        kind: 'Wallet',
        initialBalance: 4500.0,
      );
      expect(controller.state.accounts.length, 3);
      expect(controller.state.totalBalance, 3800.0);

      final sadaPay =
          controller.state.accounts.firstWhere((a) => a.name == 'SadaPay');
      controller.updateAccount(
        id: sadaPay.id,
        name: 'SadaPay PKR',
        kind: 'Digital Wallet',
        balance: 5200.0,
      );
      final updatedAccount = controller.state.accounts
          .firstWhere((a) => a.id == sadaPay.id);
      expect(updatedAccount.name, 'SadaPay PKR');
      expect(updatedAccount.kind, 'Digital Wallet');
      expect(updatedAccount.balance, 5200.0);

      controller.upsertBudgetCategory(name: 'Health', limit: 3000.0);
      final health =
          controller.state.budgets.firstWhere((b) => b.name == 'Health');
      expect(health.spent, 700.0);
      expect(health.limit, 3000.0);

      controller.updateBudgetCategory(
        id: health.id,
        name: 'Medical',
        limit: 5000.0,
      );
      final renamed =
          controller.state.budgets.firstWhere((b) => b.id == health.id);
      expect(renamed.name, 'Medical');
      expect(renamed.limit, 5000.0);
      expect(renamed.spent, 700.0);

      controller.deleteBudgetCategory(health.id);
      expect(
        controller.state.budgets.any((b) => b.id == health.id),
        isFalse,
      );

      controller.deleteAccount(sadaPay.id);
      expect(controller.state.accounts.length, 2);

      // Guard: deleting down below 1 account is ignored.
      controller.deleteAccount(controller.state.accounts.last.id);
      expect(controller.state.accounts.length, 1);
      controller.deleteAccount(controller.state.accounts.first.id);
      expect(controller.state.accounts.length, 1);
    });

    test('createSplitBill handles groups, custom shares, payer, and optional wallet impact', () {
      controller.resetForFreshUser(startingCash: 5000.0);

      // 1) Group split paid by You WITHOUT affecting main wallet
      controller.createSplitBill(
        totalAmount: 3000.0,
        title: 'Road Trip',
        friends: const ['Ali', 'Sara'],
        paidBy: 'You',
        splitEqually: true,
        affectWallet: false,
        saveGroupName: 'Trip Crew',
      );
      expect(controller.state.totalBalance, 5000.0);
      expect(controller.state.entries, isEmpty);
      expect(controller.state.splitGroups.first.name, 'Trip Crew');
      expect(controller.state.obligations.length, 2);
      expect(controller.state.netOwed, 2000.0);

      // 2) Paid by Ali with custom share & wallet impact ON (only deducts your share!)
      controller.createSplitBill(
        totalAmount: 1000.0,
        title: 'Dinner',
        friends: const ['Ali'],
        paidBy: 'Ali',
        splitEqually: false,
        customShares: const {'You': 400.0, 'Ali': 600.0},
        affectWallet: true,
      );
      expect(controller.state.totalBalance, 4600.0);
      expect(controller.state.netOwed, 1600.0);
      final youOweAli = controller.state.obligations
          .firstWhere((o) => !o.owesYou && o.personName == 'Ali');
      expect(youOweAli.amount, 400.0);
      expect(youOweAli.syncedToWallet, isTrue);
    });

    test('settleObligation supports custom partial amounts and optional wallet sync', () {
      controller.resetForFreshUser(startingCash: 5000.0);
      controller.addObligation(
        personName: 'Bilal',
        note: 'Dinner',
        amount: 1000.0,
        owesYou: true,
      );
      final obl = controller.state.obligations.first;

      // Partial settle 400 outside wallet -> 600 remains open, wallet untouched
      controller.settleObligation(
        obl.id,
        customAmount: 400.0,
        recordInWallet: false,
      );
      final afterPartial = controller.state.obligations.first;
      expect(afterPartial.settled, isFalse);
      expect(afterPartial.amount, 600.0);
      expect(afterPartial.paidAmount, 400.0);
      expect(controller.state.netOwed, 600.0);
      expect(controller.state.totalBalance, 5000.0);

      // Final settle 600 into wallet -> fully settled, balance increases by 600
      controller.settleObligation(
        obl.id,
        customAmount: 600.0,
        recordInWallet: true,
      );
      final afterFull = controller.state.obligations.first;
      expect(afterFull.settled, isTrue);
      expect(afterFull.paidAmount, 1000.0);
      expect(controller.state.netOwed, 0.0);
      expect(controller.state.totalBalance, 5600.0);
    });

    test('obligations edit/delete, currency symbol, and recurring bills CRUD',
        () {
      controller.resetForFreshUser();
      controller.addObligation(
        personName: 'Bilal',
        note: 'Movie tickets',
        amount: 1200.0,
        owesYou: true,
      );
      final obl = controller.state.obligations.first;
      expect(controller.state.netOwed, 1200.0);

      controller.updateObligation(
        id: obl.id,
        personName: 'Bilal Raza',
        note: 'IMAX tickets',
        amount: 1800.0,
        owesYou: false,
      );
      expect(controller.state.obligations.first.personName, 'Bilal Raza');
      expect(controller.state.obligations.first.note, 'IMAX tickets');
      expect(controller.state.netOwed, -1800.0);

      controller.deleteObligation(obl.id);
      expect(controller.state.obligations, isEmpty);
      expect(controller.state.netOwed, 0.0);

      controller.setCurrencySymbol('\$');
      expect(controller.state.currencySymbol, '\$');

      controller.addRecurringBill(
        name: 'Gym Membership',
        amount: 4500.0,
        cycle: 'Monthly',
        nextDueDate: DateTime(2026, 1, 1),
      );
      expect(controller.state.subscriptions.length, 1);
      final bill = controller.state.subscriptions.first;
      expect(bill.name, 'Gym Membership');

      controller.deleteRecurringBill(bill.id);
      expect(controller.state.subscriptions, isEmpty);
    });
  });

  group('AuthController & SupabaseService', () {
    test('starts signed out and supports signIn, signInDemo, signOut', () {
      final auth = AuthController();
      addTearDown(auth.dispose);

      var notifications = 0;
      auth.addListener(() => notifications++);

      expect(auth.state.signedIn, isFalse);

      auth.signInDemo();
      expect(auth.state.signedIn, isTrue);
      expect(auth.state.isDemo, isTrue);
      expect(notifications, 1);

      auth.signOut();
      expect(auth.state.signedIn, isFalse);
      expect(notifications, 2);

      auth.signIn('ali.khan@saldo.app', 'secret');
      expect(auth.state.signedIn, isTrue);
      expect(auth.state.isDemo, isFalse);
      expect(auth.state.userName, 'Ali Khan');
      expect(auth.state.email, 'ali.khan@saldo.app');
      expect(notifications, 3);
    });

    test('signUp resets ledger for fresh user and preserves lastUsedMethod',
        () async {
      final prefs = LocalPrefs();
      final ledger = LedgerController();
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/auth/v1/signup')) {
          return http.Response(
            jsonEncode({
              'access_token': 'tok-123',
              'refresh_token': 'ref-123',
              'user': {
                'id': 'user-1',
                'email': 'sana@saldo.app',
                'user_metadata': {'full_name': 'Sana Tariq'},
              },
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      });
      final supabase = SupabaseService(
        client: mockClient,
        supabaseUrl: 'https://example.supabase.co',
        supabaseAnonKey: 'anon-key',
      );
      final auth = AuthController(
        prefs: prefs,
        supabase: supabase,
        ledger: ledger,
      );
      addTearDown(() {
        auth.dispose();
        ledger.dispose();
      });

      final ok = await auth.signUp(
        name: 'Sana Tariq',
        email: 'sana@saldo.app',
        password: 'password123',
        startingCash: 1500.0,
      );

      expect(ok, isTrue);
      expect(auth.state.signedIn, isTrue);
      expect(auth.state.userName, 'Sana Tariq');
      expect(auth.state.lastUsedMethod, AuthMethod.password);
      expect(ledger.state.isDemoData, isFalse);
      expect(ledger.state.totalBalance, 1500.0);
      expect(ledger.state.entries, isEmpty);

      await auth.signOut();
      expect(auth.state.signedIn, isFalse);
      expect(auth.state.lastUsedMethod, AuthMethod.password);

      final relaunched = AuthController(prefs: prefs, supabase: supabase);
      addTearDown(relaunched.dispose);
      await relaunched.initialize();
      expect(relaunched.state.signedIn, isFalse);
      expect(relaunched.state.lastUsedMethod, AuthMethod.password);
    });

    test('Google OAuth deep-link callback signs in and tags Google as last used',
        () async {
      final prefs = LocalPrefs();
      final ledger = LedgerController();
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/auth/v1/user')) {
          return http.Response(
            jsonEncode({
              'id': 'user-google-1',
              'email': 'haris@gmail.com',
              'user_metadata': {'full_name': 'Haris Ahmed'},
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      });
      final supabase = SupabaseService(
        client: mockClient,
        supabaseUrl: 'https://example.supabase.co',
        supabaseAnonKey: 'anon-key',
      );
      Uri? launchedUri;
      final auth = AuthController(
        prefs: prefs,
        supabase: supabase,
        ledger: ledger,
        urlLauncher: (uri) async {
          launchedUri = uri;
          return true;
        },
      );
      addTearDown(() {
        auth.dispose();
        ledger.dispose();
      });

      final launched = await auth.signInWithGoogle();
      expect(launched, isTrue);
      expect(
        launchedUri.toString(),
        'https://example.supabase.co/auth/v1/authorize'
        '?provider=google&redirect_to=saldo%3A%2F%2Fauth-callback',
      );

      final completed = await auth.handleDeepLink(
        Uri.parse(
          'saldo://auth-callback#access_token=gtok&refresh_token=gref',
        ),
      );
      expect(completed, isTrue);
      expect(auth.state.signedIn, isTrue);
      expect(auth.state.userName, 'Haris Ahmed');
      expect(auth.state.lastUsedMethod, AuthMethod.google);
      expect(ledger.state.totalBalance, 0.0);
    });

    test('Magic Link + OTP verification sets magicLink as lastUsedMethod',
        () async {
      final prefs = LocalPrefs();
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/auth/v1/otp')) {
          return http.Response('{}', 200);
        }
        if (request.url.path.endsWith('/auth/v1/verify')) {
          return http.Response(
            jsonEncode({
              'access_token': 'otp-tok',
              'refresh_token': 'otp-ref',
              'user': {
                'id': 'user-otp-1',
                'email': 'zain@saldo.app',
              },
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      });
      final supabase = SupabaseService(
        client: mockClient,
        supabaseUrl: 'https://example.supabase.co',
        supabaseAnonKey: 'anon-key',
      );
      final auth = AuthController(prefs: prefs, supabase: supabase);
      addTearDown(auth.dispose);

      final sent = await auth.sendMagicLink('zain@saldo.app');
      expect(sent, isTrue);
      expect(auth.state.pendingVerificationEmail, 'zain@saldo.app');

      final verified = await auth.verifyEmailCode('zain@saldo.app', '123456');
      expect(verified, isTrue);
      expect(auth.state.signedIn, isTrue);
      expect(auth.state.lastUsedMethod, AuthMethod.magicLink);
      expect(auth.state.pendingVerificationEmail, isNull);
    });

    test('SupabaseService translates common auth errors cleanly', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'error_description': 'Invalid login credentials'}),
          400,
        );
      });
      final supabase = SupabaseService(
        client: mockClient,
        supabaseUrl: 'https://example.supabase.co',
        supabaseAnonKey: 'anon-key',
      );

      expect(
        () => supabase.signInWithPassword('x@y.com', 'wrong'),
        throwsA(
          isA<SupabaseAuthException>().having(
            (e) => e.message,
            'message',
            'Incorrect email or password.',
          ),
        ),
      );
    });

    test('updateDisplayName updates local userName, prefs, and Supabase user',
        () async {
      final prefs = LocalPrefs();
      var putCalled = false;
      var profileUpserted = false;
      final mockClient = MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path.endsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode({
              'access_token': 'tok-abc',
              'refresh_token': 'ref-abc',
              'user': {
                'id': 'user-42',
                'email': 'haris@saldo.app',
                'user_metadata': {'full_name': 'Haris'},
              },
            }),
            200,
          );
        }
        if (request.method == 'PUT' &&
            request.url.path.endsWith('/auth/v1/user')) {
          putCalled = true;
          return http.Response('{}', 200);
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/rest/v1/profiles')) {
          profileUpserted = true;
          return http.Response('', 201);
        }
        return http.Response('[]', 200);
      });
      final supabase = SupabaseService(
        client: mockClient,
        supabaseUrl: 'https://example.supabase.co',
        supabaseAnonKey: 'anon-key',
      );
      final auth = AuthController(prefs: prefs, supabase: supabase);
      addTearDown(auth.dispose);

      await auth.signInWithPassword('haris@saldo.app', 'secret123');
      expect(auth.state.userName, 'Haris');

      await auth.updateDisplayName('Haris Qureshi');
      expect(auth.state.userName, 'Haris Qureshi');
      expect(
        await prefs.getString(LocalPrefsKeys.userName),
        'Haris Qureshi',
      );
      expect(putCalled, isTrue);
      expect(profileUpserted, isTrue);
    });
  });
}
