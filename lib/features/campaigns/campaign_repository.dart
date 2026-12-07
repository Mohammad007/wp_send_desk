import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import 'campaign_models.dart';

class CampaignRepository {
  CampaignRepository(this._db);

  final AppDatabase _db;

  /// A run whose heartbeat is older than this is treated as killed and may
  /// be picked up again (Android stops background work after ~10 minutes).
  static const Duration staleAfter = Duration(minutes: 12);

  Future<List<Campaign>> getAll(String senderScope) async {
    final rows = await _db.raw.query(
      'campaigns',
      where: 'sender_scope = ?',
      whereArgs: [senderScope],
      orderBy: 'scheduled_at DESC',
    );
    return rows.map(Campaign.fromDbMap).toList();
  }

  Future<Campaign?> getById(String id) async {
    final rows = await _db.raw.query(
      'campaigns',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Campaign.fromDbMap(rows.first);
  }

  Future<void> save(Campaign c) async {
    await _db.raw.insert(
      'campaigns',
      c.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> delete(String id) async {
    await _db.raw.delete('campaigns', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> cancel(String id) async {
    await _db.raw.update(
      'campaigns',
      {
        'status': CampaignStatus.cancelled.dbValue,
        'completed_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ? AND status IN (?, ?)',
      whereArgs: [
        id,
        CampaignStatus.scheduled.dbValue,
        CampaignStatus.running.dbValue,
      ],
    );
  }

  /// Scheduled campaigns whose time has come, plus stalled runs.
  Future<List<Campaign>> getDue(DateTime now) async {
    final rows = await _db.raw.query(
      'campaigns',
      where:
          '(status = ? AND scheduled_at <= ?) OR '
          '(status = ? AND (heartbeat_at IS NULL OR heartbeat_at < ?))',
      whereArgs: [
        CampaignStatus.scheduled.dbValue,
        now.toIso8601String(),
        CampaignStatus.running.dbValue,
        now.subtract(staleAfter).toIso8601String(),
      ],
      orderBy: 'scheduled_at ASC',
    );
    return rows.map(Campaign.fromDbMap).toList();
  }

  Future<List<Campaign>> getUpcoming() async {
    final rows = await _db.raw.query(
      'campaigns',
      where: 'status = ?',
      whereArgs: [CampaignStatus.scheduled.dbValue],
    );
    return rows.map(Campaign.fromDbMap).toList();
  }

  Future<bool> hasActiveRun() async {
    final rows = await _db.raw.query(
      'campaigns',
      columns: ['id'],
      where: 'status = ? AND heartbeat_at >= ?',
      whereArgs: [
        CampaignStatus.running.dbValue,
        DateTime.now().subtract(staleAfter).toIso8601String(),
      ],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Atomically marks the campaign as running. Returns false when another
  /// runner (app or background worker) already owns it.
  Future<bool> claim(String id) async {
    final now = DateTime.now();
    final changed = await _db.raw.rawUpdate(
      '''
      UPDATE campaigns
      SET status = ?, heartbeat_at = ?, started_at = COALESCE(started_at, ?)
      WHERE id = ? AND (
        (status = ? AND scheduled_at <= ?) OR
        (status = ? AND (heartbeat_at IS NULL OR heartbeat_at < ?))
      )
    ''',
      [
        CampaignStatus.running.dbValue,
        now.toIso8601String(),
        now.toIso8601String(),
        id,
        CampaignStatus.scheduled.dbValue,
        now.toIso8601String(),
        CampaignStatus.running.dbValue,
        now.subtract(staleAfter).toIso8601String(),
      ],
    );
    return changed == 1;
  }

  Future<void> setPending(String id, List<String> pending) async {
    await _db.raw.update(
      'campaigns',
      {'pending_contact_ids': jsonEncode(pending)},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Records progress after each recipient; also acts as the heartbeat.
  Future<void> recordProgress({
    required String id,
    required List<String> pending,
    required int sentDelta,
    required int failedDelta,
    int skippedDelta = 0,
    int unknownDelta = 0,
  }) async {
    await _db.raw.rawUpdate(
      '''
      UPDATE campaigns
      SET pending_contact_ids = ?, heartbeat_at = ?,
          sent_count = sent_count + ?, failed_count = failed_count + ?,
          skipped_count = skipped_count + ?, unknown_count = unknown_count + ?,
          live_notice = NULL
      WHERE id = ?
    ''',
      [
        jsonEncode(pending),
        DateTime.now().toIso8601String(),
        sentDelta,
        failedDelta,
        skippedDelta,
        unknownDelta,
        id,
      ],
    );
  }

  /// Shows a temporary status (or clears it with null) and keeps the run's
  /// heartbeat fresh while waiting.
  Future<void> setLiveNotice(String id, String? notice) async {
    await _db.raw.update(
      'campaigns',
      {'live_notice': notice, 'heartbeat_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> finish({
    required String id,
    required CampaignStatus status,
    String? error,
  }) async {
    await _db.raw.update(
      'campaigns',
      {
        'status': status.dbValue,
        'last_error': error,
        'completed_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Hands an unfinished run back to the scheduler (time budget used up).
  Future<void> yieldRun(String id) async {
    await _db.raw.update(
      'campaigns',
      {'status': CampaignStatus.scheduled.dbValue, 'heartbeat_at': null},
      where: 'id = ? AND status = ?',
      whereArgs: [id, CampaignStatus.running.dbValue],
    );
  }

  Future<CampaignStatus?> currentStatus(String id) async {
    final rows = await _db.raw.query(
      'campaigns',
      columns: ['status'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty
        ? null
        : CampaignStatus.fromDb(rows.first['status'] as String);
  }
}
