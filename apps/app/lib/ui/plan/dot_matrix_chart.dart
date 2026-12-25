/// 7-column LED dot-matrix spend velocity visualization for Saldo.
library;

import 'package:flutter/material.dart';

import '../../core/format/money_format.dart';
import '../../core/theme/saldo_theme.dart';

/// Displays a 7-column vertical LED dot-matrix bar chart with a floating
/// Obsidian badge highlighting the peak day.
class DotMatrixChart extends StatelessWidget {
  const DotMatrixChart({
    super.key,
    required this.values,
    this.labels = const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    this.symbol = 'Rs',
  });

  final List<double> values;
  final List<String> labels;
  final String symbol;

  static const int _rowsPerColumn = 10;
  static const double _dotSize = 5.5;
  static const double _dotSpacing = 3.5;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return const SizedBox.shrink();
    }

    var maxValue = 0.0;
    var peakIndex = -1;
    for (var i = 0; i < values.length; i++) {
      if (values[i] > maxValue) {
        maxValue = values[i];
        peakIndex = i;
      }
    }

    final peakLabel = peakIndex >= 0
        ? formatCompactCurrency(maxValue, symbol: symbol)
        : '';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: _DotColumn(
              value: values[i],
              maxValue: maxValue,
              label: i < labels.length ? labels[i] : '',
              symbol: symbol,
              isPeak: i == peakIndex,
              peakBadgeText: peakLabel,
              badgeAlignment: i == 0
                  ? Alignment.centerLeft
                  : (i == values.length - 1
                      ? Alignment.centerRight
                      : Alignment.center),
            ),
          ),
      ],
    );
  }
}

class _DotColumn extends StatelessWidget {
  const _DotColumn({
    required this.value,
    required this.maxValue,
    required this.label,
    required this.symbol,
    required this.isPeak,
    required this.peakBadgeText,
    required this.badgeAlignment,
  });

  final double value;
  final double maxValue;
  final String label;
  final String symbol;
  final bool isPeak;
  final String peakBadgeText;
  final Alignment badgeAlignment;

  @override
  Widget build(BuildContext context) {
    final activeDots = (maxValue <= 0 || value <= 0)
        ? 0
        : (value / maxValue * DotMatrixChart._rowsPerColumn)
            .round()
            .clamp(1, DotMatrixChart._rowsPerColumn);

    final formattedValue = formatCompactCurrency(value, symbol: symbol);

    return Semantics(
      excludeSemantics: true,
      label: '$label: $formattedValue${isPeak ? ', highest spend day' : ''}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 24,
            child: isPeak
                ? OverflowBox(
                    maxWidth: 120,
                    maxHeight: 24,
                    alignment: badgeAlignment,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: SaldoColors.obsidian,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        peakBadgeText,
                        maxLines: 1,
                        softWrap: false,
                        style: SaldoTheme.numericStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: SaldoColors.paper,
                          letterSpacing: -0.1,
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(height: 4),
          for (var row = DotMatrixChart._rowsPerColumn - 1; row >= 0; row--) ...[
            _LedDot(
              active: row < activeDots,
              isPeak: isPeak,
            ),
            if (row > 0) const SizedBox(height: DotMatrixChart._dotSpacing),
          ],
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isPeak ? FontWeight.w700 : FontWeight.w600,
              color: SaldoColors.muted,
              letterSpacing: -0.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _LedDot extends StatelessWidget {
  const _LedDot({
    required this.active,
    required this.isPeak,
  });

  final bool active;
  final bool isPeak;

  @override
  Widget build(BuildContext context) {
    final color = !active
        ? SaldoColors.track
        : (isPeak ? SaldoColors.emerald : SaldoColors.obsidian);

    return Container(
      width: DotMatrixChart._dotSize,
      height: DotMatrixChart._dotSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: active && isPeak
            ? [
                BoxShadow(
                  color: SaldoColors.emerald.withValues(alpha: 0.35),
                  blurRadius: 4,
                ),
              ]
            : null,
      ),
    );
  }
}
