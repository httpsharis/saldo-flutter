import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saldo/data/models/ledger_models.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/data/services/notification_service.dart';
import 'package:saldo/data/services/supabase_service.dart';
import 'package:saldo/data/state/ledger_notifier.dart';

void main() {
  test(
    'Guest onboarding always shows, signed-in skips onboarding, Guest data auto-merges, and offline edits sync on reconnect',
    () async {
      var allowRestSync = false;
      var transactionSyncCalls = 0;

      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode({
              'access_token': 'tok-123',
              'refresh_token': 'ref-456',
              'user': {
                'id': 'user-cloud-1',
                'email': 'haris@saldo.app',
                'user_metadata': {'full_name': 'Haris'},
              },
            }),
            200,
          );
        }

        if (path.contains('/rest/v1/transactions')) {
          if (request.method == 'POST') {
            transactionSyncCalls += 1;
            if (!allowRestSync) {
              return http.Response('{"message":"offline"}', 503);
            }
            return http.Response(
              jsonEncode([
                {'id': 'tx-remote-$transactionSyncCalls'},
              ]),
              201,
            );
          }
          return http.Response('[]', 200);
        }

        if (path.contains('/rest/v1/')) {
          if (request.method == 'GET') {
            return http.Response('[]', 200);
          }
          if (!allowRestSync) {
            return http.Response('{"message":"offline"}', 503);
          }
          return http.Response('[{"id":"ok-1"}]', 201);
        }

        return http.Response('{}', 200);
      });

      final supabase = SupabaseService(
        client: client,
        supabaseUrl: 'https://example.supabase.co',
        supabaseAnonKey: 'anon-key',
      );
      final prefs = LocalPrefs();
      final ledger = LedgerController(prefs: prefs);
      final auth = AuthController(prefs: prefs, supabase: supabase);
      auth.attachLedger(ledger);
      addTearDown(() {
        auth.dispose();
        ledger.dispose();
      });

      // 1. Enter Guest -> onboardingCompleted must be false.
      await auth.signInOffline();
      expect(auth.state.signedIn, isTrue);
      expect(auth.state.userId, 'offline');
      expect(ledger.state.onboardingCompleted, isFalse);

      ledger.completeOnboarding(
        currencySymbol: 'Rs',
        monthStartDay: 1,
        weekStartDay: 'Monday',
        wallets: const [
          Account(
            id: 'acc-guest-cash',
            name: 'Guest Cash',
            kind: 'Cash',
            balance: 5000,
            isPrimary: true,
          ),
        ],
      );
      expect(ledger.state.onboardingCompleted, isTrue);

      ledger.addEntry(
        type: EntryType.expense,
        amount: 120,
        title: 'Chai Stop',
        category: 'Dining Out',
        accountId: 'acc-guest-cash',
      );
      ledger.createSplitBill(
        title: 'Snacks',
        totalAmount: 600,
        paidBy: 'You',
        friends: const ['Hamza'],
        groupName: 'Weekend Crew',
        saveGroupName: 'Weekend Crew',
        affectWallet: false,
      );
      await Future<void>.delayed(const Duration(milliseconds: 25));

      // 2. Re-entering Guest keeps local data AND does not re-prompt Onboarding.
      await auth.signInOffline();
      expect(ledger.state.onboardingCompleted, isTrue);
      expect(ledger.state.entries.any((e) => e.title == 'Chai Stop'), isTrue);

      // 3. Signing into a real account skips Onboarding AND merges Guest data.
      allowRestSync = true;
      final ok = await auth.signInWithPassword('haris@saldo.app', 'secret123');
      expect(ok, isTrue);
      expect(auth.state.userId, 'user-cloud-1');
      expect(ledger.state.onboardingCompleted, isTrue);
      expect(ledger.state.entries.any((e) => e.title == 'Chai Stop'), isTrue);
      expect(
        ledger.state.accounts.any((a) => a.name == 'Guest Cash'),
        isTrue,
      );
      expect(
        ledger.state.obligations.any((o) => o.personName == 'Hamza'),
        isTrue,
      );
      expect(
        await prefs.getString('${LocalPrefsKeys.ledgerSnapshotPrefix}offline'),
        isNull,
      );
      await Future<void>.delayed(const Duration(milliseconds: 25));

      // 4. Offline edit queues in pendingOps, then auto-flushes on reconnect.
      allowRestSync = false;
      ledger.addEntry(
        type: EntryType.expense,
        amount: 350,
        title: 'Metro Card',
        category: 'Transport',
        accountId: ledger.state.accounts.first.id,
      );
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(ledger.pendingSyncCount, 1);

      allowRestSync = true;
      final remaining = await ledger.flushPendingSync();
      expect(remaining, 0);
      expect(ledger.pendingSyncCount, 0);
      expect(ledger.lastSyncedAt, isNotNull);

      // 5. Full JSON backup contains wallets, entries, splits & preferences.
      final backup = jsonDecode(ledger.exportJsonBackup()) as Map<String, dynamic>;
      expect(backup['currencySymbol'], 'Rs');
      expect(
        (backup['entries'] as List<dynamic>).length,
        ledger.state.entries.length,
      );
      expect(
        (backup['accounts'] as List<dynamic>).length,
        ledger.state.accounts.length,
      );
      expect((backup['obligations'] as List<dynamic>).isNotEmpty, isTrue);
      expect((backup['splitGroups'] as List<dynamic>).isNotEmpty, isTrue);
    },
  );

  test(
    'Weekly/Monthly packages normalize monthly spend, payAndRenew logs wallet expense, and notifications are compulsory',
    () async {
      final prefs = LocalPrefs();
      final ledger = LedgerController(prefs: prefs);
      addTearDown(ledger.dispose);

      ledger.completeOnboarding(
        currencySymbol: 'Rs',
        monthStartDay: 1,
        weekStartDay: 'Monday',
        wallets: const [
          Account(
            id: 'acc-main',
            name: 'Main Wallet',
            kind: 'Cash',
            balance: 10000,
            isPrimary: true,
          ),
        ],
      );

      final baselineSubsTotal = ledger.state.monthlySubscriptionsTotal;
      final due = DateTime(2026, 12, 10);
      ledger.addRecurringBill(
        name: 'Jazz Weekly Data',
        amount: 350,
        cycle: 'Weekly',
        nextDueDate: due,
        category: 'Mobile Package',
      );
      ledger.addRecurringBill(
        name: 'Netflix',
        amount: 1100,
        cycle: 'Monthly',
        nextDueDate: due,
        category: 'Streaming',
      );

      // Weekly normalized + Monthly = 350 * 52 / 12 + 1100 added on top of baseline
      expect(
        ledger.state.monthlySubscriptionsTotal - baselineSubsTotal,
        closeTo((350 * 52 / 12) + 1100, 0.01),
      );

      final weeklyBill = ledger.state.subscriptions.firstWhere(
        (b) => b.name == 'Jazz Weekly Data',
      );
      ledger.payAndRenewRecurringBill(weeklyBill.id);

      expect(ledger.state.totalBalance, 10000 - 350);
      expect(
        ledger.state.entries.any((e) => e.title == 'Jazz Weekly Data'),
        isTrue,
      );
      final updatedBill = ledger.state.subscriptions.firstWhere(
        (b) => b.name == 'Jazz Weekly Data',
      );
      expect(
        updatedBill.nextDueDate,
        due.add(const Duration(days: 7)),
      );

      // Compulsory notifications stay enabled even if false is passed.
      final notifications = NotificationService(prefs: prefs);
      await notifications.saveAndApply(const ReminderSettings(enabled: false));
      final loaded = await notifications.loadSettings();
      expect(loaded.enabled, isTrue);
    },
  );
}
