import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../security/secret_storage.dart';
import 'evolution_api_client.dart';

/// A chat thread as stored on the Evolution API server for the connected
/// WhatsApp number (`POST /chat/findChats/{instance}`).
class LiveChat {
  const LiveChat({
    required this.remoteJid,
    required this.displayName,
    required this.phoneDigits,
    required this.isGroup,
    required this.lastMessagePreview,
    required this.lastMessageFromMe,
    required this.lastMessageAt,
    this.profilePicUrl,
    this.unreadCount = 0,
  });

  final String remoteJid;
  final String displayName;

  /// Best-known phone number (digits only), empty when WhatsApp hides it.
  final String phoneDigits;
  final bool isGroup;
  final String lastMessagePreview;
  final bool lastMessageFromMe;
  final DateTime? lastMessageAt;
  final String? profilePicUrl;
  final int unreadCount;

  LiveChat copyWithUnread(int unread) => LiveChat(
    remoteJid: remoteJid,
    displayName: displayName,
    phoneDigits: phoneDigits,
    isGroup: isGroup,
    lastMessagePreview: lastMessagePreview,
    lastMessageFromMe: lastMessageFromMe,
    lastMessageAt: lastMessageAt,
    profilePicUrl: profilePicUrl,
    unreadCount: unread,
  );

  factory LiveChat.fromJson(
    Map<String, dynamic> json, {
    Map<String, String> contactNames = const {},
  }) {
    final jid = json['remoteJid']?.toString() ?? '';
    final last = json['lastMessage'] is Map<String, dynamic>
        ? json['lastMessage'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final key = last['key'] is Map<String, dynamic>
        ? last['key'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final fromMe = key['fromMe'] == true;
    final isGroup = jid.endsWith('@g.us');

    final altJid = key['remoteJidAlt']?.toString() ?? '';
    var phone = '';
    if (jid.endsWith('@s.whatsapp.net')) {
      phone = jidUser(jid);
    } else if (altJid.endsWith('@s.whatsapp.net')) {
      phone = jidUser(altJid);
    } else if (!fromMe &&
        !isGroup &&
        (key['senderPn']?.toString() ?? '').endsWith('@s.whatsapp.net')) {
      phone = jidUser(key['senderPn'].toString());
    }

    String? name = contactNames[jid];
    name ??= contactNames[altJid];
    name ??= _nonEmpty(json['pushName']);
    if (name == null && !fromMe && !isGroup) {
      name = _nonEmpty(last['pushName']);
    }
    name ??= phone.isNotEmpty
        ? '+$phone'
        : (isGroup ? 'Group ${jidUser(jid)}' : jidUser(jid));

    final ts = last['messageTimestamp'];
    DateTime? at;
    if (ts is num && ts > 0) {
      at = DateTime.fromMillisecondsSinceEpoch(ts.toInt() * 1000);
    } else if (json['updatedAt'] != null) {
      at = DateTime.tryParse(json['updatedAt'].toString())?.toLocal();
    }

    final unread = json['unreadCount'];
    return LiveChat(
      remoteJid: jid,
      displayName: name,
      phoneDigits: phone,
      isGroup: isGroup,
      lastMessagePreview: describeMessage(last),
      lastMessageFromMe: fromMe,
      lastMessageAt: at,
      profilePicUrl: _nonEmpty(json['profilePicUrl']),
      unreadCount: unread is num ? unread.toInt() : 0,
    );
  }
}

class LiveMessage {
  const LiveMessage({
    required this.id,
    required this.fromMe,
    required this.senderName,
    required this.text,
    required this.messageType,
    required this.timestamp,
    this.status,
  });

  final String id;
  final bool fromMe;
  final String senderName;
  final String text;
  final String messageType;
  final DateTime? timestamp;
  final String? status;

  factory LiveMessage.fromJson(Map<String, dynamic> json) {
    final key = json['key'] is Map<String, dynamic>
        ? json['key'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final ts = json['messageTimestamp'];
    String? status;
    final updates = json['MessageUpdate'];
    if (updates is List && updates.isNotEmpty && updates.last is Map) {
      status = (updates.last as Map)['status']?.toString();
    }
    status ??= json['status']?.toString();
    return LiveMessage(
      id: (key['id'] ?? json['id'] ?? '').toString(),
      fromMe: key['fromMe'] == true,
      senderName: _nonEmpty(json['pushName']) ?? '',
      text: describeMessage(json),
      messageType: json['messageType']?.toString() ?? '',
      timestamp: ts is num && ts > 0
          ? DateTime.fromMillisecondsSinceEpoch(ts.toInt() * 1000)
          : null,
      status: status,
    );
  }
}

class LiveMessagePage {
  const LiveMessagePage({
    required this.messages,
    required this.currentPage,
    required this.totalPages,
    required this.total,
  });

  /// Messages in the order the server returned them (newest first).
  final List<LiveMessage> messages;
  final int currentPage;
  final int totalPages;
  final int total;

  bool get hasMore => currentPage < totalPages;
}

String jidUser(String jid) {
  final at = jid.indexOf('@');
  final user = at < 0 ? jid : jid.substring(0, at);
  final colon = user.indexOf(':');
  return colon < 0 ? user : user.substring(0, colon);
}

String? _nonEmpty(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

/// Turns an Evolution/Baileys message record into a short readable line.
String describeMessage(Map<String, dynamic> record) {
  final type = record['messageType']?.toString() ?? '';
  final msg = record['message'] is Map<String, dynamic>
      ? record['message'] as Map<String, dynamic>
      : const <String, dynamic>{};

  String? caption(String field) {
    final m = msg[field];
    if (m is Map<String, dynamic>) return _nonEmpty(m['caption']);
    return null;
  }

  switch (type) {
    case 'conversation':
      return _nonEmpty(msg['conversation']) ?? '';
    case 'extendedTextMessage':
      final m = msg['extendedTextMessage'];
      return m is Map<String, dynamic> ? (_nonEmpty(m['text']) ?? '') : '';
    case 'imageMessage':
      final c = caption('imageMessage');
      return c == null ? '📷 Photo' : '📷 $c';
    case 'videoMessage':
      final c = caption('videoMessage');
      return c == null ? '🎥 Video' : '🎥 $c';
    case 'audioMessage':
      return '🎤 Voice message';
    case 'documentMessage':
    case 'documentWithCaptionMessage':
      final d = msg['documentMessage'];
      final name = d is Map<String, dynamic> ? _nonEmpty(d['fileName']) : null;
      return '📄 ${name ?? 'Document'}';
    case 'stickerMessage':
      return '🏷️ Sticker';
    case 'locationMessage':
      return '📍 Location';
    case 'contactMessage':
    case 'contactsArrayMessage':
      return '👤 Contact card';
    case 'reactionMessage':
      final r = msg['reactionMessage'];
      final emoji = r is Map<String, dynamic> ? _nonEmpty(r['text']) : null;
      return 'Reacted ${emoji ?? ''}'.trim();
    case 'pollCreationMessage':
    case 'pollCreationMessageV3':
      return '📊 Poll';
    case 'viewOnceMessage':
    case 'viewOnceMessageV2':
      return '👁️ View-once media';
    case 'protocolMessage':
      return '(message deleted or edited)';
    case 'templateMessage':
    case 'interactiveMessage':
    case 'buttonsMessage':
    case 'listMessage':
      return '🧩 Interactive message';
  }
  final conv = _nonEmpty(msg['conversation']);
  if (conv != null) return conv;
  return type.isEmpty ? '(empty message)' : '($type)';
}

/// Read-only access to the chats and messages already stored on the
/// Evolution API server. Nothing here sends anything to WhatsApp.
/// Breakdown of the chat count, shown in the chats tab.
class ChatCountStats {
  const ChatCountStats({
    required this.fromServer,
    required this.emptyHidden,
    required this.systemHidden,
    required this.duplicatesMerged,
    required this.groups,
    required this.hiddenNumber,
    required this.shown,
  });

  final int fromServer;
  final int emptyHidden;
  final int systemHidden;
  final int duplicatesMerged;
  final int groups;

  /// People chats where WhatsApp hides the phone number (LID only).
  final int hiddenNumber;
  final int shown;
}

class EvolutionChatApi {
  EvolutionChatApi({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 40),
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Duration timeout;

  /// How the last [fetchChats] arrived at its count.
  ChatCountStats? lastStats;

  String _base(String baseUrl) {
    var b = baseUrl.trim();
    while (b.endsWith('/')) {
      b = b.substring(0, b.length - 1);
    }
    return b;
  }

  Future<dynamic> _post({
    required String baseUrl,
    required String path,
    required String instanceName,
    required String apiKey,
    required Map<String, dynamic> body,
  }) async {
    final inst = Uri.encodeComponent(instanceName.trim());
    final uri = Uri.parse('${_base(baseUrl)}/$path/$inst');
    try {
      final res = await _http
          .post(
            uri,
            headers: {
              'apikey': apiKey.trim(),
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return jsonDecode(utf8.decode(res.bodyBytes));
      }
      final kind = switch (res.statusCode) {
        401 || 403 => EvolutionErrorKind.invalidApiKey,
        404 => EvolutionErrorKind.instanceNotFound,
        429 => EvolutionErrorKind.rateLimited,
        _ => EvolutionErrorKind.serverError,
      };
      throw EvolutionApiException(
        kind: kind,
        message: redactSecret(
          'Evolution API returned HTTP ${res.statusCode} for $path.',
          apiKey,
        ),
        httpStatus: res.statusCode,
      );
    } on EvolutionApiException {
      rethrow;
    } on TimeoutException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Timed out loading data from Evolution API.',
      );
    } on SocketException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Network unavailable. Check your internet connection.',
      );
    } on FormatException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.serverError,
        message: 'Evolution API returned an unreadable response.',
      );
    }
  }

  /// Saved contact names keyed by JID (only contacts that have a name).
  Future<Map<String, String>> fetchContactNames({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  }) async {
    final decoded = await _post(
      baseUrl: baseUrl,
      path: 'chat/findContacts',
      instanceName: instanceName,
      apiKey: apiKey,
      body: {'where': <String, dynamic>{}},
    );
    final names = <String, String>{};
    if (decoded is List) {
      for (final c in decoded.whereType<Map<String, dynamic>>()) {
        final jid = c['remoteJid']?.toString() ?? '';
        final name = _nonEmpty(c['pushName']);
        if (jid.isNotEmpty && name != null) names[jid] = name;
      }
    }
    return names;
  }

  /// All chats on the connected number, most recent first.
  Future<List<LiveChat>> fetchChats({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  }) async {
    final results = await Future.wait([
      _post(
        baseUrl: baseUrl,
        path: 'chat/findChats',
        instanceName: instanceName,
        apiKey: apiKey,
        body: const {},
      ),
      fetchContactNames(
        baseUrl: baseUrl,
        instanceName: instanceName,
        apiKey: apiKey,
      ).catchError((_) => <String, String>{}),
    ]);
    final decoded = results[0];
    final names = results[1] as Map<String, String>;
    if (decoded is! List) return const [];

    final raw = decoded.whereType<Map<String, dynamic>>().toList();
    var empty = 0, hiddenSystem = 0;
    final chats = <LiveChat>[];
    for (final j in raw) {
      // The server also returns "chats" synced from the address book that
      // never had a message; WhatsApp itself does not list those.
      if (j['lastMessage'] is! Map || (j['lastMessage'] as Map).isEmpty) {
        empty++;
        continue;
      }
      final c = LiveChat.fromJson(j, contactNames: names);
      if (c.remoteJid.isEmpty ||
          c.remoteJid == 'status@broadcast' ||
          c.remoteJid.endsWith('@newsletter')) {
        hiddenSystem++;
        continue;
      }
      chats.add(c);
    }

    // The server can hold the same conversation twice (phone JID + LID).
    // Newest first, then keep one entry per person: same phone number means
    // same chat, whatever JID it was stored under.
    chats.sort((a, b) {
      final at = a.lastMessageAt?.millisecondsSinceEpoch ?? 0;
      final bt = b.lastMessageAt?.millisecondsSinceEpoch ?? 0;
      return bt.compareTo(at);
    });
    final byKey = <String, LiveChat>{};
    for (final c in chats) {
      final key = !c.isGroup && c.phoneDigits.isNotEmpty
          ? 'phone:${c.phoneDigits}'
          : c.remoteJid;
      final kept = byKey[key];
      if (kept == null) {
        byKey[key] = c;
      } else if (c.unreadCount > 0) {
        byKey[key] = kept.copyWithUnread(kept.unreadCount + c.unreadCount);
      }
    }
    final result = byKey.values.toList();
    lastStats = ChatCountStats(
      fromServer: raw.length,
      emptyHidden: empty,
      systemHidden: hiddenSystem,
      duplicatesMerged: chats.length - result.length,
      groups: result.where((c) => c.isGroup).length,
      hiddenNumber: result
          .where((c) => !c.isGroup && c.phoneDigits.isEmpty)
          .length,
      shown: result.length,
    );
    return result;
  }

  /// Whether one saved number is registered on WhatsApp
  /// (`POST /chat/whatsappNumbers/{instance}`). Deliberately single-number:
  /// it is meant for checking a contact you already have, not for bulk lookups.
  Future<bool> isOnWhatsApp({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required String numberDigits,
  }) async {
    final decoded = await _post(
      baseUrl: baseUrl,
      path: 'chat/whatsappNumbers',
      instanceName: instanceName,
      apiKey: apiKey,
      body: {
        'numbers': [numberDigits],
      },
    );
    if (decoded is List) {
      for (final r in decoded.whereType<Map<String, dynamic>>()) {
        if (r['exists'] == true) return true;
      }
    }
    return false;
  }

  /// One page of messages for [remoteJid], newest first.
  Future<LiveMessagePage> fetchMessages({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required String remoteJid,
    int page = 1,
    int pageSize = 50,
  }) async {
    final decoded = await _post(
      baseUrl: baseUrl,
      path: 'chat/findMessages',
      instanceName: instanceName,
      apiKey: apiKey,
      body: {
        'where': {
          'key': {'remoteJid': remoteJid},
        },
        'page': page,
        'offset': pageSize,
      },
    );

    var records = const <dynamic>[];
    var current = page;
    var pages = page;
    var total = 0;
    if (decoded is Map<String, dynamic>) {
      final m = decoded['messages'];
      if (m is Map<String, dynamic>) {
        records = m['records'] as List<dynamic>? ?? const [];
        current = (m['currentPage'] as num?)?.toInt() ?? page;
        pages = (m['pages'] as num?)?.toInt() ?? page;
        total = (m['total'] as num?)?.toInt() ?? records.length;
      }
    } else if (decoded is List) {
      records = decoded;
      total = decoded.length;
    }

    return LiveMessagePage(
      messages: records
          .whereType<Map<String, dynamic>>()
          .map(LiveMessage.fromJson)
          .toList(),
      currentPage: current,
      totalPages: pages,
      total: total,
    );
  }
}
