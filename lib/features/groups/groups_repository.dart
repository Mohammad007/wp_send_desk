import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../contacts/contact_models.dart';

/// A local broadcast list of saved contacts (not a WhatsApp group).
class ContactGroup {
  const ContactGroup({
    required this.id,
    required this.name,
    required this.createdAt,
    this.memberCount = 0,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final int memberCount;

  factory ContactGroup.fromDbMap(Map<String, dynamic> map) => ContactGroup(
    id: map['id'] as String,
    name: map['name'] as String,
    createdAt: DateTime.parse(map['created_at'] as String),
    memberCount: (map['member_count'] as int?) ?? 0,
  );
}

class GroupsRepository {
  GroupsRepository(this._db);

  final AppDatabase _db;
  static const Uuid _uuid = Uuid();

  Future<List<ContactGroup>> getAll() async {
    final rows = await _db.raw.rawQuery('''
      SELECT g.id, g.name, g.created_at, COUNT(m.contact_id) AS member_count
      FROM contact_groups g
      LEFT JOIN contact_group_members m ON m.group_id = g.id
      GROUP BY g.id
      ORDER BY g.name COLLATE NOCASE ASC
    ''');
    return rows.map(ContactGroup.fromDbMap).toList();
  }

  Future<ContactGroup?> getById(String id) async {
    final all = await getAll();
    for (final g in all) {
      if (g.id == id) return g;
    }
    return null;
  }

  Future<ContactGroup> create(String name) async {
    final group = ContactGroup(
      id: _uuid.v4(),
      name: name.trim(),
      createdAt: DateTime.now(),
    );
    await _db.raw.insert('contact_groups', {
      'id': group.id,
      'name': group.name,
      'created_at': group.createdAt.toIso8601String(),
    });
    return group;
  }

  Future<void> rename(String id, String name) async {
    await _db.raw.update(
      'contact_groups',
      {'name': name.trim()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(String id) async {
    await _db.raw.delete('contact_groups', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Contact>> getMembers(String groupId) async {
    final rows = await _db.raw.rawQuery(
      '''
      SELECT c.* FROM contacts c
      JOIN contact_group_members m ON m.contact_id = c.id
      WHERE m.group_id = ?
      ORDER BY c.name COLLATE NOCASE ASC
    ''',
      [groupId],
    );
    return rows.map(Contact.fromDbMap).toList();
  }

  Future<int> addMembers(String groupId, Iterable<String> contactIds) async {
    final now = DateTime.now().toIso8601String();
    var added = 0;
    await _db.raw.transaction((txn) async {
      final rows = await txn.query(
        'contact_group_members',
        columns: ['contact_id'],
        where: 'group_id = ?',
        whereArgs: [groupId],
      );
      final existing = {for (final r in rows) r['contact_id'] as String};
      for (final id in contactIds) {
        if (!existing.add(id)) continue;
        await txn.insert('contact_group_members', {
          'group_id': groupId,
          'contact_id': id,
          'added_at': now,
        });
        added++;
      }
    });
    return added;
  }

  Future<void> removeMember(String groupId, String contactId) async {
    await _db.raw.delete(
      'contact_group_members',
      where: 'group_id = ? AND contact_id = ?',
      whereArgs: [groupId, contactId],
    );
  }
}
