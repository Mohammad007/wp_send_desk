import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wa_send_desk/core/database/app_database.dart';
import 'package:wa_send_desk/core/utils/phone_normalizer.dart';
import 'package:wa_send_desk/features/contacts/contact_models.dart';
import 'package:wa_send_desk/features/contacts/contacts_repository.dart';

void main() {
  sqfliteFfiInit();

  group('PhoneNormalizer.normalizeIndia', () {
    test('accepts common Indian formats', () {
      for (final raw in [
        '9876543210',
        '+91 98765 43210',
        '09876543210',
        '919876543210',
        '0091-98765-43210',
      ]) {
        expect(PhoneNormalizer.normalizeIndia(raw).e164, '+919876543210');
      }
    });

    test('rejects landline-like or short numbers', () {
      expect(PhoneNormalizer.normalizeIndia('5876543210').isValid, isFalse);
      expect(PhoneNormalizer.normalizeIndia('98765').isValid, isFalse);
      expect(PhoneNormalizer.normalizeIndia('').isValid, isFalse);
    });
  });

  group('PhoneNormalizer', () {
    test('normalizes local number with explicit country code', () {
      final res = PhoneNormalizer.normalize(
        '415-555-0134',
        explicitCountryCode: '+1',
      );
      expect(res.isValid, isTrue);
      expect(res.e164, '+14155550134');
    });

    test('strips trunk 0 when combining with country code', () {
      final res = PhoneNormalizer.normalize(
        '07700 900199',
        explicitCountryCode: '44',
      );
      expect(res.isValid, isTrue);
      expect(res.e164, '+447700900199');
    });

    test('uses default country code when explicit is absent', () {
      final res = PhoneNormalizer.normalize(
        '4155550199',
        defaultCountryCode: '+1',
      );
      expect(res.isValid, isTrue);
      expect(res.e164, '+14155550199');
    });

    test('converts 00 prefix to +', () {
      final res = PhoneNormalizer.normalize('00447700900199');
      expect(res.isValid, isTrue);
      expect(res.e164, '+447700900199');
    });

    test('rejects too-short or invalid numbers', () {
      expect(PhoneNormalizer.normalize('123').isValid, isFalse);
      expect(PhoneNormalizer.normalize('').isValid, isFalse);
    });
  });

  group('ContactsRepository CSV import and deduplication', () {
    late AppDatabase db;
    late ContactsRepository repo;

    setUp(() async {
      db = await AppDatabase.openForTest(databaseFactoryFfi);
      repo = ContactsRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'previews valid, duplicate, and invalid rows and saves only valid',
      () async {
        const csv = '''
name,mobile
Rahul Sharma,9876543210
Duplicate Rahul,+91 98765 43210
Priya Verma,09123456789
Amit Kumar,919812345678
Bad Row,12345
No Name Here,
''';

        final preview = await repo.previewCsvImport(csvContent: csv);

        expect(preview.headerError, isNull);
        expect(preview.validRows.length, 3);
        expect(preview.duplicateRows.length, 1);
        expect(preview.invalidRows.length, 2);
        expect(preview.validRows.map((r) => r.normalizedPhone), [
          '+919876543210',
          '+919123456789',
          '+919812345678',
        ]);

        final savedCount = await repo.saveValidCsvRows(preview.validRows);
        expect(savedCount, 3);

        final all = await repo.getAll();
        expect(all.length, 3);
        expect(all.every((c) => c.optInStatus == OptInStatus.optedIn), isTrue);

        // Re-importing the same CSV marks all valid numbers as duplicates.
        final secondPreview = await repo.previewCsvImport(csvContent: csv);
        expect(secondPreview.validRows, isEmpty);
        expect(secondPreview.duplicateRows.length, 4);
      },
    );

    test('accepts a header-less name,mobile file', () async {
      final preview = await repo.previewCsvImport(
        csvContent: 'Rahul,9876543210\nPriya,9123456789\n',
      );
      expect(preview.headerError, isNull);
      expect(preview.validRows.length, 2);
    });

    test('re-importing an exported file keeps "Don\'t message"', () async {
      final preview = await repo.previewCsvImport(
        csvContent:
            'name,mobile,status,source\n'
            'Rahul,9876543210,Opted-in,Added manually\n'
            'Priya,9123456789,Opted-out,CSV import\n',
      );
      expect(preview.validRows.length, 2);
      expect(preview.validRows[0].optInStatus, OptInStatus.optedIn);
      expect(preview.validRows[1].optInStatus, OptInStatus.optedOut);
    });

    test('accepts Excel-style headers and separators', () async {
      for (final csv in [
        'Customer Name;Mobile No.\r\nRahul;9876543210\r\n',
        'S.No,Name,Mobile Number\n1,Rahul,9876543210\n',
        'NAME\tCONTACT NO\nRahul\t+91 98765 43210\n',
        'Mobile,Name\n9876543210,Rahul\n',
        '1,Rahul,9876543210\n',
      ]) {
        final preview = await repo.previewCsvImport(csvContent: csv);
        expect(preview.headerError, isNull, reason: csv);
        expect(preview.validRows.length, 1, reason: csv);
        expect(preview.validRows.first.rawName, 'Rahul', reason: csv);
      }
    });

    test('explains what it saw when no mobile column exists', () async {
      final preview = await repo.previewCsvImport(
        csvContent: 'Name,City\nRahul,Delhi\n',
      );
      expect(preview.headerError, contains('Name | City'));
    });

    test('rows without a name get unique Test-NN names', () async {
      await repo.upsertContact(
        Contact(
          id: 'c1',
          name: 'Test-07',
          phoneE164: '+919800000000',
          optInStatus: OptInStatus.optedIn,
          optInSource: 'x',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      final preview = await repo.previewCsvImport(
        csvContent:
            'name,mobile\n,9876543210\nRahul,9123456789\n ,9812345678\n',
      );
      expect(preview.validRows.map((r) => r.rawName).toList(), [
        'Test-08',
        'Rahul',
        'Test-09',
      ]);
      // A file with only numbers works too.
      final onlyNumbers = await repo.previewCsvImport(
        csvContent: 'mobile\n9876543210\n',
      );
      expect(onlyNumbers.headerError, isNull);
      expect(onlyNumbers.validRows.single.rawName, 'Test-08');
    });
  });
}
