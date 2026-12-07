import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:wa_send_desk/features/test_numbers/test_number_generator.dart';

void main() {
  group('TestNumberGenerator', () {
    test('rejects inputs that are not exactly 10 digits', () {
      final gen = TestNumberGenerator(random: Random(42));
      expect(
        () => gen.generate(input: '12345', count: 10),
        throwsArgumentError,
      );
      expect(
        () => gen.generate(input: '12345678901', count: 10),
        throwsArgumentError,
      );
      expect(
        () => gen.generate(input: '55501012ab', count: 10),
        throwsArgumentError,
      );
    });

    test(
      'preserves first 6 digits, generates unique suffixes, excludes original',
      () {
        final gen = TestNumberGenerator(random: Random(7));
        for (final preset in TestNumberGenerator.presets) {
          final res = gen.generate(
            input: '5550101234',
            count: preset,
            excludeOriginal: true,
          );
          expect(res.numbers.length, preset);
          final unique = res.numbers.map((n) => n.fullDigits).toSet();
          expect(unique.length, preset);
          expect(unique.contains('5550101234'), isFalse);
          for (final n in res.numbers) {
            expect(n.fullDigits.length, 10);
            expect(n.fullDigits.startsWith('555010'), isTrue);
          }
        }
      },
    );

    test('retains leading zeros in 4-digit suffix', () {
      // With excludeOriginal=false and count=10000, 0000..0009 must appear with leading zeros.
      final gen = TestNumberGenerator(random: Random(1));
      final res = gen.generate(
        input: '5550109999',
        count: 10000,
        excludeOriginal: false,
      );
      final digits = res.numbers.map((n) => n.fullDigits).toSet();
      expect(digits.contains('5550100000'), isTrue);
      expect(digits.contains('5550100007'), isTrue);
      expect(digits.contains('5550100099'), isTrue);
    });

    test('CSV export has only name and number columns', () {
      final gen = TestNumberGenerator(random: Random(3));
      final res = gen.generate(input: '5550101234', count: 10);
      final lines = TestNumberGenerator.exportCsv(res.numbers).split('\n');
      expect(lines.first, 'name,number');
      expect(lines[1], 'Test-01,${res.numbers.first.fullDigits}');
      expect(lines[10], startsWith('Test-10,'));
      expect(lines.where((l) => l.isNotEmpty).length, 11);
    });
  });
}
