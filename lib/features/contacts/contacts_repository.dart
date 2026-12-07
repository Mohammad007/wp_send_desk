import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/utils/auto_name.dart';
import '../../core/utils/csv_utils.dart';
import '../../core/utils/phone_normalizer.dart';
import 'contact_models.dart';

class ContactsRepository {
  ContactsRepository(this._db);

  final AppDatabase _db;
  static const Uuid _uuid = Uuid();

  Future<List<Contact>> getAll() async {
    final rows = await _db.raw.query(
      'contacts',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Contact.fromDbMap).toList();
  }

  Future<Contact?> getById(String id) async {
    final rows = await _db.raw.query(
      'contacts',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Contact.fromDbMap(rows.first);
  }

  Future<Contact?> getByPhone(String e164) async {
    final rows = await _db.raw.query(
      'contacts',
      where: 'phone_e164 = ?',
      whereArgs: [e164],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Contact.fromDbMap(rows.first);
  }

  Future<void> upsertContact(Contact contact) async {
    await _db.raw.insert(
      'contacts',
      contact.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteContact(String id) async {
    await _db.raw.delete('contacts', where: 'id = ?', whereArgs: [id]);
  }

  static const _nameHeaders = {
    'name',
    'full name',
    'full_name',
    'contact name',
  };
  static const _phoneHeaders = {
    'mobile',
    'mobile number',
    'mobile_number',
    'mobile no',
    'phone',
    'phone number',
    'phone_number',
    'number',
    'contact',
    'whatsapp',
  };

  /// Excel in many locales saves with `;`, some tools with tabs.
  static String _guessDelimiter(String content) {
    final firstLine = content.split('\n').first;
    var best = ',';
    var bestCount = ','.allMatches(firstLine).length;
    for (final d in const [';', '\t']) {
      final n = d.allMatches(firstLine).length;
      if (n > bestCount) {
        best = d;
        bestCount = n;
      }
    }
    return best;
  }

  /// "Mobile No." / "MOBILE_NUMBER" / " Phone " -> "mobile no", "mobile number", "phone".
  static String _normHeader(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static bool _looksLikePhoneHeader(String h) =>
      _phoneHeaders.contains(h) ||
      (RegExp(
            r'\b(mobile|mob|phone|number|no|whatsapp|cell|contact|tel)\b',
          ).hasMatch(h) &&
          !h.contains('name'));

  /// Parses a CSV with two columns: `name,mobile` (Indian mobile numbers).
  /// A header row is optional; extra columns are ignored.
  Future<CsvImportPreviewResult> previewCsvImport({
    required String csvContent,
  }) async {
    // Files saved for Excel (including this app's exports) start with a BOM.
    final content = csvContent.startsWith('﻿')
        ? csvContent.substring(1)
        : csvContent;
    final table = CsvUtils.parse(content, delimiter: _guessDelimiter(content));
    if (table.isEmpty) {
      return const CsvImportPreviewResult(
        rows: [],
        headerError: 'The selected CSV file is empty.',
      );
    }

    final header = table.first.map((c) => _normHeader(c.toString())).toList();
    // Several headers can look like a number ("S.No", "Mobile No"): take the
    // one whose first value really is a mobile number.
    final phoneCandidates = [
      for (var i = 0; i < header.length; i++)
        if (_looksLikePhoneHeader(header[i])) i,
    ];
    var phoneIdx = phoneCandidates.isEmpty ? -1 : phoneCandidates.first;
    if (table.length > 1) {
      final sample = table[1];
      for (final i in phoneCandidates) {
        if (i < sample.length &&
            PhoneNormalizer.normalizeIndia(sample[i].toString()).isValid) {
          phoneIdx = i;
          break;
        }
      }
    }
    // Prefer an exact "name" header, else any header mentioning a name.
    var nameIdx = header.indexWhere(_nameHeaders.contains);
    if (nameIdx == phoneIdx) nameIdx = -1;
    if (nameIdx == -1) {
      for (var i = 0; i < header.length; i++) {
        if (i != phoneIdx && header[i].contains('name')) {
          nameIdx = i;
          break;
        }
      }
    }
    var firstDataRow = 1;
    // Optional: files exported from this app carry each contact's status,
    // so a "Don't message" contact stays that way after re-import.
    final statusIdx = header.indexOf('status');

    if (phoneIdx == -1) {
      // No header row: find the column holding a mobile number in row 1.
      final first = table.first.map((c) => c.toString().trim()).toList();
      phoneIdx = first.indexWhere(
        (c) => PhoneNormalizer.normalizeIndia(c).isValid,
      );
      if (phoneIdx == -1) {
        final seen = table.first.map((c) => c.toString().trim()).join(' | ');
        return CsvImportPreviewResult(
          rows: const [],
          headerError:
              'Could not find a mobile number column. Use two columns: '
              'name and mobile (e.g. "name,mobile").\n\nFirst row: $seen',
        );
      }
      firstDataRow = 0;
      nameIdx = -1;
      // The name is the first other cell with letters (skips serial numbers).
      final letters = RegExp(r'[A-Za-z\u0900-\u097F]');
      for (var i = 0; i < first.length; i++) {
        if (i != phoneIdx && letters.hasMatch(first[i])) {
          nameIdx = i;
          break;
        }
      }
    }

    final existing = await getAll();
    final seenPhones = <String>{for (final c in existing) c.phoneE164};
    final previews = <CsvContactRowPreview>[];
    // Rows without a name become Test-01, Test-02, ... (after any Test-NN
    // already saved).
    final namer = AutoNamer(existing.map((c) => c.name));

    for (var i = firstDataRow; i < table.length; i++) {
      final row = table[i];
      if (row.every((c) => c.toString().trim().isEmpty)) continue;

      String cell(int idx) =>
          (idx >= 0 && idx < row.length) ? row[idx].toString().trim() : '';

      final rawName = cell(nameIdx);
      final rawPhone = cell(phoneIdx);
      final rowNumber = i + 1;

      final normalized = PhoneNormalizer.normalizeIndia(rawPhone);
      if (!normalized.isValid || normalized.e164 == null) {
        previews.add(
          CsvContactRowPreview(
            rowNumber: rowNumber,
            rawName: rawName,
            rawPhone: rawPhone,
            optInStatus: OptInStatus.optedIn,
            status: CsvRowValidationStatus.invalid,
            errorMessage: normalized.error ?? 'Invalid mobile number',
          ),
        );
        continue;
      }

      final e164 = normalized.e164!;
      final isDuplicate = !seenPhones.add(e164);
      // Saved numbers keep their saved name, so only new ones use a number.
      final name = isDuplicate ? rawName : namer.orNext(rawName);
      final rawStatus = cell(statusIdx);
      final optIn = rawStatus.isEmpty
          ? OptInStatus.optedIn
          : OptInStatus.fromDb(rawStatus);
      previews.add(
        CsvContactRowPreview(
          rowNumber: rowNumber,
          rawName: name,
          rawPhone: rawPhone,
          normalizedPhone: e164,
          optInStatus: optIn,
          optInSource: 'CSV import',
          status: isDuplicate
              ? CsvRowValidationStatus.duplicate
              : CsvRowValidationStatus.valid,
          errorMessage: isDuplicate ? 'Number already saved' : null,
        ),
      );
    }

    return CsvImportPreviewResult(rows: previews);
  }

  /// Finds a contact by number or creates one (used for campaign numbers and
  /// adding WhatsApp chats to groups).
  Future<Contact> findOrCreateByPhone({
    required String e164,
    required String name,
    String source = 'Added manually',
    OptInStatus optInStatus = OptInStatus.optedIn,
  }) async {
    final existing = await getByPhone(e164);
    if (existing != null) return existing;
    final now = DateTime.now();
    final contact = Contact(
      id: _uuid.v4(),
      name: name.trim().isEmpty
          ? PhoneNormalizer.displayIndia(e164)
          : name.trim(),
      phoneE164: e164,
      optInStatus: optInStatus,
      optInSource: source,
      createdAt: now,
      updatedAt: now,
    );
    await upsertContact(contact);
    return contact;
  }

  Future<int> saveValidCsvRows(List<CsvContactRowPreview> validRows) async {
    final now = DateTime.now();
    var inserted = 0;
    await _db.raw.transaction((txn) async {
      for (final row in validRows) {
        if (row.status != CsvRowValidationStatus.valid ||
            row.normalizedPhone == null) {
          continue;
        }
        final contact = Contact(
          id: _uuid.v4(),
          name: row.rawName,
          phoneE164: row.normalizedPhone!,
          optInStatus: row.optInStatus,
          optInSource: row.optInSource,
          optInDate: row.optInDate,
          tags: row.tags,
          createdAt: now,
          updatedAt: now,
        );
        await txn.insert(
          'contacts',
          contact.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        inserted++;
      }
    });
    return inserted;
  }
}
