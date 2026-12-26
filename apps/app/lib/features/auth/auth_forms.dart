/// Cohesive v3 email sign-in, account creation, and email-link screen.
library;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../state/app_scope.dart';

/// Clean Login & Sign Up screen wired strictly to [AppScope.authOf].
class AuthFormsScreen extends StatefulWidget {
  const AuthFormsScreen({super.key, this.initialSignUp = false});
  final bool initialSignUp;

  @override
  State<AuthFormsScreen> createState() => _AuthFormsScreenState();
}

class _AuthFormsScreenState extends State<AuthFormsScreen> {
  static final _emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  late bool _isSignUp = widget.initialSignUp;
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _hideRemoteBanners = false;
  String? _validationError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  bool _isValidEmail(String raw) => _emailRe.hasMatch(raw.trim());

  Future<void> _submit() async {
    final auth = AppScope.authOf(context);
    if (auth.state.isBusy) return;
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (!_isValidEmail(email)) {
      setState(() { _validationError = 'Enter a valid email address.'; _hideRemoteBanners = true; });
      return;
    }
    if (password.length < 6) {
      setState(() { _validationError = 'Password must be at least 6 characters.'; _hideRemoteBanners = true; });
      return;
    }
    setState(() { _validationError = null; _hideRemoteBanners = false; });

    if (_isSignUp) {
      await auth.signUpWithEmail(
        email: email,
        password: password,
        displayName: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
      );
    } else {
      await auth.signInWithEmail(email, password);
    }
  }

  Future<void> _sendEmailLink() async {
    final auth = AppScope.authOf(context);
    if (auth.state.isBusy) return;
    final email = _emailCtrl.text.trim();
    if (!_isValidEmail(email)) {
      setState(() { _validationError = 'Enter your email address to receive a sign-in link.'; _hideRemoteBanners = true; });
      return;
    }
    setState(() { _validationError = null; _hideRemoteBanners = false; });
    await auth.sendEmailSignInLink(email);
  }

  Future<void> _signInWithGoogle() async {
    final auth = AppScope.authOf(context);
    if (auth.state.isBusy) return;
    setState(() { _validationError = null; _hideRemoteBanners = false; });
    await auth.signInWithGoogle();
  }

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.authOf(context);
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: SaldoColors.canvas,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: canPop
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        title: Text(_isSignUp ? 'Create account' : 'Sign in'),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: auth,
          builder: (context, _) {
            final st = auth.state;
            final busy = st.isBusy;
            final errorText = _validationError ?? (_hideRemoteBanners ? null : st.errorMessage);
            final infoText = (_validationError == null && !_hideRemoteBanners) ? st.infoMessage : null;

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SaldoSlidingTabs(
                        labels: const ['Sign in', 'Create account'],
                        selectedIndex: _isSignUp ? 1 : 0,
                        enabled: !busy,
                        onChanged: (idx) => setState(() {
                          _isSignUp = idx == 1;
                          _validationError = null;
                          _hideRemoteBanners = true;
                        }),
                      ),
                      const SizedBox(height: 20),
                      SaldoCard(
                        child: AutofillGroup(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_isSignUp) ...[
                                TextField(
                                  controller: _nameCtrl,
                                  enabled: !busy,
                                  autofillHints: const [AutofillHints.name],
                                  textCapitalization: TextCapitalization.words,
                                  textInputAction: TextInputAction.next,
                                  decoration: const InputDecoration(labelText: 'Your name', hintText: 'Optional'),
                                ),
                                const SizedBox(height: 12),
                              ],
                              TextField(
                                controller: _emailCtrl,
                                enabled: !busy,
                                autofillHints: const [AutofillHints.email],
                                keyboardType: TextInputType.emailAddress,
                                autocorrect: false,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(labelText: 'Email', hintText: 'you@example.com'),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _passwordCtrl,
                                enabled: !busy,
                                autofillHints: [_isSignUp ? AutofillHints.newPassword : AutofillHints.password],
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _submit(),
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  hintText: 'At least 6 characters',
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                                    icon: Icon(
                                      _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                      color: SaldoColors.inkMuted,
                                      size: 20,
                                    ),
                                    onPressed: busy ? null : () => setState(() => _obscurePassword = !_obscurePassword),
                                  ),
                                ),
                              ),
                              if (errorText != null) ...[const SizedBox(height: 14), _InlineMessage(text: errorText, isError: true)],
                              if (infoText != null) ...[const SizedBox(height: 14), _InlineMessage(text: infoText, isError: false)],
                              const SizedBox(height: 18),
                              if (busy)
                                const SaldoSkeleton(height: 52, radius: 999)
                              else
                                FilledButton(onPressed: _submit, child: Text(_isSignUp ? 'Create account' : 'Sign in')),
                              if (!_isSignUp) ...[
                                const SizedBox(height: 8),
                                Center(
                                  child: TextButton(
                                    onPressed: busy ? null : _sendEmailLink,
                                    child: const Text('Send sign-in link'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Row(children: [
                        Expanded(child: Divider()),
                        Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: TextStyle(fontSize: 13, color: SaldoColors.inkMuted))),
                        Expanded(child: Divider()),
                      ]),
                      const SizedBox(height: 18),
                      OutlinedButton.icon(
                        onPressed: busy ? null : _signInWithGoogle,
                        icon: const Icon(Icons.g_mobiledata_rounded, size: 24),
                        label: const Text('Continue with Google'),
                      ),
                    ],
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

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({required this.text, required this.isError});
  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final bg = isError ? SaldoColors.terracottaSoft : SaldoColors.emeraldSoft;
    final fg = isError ? SaldoColors.terracotta : SaldoColors.emerald;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg)),
    );
  }
}
