/// Formatting helpers for Saldo currency values and decimal parts.
library;

import 'package:intl/intl.dart';

final NumberFormat _wholeNumberFormat = NumberFormat('#,##0', 'en_US');

/// Formats [amount] into separate [whole] (with sign, [symbol], and comma
/// grouping) and 2-digit [decimal] (`.00`) parts for dimmed decimal display.
({String whole, String decimal}) formatCurrencyParts(
  double amount, {
  String symbol = 'Rs',
  bool signed = false,
}) {
  final totalCents = (amount.abs() * 100).round();
  final intPart = totalCents ~/ 100;
  final fracPart = totalCents % 100;

  final sign = totalCents == 0
      ? ''
      : amount < 0
          ? '-'
          : (signed ? '+' : '');
  final prefix = symbol.isEmpty ? sign : '$sign$symbol ';
  final whole = '$prefix${_wholeNumberFormat.format(intPart)}';
  final decimal = '.${fracPart.toString().padLeft(2, '0')}';

  return (whole: whole, decimal: decimal);
}

/// Formats [amount] concisely, omitting `.00` when it is an exact whole unit.
String formatCompactCurrency(
  double amount, {
  String symbol = 'Rs',
  bool signed = false,
}) {
  final parts = formatCurrencyParts(amount, symbol: symbol, signed: signed);
  return parts.decimal == '.00' ? parts.whole : '${parts.whole}${parts.decimal}';
}
