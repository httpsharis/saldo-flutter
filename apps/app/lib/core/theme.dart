/// Fold Money × Saldo° design tokens, Apple-grade motion, and UI primitives.
library;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Semantic editorial color tokens (zero blue, zero purple, zero pure black).
abstract final class SaldoColors {
  static const canvas = Color(0xFFF7F7F4), surface = Color(0xFFFFFFFF), surfaceMuted = Color(0xFFEFEFE9);
  static const ink = Color(0xFF111312), inkMuted = Color(0xFF5C645E), inkWhisper = Color(0xFF636B65), hairline = Color(0xFFE7E7E2);
  static const emerald = Color(0xFF137336), emeraldBright = Color(0xFF16A34A), emeraldSoft = Color(0xFFE8F3EC);
  static const terracotta = Color(0xFFB53B0A), terracottaSoft = Color(0xFFFCECE6);
  static const amber = Color(0xFFB45309), amberSoft = Color(0xFFFEF3C7), shadow = Color(0x0A111312);
}

/// Shared motion durations and curve tuned for calm tactile responsiveness.
abstract final class SaldoMotion {
  static const fast = Duration(milliseconds: 160), normal = Duration(milliseconds: 260), slow = Duration(milliseconds: 380);
  static const Curve curve = Curves.easeOutCubic;
}

/// Cross-platform bouncing scroll physics for fluid Apple-like scrolling.
class BouncingScrollBehavior extends MaterialScrollBehavior {
  const BouncingScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

/// Typography helper enforcing tabular figures on every numeric value.
abstract final class SaldoText {
  static TextStyle numeral(TextStyle base) =>
      base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

/// Root Material 3 light theme styled to the Fold × Saldo° editorial system.
abstract final class SaldoV3Theme {
  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: SaldoColors.emerald, onPrimary: SaldoColors.surface,
      primaryContainer: SaldoColors.emeraldSoft, onPrimaryContainer: SaldoColors.emerald,
      secondary: SaldoColors.ink, onSecondary: SaldoColors.surface,
      secondaryContainer: SaldoColors.surfaceMuted, onSecondaryContainer: SaldoColors.ink,
      surface: SaldoColors.surface, onSurface: SaldoColors.ink,
      onSurfaceVariant: SaldoColors.inkMuted, outline: SaldoColors.hairline,
      outlineVariant: SaldoColors.hairline, error: SaldoColors.terracotta,
      onError: SaldoColors.surface, errorContainer: SaldoColors.terracottaSoft,
      onErrorContainer: SaldoColors.terracotta, surfaceContainerLowest: SaldoColors.surface,
      surfaceContainerLow: SaldoColors.canvas, surfaceContainer: SaldoColors.surfaceMuted,
      surfaceContainerHigh: SaldoColors.surfaceMuted, surfaceContainerHighest: SaldoColors.hairline,
    );
    final stadium = RoundedRectangleBorder(borderRadius: BorderRadius.circular(999));
    final inputBorder = OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none);
    return ThemeData(
      useMaterial3: true, colorScheme: scheme, scaffoldBackgroundColor: SaldoColors.canvas, canvasColor: SaldoColors.canvas,
      splashFactory: NoSplash.splashFactory, highlightColor: Colors.transparent,
      pageTransitionsTheme: PageTransitionsTheme(builders: {for (final p in TargetPlatform.values) p: const CupertinoPageTransitionsBuilder()}),
      appBarTheme: const AppBarTheme(
        backgroundColor: SaldoColors.canvas, foregroundColor: SaldoColors.ink, elevation: 0, scrolledUnderElevation: 0, centerTitle: false,
        titleTextStyle: TextStyle(color: SaldoColors.ink, fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.3),
      ),
      textTheme: const TextTheme(
        displaySmall: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -1.1, height: 1.1, color: SaldoColors.ink),
        headlineMedium: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.7, height: 1.18, color: SaldoColors.ink),
        headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.5, height: 1.22, color: SaldoColors.ink),
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.3, color: SaldoColors.ink),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: SaldoColors.ink),
        bodyLarge: TextStyle(fontSize: 15, height: 1.45, color: SaldoColors.ink),
        bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: SaldoColors.inkMuted),
        labelLarge: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.1, color: SaldoColors.ink),
        labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.1, color: SaldoColors.inkMuted),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        backgroundColor: SaldoColors.emerald, foregroundColor: SaldoColors.surface,
        disabledBackgroundColor: SaldoColors.surfaceMuted, disabledForegroundColor: SaldoColors.inkWhisper,
        minimumSize: const Size(48, 52), padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: stadium, elevation: 0, textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.1),
      )),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        backgroundColor: SaldoColors.surface, foregroundColor: SaldoColors.ink, side: const BorderSide(color: SaldoColors.hairline),
        minimumSize: const Size(48, 52), padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: stadium, textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.1),
      )),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(
        foregroundColor: SaldoColors.inkMuted, minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: stadium, textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      )),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: SaldoColors.surfaceMuted, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        hintStyle: const TextStyle(color: SaldoColors.inkWhisper, fontSize: 15), labelStyle: const TextStyle(color: SaldoColors.inkMuted, fontSize: 14),
        border: inputBorder, enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(borderSide: const BorderSide(color: SaldoColors.emerald, width: 1.4)),
        errorBorder: inputBorder.copyWith(borderSide: const BorderSide(color: SaldoColors.terracotta, width: 1.2)),
        focusedErrorBorder: inputBorder.copyWith(borderSide: const BorderSide(color: SaldoColors.terracotta, width: 1.4)),
      ),
      dividerTheme: const DividerThemeData(color: SaldoColors.hairline, thickness: 1, space: 1),
    );
  }
}

/// Crisp editorial Saldo° wordmark with Forest Emerald degree mark.
class SaldoWordmark extends StatelessWidget {
  const SaldoWordmark({super.key, this.fontSize = 26});
  final double fontSize;
  @override
  Widget build(BuildContext context) => Text.rich(TextSpan(
        text: 'Saldo', style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700, letterSpacing: -0.9, color: SaldoColors.ink),
        children: const [TextSpan(text: '°', style: TextStyle(color: SaldoColors.emerald))],
      ));
}

/// Borderless pure-white floating card with soft whisper diffusion shadow.
class SaldoCard extends StatelessWidget {
  const SaldoCard({
    super.key, required this.child, this.padding = const EdgeInsets.all(20),
    this.color = SaldoColors.surface, this.radius = 24, this.onTap, this.semanticLabel,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final double radius;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius), boxShadow: const [BoxShadow(color: SaldoColors.shadow, blurRadius: 24, offset: Offset(0, 8))]),
      child: child,
    );
    return onTap == null ? box : SaldoPressable(onTap: onTap, semanticLabel: semanticLabel, child: box);
  }
}

/// Tactile press wrapper with 0.97 scale compression, keyboard/focus support, and 44x44 floor.
class SaldoPressable extends StatefulWidget {
  const SaldoPressable({
    super.key, required this.child, this.onTap, this.minTouchTarget = true,
    this.semanticLabel, this.selected, this.excludeSemantics = false,
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool minTouchTarget, excludeSemantics;
  final String? semanticLabel;
  final bool? selected;
  @override
  State<SaldoPressable> createState() => _SaldoPressableState();
}

class _SaldoPressableState extends State<SaldoPressable> {
  bool _pressed = false, _focused = false;

  @override
  void didUpdateWidget(covariant SaldoPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null && _pressed) _pressed = false;
  }

  void _setPressed(bool v) { if (_pressed != v && mounted) setState(() => _pressed = v); }
  void _setFocused(bool v) { if (_focused != v && mounted) setState(() => _focused = v); }
  void _activate() { if (widget.onTap == null) return; HapticFeedback.selectionClick(); widget.onTap!(); }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Widget inner = AnimatedScale(scale: _pressed ? 0.97 : 1.0, duration: SaldoMotion.fast, curve: SaldoMotion.curve, child: widget.child);
    if (_focused && enabled) {
      inner = DecoratedBox(position: DecorationPosition.foreground, decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: SaldoColors.ink, width: 2)), child: inner);
    }
    if (widget.minTouchTarget) inner = ConstrainedBox(constraints: const BoxConstraints(minWidth: 44, minHeight: 44), child: inner);
    return FocusableActionDetector(
      enabled: enabled, mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic, onShowFocusHighlight: _setFocused,
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) { _activate(); return null; }),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: (_) { _activate(); return null; }),
      },
      child: Semantics(
        button: true, enabled: enabled, selected: widget.selected, label: widget.semanticLabel,
        excludeSemantics: widget.excludeSemantics, onTap: (enabled && widget.excludeSemantics) ? _activate : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => _setPressed(true) : null, onTapCancel: enabled ? () => _setPressed(false) : null,
          onTapUp: enabled ? (_) => _setPressed(false) : null, onTap: enabled ? _activate : null,
          child: inner,
        ),
      ),
    );
  }
}

/// Smooth Apple-style animated sliding pill selector over a warm stone track.
class SaldoSlidingTabs extends StatelessWidget {
  const SaldoSlidingTabs({
    super.key, required this.labels, required this.selectedIndex, required this.onChanged, this.enabled = true,
  });
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final n = labels.length;
    final alignX = n <= 1 ? 0.0 : -1.0 + (2.0 * selectedIndex / (n - 1));
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(999)),
      child: LayoutBuilder(
        builder: (_, c) => Stack(children: [
          Positioned.fill(
            child: AnimatedAlign(
              alignment: Alignment(alignX, 0), duration: SaldoMotion.normal, curve: SaldoMotion.curve,
              child: Container(
                width: c.maxWidth / (n == 0 ? 1 : n),
                decoration: BoxDecoration(color: SaldoColors.surface, borderRadius: BorderRadius.circular(999), boxShadow: const [BoxShadow(color: SaldoColors.shadow, blurRadius: 10, offset: Offset(0, 2))]),
              ),
            ),
          ),
          Row(children: [
            for (var i = 0; i < n; i++)
              Expanded(
                child: SaldoPressable(
                  selected: i == selectedIndex, onTap: enabled ? () => onChanged(i) : null,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      child: Text(
                        labels[i], maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: i == selectedIndex ? FontWeight.w600 : FontWeight.w500, color: i == selectedIndex ? SaldoColors.ink : SaldoColors.inkMuted),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Warm alabaster-stone shimmer placeholder replacing bare progress spinners.
class SaldoSkeleton extends StatefulWidget {
  const SaldoSkeleton({super.key, this.width = double.infinity, this.height = 16, this.radius = 12, this.semanticLabel = 'Loading'});
  final double width, height, radius;
  final String? semanticLabel;
  @override
  State<SaldoSkeleton> createState() => _SaldoSkeletonState();
}

class _SaldoSkeletonState extends State<SaldoSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) { _ctrl..stop()..value = 0.5; }
    else if (!_ctrl.isAnimating) { _ctrl.repeat(reverse: true); }
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.semanticLabel, liveRegion: widget.semanticLabel != null, excludeSemantics: true,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, _) => Opacity(
            opacity: 0.45 + (_ctrl.value * 0.45),
            child: Container(width: widget.width, height: widget.height, decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(widget.radius))),
          ),
        ),
      );
}

/// Calm editorial empty state with soft icon badge and optional action CTA.
class SaldoEmptyState extends StatelessWidget {
  const SaldoEmptyState({super.key, required this.icon, required this.title, required this.subtitle, this.actionLabel, this.onAction});
  final IconData icon;
  final String title, subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 56, height: 56, decoration: const BoxDecoration(color: SaldoColors.surfaceMuted, shape: BoxShape.circle), child: Icon(icon, color: SaldoColors.inkMuted, size: 26)),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(subtitle, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
          if (actionLabel != null && onAction != null) ...[const SizedBox(height: 18), FilledButton(onPressed: onAction, child: Text(actionLabel!))],
        ]),
      );
}

/// Displays a rounded Fold-styled modal bottom sheet with warm drag handle.
Future<T?> showSaldoSheet<T>({required BuildContext context, required WidgetBuilder builder, String? title}) =>
    showModalBottomSheet<T>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: Colors.transparent, barrierColor: const Color(0x52111312),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: Container(
          decoration: const BoxDecoration(color: SaldoColors.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          child: SafeArea(top: false, child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: SaldoColors.hairline, borderRadius: BorderRadius.circular(999)))),
              if (title != null) ...[const SizedBox(height: 16), Text(title, style: Theme.of(ctx).textTheme.titleLarge)],
              const SizedBox(height: 16),
              builder(ctx),
            ]),
          )),
        ),
      ),
    );
