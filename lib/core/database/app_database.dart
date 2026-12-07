import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._(this._db);

  static const int currentVersion = 4;
  final Database _db;

  Database get raw => _db;

  static Future<AppDatabase> openDefault() async {
    final dir = await getDatabasesPath();
    final dbPath = p.join(dir, 'wa_send_desk.db');
    final db = await openDatabase(
      dbPath,
      version: currentVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return AppDatabase._(db);
  }

  static Future<AppDatabase> openForTest(DatabaseFactory factory) async {
    final db = await factory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: currentVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _createV2Tables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS contact_groups (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS contact_group_members (
        group_id TEXT NOT NULL,
        contact_id TEXT NOT NULL,
        added_at TEXT NOT NULL,
        PRIMARY KEY (group_id, contact_id),
        FOREIGN KEY (group_id) REFERENCES contact_groups(id) ON DELETE CASCADE,
        FOREIGN KEY (contact_id) REFERENCES contacts(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS campaigns (
        id TEXT PRIMARY KEY,
        sender_scope TEXT NOT NULL,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        message_text TEXT NOT NULL DEFAULT '',
        media_path TEXT NOT NULL DEFAULT '',
        media_mime TEXT NOT NULL DEFAULT '',
        target_type TEXT NOT NULL,
        target_group_id TEXT,
        target_contact_ids TEXT NOT NULL DEFAULT '[]',
        pending_contact_ids TEXT,
        scheduled_at TEXT NOT NULL,
        status TEXT NOT NULL,
        batch_id TEXT,
        last_error TEXT,
        sent_count INTEGER NOT NULL DEFAULT 0,
        failed_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        started_at TEXT,
        heartbeat_at TEXT,
        completed_at TEXT
      )
    ''');
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE contacts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone_e164 TEXT NOT NULL UNIQUE,
        opt_in_status TEXT NOT NULL,
        opt_in_source TEXT NOT NULL DEFAULT '',
        opt_in_date TEXT NOT NULL DEFAULT '',
        tags TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE chat_threads (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        operator_sender_name TEXT NOT NULL DEFAULT '',
        linked_contact_id TEXT,
        source_file_name TEXT NOT NULL,
        imported_at TEXT NOT NULL,
        message_count INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (linked_contact_id) REFERENCES contacts(id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE chat_messages (
        id TEXT PRIMARY KEY,
        thread_id TEXT NOT NULL,
        sender_name TEXT NOT NULL,
        content TEXT NOT NULL,
        timestamp_iso TEXT NOT NULL,
        dedup_hash TEXT NOT NULL UNIQUE,
        is_unsupported_line INTEGER NOT NULL DEFAULT 0,
        raw_line TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (thread_id) REFERENCES chat_threads(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE drafts (
        id TEXT PRIMARY KEY,
        sender_scope TEXT NOT NULL,
        mode TEXT NOT NULL,
        message_type TEXT NOT NULL,
        template_name TEXT NOT NULL DEFAULT '',
        template_language TEXT NOT NULL DEFAULT 'en_US',
        template_components_json TEXT NOT NULL DEFAULT '[]',
        freeform_text TEXT NOT NULL DEFAULT '',
        variable_values_json TEXT NOT NULL DEFAULT '{}',
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE send_batches (
        id TEXT PRIMARY KEY,
        sender_scope TEXT NOT NULL,
        mode TEXT NOT NULL,
        message_type TEXT NOT NULL,
        template_name TEXT NOT NULL DEFAULT '',
        template_language TEXT NOT NULL DEFAULT '',
        preview_summary TEXT NOT NULL DEFAULT '',
        total_count INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        completed_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE send_attempts (
        id TEXT PRIMARY KEY,
        batch_id TEXT NOT NULL,
        contact_id TEXT NOT NULL,
        recipient_name TEXT NOT NULL,
        recipient_phone TEXT NOT NULL,
        status TEXT NOT NULL,
        meta_message_id TEXT,
        error_code TEXT,
        error_message TEXT,
        resolved_payload_summary TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL,
        FOREIGN KEY (batch_id) REFERENCES send_batches(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE test_number_batches (
        id TEXT PRIMARY KEY,
        prefix_six TEXT NOT NULL,
        requested_count INTEGER NOT NULL,
        excluded_original INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE test_numbers (
        id TEXT PRIMARY KEY,
        batch_id TEXT NOT NULL,
        full_digits TEXT NOT NULL,
        formatted_display TEXT NOT NULL,
        verification_status TEXT NOT NULL DEFAULT 'unverified',
        whatsapp_jid TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (batch_id) REFERENCES test_number_batches(id) ON DELETE CASCADE
      )
    ''');

    await _createV2Tables(db);
    await _addV4Columns(db);
  }

  /// Campaign progress breakdown and live status text.
  static Future<void> _addV4Columns(DatabaseExecutor db) async {
    await db.execute(
      'ALTER TABLE campaigns ADD COLUMN skipped_count INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute(
      'ALTER TABLE campaigns ADD COLUMN unknown_count INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('ALTER TABLE campaigns ADD COLUMN live_notice TEXT');
  }

  static Future<void> _onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await _createV2Tables(db);
    }
    if (oldVersion < 3) {
      await db.execute(
        "ALTER TABLE test_numbers ADD COLUMN verification_status TEXT NOT NULL DEFAULT 'unverified'",
      );
      await db.execute('ALTER TABLE test_numbers ADD COLUMN whatsapp_jid TEXT');
    }
    if (oldVersion < 4) {
      await _addV4Columns(db);
    }
  }

  Future<void> clearAllLocalData() async {
    await _db.transaction((txn) async {
      await txn.delete('campaigns');
      await txn.delete('contact_group_members');
      await txn.delete('contact_groups');
      await txn.delete('test_numbers');
      await txn.delete('test_number_batches');
      await txn.delete('send_attempts');
      await txn.delete('send_batches');
      await txn.delete('drafts');
      await txn.delete('chat_messages');
      await txn.delete('chat_threads');
      await txn.delete('contacts');
      await txn.delete('settings');
    });
  }

  Future<void> close() => _db.close();
}
