/// Compact, minimal authentication screen for Saldo.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';
import 'sign_up_screen.dart';

/// Compact login screen prioritizing Google OAuth, Password, Magic Link, and Demo.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();

  bool _useMagicLink = false;
  bool _methodInitialized = false;
  bool _obscurePassword = true;
  String? _localError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = SaldoScope.authOf(context);
    if (!_methodInitialized && auth.state.lastUsedMethod != null) {
      _useMagicLink = auth.state.lastUsedMethod == AuthMethod.magicLink;
      _methodInitialized = true;
    }
    if (auth.state.pendingVerificationEmail != null && !_useMagicLink) {
      _useMagicLink = true;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _clearErrors(AuthController auth) {
    if (_localError != null) {
      setState(() => _localError = null);
    }
    if (auth.state.errorMessage != null || auth.state.infoMessage != null) {
      auth.clearMessages();
    }
  }

  Future<void> _handlePasswordSignIn(AuthController auth) async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || !email.contains('@') || password.isEmpty) {
      setState(() {
        _localError = 'Enter a valid email address and password.';
      });
      return;
    }

    setState(() => _localError = null);
    await auth.signInWithPassword(email, password);
  }

  Future<void> _handleSendMagicLink(AuthController auth) async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _localError = 'Enter a valid email address.');
      return;
    }

    setState(() => _localError = null);
    await auth.sendMagicLink(email);
  }

  Future<void> _handleVerifyCode(AuthController auth, String email) async {
    final code = _codeController.text.trim();
    if (code.length < 6) {
      setState(() {
        _localError = 'Enter the 6-digit verification code from your email.';
      });
      return;
    }

    setState(() => _localError = null);
    await auth.verifyEmailCode(email, code);
  }

  @override
  Widget build(BuildContext context) {
    final auth = SaldoScope.authOf(context);
    final state = auth.state;
    final textTheme = Theme.of(context).textTheme;
    final errorText = _localError ?? state.errorMessage;
    final pendingEmail = state.pendingVerificationEmail;

    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      appBar: canPop ? AppBar(backgroundColor: SaldoColors.stone) : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: SaldoTheme.smoothScrollPhysics,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            const SaldoLogoMark(size: 40),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Saldo°',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.titleLarge?.copyWith(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.7,
                                    ),
                                  ),
                                  const Text(
                                    'Money, without the noise',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: SaldoColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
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
                  const SizedBox(height: 24),
                  Text(
                    'Sign in',
                    style: textTheme.headlineMedium?.copyWith(
                      fontSize: 26,
                      letterSpacing: -0.7,
                    ),
                  ),
                  const SizedBox(height: 14),
                  GoogleContinueButton(
                    isBusy: state.isBusy,
                    isLastUsed: state.lastUsedMethod == AuthMethod.google,
                    onPressed: () {
                      _clearErrors(auth);
                      auth.signInWithGoogle();
                    },
                  ),
                  const SizedBox(height: 16),
                  const Row(
                    children: [
                      Expanded(child: Divider(color: SaldoColors.hairline)),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'or with email',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: SaldoColors.muted,
                          ),
                        ),
                      ),
                      Expanded(child: Divider(color: SaldoColors.hairline)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Email address',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: SaldoColors.obsidian,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: _useMagicLink
                        ? TextInputAction.done
                        : TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    onChanged: (_) => _clearErrors(auth),
                    onSubmitted: _useMagicLink
                        ? (_) => _handleSendMagicLink(auth)
                        : null,
                    decoration: const InputDecoration(
                      hintText: 'you@example.com',
                      hintStyle: TextStyle(color: SaldoColors.muted),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _AuthMethodToggle(
                    useMagicLink: _useMagicLink,
                    lastUsedMethod: state.lastUsedMethod,
                    onSelect: (magic) {
                      setState(() {
                        _useMagicLink = magic;
                        _localError = null;
                      });
                      auth.clearMessages();
                    },
                  ),
                  const SizedBox(height: 12),
                  if (!_useMagicLink) ...[
                    const Text(
                      'Password',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: SaldoColors.obsidian,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onChanged: (_) => _clearErrors(auth),
                      onSubmitted: (_) => _handlePasswordSignIn(auth),
                      decoration: InputDecoration(
                        hintText: 'Enter your password',
                        hintStyle: const TextStyle(color: SaldoColors.muted),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword
                              ? 'Show password'
                              : 'Hide password',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          onPressed: () {
                            setState(
                              () => _obscurePassword = !_obscurePassword,
                            );
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: SaldoColors.muted,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton(
                      onPressed: state.isBusy
                          ? null
                          : () => _handlePasswordSignIn(auth),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SaldoColors.obsidian,
                        foregroundColor: SaldoColors.paper,
                        minimumSize: const Size(double.infinity, 48),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        state.isBusy ? 'Signing in...' : 'Sign In',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ] else ...[
                    ElevatedButton(
                      onPressed: state.isBusy
                          ? null
                          : () => _handleSendMagicLink(auth),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SaldoColors.obsidian,
                        foregroundColor: SaldoColors.paper,
                        minimumSize: const Size(double.infinity, 48),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        state.isBusy
                            ? 'Sending...'
                            : 'Send Login Link / Code',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (pendingEmail != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: SaldoColors.paper,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: SaldoColors.hairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Code sent to $pendingEmail',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: SaldoColors.muted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _codeController,
                                    keyboardType: TextInputType.number,
                                    maxLength: 6,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    onChanged: (_) => _clearErrors(auth),
                                    onSubmitted: (_) =>
                                        _handleVerifyCode(auth, pendingEmail),
                                    style: SaldoTheme.numericStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 3,
                                    ),
                                    decoration: const InputDecoration(
                                      counterText: '',
                                      isDense: true,
                                      hintText: '6-digit code',
                                      hintStyle: TextStyle(
                                        color: SaldoColors.muted,
                                        letterSpacing: 0,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton(
                                  onPressed: state.isBusy
                                      ? null
                                      : () =>
                                          _handleVerifyCode(auth, pendingEmail),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: SaldoColors.emerald,
                                    foregroundColor: SaldoColors.obsidian,
                                    minimumSize: const Size(96, 48),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    shape: const StadiumBorder(),
                                  ),
                                  child: const Text(
                                    'Verify Code',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                  if (errorText != null) ...[
                    const SizedBox(height: 12),
                    AuthStatusBanner(message: errorText, isError: true),
                  ] else if (state.infoMessage != null) ...[
                    const SizedBox(height: 12),
                    AuthStatusBanner(
                      message: state.infoMessage!,
                      isError: false,
                    ),
                  ],
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'New to Saldo?',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: SaldoColors.muted,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          auth.clearMessages(clearPendingVerification: true);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const SignUpScreen(),
                            ),
                          );
                        },
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          foregroundColor: SaldoColors.obsidian,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text(
                          'Create an account',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.underline,
                          ),
                        ),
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
  }
}

class _AuthMethodToggle extends StatelessWidget {
  const _AuthMethodToggle({
    required this.useMagicLink,
    required this.lastUsedMethod,
    required this.onSelect,
  });

  final bool useMagicLink;
  final AuthMethod? lastUsedMethod;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: SaldoColors.well,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          Expanded(
            child: _MethodSegment(
              label: 'Password',
              selected: !useMagicLink,
              isLastUsed: lastUsedMethod == AuthMethod.password,
              onTap: () => onSelect(false),
            ),
          ),
          Expanded(
            child: _MethodSegment(
              label: 'Magic Link',
              selected: useMagicLink,
              isLastUsed: lastUsedMethod == AuthMethod.magicLink,
              onTap: () => onSelect(true),
            ),
          ),
        ],
      ),
    );
  }
}

class _MethodSegment extends StatelessWidget {
  const _MethodSegment({
    required this.label,
    required this.selected,
    required this.isLastUsed,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isLastUsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: isLastUsed ? '$label, last used' : label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? SaldoColors.obsidian : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected ? SaldoColors.paper : SaldoColors.muted,
                  ),
                ),
              ),
              if (isLastUsed) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? SaldoColors.obsidianSurface
                        : SaldoColors.emeraldSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: selected
                              ? SaldoColors.emerald
                              : SaldoColors.emeraldInk,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Last used',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? SaldoColors.paper
                              : SaldoColors.emeraldInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
