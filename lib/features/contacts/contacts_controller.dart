import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'contact_models.dart';
import 'contacts_repository.dart';

class ContactsController extends StateNotifier<AsyncValue<List<Contact>>> {
  ContactsController(this._repo) : super(const AsyncValue.loading()) {
    refresh();
  }

  final ContactsRepository _repo;
  static const Uuid _uuid = Uuid();

  Future<void> refresh() async {
    try {
      final list = await _repo.getAll();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> saveContact({
    String? existingId,
    required String name,
    required String phoneE164,
    required OptInStatus optInStatus,
    required String optInSource,
    required String optInDate,
    required List<String> tags,
  }) async {
    final now = DateTime.now();
    final existing = existingId != null
        ? await _repo.getById(existingId)
        : null;
    final contact = Contact(
      id: existing?.id ?? _uuid.v4(),
      name: name.trim(),
      phoneE164: phoneE164.trim(),
      optInStatus: optInStatus,
      optInSource: optInSource.trim(),
      optInDate: optInDate.trim(),
      tags: tags,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await _repo.upsertContact(contact);
    await refresh();
  }

  Future<void> deleteContact(String id) async {
    await _repo.deleteContact(id);
    await refresh();
  }

  Future<CsvImportPreviewResult> previewCsv({required String csvContent}) {
    return _repo.previewCsvImport(csvContent: csvContent);
  }

  Future<int> commitCsvImport(List<CsvContactRowPreview> validRows) async {
    final count = await _repo.saveValidCsvRows(validRows);
    await refresh();
    return count;
  }
}
