import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'chat_models.dart';
import 'chats_repository.dart';

class ChatsController extends StateNotifier<AsyncValue<List<ChatThread>>> {
  ChatsController(this._repo) : super(const AsyncValue.loading()) {
    refresh();
  }

  final ChatsRepository _repo;

  Future<void> refresh() async {
    try {
      final list = await _repo.getThreads();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<({ChatThread thread, int insertedCount, int skippedDuplicates})>
  importChat({
    required ParsedChatImport parsed,
    required String title,
    required String operatorSenderName,
    String? linkedContactId,
  }) async {
    final result = await _repo.importParsedChat(
      parsed: parsed,
      title: title,
      operatorSenderName: operatorSenderName,
      linkedContactId: linkedContactId,
    );
    await refresh();
    return result;
  }

  Future<List<ChatMessage>> loadMessages(String threadId) {
    return _repo.getMessagesForThread(threadId);
  }

  Future<void> updateLinkAndOwner({
    required String threadId,
    String? contactId,
    required String operatorSenderName,
  }) async {
    await _repo.linkThreadToContact(
      threadId: threadId,
      contactId: contactId,
      operatorSenderName: operatorSenderName,
    );
    await refresh();
  }

  Future<void> deleteThread(String threadId) async {
    await _repo.deleteThread(threadId);
    await refresh();
  }
}
