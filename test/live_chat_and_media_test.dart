import 'package:flutter_test/flutter_test.dart';
import 'package:wa_send_desk/core/evolution_api/evolution_api_client.dart';
import 'package:wa_send_desk/core/evolution_api/evolution_chat_api.dart';

void main() {
  group('LiveChat.fromJson', () {
    test('uses contact name, then alt phone JID for LID chats', () {
      final json = {
        'remoteJid': '1266159@lid',
        'pushName': null,
        'lastMessage': {
          'key': {
            'fromMe': false,
            'remoteJid': '1266159@lid',
            'remoteJidAlt': '911234567890@s.whatsapp.net',
          },
          'pushName': 'Asha',
          'messageType': 'conversation',
          'message': {'conversation': 'Hello'},
          'messageTimestamp': 1700000000,
        },
      };

      final named = LiveChat.fromJson(
        json,
        contactNames: {'1266159@lid': 'Saved Name'},
      );
      expect(named.displayName, 'Saved Name');
      expect(named.phoneDigits, '911234567890');
      expect(named.lastMessagePreview, 'Hello');

      final fallback = LiveChat.fromJson(json);
      expect(fallback.displayName, 'Asha');
    });

    test('does not use own pushName when last message is from me', () {
      final chat = LiveChat.fromJson({
        'remoteJid': '919999999999@s.whatsapp.net',
        'lastMessage': {
          'key': {'fromMe': true},
          'pushName': 'Me',
          'messageType': 'imageMessage',
          'message': {
            'imageMessage': {'caption': 'Offer'},
          },
        },
      });
      expect(chat.displayName, '+919999999999');
      expect(chat.lastMessagePreview, '📷 Offer');
    });
  });

  test('media send request targets sendMedia with caption', () {
    const req = EvolutionSendRequest(
      numberDigits: '919999999999',
      isTemplate: false,
      textBody: 'Hi Asha',
      mediaBase64: 'QUJD',
      mediaMimeType: 'image/png',
      mediaFileName: 'banner.png',
    );
    expect(req.endpointPath, 'message/sendMedia');
    final p = req.toPayload();
    expect(p['mediatype'], 'image');
    expect(p['caption'], 'Hi Asha');
    expect(p['media'], 'QUJD');
    expect(p['mimetype'], 'image/png');

    const text = EvolutionSendRequest(
      numberDigits: '919999999999',
      isTemplate: false,
      textBody: 'Hi',
    );
    expect(text.endpointPath, 'message/sendText');
  });
}
