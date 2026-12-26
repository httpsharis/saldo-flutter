/// Minimal, calm Fold-inspired welcome screen for Saldo° v3.
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../state/app_scope.dart';
import 'auth_forms.dart';

/// Entry screen offering Google-first sign-in, email auth, and offline Guest mode.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _enteringGuest = false;

  void _openAuth(BuildContext context, {required bool signUp}) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => AuthFormsScreen(initialSignUp: signUp)));

  Future<void> _signInWithGoogle() async {
    final auth = AppScope.authOf(context);
    if (auth.state.isBusy || _enteringGuest) return;
    await auth.signInWithGoogle();
  }

  Future<void> _continueAsGuest() async {
    final auth = AppScope.authOf(context);
    if (auth.state.isBusy || _enteringGuest) return;
    setState(() => _enteringGuest = true);
    try {
      await auth.continueAsGuest();
    } finally {
      if (mounted) setState(() => _enteringGuest = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.authOf(context);
    return Scaffold(
      backgroundColor: SaldoColors.canvas,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: auth,
          builder: (context, _) {
            final st = auth.state;
            final busy = st.isBusy || _enteringGuest;
            final lastGoogle = st.lastAuthMethod == 'google';
            final lastEmail = st.lastAuthMethod == 'email' || st.lastAuthMethod == 'emailLink';

            return LayoutBuilder(
              builder: (context, c) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: (c.maxHeight - 36).clamp(0.0, double.infinity)),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SaldoWordmark(fontSize: 30),
                                const SizedBox(height: 14),
                                Text('Money clarity, without the noise.', style: Theme.of(context).textTheme.displaySmall),
                                const SizedBox(height: 10),
                                Text(
                                  'Track everyday wallets, split tabs with friends, and stay ahead of every month.',
                                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: SaldoColors.inkMuted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 24),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (st.errorMessage != null) ...[_StatusBanner(message: st.errorMessage!, isError: true), const SizedBox(height: 12)],
                              if (st.infoMessage != null) ...[_StatusBanner(message: st.infoMessage!, isError: false), const SizedBox(height: 12)],
                              if (busy) ...[
                                const SaldoSkeleton(height: 52, radius: 999),
                                const SizedBox(height: 12),
                                const SaldoSkeleton(height: 52, radius: 999),
                              ] else ...[
                                SaldoPressable(
                                  onTap: _signInWithGoogle,
                                  child: Container(
                                    height: 54,
                                    padding: const EdgeInsets.symmetric(horizontal: 20),
                                    decoration: BoxDecoration(
                                      color: SaldoColors.emerald, borderRadius: BorderRadius.circular(999),
                                      boxShadow: const [BoxShadow(color: SaldoColors.shadow, blurRadius: 16, offset: Offset(0, 6))],
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        const Icon(Icons.g_mobiledata_rounded, color: SaldoColors.surface, size: 26),
                                        const SizedBox(width: 6),
                                        const Flexible(
                                          child: Text(
                                            'Continue with Google', maxLines: 1, overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: SaldoColors.surface, fontSize: 15, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                        if (lastGoogle) ...[const SizedBox(width: 8), const _LastUsedPill(inverted: true)],
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: () => _openAuth(context, signUp: false),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Flexible(child: Text('Sign in with email', maxLines: 1, overflow: TextOverflow.ellipsis)),
                                      if (lastEmail) ...[const SizedBox(width: 8), const _LastUsedPill(inverted: false)],
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                FilledButton(
                                  style: FilledButton.styleFrom(backgroundColor: SaldoColors.surfaceMuted, foregroundColor: SaldoColors.ink),
                                  onPressed: () => _openAuth(context, signUp: true),
                                  child: const Text('Create account'),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Center(
                                child: TextButton(
                                  onPressed: busy ? null : _continueAsGuest,
                                  child: const Text('Continue as Guest'),
                                ),
                              ),
                              const Text(
                                'Offline mode keeps your data on this device until you sign in.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: SaldoColors.inkMuted),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LastUsedPill extends StatelessWidget {
  const _LastUsedPill({required this.inverted});
  final bool inverted;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: inverted ? SaldoColors.surface : SaldoColors.emeraldSoft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: const Text(
          'Last used',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: SaldoColors.emerald),
        ),
      );
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.message, required this.isError});
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final bg = isError ? SaldoColors.terracottaSoft : SaldoColors.emeraldSoft;
    final fg = isError ? SaldoColors.terracotta : SaldoColors.emerald;
    return Semantics(
      container: true, liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg))),
        ]),
      ),
    );
  }
}
