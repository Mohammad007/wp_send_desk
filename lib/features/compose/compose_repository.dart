import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import 'compose_models.dart';

class ComposeRepository {
  ComposeRepository(this._db);

  final AppDatabase _db;

  Future<List<MessageDraft>> getDraftsForSender(String senderScope) async {
    final rows = await _db.raw.query(
      'drafts',
      where: 'sender_scope = ?',
      whereArgs: [senderScope],
      orderBy: 'updated_at DESC',
    );
    return rows.map(MessageDraft.fromDbMap).toList();
  }

  Future<void> saveDraft(MessageDraft draft) async {
    await _db.raw.insert(
      'drafts',
      draft.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteDraft(String id) async {
    await _db.raw.delete('drafts', where: 'id = ?', whereArgs: [id]);
  }
}
