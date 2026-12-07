import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wa_send_desk/core/database/app_database.dart';
import 'package:wa_send_desk/features/chats/chat_models.dart';
import 'package:wa_send_desk/features/chats/chat_parser.dart';
import 'package:wa_send_desk/features/chats/chats_repository.dart';
import 'package:wa_send_desk/features/contacts/contacts_repository.dart';

void main() {
  sqfliteFfiInit();

  group('WhatsAppChatParser', () {
    test('parses Android multiline, Unicode, and system lines', () {
      const raw = '''
14/01/2025, 09:15 - Messages and calls are end-to-end encrypted.
14/01/2025, 09:16 - Ava Keller: Hi! 😊
14/01/2025, 09:17 - Desk Operator: Line 1
Line 2 continued
''';
      final parsed = WhatsAppChatParser.parse(
        fileName: 'ava.txt',
        content: raw,
      );

      expect(parsed.isDateAmbiguous, isFalse);
      expect(parsed.validMessageCount, 2);
      expect(parsed.unsupportedCount, 1);
      expect(parsed.messages[1].content, 'Hi! 😊');
      expect(parsed.messages[2].content, 'Line 1\nLine 2 continued');
    });

    test('parses iOS bracketed format with AM/PM and narrow space', () {
      const raw =
          '[15/01/2025, 11:02:10\u202FAM] Clara Moss: Good morning!\n'
          '[15/01/2025, 1:05:44\u202FPM] Desk Operator: Hello!';
      final parsed = WhatsAppChatParser.parse(
        fileName: 'clara_ios.txt',
        content: raw,
      );

      expect(parsed.validMessageCount, 2);
      expect(parsed.messages[0].timestamp.hour, 11);
      expect(parsed.messages[1].timestamp.hour, 13);
    });

    test('detects ambiguous dates and respects dayFirst vs monthFirst', () {
      const raw = '03/04/2025, 10:00 - Ava: Hello';

      final dayFirst = WhatsAppChatParser.parse(
        fileName: 'ambig.txt',
        content: raw,
        dateOrder: DateOrderPreference.dayFirst,
      );
      expect(dayFirst.isDateAmbiguous, isTrue);
      expect(dayFirst.messages.first.timestamp.day, 3);
      expect(dayFirst.messages.first.timestamp.month, 4);

      final monthFirst = WhatsAppChatParser.parse(
        fileName: 'ambig.txt',
        content: raw,
        dateOrder: DateOrderPreference.monthFirst,
      );
      expect(monthFirst.isDateAmbiguous, isTrue);
      expect(monthFirst.messages.first.timestamp.month, 3);
      expect(monthFirst.messages.first.timestamp.day, 4);
    });
  });

  group('ChatsRepository re-import deduplication', () {
    late AppDatabase db;
    late ChatsRepository chatsRepo;
    late ContactsRepository contactsRepo;

    setUp(() async {
      db = await AppDatabase.openForTest(databaseFactoryFfi);
      chatsRepo = ChatsRepository(db);
      contactsRepo = ContactsRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      're-importing same chat skips duplicates and never grants consent',
      () async {
        const raw = '''
14/01/2025, 09:16 - Ava Keller: Hi +1 415 555 0134!
14/01/2025, 09:17 - Desk Operator: Hello Ava
''';
        final parsed = WhatsAppChatParser.parse(
          fileName: 'ava.txt',
          content: raw,
        );

        final first = await chatsRepo.importParsedChat(
          parsed: parsed,
          title: 'Ava Chat',
          operatorSenderName: 'Desk Operator',
        );
        expect(first.insertedCount, 2);
        expect(first.skippedDuplicates, 0);

        final second = await chatsRepo.importParsedChat(
          parsed: parsed,
          title: 'Ava Chat',
          operatorSenderName: 'Desk Operator',
        );
        expect(second.insertedCount, 0);
        expect(second.skippedDuplicates, 2);

        // Importing a chat must not auto-create or opt-in any contact.
        final contacts = await contactsRepo.getAll();
        expect(contacts, isEmpty);
      },
    );
  });
}
