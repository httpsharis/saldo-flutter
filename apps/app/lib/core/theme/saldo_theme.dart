/// Tactile hardware design tokens, theme, and numeric typography for Saldo.
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format/money_format.dart';

/// Color tokens defined in `docs/DESIGN.md`.
abstract final class SaldoColors {
  static const Color stone = Color(0xFFF3F2EE);
  static const Color paper = Color(0xFFFFFFFF);
  static const Color well = Color(0xFFE8E6E0);
  static const Color track = Color(0xFFECEAE3);
  static const Color hairline = Color(0xFFDFDDD6);

  static const Color obsidian = Color(0xFF0E0F12);
  static const Color obsidianSurface = Color(0xFF1A1C21);
  static const Color obsidianEdge = Color(0xFF2B2E36);

  static const Color muted = Color(0xFF5E5D58);
  static const Color whisper = Color(0xFFA8A6A0);

  static const Color emerald = Color(0xFF00D64F);
  static const Color emeraldInk = Color(0xFF007D32);
  static const Color emeraldSoft = Color(0xFFE2FAEB);

  static const Color gold = Color(0xFFC9A24B);
  static const Color goldInk = Color(0xFF8A691E);
  static const Color goldSoft = Color(0xFFFAF2DF);

  static const Color coral = Color(0xFFF04438);
  static const Color coralInk = Color(0xFFC62828);
  static const Color coralSoft = Color(0xFFFEECEB);

  static const Color indigoSoft = Color(0xFFECEBFF);
  static const Color indigoInk = Color(0xFF3730A3);
  static const Color violetSoft = Color(0xFFF3E8FF);
  static const Color violetInk = Color(0xFF6B21A8);
  static const Color skySoft = Color(0xFFE0F2FE);
  static const Color skyInk = Color(0xFF0369A1);

  /// Jewel-toned Ivy Wallet inspired account palette.
  static const List<int> walletPalette = [
    0xFF00A859, // Emerald Cash
    0xFF4F46E5, // Indigo Bank
    0xFF7C3AED, // Violet Vault
    0xFFD97706, // Amber Savings
    0xFF0284C7, // Ocean Checking
    0xFFDB2777, // Rose Card
  ];

  static Color walletColorFor(int? colorValue, int index) {
    final hex = colorValue ?? walletPalette[index % walletPalette.length];
    return Color(hex);
  }

  /// Semantic pastel tint + crisp accessible ink per category.
  static ({Color bg, Color ink}) categoryStyle(String category) {
    final c = category.trim().toLowerCase();
    if (c.contains('coffee') || c.contains('dining') || c.contains('food')) {
      return (bg: goldSoft, ink: goldInk);
    }
    if (c.contains('grocer') || c.contains('health')) {
      return (bg: emeraldSoft, ink: emeraldInk);
    }
    if (c.contains('transport') || c.contains('uber') || c.contains('fuel')) {
      return (bg: skySoft, ink: skyInk);
    }
    if (c.contains('utilit') || c.contains('bill') || c.contains('rent')) {
      return (bg: indigoSoft, ink: indigoInk);
    }
    if (c.contains('shop') || c.contains('entertain')) {
      return (bg: violetSoft, ink: violetInk);
    }
    if (c.contains('income') || c.contains('salary')) {
      return (bg: emeraldSoft, ink: emeraldInk);
    }
    return (bg: well, ink: obsidian);
  }
}

/// Application theme builder adhering to the Warm Stone & Obsidian palette.
abstract final class SaldoTheme {
  static const List<FontFeature> tabularFeatures = [
    FontFeature.tabularFigures(),
  ];

  /// Returns an Apple-style continuous superellipse squircle shape.
  static ContinuousRectangleBorder squircle([
    double radius = 24,
    BorderSide side = BorderSide.none,
  ]) {
    return ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: side,
    );
  }

  static const ScrollPhysics smoothScrollPhysics = BouncingScrollPhysics(
    parent: AlwaysScrollableScrollPhysics(),
  );

  static const LinearGradient vaultGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF1C1E24),
      Color(0xFF101115),
      Color(0xFF08090B),
    ],
  );

  /// Returns a [TextStyle] configured with tabular numeric alignment.
  static TextStyle numericStyle({
    double fontSize = 16,
    FontWeight fontWeight = FontWeight.w600,
    Color color = SaldoColors.obsidian,
    double? letterSpacing,
    double? height,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing ?? -0.3,
      height: height,
      fontFeatures: tabularFeatures,
    );
  }

  /// Light tactile hardware theme for Saldo.
  static ThemeData light() {
    const colorScheme = ColorScheme.light(
      primary: SaldoColors.obsidian,
      onPrimary: SaldoColors.paper,
      secondary: SaldoColors.emerald,
      onSecondary: SaldoColors.obsidian,
      surface: SaldoColors.paper,
      onSurface: SaldoColors.obsidian,
      error: SaldoColors.coral,
      onError: SaldoColors.paper,
      outline: SaldoColors.hairline,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: SaldoColors.stone,
      canvasColor: SaldoColors.stone,
      dividerColor: SaldoColors.hairline,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: SaldoColors.stone,
        foregroundColor: SaldoColors.obsidian,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: SaldoColors.paper,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: const BorderSide(color: SaldoColors.hairline, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: SaldoColors.paper,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(30),
          side: const BorderSide(color: SaldoColors.hairline, width: 1),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: SaldoColors.stone,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(34)),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: SaldoColors.hairline,
        thickness: 1,
        space: 1,
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.9,
          color: SaldoColors.obsidian,
          height: 1.15,
        ),
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.7,
          color: SaldoColors.obsidian,
          height: 1.2,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
          color: SaldoColors.obsidian,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: SaldoColors.obsidian,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: SaldoColors.obsidian,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: SaldoColors.muted,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: SaldoColors.obsidian,
          fontFeatures: tabularFeatures,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: SaldoColors.muted,
          fontFeatures: tabularFeatures,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SaldoColors.obsidian,
          foregroundColor: SaldoColors.paper,
          elevation: 0,
          minimumSize: const Size(44, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: SaldoColors.paper,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: SaldoColors.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: SaldoColors.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: SaldoColors.obsidian, width: 1.2),
        ),
      ),
    );
  }
}

/// Renders a formatted currency figure on a single line with a bold whole
/// prefix and dimmed `.00` decimal suffix (e.g. `Rs 148,250` + `.00`).
class DimmedAmountText extends StatelessWidget {
  const DimmedAmountText({
    super.key,
    required this.amount,
    this.symbol = 'Rs',
    this.signed = false,
    this.style,
    this.wholeColor = SaldoColors.obsidian,
    this.decimalColor = SaldoColors.muted,
    this.alignment = Alignment.centerLeft,
  });

  final double amount;
  final String symbol;
  final bool signed;
  final TextStyle? style;
  final Color wholeColor;
  final Color decimalColor;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final parts = formatCurrencyParts(amount, symbol: symbol, signed: signed);
    final baseStyle = (style ??
            SaldoTheme.numericStyle(
              fontSize: 32,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.8,
            ))
        .copyWith(fontFeatures: SaldoTheme.tabularFeatures);

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: parts.whole,
              style: baseStyle.copyWith(color: wholeColor),
            ),
            TextSpan(
              text: parts.decimal,
              style: baseStyle.copyWith(color: decimalColor),
            ),
          ],
        ),
        maxLines: 1,
        softWrap: false,
      ),
    );
  }
}

/// Smooth animated rolling currency readout for Hero balance cards.
class AnimatedBalanceText extends StatelessWidget {
  const AnimatedBalanceText({
    super.key,
    required this.amount,
    this.symbol = 'Rs',
    this.style,
    this.wholeColor = SaldoColors.paper,
    this.decimalColor = SaldoColors.whisper,
  });

  final double amount;
  final String symbol;
  final TextStyle? style;
  final Color wholeColor;
  final Color decimalColor;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: amount),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return DimmedAmountText(
          amount: value,
          symbol: symbol,
          style: style,
          wholeColor: wholeColor,
          decimalColor: decimalColor,
        );
      },
    );
  }
}

/// Crisp physical spring-depression wrapper for primary hardware/Cash App actions.
class TactileScaleTap extends StatefulWidget {
  const TactileScaleTap({
    super.key,
    required this.onTap,
    required this.child,
    this.haptic = true,
  });

  final VoidCallback? onTap;
  final Widget child;
  final bool haptic;

  @override
  State<TactileScaleTap> createState() => _TactileScaleTapState();
}

class _TactileScaleTapState extends State<TactileScaleTap> {
  bool _pressed = false;

  void _triggerTap() {
    final cb = widget.onTap;
    if (cb == null) return;
    if (widget.haptic) {
      HapticFeedback.selectionClick();
    }
    cb();
  }

  @override
  Widget build(BuildContext context) {
    return FocusableActionDetector(
      enabled: widget.onTap != null,
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _triggerTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown:
            widget.onTap == null ? null : (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap == null ? null : _triggerTap,
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1.0,
          duration: const Duration(milliseconds: 95),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Signature Saldo° emblem matching the Android launcher icon (`S` + Emerald degree dot).
class SaldoLogoMark extends StatelessWidget {
  const SaldoLogoMark({
    super.key,
    this.size = 38,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
      decoration: ShapeDecoration(
        gradient: SaldoTheme.vaultGradient,
        shape: SaldoTheme.squircle(
          size * 0.34,
          const BorderSide(color: SaldoColors.obsidianEdge),
        ),
        shadows: [
          BoxShadow(
            color: SaldoColors.obsidian.withValues(alpha: 0.16),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            'S',
            style: TextStyle(
              color: SaldoColors.paper,
              fontSize: size * 0.56,
              fontWeight: FontWeight.w800,
              height: 1.0,
              letterSpacing: -1,
            ),
          ),
          Positioned(
            top: size * 0.17,
            right: size * 0.17,
            child: Container(
              width: size * 0.21,
              height: size * 0.21,
              decoration: BoxDecoration(
                color: SaldoColors.emerald,
                shape: BoxShape.circle,
                border: Border.all(
                  color: SaldoColors.obsidian,
                  width: size * 0.055,
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// Centers content with a clean max width on tablets and desktop viewports.
class SaldoResponsiveFrame extends StatelessWidget {
  const SaldoResponsiveFrame({
    super.key,
    required this.child,
    this.maxWidth = 640,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
