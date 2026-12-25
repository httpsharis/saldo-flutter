import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/data/models/ledger_models.dart';
import 'package:saldo/data/services/local_prefs.dart';
import 'package:saldo/data/services/supabase_service.dart';
import 'package:saldo/data/state/ledger_notifier.dart';

void main() {
  test('Offline Vault persists accounts, entries, and exclude-from-total across restart', () async {
    final prefs = LocalPrefs();
    final ledger1 = LedgerController(prefs: prefs);
    final auth1 = AuthController(
      prefs: prefs,
      supabase: SupabaseService(supabaseUrl: '', supabaseAnonKey: ''),
    );
    auth1.attachLedger(ledger1);

    await auth1.signInOffline(userName: 'Haris Offline');
    expect(auth1.state.signedIn, isTrue);

    ledger1.addAccount(
      name: 'Locked Vault',
      kind: 'Vault',
      initialBalance: 50000,
      includeInTotal: false,
      colorValue: 0xFF7C3AED,
    );
    ledger1.addEntry(
      type: EntryType.expense,
      amount: 850,
      title: 'Biryani House',
      category: 'Dining',
      accountId: ledger1.state.accounts.first.id,
    );

    // Wait a tick for unawaited persist write to complete cleanly.
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Excluded account should NOT inflate liquid totalBalance.
    expect(ledger1.state.totalBalance, -850);

    // Simulate cold restart with fresh controllers reading the same persistent store.
    final ledger2 = LedgerController(prefs: prefs);
    final auth2 = AuthController(
      prefs: prefs,
      supabase: SupabaseService(supabaseUrl: '', supabaseAnonKey: ''),
    );
    auth2.attachLedger(ledger2);

    await auth2.initialize();

    expect(auth2.state.signedIn, isTrue);
    expect(auth2.state.userName, 'Haris Offline');
    expect(ledger2.state.entries.any((e) => e.title == 'Biryani House'), isTrue);
    final restoredVault =
        ledger2.state.accounts.firstWhere((a) => a.name == 'Locked Vault');
    expect(restoredVault.includeInTotal, isFalse);
    expect(restoredVault.colorValue, 0xFF7C3AED);
    expect(ledger2.state.totalBalance, -850);

    // Complete onboarding and verify currency, cycle settings, and flag persist across restart.
    ledger2.completeOnboarding(
      currencySymbol: '£',
      monthStartDay: 15,
      weekStartDay: 'Sunday',
      wallets: const [
        Account(
          id: 'acc-uk',
          name: 'Monzo',
          kind: 'Bank',
          balance: 2400,
          isPrimary: true,
        ),
      ],
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final ledger3 = LedgerController(prefs: prefs);
    final auth3 = AuthController(
      prefs: prefs,
      supabase: SupabaseService(supabaseUrl: '', supabaseAnonKey: ''),
    );
    auth3.attachLedger(ledger3);
    await auth3.initialize();

    expect(ledger3.state.onboardingCompleted, isTrue);
    expect(ledger3.state.currencySymbol, '£');
    expect(ledger3.state.monthStartDay, 15);
    expect(ledger3.state.weekStartDay, 'Sunday');
    expect(ledger3.state.accounts.first.name, 'Monzo');
  });
}
