/// Fold × Saldo° lightweight GPU-friendly CustomPainter analytics charts.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/money.dart';
import '../../core/theme.dart';

/// 7-day rounded vertical bar chart with weekday labels and tap highlight pill.
class WeeklyBarChart extends StatefulWidget {
  const WeeklyBarChart({
    super.key, required this.dailyExpenseMinor, required this.currency,
    this.weekStartDay = 'Monday', this.initialSelectedIndex,
  });

  final List<int> dailyExpenseMinor;
  final String currency, weekStartDay;
  final int? initialSelectedIndex;

  @override
  State<WeeklyBarChart> createState() => _WeeklyBarChartState();
}

class _WeeklyBarChartState extends State<WeeklyBarChart> {
  late int _selected = _defaultIndex();

  List<int> get _values => List<int>.generate(7, (i) => i < widget.dailyExpenseMinor.length ? math.max(0, widget.dailyExpenseMinor[i]) : 0);

  int _defaultIndex() {
    if (widget.initialSelectedIndex != null) return widget.initialSelectedIndex!.clamp(0, 6);
    final vals = _values;
    var best = 0;
    for (var i = 1; i < 7; i++) { if (vals[i] > vals[best]) best = i; }
    return best;
  }

  List<String> get _labels => switch (widget.weekStartDay.trim().toLowerCase()) {
        'sunday' => const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
        'saturday' => const ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri'],
        _ => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
      };

  void _select(int index) {
    final next = index.clamp(0, 6);
    if (next == _selected) return;
    HapticFeedback.selectionClick();
    setState(() => _selected = next);
  }

  @override
  Widget build(BuildContext context) {
    final vals = _values, labels = _labels;
    final semanticLabels = [for (var i = 0; i < labels.length; i++) '${labels[i]}: ${Money.formatCompactMinor(vals[i], currency: widget.currency)}'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          container: true, liveRegion: true,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(999)),
            child: Text(
              '${labels[_selected]} · ${Money.formatCompactMinor(vals[_selected], currency: widget.currency)}',
              style: SaldoText.numeral(const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: SaldoColors.ink)),
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (_, c) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _select(((d.localPosition.dx / math.max(1, c.maxWidth)) * 7).floor()),
          child: ExcludeSemantics(child: SizedBox(height: 124, width: double.infinity, child: CustomPaint(painter: _WeeklyBarPainter(values: vals, selected: _selected)))),
        ),
      ),
      const SizedBox(height: 6),
      _labelRow(labels, semanticLabels, _selected, _select),
    ]);
  }
}

class _WeeklyBarPainter extends CustomPainter {
  const _WeeklyBarPainter({required this.values, required this.selected});
  final List<int> values;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    final maxVal = values.fold(0, math.max), slotW = size.width / 7, barW = math.min(26.0, slotW * 0.52), chartH = size.height - 6;
    canvas.drawLine(Offset(0, chartH), Offset(size.width, chartH), Paint()..color = SaldoColors.hairline..strokeWidth = 1);
    final track = Paint()..color = SaldoColors.surfaceMuted;
    for (var i = 0; i < 7; i++) {
      final left = (i + 0.5) * slotW - barW / 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left, 4, barW, chartH - 4), const Radius.circular(8)), track);
      final v = values[i], h = v > 0 && maxVal > 0 ? math.max(8.0, (chartH - 8) * (v / maxVal)) : 4.0;
      final fill = v == 0
          ? (i == selected ? SaldoColors.inkMuted : SaldoColors.hairline)
          : (i == selected ? SaldoColors.terracotta : SaldoColors.terracotta.withValues(alpha: 0.65));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left, chartH - h, barW, h), const Radius.circular(8)), Paint()..color = fill);
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyBarPainter old) => old.selected != selected || old.values != values;
}

/// Paired Income (Emerald) vs Expense (Terracotta) bar chart with selection pill.
class MonthlyCashflowChart extends StatefulWidget {
  const MonthlyCashflowChart({super.key, required this.months, required this.currency});
  final List<({String label, int incomeMinor, int expenseMinor})> months;
  final String currency;

  @override
  State<MonthlyCashflowChart> createState() => _MonthlyCashflowChartState();
}

class _MonthlyCashflowChartState extends State<MonthlyCashflowChart> {
  late int _selected = widget.months.isEmpty ? 0 : widget.months.length - 1;

  @override
  void didUpdateWidget(covariant MonthlyCashflowChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.months.isEmpty) { _selected = 0; }
    else if (_selected >= widget.months.length) { _selected = widget.months.length - 1; }
  }

  void _select(int index) {
    if (widget.months.isEmpty) return;
    final next = index.clamp(0, widget.months.length - 1);
    if (next == _selected) return;
    HapticFeedback.selectionClick();
    setState(() => _selected = next);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.months.isEmpty) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('No monthly activity yet', style: TextStyle(fontSize: 13, color: SaldoColors.inkMuted)));
    }
    final active = widget.months[_selected], net = active.incomeMinor - active.expenseMinor;
    final semanticLabels = [
      for (final m in widget.months)
        '${m.label}: Income ${Money.formatCompactMinor(m.incomeMinor, currency: widget.currency)}, Expense ${Money.formatCompactMinor(m.expenseMinor, currency: widget.currency)}',
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        container: true, liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: SaldoColors.surfaceMuted, borderRadius: BorderRadius.circular(14)),
          child: Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(active.label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: SaldoColors.ink)),
            _pillMetric('In', Money.formatCompactMinor(active.incomeMinor, currency: widget.currency), SaldoColors.emerald),
            _pillMetric('Out', Money.formatCompactMinor(active.expenseMinor, currency: widget.currency), SaldoColors.terracotta),
            _pillMetric('Net', Money.formatCompactMinor(net, currency: widget.currency, signed: true), net >= 0 ? SaldoColors.ink : SaldoColors.terracotta),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      const Row(children: [_LegendDot(color: SaldoColors.emerald, label: 'Income'), SizedBox(width: 14), _LegendDot(color: SaldoColors.terracotta, label: 'Expense')]),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (_, c) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _select(((d.localPosition.dx / math.max(1, c.maxWidth)) * widget.months.length).floor()),
          child: ExcludeSemantics(child: SizedBox(height: 132, width: double.infinity, child: CustomPaint(painter: _MonthlyBarPainter(months: widget.months, selected: _selected)))),
        ),
      ),
      const SizedBox(height: 6),
      _labelRow([for (final m in widget.months) m.label], semanticLabels, _selected, _select),
    ]);
  }

  Widget _pillMetric(String k, String v, Color color) => Text.rich(TextSpan(
        text: '$k ', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: SaldoColors.inkMuted),
        children: [TextSpan(text: v, style: SaldoText.numeral(TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)))],
      ));
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: SaldoColors.inkMuted)),
      ]);
}

class _MonthlyBarPainter extends CustomPainter {
  const _MonthlyBarPainter({required this.months, required this.selected});
  final List<({String label, int incomeMinor, int expenseMinor})> months;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    final n = months.length;
    if (n == 0) return;
    final maxVal = months.fold(0, (m, x) => math.max(m, math.max(x.incomeMinor, x.expenseMinor)));
    final slotW = size.width / n, pairGap = 3.0, barW = math.min(16.0, math.max(5.0, (slotW * 0.66 - pairGap) / 2)), chartH = size.height - 6;
    canvas.drawLine(Offset(0, chartH), Offset(size.width, chartH), Paint()..color = SaldoColors.hairline..strokeWidth = 1);
    for (var i = 0; i < n; i++) {
      final isSel = i == selected, slotLeft = i * slotW, m = months[i], alpha = isSel ? 1.0 : 0.65;
      if (isSel) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(slotLeft + 3, 2, slotW - 6, chartH - 2), const Radius.circular(10)), Paint()..color = SaldoColors.surfaceMuted.withValues(alpha: 0.75));
      }
      final incH = m.incomeMinor > 0 && maxVal > 0 ? math.max(6.0, (chartH - 10) * (m.incomeMinor / maxVal)) : 3.0;
      final expH = m.expenseMinor > 0 && maxVal > 0 ? math.max(6.0, (chartH - 10) * (m.expenseMinor / maxVal)) : 3.0;
      final cx = slotLeft + slotW / 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx - pairGap / 2 - barW, chartH - incH, barW, incH), const Radius.circular(6)), Paint()..color = m.incomeMinor > 0 ? SaldoColors.emerald.withValues(alpha: alpha) : SaldoColors.hairline);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx + pairGap / 2, chartH - expH, barW, expH), const Radius.circular(6)), Paint()..color = m.expenseMinor > 0 ? SaldoColors.terracotta.withValues(alpha: alpha) : SaldoColors.hairline);
    }
  }

  @override
  bool shouldRepaint(covariant _MonthlyBarPainter old) => old.selected != selected || old.months != months;
}

/// Clean horizontal category breakdown bars sorted descending with tabular amounts.
class CategoryBreakdownBars extends StatelessWidget {
  const CategoryBreakdownBars({
    super.key, required this.byCategoryMinor, required this.currency,
    this.maxItems = 6, this.emptyMessage = 'No spending in this period',
  });

  final Map<String, int> byCategoryMinor;
  final String currency, emptyMessage;
  final int maxItems;

  @override
  Widget build(BuildContext context) {
    final sorted = byCategoryMinor.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
    if (sorted.isEmpty) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(emptyMessage, style: const TextStyle(fontSize: 13, color: SaldoColors.inkMuted)));
    }
    final total = sorted.fold(0, (s, e) => s + e.value), visible = sorted.take(maxItems).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < visible.length; i++) ...[if (i > 0) const SizedBox(height: 12), _row(visible[i].key, visible[i].value, total > 0 ? visible[i].value / total : 0.0, i)],
    ]);
  }

  Widget _row(String category, int amountMinor, double ratio, int rank) {
    final barColor = rank == 0 ? SaldoColors.terracotta : (rank == 1 ? SaldoColors.ink : SaldoColors.inkMuted);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(category, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: SaldoColors.ink))),
        const SizedBox(width: 8),
        Text('${(ratio * 100).round()}%', style: SaldoText.numeral(const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: SaldoColors.inkMuted))),
        const SizedBox(width: 10),
        Text(Money.formatCompactMinor(amountMinor, currency: currency), style: SaldoText.numeral(const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: SaldoColors.ink))),
      ]),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: 7, color: SaldoColors.surfaceMuted, alignment: Alignment.centerLeft,
          child: FractionallySizedBox(widthFactor: ratio.clamp(0.03, 1.0), child: Container(decoration: BoxDecoration(color: barColor, borderRadius: BorderRadius.circular(999)))),
        ),
      ),
    ]);
  }
}

Widget _labelRow(List<String> labels, List<String> semanticLabels, int selected, ValueChanged<int> onTap) => Row(children: [
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: SaldoPressable(
            selected: i == selected, semanticLabel: semanticLabels[i], excludeSemantics: true,
            onTap: () => onTap(i),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                child: Text(
                  labels[i], textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500, color: i == selected ? SaldoColors.ink : SaldoColors.inkMuted),
                ),
              ),
            ),
          ),
        ),
    ]);
