import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wa_send_desk/core/evolution_api/evolution_chat_api.dart';

Map<String, dynamic> _chat(
  String jid, {
  Map<String, dynamic>? last,
  int unread = 0,
}) => {'remoteJid': jid, 'unreadCount': unread, 'lastMessage': ?last};

Map<String, dynamic> _msg(String jid, int ts, {String? alt}) => {
  'key': {'remoteJid': jid, 'fromMe': false, 'remoteJidAlt': ?alt},
  'messageTimestamp': ts,
  'message': {'conversation': 'hi'},
};

void main() {
  test(
    'fetchChats drops empty chats and merges phone + LID duplicates',
    () async {
      final client = MockClient((req) async {
        if (req.url.path.contains('findContacts')) {
          return http.Response('[]', 200);
        }
        return http.Response(
          jsonEncode([
            _chat(
              '919811111111@s.whatsapp.net',
              last: _msg('919811111111@s.whatsapp.net', 100),
              unread: 1,
            ),
            _chat(
              '5555@lid',
              last: _msg('5555@lid', 200, alt: '919811111111@s.whatsapp.net'),
              unread: 2,
            ),
            _chat('919822222222@s.whatsapp.net'), // contact only, no messages
            _chat('12345@g.us', last: _msg('12345@g.us', 50)),
            _chat('status@broadcast', last: _msg('status@broadcast', 300)),
          ]),
          200,
        );
      });
      final chats = await EvolutionChatApi(
        httpClient: client,
      ).fetchChats(baseUrl: 'https://x', instanceName: 'i', apiKey: 'k');
      expect(chats.length, 2);
      expect(chats.first.remoteJid, '5555@lid'); // newest copy kept
      expect(chats.first.unreadCount, 3);
      expect(chats.last.isGroup, isTrue);
    },
  );
}
