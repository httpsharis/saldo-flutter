import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/core/math/expression_evaluator.dart';

void main() {
  group('ExpressionEvaluator.evaluate', () {
    test('evaluates multiplication before addition with × symbol', () {
      expect(ExpressionEvaluator.evaluate('450 + 120 × 2'), 690.0);
    });

    test('supports decimals and standard * and / precedence', () {
      expect(
        ExpressionEvaluator.evaluate('100.5 - 20.5 * 2 + 15 ÷ 3'),
        64.5,
      );
      expect(ExpressionEvaluator.evaluate('10 + 12 / 4 * 2'), 16.0);
    });

    test('tolerates trailing operators while typing', () {
      expect(ExpressionEvaluator.evaluate('450 +'), 450.0);
      expect(ExpressionEvaluator.evaluate('450 + 120 × '), 570.0);
    });

    test('returns null on division by zero', () {
      expect(ExpressionEvaluator.evaluate('120 / 0'), isNull);
      expect(ExpressionEvaluator.evaluate('120 ÷ 0.0'), isNull);
    });

    test('returns null on empty or malformed input', () {
      expect(ExpressionEvaluator.evaluate(''), isNull);
      expect(ExpressionEvaluator.evaluate('   '), isNull);
      expect(ExpressionEvaluator.evaluate('abc'), isNull);
    });
  });
}
