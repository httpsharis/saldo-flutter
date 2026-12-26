/// Pure-Dart integer minor-unit currency parsing and formatting helpers.
library;

import 'package:intl/intl.dart';

/// Stateless utilities for exact integer minor-unit money handling.
abstract final class Money {
  static const Map<String, int> _minorUnits = {
    'PKR': 2, 'USD': 2, 'EUR': 2, 'GBP': 2, 'AED': 2,
    'SAR': 2, 'INR': 2, 'CAD': 2, 'AUD': 2, 'JPY': 0,
  };

  static const Map<String, String> _symbols = {
    'PKR': 'Rs', 'USD': r'$', 'EUR': '€', 'GBP': '£', 'AED': 'AED',
    'SAR': 'SAR', 'INR': '₹', 'CAD': r'C$', 'AUD': r'A$', 'JPY': '¥',
  };

  static final NumberFormat _wholeFormat = NumberFormat('#,##0', 'en_US');
  // Accepts ungrouped digits, 3-digit grouping, or South-Asian lakh/crore grouping.
  static final RegExp _numericPattern = RegExp(
    r'^(\d+|\d{1,3}(?:,\d{3})+|\d{1,2}(?:,\d{2})*,\d{3})(?:\.(\d*))?$',
  );
  static final RegExp _leadingDotPattern = RegExp(r'^\.(\d+)$');

  /// Decimal digits for [currency] (2 for PKR/USD/etc., 0 for JPY).
  static int minorUnits(String currency) =>
      _minorUnits[currency.trim().toUpperCase()] ?? 2;

  /// Scale factor `10^minorUnits` for [currency] (100 for PKR, 1 for JPY).
  static int minorScale(String currency) {
    var scale = 1;
    final digits = minorUnits(currency);
    for (var i = 0; i < digits; i++) {
      scale *= 10;
    }
    return scale;
  }

  /// Display symbol for [currency], falling back to its uppercase ISO code.
  static String symbolFor(String currency) {
    final code = currency.trim().toUpperCase();
    return _symbols[code] ?? code;
  }

  /// Converts [amountMinor] from [fromCurrency] to [toCurrency] using [fxRate]
  /// (`1 fromCurrency = fxRate toCurrency`), adjusting for differing minor scales.
  static int convertMinor(
    int amountMinor, {
    required String fromCurrency,
    required String toCurrency,
    required double fxRate,
  }) {
    final from = fromCurrency.trim().toUpperCase();
    final to = toCurrency.trim().toUpperCase();
    if (from == to) return amountMinor;
    if (!fxRate.isFinite || fxRate <= 0) {
      throw ArgumentError('Exchange rate must be a positive finite number.');
    }
    final converted = amountMinor * fxRate * minorScale(to) / minorScale(from);
    if (!converted.isFinite) {
      throw ArgumentError('Converted amount is out of range.');
    }
    return converted.round();
  }

  /// Parses [raw] into exact integer minor units using pure string math.
  ///
  /// Returns `null` for empty, malformed, or out-of-range inputs (including
  /// invalid comma grouping). Extra digits beyond [minorUnits] round half away from zero.
  static int? parseToMinor(String raw, {String currency = 'PKR'}) {
    final code = currency.trim().toUpperCase();
    final sym = symbolFor(code);
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    var negative = false;
    final outerSign = _stripSign(cleaned);
    if (outerSign.$1 != null) {
      negative = outerSign.$1!;
      cleaned = outerSign.$2;
    }

    cleaned = _stripCurrencyAffix(cleaned, code, sym).trim();
    if (outerSign.$1 == null) {
      final innerSign = _stripSign(cleaned);
      if (innerSign.$1 != null) {
        negative = innerSign.$1!;
        cleaned = innerSign.$2;
      }
    }

    cleaned = cleaned.trim();
    String intStr;
    String fracStr;
    final match = _numericPattern.firstMatch(cleaned);
    if (match != null) {
      intStr = match.group(1)!.replaceAll(',', '');
      fracStr = match.group(2) ?? '';
    } else {
      final dotMatch = _leadingDotPattern.firstMatch(cleaned);
      if (dotMatch == null) return null;
      intStr = '0';
      fracStr = dotMatch.group(1)!;
    }

    final digits = minorUnits(code);
    final paddedFrac = fracStr.padRight(digits + 1, '0');
    final keptFrac = digits == 0 ? '' : paddedFrac.substring(0, digits);
    final roundDigit = paddedFrac.codeUnitAt(digits) - 48;
    var magnitude = BigInt.parse('$intStr$keptFrac');
    if (roundDigit >= 5) magnitude += BigInt.one;
    if (magnitude == BigInt.zero) return 0;

    final signed = negative ? -magnitude : magnitude;
    return signed.isValidInt ? signed.toInt() : null;
  }

  /// Splits [amountMinor] into [whole] (with sign, symbol, commas) and
  /// [decimal] (`.00` or empty for zero-decimal currencies).
  static ({String whole, String decimal}) formatParts(
    int amountMinor, {
    String currency = 'PKR',
    String? symbol,
    bool signed = false,
  }) {
    final digits = minorUnits(currency);
    final scale = BigInt.from(minorScale(currency));
    final absValue = BigInt.from(amountMinor).abs();
    final intPart = (absValue ~/ scale).toInt();
    final fracPart = (absValue % scale).toInt();

    final sign = amountMinor == 0 ? '' : (amountMinor < 0 ? '-' : (signed ? '+' : ''));
    final resolvedSymbol = symbol ?? symbolFor(currency);
    final prefix = resolvedSymbol.isEmpty ? sign : '$sign$resolvedSymbol ';
    final whole = '$prefix${_wholeFormat.format(intPart)}';
    final decimal = digits == 0 ? '' : '.${fracPart.toString().padLeft(digits, '0')}';
    return (whole: whole, decimal: decimal);
  }

  /// Formats [amountMinor] with optional sign and full minor-unit decimals.
  static String formatMinor(
    int amountMinor, {
    String currency = 'PKR',
    String? symbol,
    bool signed = false,
    bool showDecimals = true,
  }) {
    final parts = formatParts(amountMinor, currency: currency, symbol: symbol, signed: signed);
    return showDecimals ? '${parts.whole}${parts.decimal}' : parts.whole;
  }

  /// Formats [amountMinor], omitting fractional digits when exact whole units.
  static String formatCompactMinor(
    int amountMinor, {
    String currency = 'PKR',
    String? symbol,
    bool signed = false,
  }) {
    final scale = minorScale(currency);
    final hasFraction = scale > 1 && amountMinor.abs() % scale != 0;
    return formatMinor(
      amountMinor,
      currency: currency,
      symbol: symbol,
      signed: signed,
      showDecimals: hasFraction,
    );
  }

  /// Evaluates a basic arithmetic expression (e.g. `"1200+350"`, `"500*2-100"`)
  /// into exact integer minor units for [currency], or `null` if invalid.
  static int? evaluateExpression(String raw, {String currency = 'PKR'}) {
    var s = raw.replaceAll('×', '*').replaceAll('÷', '/').replaceAll(',', '').trim();
    while (s.isNotEmpty && '+-*/'.contains(s[s.length - 1])) {
      s = s.substring(0, s.length - 1).trimRight();
    }
    if (s.isEmpty) return null;
    final hasOp = RegExp(r'[+\-*/()]').hasMatch(s.startsWith('-') || s.startsWith('+') ? s.substring(1) : s);
    if (!hasOp) return parseToMinor(s, currency: currency);
    final parser = _ExprParser(s);
    final val = parser.parseExpr();
    if (val == null || parser.hasMore || !val.isFinite || val.isNaN) return null;
    final scaled = val * minorScale(currency);
    if (!scaled.isFinite || scaled.abs() > 9007199254740991) return null;
    return scaled.round();
  }

  static (bool?, String) _stripSign(String value) {
    if (value.startsWith('-')) return (true, value.substring(1).trim());
    if (value.startsWith('+')) return (false, value.substring(1).trim());
    return (null, value);
  }

  static String _stripCurrencyAffix(String value, String code, String symbol) {
    final tokens = <String>{code, symbol, if (symbol == 'Rs') 'Rs.'}
      ..removeWhere((t) => t.isEmpty);
    final lower = value.toLowerCase();
    for (final token in tokens.toList()..sort((a, b) => b.length.compareTo(a.length))) {
      final tokenLower = token.toLowerCase();
      if (lower.startsWith(tokenLower)) return value.substring(token.length);
      if (lower.endsWith(tokenLower)) return value.substring(0, value.length - token.length);
    }
    return value;
  }
}

class _ExprParser {
  _ExprParser(this.s);
  final String s;
  int i = 0;

  bool get hasMore { _ws(); return i < s.length; }
  void _ws() { while (i < s.length && s[i].trim().isEmpty) { i++; } }

  double? parseExpr() {
    var left = _term();
    if (left == null) return null;
    while (true) {
      _ws();
      if (i >= s.length || (s[i] != '+' && s[i] != '-')) break;
      final op = s[i++];
      final right = _term();
      if (right == null) return null;
      left = op == '+' ? left! + right : left! - right;
    }
    return left;
  }

  double? _term() {
    var left = _factor();
    if (left == null) return null;
    while (true) {
      _ws();
      if (i >= s.length || (s[i] != '*' && s[i] != '/')) break;
      final op = s[i++];
      final right = _factor();
      if (right == null || (op == '/' && right == 0)) return null;
      left = op == '*' ? left! * right : left! / right;
    }
    return left;
  }

  double? _factor() {
    _ws();
    if (i >= s.length) return null;
    if (s[i] == '+' || s[i] == '-') {
      final neg = s[i++] == '-';
      final v = _factor();
      return v == null ? null : (neg ? -v : v);
    }
    if (s[i] == '(') {
      i++;
      final v = parseExpr();
      _ws();
      if (v == null || i >= s.length || s[i] != ')') return null;
      i++;
      return v;
    }
    final start = i;
    var digits = false, dot = false;
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c >= 48 && c <= 57) { digits = true; i++; }
      else if (c == 46 && !dot) { dot = true; i++; }
      else { break; }
    }
    return digits ? double.tryParse(s.substring(start, i)) : null;
  }
}
