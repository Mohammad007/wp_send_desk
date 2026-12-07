import 'dart:math';

import 'package:uuid/uuid.dart';

import '../../core/utils/csv_utils.dart';
import 'test_number_models.dart';

class TestNumberGenerator {
  TestNumberGenerator({Random? random}) : _random = random ?? Random();

  final Random _random;
  static const Uuid _uuid = Uuid();
  static final RegExp _tenDigits = RegExp(r'^\d{10}$');
  static const List<int> presets = [10, 100, 500];

  /// Validates that [input] is exactly 10 digits and generates [count] unique
  /// numbers preserving the first 6 digits and randomizing the last 4 digits
  /// without replacement (retaining leading zeros).
  ({TestNumberBatch batch, List<SyntheticTestNumber> numbers}) generate({
    required String input,
    required int count,
    bool excludeOriginal = true,
  }) {
    final cleaned = input.trim();
    if (!_tenDigits.hasMatch(cleaned)) {
      throw ArgumentError('Input must be exactly 10 digits.');
    }
    if (count < 1 || count > (excludeOriginal ? 9999 : 10000)) {
      throw ArgumentError('Requested count out of range.');
    }

    final prefixSix = cleaned.substring(0, 6);
    final originalSuffix = int.parse(cleaned.substring(6));

    // Build pool of 0..9999, optionally excluding the original suffix.
    final pool = <int>[
      for (var i = 0; i < 10000; i++)
        if (!excludeOriginal || i != originalSuffix) i,
    ];

    // Partial Fisher-Yates shuffle for [count] unique items without replacement.
    for (var i = 0; i < count; i++) {
      final j = i + _random.nextInt(pool.length - i);
      final tmp = pool[i];
      pool[i] = pool[j];
      pool[j] = tmp;
    }

    final now = DateTime.now();
    final batchId = _uuid.v4();
    final batch = TestNumberBatch(
      id: batchId,
      prefixSix: prefixSix,
      requestedCount: count,
      excludedOriginal: excludeOriginal,
      createdAt: now,
    );

    final numbers = <SyntheticTestNumber>[];
    for (var i = 0; i < count; i++) {
      final suffix = pool[i].toString().padLeft(4, '0');
      final full = '$prefixSix$suffix';
      numbers.add(
        SyntheticTestNumber(
          id: _uuid.v4(),
          batchId: batchId,
          fullDigits: full,
          formattedDisplay: '+$full',
          createdAt: now,
        ),
      );
    }

    return (batch: batch, numbers: numbers);
  }

  static String exportCsv(List<SyntheticTestNumber> numbers) {
    final rows = <List<dynamic>>[
      ['name', 'number'],
      for (var i = 0; i < numbers.length; i++)
        ['Test-${(i + 1).toString().padLeft(2, '0')}', numbers[i].fullDigits],
    ];
    return CsvUtils.encode(rows);
  }
}
