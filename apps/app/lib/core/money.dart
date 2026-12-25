/// Pure-Dart integer minor-unit currency parsing and formatting helpers.
library;

import 'package:intl/intl.dart';

/// Stateless utilities for exact integer minor-unit money handling.
abstract final class Money {
  static const Map<String, int> _minorUnits = {
    'PKR': 2,
    'USD': 2,
    'EUR': 2,
    'GBP': 2,
    'AED': 2,
    'SAR': 2,
    'INR': 2,
    'CAD': 2,
    'AUD': 2,
    'JPY': 0,
  };

  static const Map<String, String> _symbols = {
    'PKR': 'Rs',
    'USD': r'$',
    'EUR': '€',
    'GBP': '£',
    'AED': 'AED',
    'SAR': 'SAR',
    'INR': '₹',
    'CAD': r'C$',
    'AUD': r'A$',
    'JPY': '¥',
  };

  static final NumberFormat _wholeFormat = NumberFormat('#,##0', 'en_US');
  static final RegExp _numericPattern = RegExp(r'^(\d+)(?:\.(\d*))?$');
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

  /// Parses [raw] into exact integer minor units using pure string math.
  ///
  /// Returns `null` for empty, malformed, or out-of-range inputs. Extra
  /// fractional digits beyond [minorUnits] round half away from zero.
  static int? parseToMinor(String raw, {String currency = 'PKR'}) {
    final code = currency.trim().toUpperCase();
    final sym = symbolFor(code);
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    var negative = false;
    final signAndToken = _stripSign(cleaned);
    if (signAndToken.$1 != null) {
      negative = signAndToken.$1!;
      cleaned = signAndToken.$2;
    }

    cleaned = _stripCurrencyAffix(cleaned, code, sym).trim();
    if (signAndToken.$1 == null) {
      final innerSign = _stripSign(cleaned);
      if (innerSign.$1 != null) {
        negative = innerSign.$1!;
        cleaned = innerSign.$2;
      }
    }

    cleaned = cleaned.replaceAll(',', '').trim();
    String intStr;
    String fracStr;
    final match = _numericPattern.firstMatch(cleaned);
    if (match != null) {
      intStr = match.group(1)!;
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
    if (!signed.isValidInt) return null;
    return signed.toInt();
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

    final sign = amountMinor == 0
        ? ''
        : amountMinor < 0
            ? '-'
            : (signed ? '+' : '');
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
    final parts = formatParts(
      amountMinor,
      currency: currency,
      symbol: symbol,
      signed: signed,
    );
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
      if (lower.startsWith(tokenLower)) {
        return value.substring(token.length);
      }
      if (lower.endsWith(tokenLower)) {
        return value.substring(0, value.length - token.length);
      }
    }
    return value;
  }
}
