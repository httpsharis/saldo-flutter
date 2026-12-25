/// First-launch Welcome page offering Account Login/Sign-Up or Guest start.
library;

import 'package:flutter/material.dart';

import '../../core/theme/saldo_theme.dart';
import '../../data/state/ledger_notifier.dart';
import 'auth_screen.dart';
import 'sign_up_screen.dart';

/// Calm hardware-minimalist entry page before [AuthScreen] or Guest [OnboardingScreen].
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = SaldoScope.authOf(context);
    final isBusy = auth.state.isBusy;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: SaldoTheme.smoothScrollPhysics,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const SaldoLogoMark(size: 52),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: SaldoColors.emeraldSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'v2.0',
                          style: SaldoTheme.numericStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: SaldoColors.emeraldInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'Money clarity,\neven offline.',
                    style: textTheme.headlineMedium?.copyWith(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.3,
                      height: 1.08,
                      color: SaldoColors.obsidian,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Track daily expenses, split group bills cleanly, scan receipts with AI, and export your data anytime.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: SaldoColors.muted,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: ShapeDecoration(
                      color: SaldoColors.paper,
                      shape: SaldoTheme.squircle(
                        22,
                        const BorderSide(color: SaldoColors.hairline),
                      ),
                    ),
                    child: const Column(
                      children: [
                        _WelcomeFeatureRow(
                          icon: Icons.offline_pin_outlined,
                          title: 'Works completely offline',
                          subtitle: 'Auto-syncs to cloud whenever you connect',
                        ),
                        Divider(height: 20),
                        _WelcomeFeatureRow(
                          icon: Icons.call_split_rounded,
                          title: 'Simple friend & group splits',
                          subtitle: 'Custom settlements, optional wallet impact',
                        ),
                        Divider(height: 20),
                        _WelcomeFeatureRow(
                          icon: Icons.download_done_rounded,
                          title: 'Your data stays portable',
                          subtitle: 'Export CSV or full JSON backup anytime',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 26),
                  ElevatedButton(
                    onPressed: isBusy
                        ? null
                        : () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const AuthScreen(),
                              ),
                            );
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: SaldoColors.obsidian,
                      foregroundColor: SaldoColors.paper,
                      minimumSize: const Size(double.infinity, 52),
                      shape: const StadiumBorder(),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Log in',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: isBusy
                        ? null
                        : () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const SignUpScreen(),
                              ),
                            );
                          },
                    style: OutlinedButton.styleFrom(
                      backgroundColor: SaldoColors.paper,
                      foregroundColor: SaldoColors.obsidian,
                      side: const BorderSide(color: SaldoColors.hairline),
                      minimumSize: const Size(double.infinity, 50),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Create an account',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: isBusy ? null : () => auth.signInOffline(),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                      foregroundColor: SaldoColors.emeraldInk,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                    label: const Text(
                      'Continue as Guest',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeFeatureRow extends StatelessWidget {
  const _WelcomeFeatureRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: SaldoColors.emeraldSoft,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 19, color: SaldoColors.emeraldInk),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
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
      ],
    );
  }
}
