enum DateOrderPreference {
  dayFirst('DD/MM/YYYY (Day first)'),
  monthFirst('MM/DD/YYYY (Month first)');

  const DateOrderPreference(this.label);
  final String label;
}

class ParsedChatMessage {
  const ParsedChatMessage({
    required this.senderName,
    required this.content,
    required this.timestamp,
    required this.dedupHash,
    this.isUnsupportedLine = false,
    this.rawLine = '',
  });

  final String senderName;
  final String content;
  final DateTime timestamp;
  final String dedupHash;
  final bool isUnsupportedLine;
  final String rawLine;
}

class ParsedChatImport {
  const ParsedChatImport({
    required this.fileName,
    required this.messages,
    required this.isDateAmbiguous,
    required this.detectedSenders,
    required this.suggestedTitle,
  });

  final String fileName;
  final List<ParsedChatMessage> messages;
  final bool isDateAmbiguous;
  final List<String> detectedSenders;
  final String suggestedTitle;

  int get validMessageCount =>
      messages.where((m) => !m.isUnsupportedLine).length;
  int get unsupportedCount => messages.where((m) => m.isUnsupportedLine).length;
}

class ChatThread {
  const ChatThread({
    required this.id,
    required this.title,
    this.operatorSenderName = '',
    this.linkedContactId,
    required this.sourceFileName,
    required this.importedAt,
    required this.messageCount,
  });

  final String id;
  final String title;
  final String operatorSenderName;
  final String? linkedContactId;
  final String sourceFileName;
  final DateTime importedAt;
  final int messageCount;

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'title': title,
    'operator_sender_name': operatorSenderName,
    'linked_contact_id': linkedContactId,
    'source_file_name': sourceFileName,
    'imported_at': importedAt.toIso8601String(),
    'message_count': messageCount,
  };

  factory ChatThread.fromDbMap(Map<String, dynamic> map) {
    return ChatThread(
      id: map['id'] as String,
      title: map['title'] as String,
      operatorSenderName: map['operator_sender_name'] as String? ?? '',
      linkedContactId: map['linked_contact_id'] as String?,
      sourceFileName: map['source_file_name'] as String,
      importedAt: DateTime.parse(map['imported_at'] as String),
      messageCount: (map['message_count'] as int?) ?? 0,
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.threadId,
    required this.senderName,
    required this.content,
    required this.timestamp,
    required this.dedupHash,
    this.isUnsupportedLine = false,
    this.rawLine = '',
  });

  final String id;
  final String threadId;
  final String senderName;
  final String content;
  final DateTime timestamp;
  final String dedupHash;
  final bool isUnsupportedLine;
  final String rawLine;

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'thread_id': threadId,
    'sender_name': senderName,
    'content': content,
    'timestamp_iso': timestamp.toIso8601String(),
    'dedup_hash': dedupHash,
    'is_unsupported_line': isUnsupportedLine ? 1 : 0,
    'raw_line': rawLine,
  };

  factory ChatMessage.fromDbMap(Map<String, dynamic> map) {
    return ChatMessage(
      id: map['id'] as String,
      threadId: map['thread_id'] as String,
      senderName: map['sender_name'] as String,
      content: map['content'] as String,
      timestamp: DateTime.parse(map['timestamp_iso'] as String),
      dedupHash: map['dedup_hash'] as String,
      isUnsupportedLine: (map['is_unsupported_line'] as int? ?? 0) == 1,
      rawLine: map['raw_line'] as String? ?? '',
    );
  }
}
