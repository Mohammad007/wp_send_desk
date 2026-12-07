import '../contacts/contact_models.dart';
import '../contacts/contacts_repository.dart';
import '../test_numbers/test_numbers_repository.dart';
import 'groups_repository.dart';

/// What happened to each row of a CSV imported into a group.
class GroupCsvImportResult {
  const GroupCsvImportResult({
    required this.added,
    required this.alreadyInGroup,
    required this.repeatedInFile,
    required this.invalid,
    required this.generated,
    this.headerError,
  });

  final int added;
  final int alreadyInGroup;
  final int repeatedInFile;
  final int invalid;

  /// Rows whose number came from the Test Number Generator (never added).
  final int generated;
  final String? headerError;
}

/// Reads a `name,number` CSV, saves new numbers as contacts and adds them to
/// a group. Numbers already in the group, or repeated in the file, are
/// skipped.
class GroupCsvImporter {
  GroupCsvImporter({
    required ContactsRepository contacts,
    required GroupsRepository groups,
    required TestNumbersRepository testNumbers,
  }) : _contacts = contacts,
       _groups = groups,
       _testNumbers = testNumbers;

  final ContactsRepository _contacts;
  final GroupsRepository _groups;
  final TestNumbersRepository _testNumbers;

  Future<GroupCsvImportResult> import({
    required String groupId,
    required String csvContent,
  }) async {
    final preview = await _contacts.previewCsvImport(csvContent: csvContent);
    if (preview.headerError != null) {
      return GroupCsvImportResult(
        added: 0,
        alreadyInGroup: 0,
        repeatedInFile: 0,
        invalid: 0,
        generated: 0,
        headerError: preview.headerError,
      );
    }

    final generatedDigits = await _testNumbers.allGeneratedDigits();
    final members = {
      for (final c in await _groups.getMembers(groupId)) c.phoneE164,
    };
    final seenInFile = <String>{};
    final toAdd = <String>[];
    var invalid = 0, repeated = 0, already = 0, generated = 0;

    for (final row in preview.rows) {
      final e164 = row.normalizedPhone;
      // The preview marks a number already saved in Contacts as "duplicate";
      // for a group that is fine, it only has to join the group.
      if (e164 == null || row.status == CsvRowValidationStatus.invalid) {
        invalid++;
        continue;
      }
      if (!seenInFile.add(e164)) {
        repeated++;
        continue;
      }
      if (generatedDigits.contains(e164.substring(3))) {
        generated++;
        continue;
      }
      if (members.contains(e164)) {
        already++;
        continue;
      }
      final contact = await _contacts.findOrCreateByPhone(
        e164: e164,
        name: row.rawName,
        source: 'CSV import',
        optInStatus: row.optInStatus,
      );
      toAdd.add(contact.id);
    }

    final added = await _groups.addMembers(groupId, toAdd);
    return GroupCsvImportResult(
      added: added,
      alreadyInGroup: already + (toAdd.length - added),
      repeatedInFile: repeated,
      invalid: invalid,
      generated: generated,
    );
  }
}
