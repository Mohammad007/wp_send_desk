import '../../core/database/app_database.dart';
import 'send_models.dart';

class SendRepository {
  SendRepository(this._db);

  final AppDatabase _db;

  Future<List<SendBatch>> getBatchesForSender(String senderScope) async {
    final rows = await _db.raw.query(
      'send_batches',
      where: 'sender_scope = ?',
      whereArgs: [senderScope],
      orderBy: 'created_at DESC',
    );
    return rows.map(SendBatch.fromDbMap).toList();
  }

  Future<List<SendAttempt>> getAttemptsForBatch(String batchId) async {
    final rows = await _db.raw.query(
      'send_attempts',
      where: 'batch_id = ?',
      whereArgs: [batchId],
      orderBy: 'rowid ASC',
    );
    return rows.map(SendAttempt.fromDbMap).toList();
  }

  Future<void> createBatchWithAttempts(
    SendBatch batch,
    List<SendAttempt> attempts,
  ) async {
    await _db.raw.transaction((txn) async {
      await txn.insert('send_batches', batch.toDbMap());
      for (final attempt in attempts) {
        await txn.insert('send_attempts', attempt.toDbMap());
      }
    });
  }

  Future<void> updateAttempt(SendAttempt attempt) async {
    await _db.raw.update(
      'send_attempts',
      attempt.toDbMap(),
      where: 'id = ?',
      whereArgs: [attempt.id],
    );
  }

  Future<void> updateBatchStatus({
    required String batchId,
    required String status,
    DateTime? completedAt,
  }) async {
    await _db.raw.update(
      'send_batches',
      {'status': status, 'completed_at': completedAt?.toIso8601String()},
      where: 'id = ?',
      whereArgs: [batchId],
    );
  }

  /// Marks any `in_progress` attempt left over from an app crash/restart as
  /// `unknown` so it is never automatically resent.
  Future<int> recoverInterruptedAttempts() async {
    final now = DateTime.now().toIso8601String();
    final updated = await _db.raw.update(
      'send_attempts',
      {
        'status': AttemptStatus.unknown.dbValue,
        'error_message':
            'App restarted while request was in flight. Outcome unknown.',
        'updated_at': now,
      },
      where: 'status = ?',
      whereArgs: [AttemptStatus.inProgress.dbValue],
    );
    if (updated > 0) {
      await _db.raw.update(
        'send_batches',
        {'status': 'with_issues', 'completed_at': now},
        where: 'status = ?',
        whereArgs: ['running'],
      );
    }
    return updated;
  }

  /// Returns only explicitly rejected or unsent (`pending`) attempts.
  /// Accepted and unknown attempts are excluded from automatic retry selection.
  Future<List<SendAttempt>> getRetryableAttempts(String batchId) async {
    final rows = await _db.raw.query(
      'send_attempts',
      where: 'batch_id = ? AND (status = ? OR status = ?)',
      whereArgs: [
        batchId,
        AttemptStatus.rejected.dbValue,
        AttemptStatus.pending.dbValue,
      ],
      orderBy: 'rowid ASC',
    );
    return rows.map(SendAttempt.fromDbMap).toList();
  }
}
