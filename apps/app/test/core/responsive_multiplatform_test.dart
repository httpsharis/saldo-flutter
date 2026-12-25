import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/core/theme/saldo_theme.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/data/state/ledger_notifier.dart';
import 'package:saldo/ui/account/profile_screen.dart';
import 'package:saldo/ui/account/settings_screen.dart';
import 'package:saldo/ui/account/subscriptions_screen.dart';
import 'package:saldo/ui/auth/auth_screen.dart';
import 'package:saldo/ui/auth/sign_up_screen.dart';
import 'package:saldo/ui/auth/welcome_screen.dart';
import 'package:saldo/ui/onboarding/onboarding_screen.dart';
import 'package:saldo/ui/shell/app_shell.dart';

typedef _ViewportSpec = ({String label, Size size});

const List<_ViewportSpec> _viewports = [
  (label: 'Compact Phone', size: Size(360, 780)),
  (label: 'Standard Phone', size: Size(390, 844)),
  (label: 'Tablet', size: Size(768, 1024)),
  (label: 'Desktop / Linux', size: Size(1280, 800)),
];

Future<void> _pumpScreen(
  WidgetTester tester, {
  required Size size,
  required AuthController auth,
  required LedgerController ledger,
  required Widget screen,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;

  await tester.pumpWidget(
    SaldoScope(
      auth: auth,
      ledger: ledger,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: SaldoTheme.light(),
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();

  final exception = tester.takeException();
  if (exception is FlutterError) {
    debugPrint(exception.toStringDeep());
  }
  expect(exception, isNull, reason: 'Unexpected exception on ${screen.runtimeType} at $size');
}

void _expectNoRenderException(WidgetTester tester, String label) {
  final exception = tester.takeException();
  if (exception is FlutterError) {
    debugPrint(
      DiagnosticsNode.message(exception.toString()).toStringDeep(),
    );
    for (final line in exception.diagnostics) {
      debugPrint(line.toStringDeep());
    }
  }
  expect(exception, isNull, reason: 'Unexpected exception on $label');
}

void main() {
  for (final viewport in _viewports) {
    testWidgets(
      'Zero overflow across all core screens at ${viewport.label} (${viewport.size.width.toInt()}x${viewport.size.height.toInt()})',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final previousOnError = FlutterError.onError;
        FlutterError.onError = (FlutterErrorDetails details) {
          debugPrint(details.toString());
          previousOnError?.call(details);
        };
        addTearDown(() => FlutterError.onError = previousOnError);

        final prefs = LocalPrefs(
          initialMemory: {LocalPrefsKeys.lastAuthMethod: 'google'},
        );
        final auth = AuthController(prefs: prefs);
        final ledger = LedgerController(prefs: prefs);
        auth.attachLedger(ledger);
        addTearDown(() {
          auth.dispose();
          ledger.dispose();
        });

        // 1. Signed-out entry screens
        await _pumpScreen(
          tester,
          size: viewport.size,
          auth: auth,
          ledger: ledger,
          screen: const WelcomeScreen(),
        );
        expect(find.text('Log in'), findsOneWidget);

        await _pumpScreen(
          tester,
          size: viewport.size,
          auth: auth,
          ledger: ledger,
          screen: const AuthScreen(),
        );
        expect(find.text('Continue with Google'), findsOneWidget);

        await _pumpScreen(
          tester,
          size: viewport.size,
          auth: auth,
          ledger: ledger,
          screen: const SignUpScreen(),
        );
        expect(find.text('Create account'), findsOneWidget);

        // 2. Separate-page Onboarding (steps 1 -> 2 -> 3 -> 4)
        await tester.runAsync(auth.signInOffline);
        await _pumpScreen(
          tester,
          size: viewport.size,
          auth: auth,
          ledger: ledger,
          screen: const OnboardingScreen(),
        );
        expect(find.text('Preferred currency'), findsOneWidget);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Billing cycle'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Create your wallet'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Monthly budget'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 3. Authenticated Demo workspace for AppShell tabs & Account screens
        auth.signInDemo();
        await _pumpScreen(
          tester,
          size: viewport.size,
          auth: auth,
          ledger: ledger,
          screen: const AppShell(),
        );
        expect(find.text('Feed'), findsOneWidget);

        // Verify Budgets tab
        await tester.tap(find.text('Budgets'));
        await tester.pumpAndSettle();
        expect(find.text('This month'), findsOneWidget);
        _expectNoRenderException(tester, 'Budgets tab at ${viewport.label}');

        // Verify Splits tab
        await tester.tap(find.text('Splits'));
        await tester.pumpAndSettle();
        expect(find.text('Net balance'), findsOneWidget);
        _expectNoRenderException(tester, 'Splits tab at ${viewport.label}');

        // Verify AI tab
        await tester.tap(find.text('AI'));
        await tester.pumpAndSettle();
        expect(find.text('Talk to your money.'), findsOneWidget);
        _expectNoRenderException(tester, 'AI tab at ${viewport.label}');

        // 4. Profile, Packages & Subscriptions, Settings
        await _pumpScreen(
          tester,
          size: viewport.size,
          auth: auth,
          ledger: ledger,
          screen: const ProfileScreen(),
        );
        expect(find.text('Profile & Stats'), findsOneWidget);

        await _pumpScreen(
          tester,
          size: viewport.size,
          auth: auth,
          ledger: ledger,
          screen: const SubscriptionsScreen(),
        );
        expect(find.text('Packages & Subscriptions'), findsOneWidget);

        await _pumpScreen(
          tester,
          size: viewport.size,
          auth: auth,
          ledger: ledger,
          screen: const SettingsScreen(),
        );
        expect(find.text('Preferences'), findsOneWidget);
      },
    );
  }
}
