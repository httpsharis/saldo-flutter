/// Deterministic arithmetic expression evaluator for the Saldo quick-add keypad.
library;

/// Evaluates basic arithmetic expressions (`+`, `-`, `*`/`×`, `/`/`÷`, decimals)
/// with standard operator precedence and zero reliance on dynamic code execution.
abstract final class ExpressionEvaluator {
  /// Evaluates [expression] and returns the numeric result, or `null` when the
  /// expression is empty, malformed, or divides by zero.
  ///
  /// Trailing binary operators (for example `"450 +"`) are gracefully ignored
  /// so live keypad previews remain stable while typing.
  static double? evaluate(String expression) {
    final normalized = _normalizeTrailingOperators(
      expression.replaceAll('×', '*').replaceAll('÷', '/').trim(),
    );
    if (normalized.isEmpty) return null;

    final parser = _Parser(normalized);
    final value = parser.parseExpression();
    if (value == null || parser.hasRemaining || !value.isFinite || value.isNaN) {
      return null;
    }
    return value;
  }

  static String _normalizeTrailingOperators(String input) {
    var result = input.trim();
    while (result.isNotEmpty && _isBinaryOperator(result[result.length - 1])) {
      result = result.substring(0, result.length - 1).trimRight();
    }
    return result;
  }

  static bool _isBinaryOperator(String ch) =>
      ch == '+' || ch == '-' || ch == '*' || ch == '/';
}

class _Parser {
  _Parser(this._input);

  final String _input;
  int _index = 0;

  bool get hasRemaining {
    _skipWhitespace();
    return _index < _input.length;
  }

  void _skipWhitespace() {
    while (_index < _input.length && _input[_index].trim().isEmpty) {
      _index++;
    }
  }

  double? parseExpression() {
    var left = _parseTerm();
    if (left == null) return null;

    while (true) {
      _skipWhitespace();
      if (_index >= _input.length) break;
      final op = _input[_index];
      if (op != '+' && op != '-') break;
      _index++;
      final right = _parseTerm();
      if (right == null) return null;
      left = op == '+' ? left! + right : left! - right;
    }
    return left;
  }

  double? _parseTerm() {
    var left = _parseFactor();
    if (left == null) return null;

    while (true) {
      _skipWhitespace();
      if (_index >= _input.length) break;
      final op = _input[_index];
      if (op != '*' && op != '/') break;
      _index++;
      final right = _parseFactor();
      if (right == null) return null;
      if (op == '/') {
        if (right == 0) return null;
        left = left! / right;
      } else {
        left = left! * right;
      }
    }
    return left;
  }

  double? _parseFactor() {
    _skipWhitespace();
    if (_index >= _input.length) return null;

    final ch = _input[_index];
    if (ch == '+' || ch == '-') {
      _index++;
      final inner = _parseFactor();
      if (inner == null) return null;
      return ch == '-' ? -inner : inner;
    }

    if (ch == '(') {
      _index++;
      final inner = parseExpression();
      _skipWhitespace();
      if (inner == null || _index >= _input.length || _input[_index] != ')') {
        return null;
      }
      _index++;
      return inner;
    }

    return _parseNumber();
  }

  double? _parseNumber() {
    _skipWhitespace();
    final start = _index;
    var hasDigit = false;
    var hasDot = false;

    while (_index < _input.length) {
      final ch = _input[_index];
      final code = ch.codeUnitAt(0);
      if (code >= 48 && code <= 57) {
        hasDigit = true;
        _index++;
      } else if (ch == '.' && !hasDot) {
        hasDot = true;
        _index++;
      } else {
        break;
      }
    }

    if (!hasDigit) return null;
    return double.tryParse(_input.substring(start, _index));
  }
}
