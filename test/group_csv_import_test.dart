import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wa_send_desk/core/database/app_database.dart';
import 'package:wa_send_desk/features/contacts/contact_models.dart';
import 'package:wa_send_desk/features/contacts/contacts_repository.dart';
import 'package:wa_send_desk/features/groups/group_csv_importer.dart';
import 'package:wa_send_desk/features/groups/groups_repository.dart';
import 'package:wa_send_desk/features/test_numbers/test_number_generator.dart';
import 'package:wa_send_desk/features/test_numbers/test_numbers_repository.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase db;
  late ContactsRepository contacts;
  late GroupsRepository groups;
  late TestNumbersRepository testNumbers;
  late GroupCsvImporter importer;

  setUp(() async {
    db = await AppDatabase.openForTest(databaseFactoryFfi);
    contacts = ContactsRepository(db);
    groups = GroupsRepository(db);
    testNumbers = TestNumbersRepository(db);
    importer = GroupCsvImporter(
      contacts: contacts,
      groups: groups,
      testNumbers: testNumbers,
    );
  });

  tearDown(() => db.close());

  test('adds new and saved numbers, skips duplicates', () async {
    final g = await groups.create('Customers');
    final saved = await contacts.findOrCreateByPhone(
      e164: '+919811111111',
      name: 'Already saved',
    );
    final member = await contacts.findOrCreateByPhone(
      e164: '+919822222222',
      name: 'Already member',
    );
    await groups.addMembers(g.id, [member.id]);

    final result = await importer.import(
      groupId: g.id,
      // BOM first, like this app's own exports.
      csvContent:
          '﻿name,number\n'
          'Rahul,9876543210\n'
          'Rahul again,+91 98765 43210\n'
          'Saved,9811111111\n'
          'Member,9822222222\n'
          'Bad,12345\n'
          ',9123456789\n',
    );

    expect(result.headerError, isNull);
    expect(result.added, 3); // Rahul, the saved contact, the unnamed row
    expect(result.repeatedInFile, 1);
    expect(result.alreadyInGroup, 1);
    expect(result.invalid, 1); // bad number
    final members = await groups.getMembers(g.id);
    final ids = members.map((c) => c.id).toSet();
    expect(ids, containsAll([saved.id, member.id]));
    expect(ids.length, 4);
    expect(members.map((c) => c.name), contains('Test-01'));
  });

  test('never adds numbers made by the Test Number Generator', () async {
    final g = await groups.create('G');
    final gen = TestNumberGenerator().generate(input: '9876500000', count: 3);
    await testNumbers.saveBatch(gen.batch, gen.numbers);
    final csv = StringBuffer('name,number\n');
    for (final n in gen.numbers) {
      csv.writeln('Someone,${n.fullDigits}');
    }

    final result = await importer.import(
      groupId: g.id,
      csvContent: csv.toString(),
    );

    expect(result.added, 0);
    expect(result.generated, 3);
    expect(await groups.getMembers(g.id), isEmpty);
  });

  test('keeps opted-out status from the file', () async {
    final g = await groups.create('G');
    await importer.import(
      groupId: g.id,
      csvContent: 'name,number,status\nPriya,9123456789,Opted-out\n',
    );
    final c = await contacts.getByPhone('+919123456789');
    expect(c?.optInStatus, OptInStatus.optedOut);
  });
}
