/// Dedicated account creation and 6-digit verification screen for Saldo.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/saldo_theme.dart';
import '../../data/models/ledger_models.dart';
import '../../data/state/ledger_notifier.dart';

/// Shared priority button for Google OAuth sign-in / sign-up.
class GoogleContinueButton extends StatelessWidget {
  const GoogleContinueButton({
    super.key,
    required this.onPressed,
    this.isLastUsed = false,
    this.isBusy = false,
  });

  final VoidCallback? onPressed;
  final bool isLastUsed;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: isLastUsed
          ? 'Continue with Google, last used sign-in method'
          : 'Continue with Google',
      child: OutlinedButton(
        onPressed: isBusy ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: SaldoColors.paper,
          foregroundColor: SaldoColors.obsidian,
          disabledBackgroundColor: SaldoColors.well,
          side: const BorderSide(color: SaldoColors.hairline),
          minimumSize: const Size(double.infinity, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: SaldoTheme.squircle(28),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CustomPaint(painter: _GoogleLogoPainter()),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'Continue with Google',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: SaldoColors.obsidian,
                ),
              ),
            ),
            if (isLastUsed) ...[
              const SizedBox(width: 8),
              const LastUsedBadge(),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compact pill badge marking the user's most recent authentication method.
class LastUsedBadge extends StatelessWidget {
  const LastUsedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: SaldoColors.emeraldSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'Last used',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: SaldoColors.emeraldInk,
        ),
      ),
    );
  }
}

/// Accessible inline error/info banner with `liveRegion: true`.
class AuthStatusBanner extends StatelessWidget {
  const AuthStatusBanner({
    super.key,
    required this.message,
    this.isError = true,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isError ? SaldoColors.coralSoft : SaldoColors.emeraldSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: (isError ? SaldoColors.coral : SaldoColors.emerald)
                .withValues(alpha: 0.35),
          ),
        ),
        child: Text(
          message,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isError ? SaldoColors.coralInk : SaldoColors.emeraldInk,
          ),
        ),
      ),
    );
  }
}

/// Dedicated Sign-Up page reached from [AuthScreen].
class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();

  bool _obscurePassword = true;
  bool _poppedOnSignIn = false;
  String? _localError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = SaldoScope.authOf(context);
    if (auth.state.signedIn && !_poppedOnSignIn) {
      _poppedOnSignIn = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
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

  Future<void> _handleSignUp(AuthController auth) async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (name.isEmpty) {
      setState(() => _localError = 'Enter your full name to create an account.');
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _localError = 'Enter a valid email address.');
      return;
    }
    if (password.length < 6) {
      setState(() => _localError = 'Password must be at least 6 characters.');
      return;
    }

    setState(() => _localError = null);
    final ok = await auth.signUp(
      name: name,
      email: email,
      password: password,
    );
    if (ok && mounted && auth.state.signedIn) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _handleVerifyCode(AuthController auth, String email) async {
    final code = _codeController.text.trim();
    if (code.length < 6) {
      setState(() => _localError = 'Enter the 6-digit code sent to $email.');
      return;
    }

    setState(() => _localError = null);
    final ok = await auth.verifyEmailCode(email, code);
    if (ok && mounted && auth.state.signedIn) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = SaldoScope.authOf(context);
    final state = auth.state;
    final textTheme = Theme.of(context).textTheme;
    final pendingEmail = state.pendingVerificationEmail;
    final errorText = _localError ?? state.errorMessage;

    return Scaffold(
      backgroundColor: SaldoColors.stone,
      appBar: AppBar(
        title: const Text('Create account'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: SaldoTheme.smoothScrollPhysics,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Start your private ledger with zero clutter.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: SaldoColors.muted,
                    ),
                  ),
                  const SizedBox(height: 16),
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
                          'or use email',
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
                  if (pendingEmail != null) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: SaldoColors.paper,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: SaldoColors.hairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Verify your email',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Enter the 6-digit code sent to $pendingEmail',
                            style: textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _codeController,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.done,
                            maxLength: 6,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            onChanged: (_) => _clearErrors(auth),
                            onSubmitted: (_) =>
                                _handleVerifyCode(auth, pendingEmail),
                            style: SaldoTheme.numericStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 4,
                            ),
                            decoration: const InputDecoration(
                              counterText: '',
                              hintText: '6-digit code',
                              hintStyle: TextStyle(
                                color: SaldoColors.muted,
                                letterSpacing: 0,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: state.isBusy
                                ? null
                                : () => _handleVerifyCode(auth, pendingEmail),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: SaldoColors.obsidian,
                              foregroundColor: SaldoColors.paper,
                              minimumSize: const Size(double.infinity, 48),
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              state.isBusy ? 'Verifying...' : 'Verify Code',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed: state.isBusy
                                ? null
                                : () => auth.clearMessages(
                                      clearPendingVerification: true,
                                    ),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(44, 44),
                              foregroundColor: SaldoColors.muted,
                            ),
                            child: const Text('Use a different email'),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    const Text(
                      'Full name',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: SaldoColors.obsidian,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.name],
                      onChanged: (_) => _clearErrors(auth),
                      decoration: const InputDecoration(
                        hintText: 'Your full name',
                        hintStyle: TextStyle(color: SaldoColors.muted),
                      ),
                    ),
                    const SizedBox(height: 12),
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
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      onChanged: (_) => _clearErrors(auth),
                      decoration: const InputDecoration(
                        hintText: 'you@example.com',
                        hintStyle: TextStyle(color: SaldoColors.muted),
                      ),
                    ),
                    const SizedBox(height: 12),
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
                      autofillHints: const [AutofillHints.newPassword],
                      onChanged: (_) => _clearErrors(auth),
                      onSubmitted: (_) => _handleSignUp(auth),
                      decoration: InputDecoration(
                        hintText: 'Min 6 characters',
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
                            setState(() => _obscurePassword = !_obscurePassword);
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
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: state.isBusy ? null : () => _handleSignUp(auth),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SaldoColors.obsidian,
                        foregroundColor: SaldoColors.paper,
                        minimumSize: const Size(double.infinity, 48),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        state.isBusy ? 'Creating account...' : 'Create Account',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  if (errorText != null) ...[
                    const SizedBox(height: 12),
                    AuthStatusBanner(message: errorText, isError: true),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: () async {
                        await auth.signInOffline();
                        if (!context.mounted) return;
                        Navigator.of(context).popUntil((route) => route.isFirst);
                      },
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        foregroundColor: SaldoColors.emeraldInk,
                      ),
                      child: const Text(
                        'Continue as Guest offline instead',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ] else if (state.infoMessage != null) ...[
                    const SizedBox(height: 12),
                    AuthStatusBanner(
                      message: state.infoMessage!,
                      isError: false,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp multi-color Google `G` emblem painted without external SVG dependencies.
class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = size.width * 0.2;
    final rect = Rect.fromLTWH(
      strokeWidth / 2,
      strokeWidth / 2,
      size.width - strokeWidth,
      size.height - strokeWidth,
    );

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    // Red top-left arc
    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -2.55, 1.85, false, paint);

    // Yellow left-bottom arc
    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 2.35, 1.38, false, paint);

    // Green bottom-right arc
    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 0.72, 1.63, false, paint);

    // Blue right arc
    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.15, 0.92, false, paint);

    // Blue horizontal crossbar
    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.square;
    final centerY = size.height / 2;
    canvas.drawLine(
      Offset(size.width * 0.52, centerY),
      Offset(size.width - strokeWidth * 0.5, centerY),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
