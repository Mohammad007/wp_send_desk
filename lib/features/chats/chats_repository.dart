import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import 'chat_models.dart';

class ChatsRepository {
  ChatsRepository(this._db);

  final AppDatabase _db;
  static const Uuid _uuid = Uuid();

  Future<List<ChatThread>> getThreads() async {
    final rows = await _db.raw.query(
      'chat_threads',
      orderBy: 'imported_at DESC',
    );
    return rows.map(ChatThread.fromDbMap).toList();
  }

  Future<List<ChatMessage>> getMessagesForThread(String threadId) async {
    final rows = await _db.raw.query(
      'chat_messages',
      where: 'thread_id = ?',
      whereArgs: [threadId],
      orderBy: 'timestamp_iso ASC',
    );
    return rows.map(ChatMessage.fromDbMap).toList();
  }

  Future<({ChatThread thread, int insertedCount, int skippedDuplicates})>
  importParsedChat({
    required ParsedChatImport parsed,
    required String title,
    required String operatorSenderName,
    String? linkedContactId,
  }) async {
    final now = DateTime.now();

    // Reuse existing thread if same title or source file was already imported.
    final existingThreads = await _db.raw.query(
      'chat_threads',
      where: 'source_file_name = ? OR title = ?',
      whereArgs: [parsed.fileName, title],
      limit: 1,
    );

    final String threadId;
    if (existingThreads.isNotEmpty) {
      threadId = existingThreads.first['id'] as String;
      await _db.raw.update(
        'chat_threads',
        {
          'operator_sender_name': operatorSenderName,
          'linked_contact_id': linkedContactId,
          'imported_at': now.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [threadId],
      );
    } else {
      threadId = _uuid.v4();
      final thread = ChatThread(
        id: threadId,
        title: title,
        operatorSenderName: operatorSenderName,
        linkedContactId: linkedContactId,
        sourceFileName: parsed.fileName,
        importedAt: now,
        messageCount: 0,
      );
      await _db.raw.insert('chat_threads', thread.toDbMap());
    }

    var inserted = 0;
    var duplicates = 0;

    await _db.raw.transaction((txn) async {
      for (final msg in parsed.messages) {
        final chatMsg = ChatMessage(
          id: _uuid.v4(),
          threadId: threadId,
          senderName: msg.senderName,
          content: msg.content,
          timestamp: msg.timestamp,
          dedupHash: msg.dedupHash,
          isUnsupportedLine: msg.isUnsupportedLine,
          rawLine: msg.rawLine,
        );
        final rowId = await txn.insert(
          'chat_messages',
          chatMsg.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (rowId > 0) {
          inserted++;
        } else {
          duplicates++;
        }
      }

      final countRes = await txn.rawQuery(
        'SELECT COUNT(*) as cnt FROM chat_messages WHERE thread_id = ? AND is_unsupported_line = 0',
        [threadId],
      );
      final totalCount = Sqflite.firstIntValue(countRes) ?? 0;
      await txn.update(
        'chat_threads',
        {'message_count': totalCount},
        where: 'id = ?',
        whereArgs: [threadId],
      );
    });

    final updatedRow = await _db.raw.query(
      'chat_threads',
      where: 'id = ?',
      whereArgs: [threadId],
      limit: 1,
    );
    return (
      thread: ChatThread.fromDbMap(updatedRow.first),
      insertedCount: inserted,
      skippedDuplicates: duplicates,
    );
  }

  Future<void> linkThreadToContact({
    required String threadId,
    String? contactId,
    required String operatorSenderName,
  }) async {
    await _db.raw.update(
      'chat_threads',
      {
        'linked_contact_id': contactId,
        'operator_sender_name': operatorSenderName,
      },
      where: 'id = ?',
      whereArgs: [threadId],
    );
  }

  Future<void> deleteThread(String threadId) async {
    await _db.raw.delete(
      'chat_threads',
      where: 'id = ?',
      whereArgs: [threadId],
    );
  }
}
