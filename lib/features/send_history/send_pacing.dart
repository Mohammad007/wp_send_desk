import '../../core/database/app_database.dart';

/// How fast messages go out, chosen in Settings.
enum SendPacing {
  /// One message, then a 3 second gap.
  oneByOne('one_by_one', 'One by one', '3 sec gap after every message'),

  /// Five messages back to back, then a 5 second break.
  groupsOfFive('groups_of_5', '5 at a time', '5 messages, then a 5 sec break');

  const SendPacing(this.storageKey, this.label, this.description);
  final String storageKey;
  final String label;
  final String description;

  static const String settingsKey = 'send_pacing';

  static SendPacing fromStorage(String? key) => SendPacing.values.firstWhere(
    (p) => p.storageKey == key,
    orElse: () => SendPacing.oneByOne,
  );

  /// A fresh gap schedule for one batch. The engine calls it after every
  /// message that went out over the network.
  Duration Function() schedule() {
    var sent = 0;
    return () {
      sent++;
      return switch (this) {
        SendPacing.oneByOne => const Duration(seconds: 3),
        SendPacing.groupsOfFive =>
          sent % 5 == 0 ? const Duration(seconds: 5) : Duration.zero,
      };
    };
  }

  static Future<SendPacing> load(AppDatabase db) async {
    final rows = await db.raw.query(
      'settings',
      where: 'key = ?',
      whereArgs: [settingsKey],
    );
    return fromStorage(rows.isEmpty ? null : rows.first['value'] as String?);
  }

  Future<void> save(AppDatabase db) => db.raw.rawInsert(
    'INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)',
    [settingsKey, storageKey],
  );
}
