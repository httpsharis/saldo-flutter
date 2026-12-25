import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/data/state/ledger_notifier.dart';
import 'package:saldo/main.dart';
import 'package:saldo/ui/plan/dot_matrix_chart.dart';

Future<void> _enterDemoMode(WidgetTester tester) async {
  final prefs = LocalPrefs();
  final auth = AuthController(prefs: prefs);
  final ledger = LedgerController(prefs: prefs);
  auth.attachLedger(ledger);
  addTearDown(() {
    auth.dispose();
    ledger.dispose();
  });
  auth.signInDemo();

  await tester.pumpWidget(
    SaldoApp(authController: auth, ledgerController: ledger),
  );
  await tester.pumpAndSettle();
}

Future<void> _navigateBack(WidgetTester tester) async {
  final backButton = find.byType(BackButton);
  if (backButton.evaluate().isNotEmpty) {
    await tester.tap(backButton.first);
    await tester.pumpAndSettle();
    return;
  }
  final tooltipBack = find.byTooltip('Back');
  if (tooltipBack.evaluate().isNotEmpty) {
    await tester.tap(tooltipBack.first);
    await tester.pumpAndSettle();
    return;
  }
  final arrowBack = find.byIcon(Icons.arrow_back);
  if (arrowBack.evaluate().isNotEmpty) {
    await tester.tap(arrowBack.first);
    await tester.pumpAndSettle();
    return;
  }
  final arrowBackRounded = find.byIcon(Icons.arrow_back_rounded);
  if (arrowBackRounded.evaluate().isNotEmpty) {
    await tester.tap(arrowBackRounded.first);
    await tester.pumpAndSettle();
    return;
  }
  await tester.pageBack();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Auth Flow: Welcome gate, Google-first login, Last used badge, Sign-Up, and Guest entry',
    (WidgetTester tester) async {
      final prefs = LocalPrefs(
        initialMemory: {LocalPrefsKeys.lastAuthMethod: 'google'},
      );
      final authController = AuthController(prefs: prefs);
      final ledgerController = LedgerController(prefs: prefs);
      authController.attachLedger(ledgerController);
      addTearDown(() {
        authController.dispose();
        ledgerController.dispose();
      });
      await tester.runAsync(authController.initialize);

      await tester.pumpWidget(
        SaldoApp(
          authController: authController,
          ledgerController: ledgerController,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Log in'), findsOneWidget);
      expect(find.text('Create an account'), findsOneWidget);
      expect(find.text('Continue as Guest'), findsOneWidget);

      await tester.ensureVisible(find.text('Log in'));
      await tester.tap(find.text('Log in'));
      await tester.pumpAndSettle();

      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Last used'), findsOneWidget);
      expect(find.text('Password'), findsWidgets);
      expect(find.text('Magic Link'), findsOneWidget);
      expect(find.text('Try Demo Mode'), findsNothing);
      expect(find.text('Use Offline Wallet'), findsNothing);

      final createAccountButton = find.text('Create an account');
      expect(createAccountButton, findsOneWidget);
      await tester.ensureVisible(createAccountButton);
      await tester.tap(createAccountButton);
      await tester.pumpAndSettle();

      expect(find.text('Create account'), findsOneWidget);
      expect(find.textContaining('Starting cash'), findsNothing);
      await _navigateBack(tester);
      expect(find.text('Continue with Google'), findsOneWidget);
      await _navigateBack(tester);
      expect(find.text('Continue as Guest'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Transactions & Edit/Delete: Home layout, opening Edit entry, and deleting updates balance',
    (WidgetTester tester) async {
      await _enterDemoMode(tester);

      expect(find.textContaining('Haris'), findsWidgets);
      expect(find.text('Split'), findsOneWidget);
      expect(find.text('Scan'), findsOneWidget);
      expect(find.text('Transfer'), findsOneWidget);
      expect(find.textContaining('148,250'), findsWidgets);

      final coffeeRow = find.text('Third Wave Coffee');
      expect(coffeeRow, findsOneWidget);
      await tester.ensureVisible(coffeeRow);
      await tester.tap(coffeeRow);
      await tester.pumpAndSettle();

      expect(find.text('Edit entry'), findsOneWidget);
      expect(find.textContaining('Save Changes'), findsOneWidget);

      final deleteTooltip = find.byTooltip('Delete entry');
      if (deleteTooltip.evaluate().isNotEmpty) {
        await tester.tap(deleteTooltip.first);
      } else {
        final deleteText = find.textContaining('Delete');
        await tester.ensureVisible(deleteText.last);
        await tester.tap(deleteText.last);
      }
      await tester.pumpAndSettle();

      // Confirm deletion if a confirmation dialog appeared.
      if (find.text('Edit entry').evaluate().isNotEmpty &&
          find.text('Delete').evaluate().isNotEmpty) {
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();
      }

      expect(find.text('Third Wave Coffee'), findsNothing);
      expect(find.textContaining('148,730'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Tab Navigation, Editable Budgets & Splits: edits budget limit, settles and adds split',
    (WidgetTester tester) async {
      await _enterDemoMode(tester);

      await tester.tap(find.text('Budgets'));
      await tester.pumpAndSettle();

      expect(find.text('Budgets'), findsWidgets);
      expect(find.byType(DotMatrixChart), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);

      await tester.ensureVisible(find.text('Groceries'));
      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Budget'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '12000');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('12,000'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Splits'));
      await tester.pumpAndSettle();

      expect(find.text('Net balance'), findsOneWidget);
      expect(find.textContaining('Owed to you: Rs 6,400'), findsOneWidget);
      expect(find.text('Hamza'), findsOneWidget);

      await tester.tap(find.text('Settle').first);
      await tester.pumpAndSettle();

      expect(find.text('Settled (1)'), findsOneWidget);
      expect(find.textContaining('3,600'), findsWidgets);

      await tester.tap(find.text('+ Split'));
      await tester.pumpAndSettle();

      expect(find.text('New Split'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '2000');
      await tester.enterText(find.byType(TextField).at(1), 'Snacks');
      await tester.enterText(find.byType(TextField).at(2), 'Bilal');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(find.textContaining('You + Bilal (2 people)'), findsOneWidget);
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Bilal'), findsWidgets);
      expect(find.textContaining('Splits only'), findsWidgets);
      expect(find.textContaining('4,600'), findsWidgets);

      await tester.tap(find.text('Pay part').first);
      await tester.pumpAndSettle();

      expect(find.text('Custom Settlement'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '400');
      await tester.pumpAndSettle();
      expect(find.textContaining('Rs 600 will stay open'), findsOneWidget);
      await tester.tap(find.text('Save Settlement'));
      await tester.pumpAndSettle();

      expect(find.text('Paid Rs 400'), findsOneWidget);
      expect(find.textContaining('4,200'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Quick-Add Sheet: opens via dock trigger, enters 500 expense, and updates balance',
    (WidgetTester tester) async {
      await _enterDemoMode(tester);
      expect(find.textContaining('148,250'), findsWidgets);

      final quickAddTrigger = find.byKey(const Key('dock_quick_add'));
      expect(quickAddTrigger, findsOneWidget);
      await tester.tap(quickAddTrigger);
      await tester.pumpAndSettle();

      expect(find.textContaining('AI / Scan Receipt'), findsOneWidget);
      expect(find.text('Calc'), findsOneWidget);

      if (find.text('5').evaluate().isEmpty) {
        await tester.tap(find.text('Calc'));
        await tester.pumpAndSettle();
      }

      if (find.text('5').evaluate().isNotEmpty &&
          find.text('0').evaluate().isNotEmpty) {
        await tester.tap(find.text('5').last);
        await tester.pump();
        await tester.tap(find.text('0').last);
        await tester.pump();
        await tester.tap(find.text('0').last);
        await tester.pumpAndSettle();
      } else {
        await tester.enterText(find.byType(TextField).first, '500');
        await tester.pumpAndSettle();
      }

      final saveFinder = find.textContaining('Save ·');
      final submitCta = saveFinder.evaluate().isNotEmpty
          ? saveFinder.last
          : find.text('Save').last;
      await tester.ensureVisible(submitCta);
      await tester.tap(submitCta);
      await tester.pumpAndSettle();

      expect(find.textContaining('147,750'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AI Chat Tab: opens copilot, executes add & delete commands, and supports Undo',
    (WidgetTester tester) async {
      await _enterDemoMode(tester);

      await tester.tap(find.text('AI'));
      await tester.pumpAndSettle();

      expect(find.text('Talk to your money.'), findsOneWidget);
      expect(find.text('Upload Receipt Photo'), findsOneWidget);

      await tester.tap(find.text('Log Rs 450 coffee'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Added Coffee'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);

      await tester.tap(find.text('Delete last'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Deleted Coffee'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Onboarding Flow: Continue as Guest runs 3-step setup (Currency/Cycle, Wallet, Budget) into Home',
    (WidgetTester tester) async {
      final prefs = LocalPrefs();
      final authController = AuthController(prefs: prefs);
      final ledgerController = LedgerController(prefs: prefs);
      authController.attachLedger(ledgerController);
      addTearDown(() {
        authController.dispose();
        ledgerController.dispose();
      });

      await tester.runAsync(authController.initialize);
      await tester.pumpWidget(
        SaldoApp(
          authController: authController,
          ledgerController: ledgerController,
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Continue as Guest'));
      await tester.tap(find.text('Continue as Guest'));
      await tester.pumpAndSettle();

      // Step 1: Currency
      expect(find.text('Preferred currency'), findsOneWidget);
      await tester.tap(find.text('USD'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 2: Billing Cycle
      expect(find.text('Billing cycle'), findsOneWidget);
      await tester.tap(find.text('Sun'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 3: Create wallet
      expect(find.text('Create your wallet'), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), 'Main Cash');
      await tester.enterText(find.byType(TextField).at(1), '12500');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 4: Optional Monthly Budget
      expect(find.text('Monthly budget'), findsOneWidget);
      expect(find.text('Skip budget for now'), findsOneWidget);
      await tester.tap(find.text('Finish & Start Tracking'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Main Cash'), findsWidgets);
      expect(find.textContaining('12,500'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Profile Analytics, Packages & Minimized Settings: Monthly/Weekly toggle, Packages, Compulsory Notifications',
    (WidgetTester tester) async {
      await _enterDemoMode(tester);

      await tester.tap(find.text('MH'));
      await tester.pumpAndSettle();

      expect(find.text('Profile & Stats'), findsOneWidget);
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(find.text('Analytics'), findsOneWidget);
      expect(find.text('This month spending'), findsOneWidget);
      expect(find.text('Monthly spend by category'), findsOneWidget);

      await tester.ensureVisible(find.text('Weekly'));
      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      expect(find.text('This week spending'), findsOneWidget);
      expect(find.text('7-day spend velocity'), findsOneWidget);

      final packagesLink = find.text('Packages →');
      await tester.scrollUntilVisible(
        packagesLink,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(packagesLink);
      await tester.pumpAndSettle();

      expect(find.text('Packages & Subscriptions'), findsOneWidget);
      expect(find.text('Monthly recurring load'), findsOneWidget);
      expect(find.text('Weekly Mobile Package'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);
      expect(find.text('Pay & Renew'), findsWidgets);

      await _navigateBack(tester);
      await tester.ensureVisible(find.byTooltip('Settings'));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      expect(find.text('Preferences'), findsOneWidget);
      expect(find.text('Wallets & packages'), findsOneWidget);
      expect(find.text('Daily check-ins & renewal alerts'), findsOneWidget);
      expect(find.text('Always On'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Payable Isolation: Keep separate in Quick Add and Direct IOU in Splits leave main wallet balance untouched',
    (WidgetTester tester) async {
      await _enterDemoMode(tester);
      expect(find.textContaining('148,250'), findsWidgets);

      await tester.tap(find.byKey(const Key('dock_quick_add')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('5').last);
      await tester.pump();
      await tester.tap(find.text('0').last);
      await tester.pump();
      await tester.tap(find.text('0').last);
      await tester.pump();
      await tester.tap(find.text('0').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Keep separate'));
      await tester.tap(find.text('Keep separate'));
      await tester.pumpAndSettle();

      expect(find.text('Payable · Separate from main balance'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Ali');
      await tester.pumpAndSettle();

      final savePayable = find.textContaining('Save Payable');
      await tester.ensureVisible(savePayable);
      await tester.tap(savePayable);
      await tester.pumpAndSettle();

      // Main balance remains untouched at 148,250.
      expect(find.textContaining('148,250'), findsWidgets);

      await tester.tap(find.text('Splits'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('You owe'));
      await tester.pumpAndSettle();

      expect(find.text('Ali'), findsWidgets);
      expect(find.textContaining('5,000'), findsWidgets);

      await tester.tap(find.text('+ Split'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Direct IOU'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(0), '3000');
      await tester.enterText(find.byType(TextField).at(1), 'Bike fuel');
      await tester.enterText(find.byType(TextField).at(2), 'Ali');
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Bike fuel'), findsWidgets);
      expect(find.textContaining('3,000'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
