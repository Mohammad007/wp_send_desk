import '../../core/database/app_database.dart';
import 'test_number_models.dart';

class TestNumbersRepository {
  TestNumbersRepository(this._db);

  final AppDatabase _db;

  Future<void> saveBatch(
    TestNumberBatch batch,
    List<SyntheticTestNumber> numbers,
  ) async {
    await _db.raw.transaction((txn) async {
      await txn.insert('test_number_batches', batch.toDbMap());
      for (final n in numbers) {
        await txn.insert('test_numbers', n.toDbMap());
      }
    });
  }

  Future<void> updateVerifications(List<SyntheticTestNumber> numbers) async {
    await _db.raw.transaction((txn) async {
      for (final n in numbers) {
        await txn.update(
          'test_numbers',
          {
            'verification_status': n.verificationStatus.dbValue,
            'whatsapp_jid': n.whatsappJid,
          },
          where: 'id = ?',
          whereArgs: [n.id],
        );
      }
    });
  }

  Future<List<TestNumberBatch>> getBatches() async {
    final rows = await _db.raw.query(
      'test_number_batches',
      orderBy: 'created_at DESC',
    );
    return rows.map(TestNumberBatch.fromDbMap).toList();
  }

  Future<List<SyntheticTestNumber>> getNumbersForBatch(String batchId) async {
    final rows = await _db.raw.query(
      'test_numbers',
      where: 'batch_id = ?',
      whereArgs: [batchId],
      orderBy: 'rowid ASC',
    );
    return rows.map(SyntheticTestNumber.fromDbMap).toList();
  }

  /// Every number the generator has produced (10 digits), so they can be
  /// kept out of contacts and groups.
  Future<Set<String>> allGeneratedDigits() async {
    final rows = await _db.raw.query('test_numbers', columns: ['full_digits']);
    return {for (final r in rows) (r['full_digits'] as String? ?? '')};
  }

  Future<void> deleteNumbers(List<String> ids) async {
    if (ids.isEmpty) return;
    await _db.raw.transaction((txn) async {
      for (final id in ids) {
        await txn.delete('test_numbers', where: 'id = ?', whereArgs: [id]);
      }
    });
  }
}
