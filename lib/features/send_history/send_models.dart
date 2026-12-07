import '../../core/utils/csv_utils.dart';

enum AttemptStatus {
  pending('pending', 'Pending'),
  inProgress('in_progress', 'In progress'),
  accepted('accepted', 'Accepted by WhatsApp'),
  rejected('rejected', 'Rejected'),
  skipped('skipped', 'Skipped'),
  unknown('unknown', 'Unknown');

  const AttemptStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static AttemptStatus fromDb(String raw) {
    return AttemptStatus.values.firstWhere(
      (s) => s.dbValue == raw,
      orElse: () => AttemptStatus.unknown,
    );
  }
}

class SendBatch {
  const SendBatch({
    required this.id,
    required this.senderScope,
    required this.mode,
    required this.messageType,
    this.templateName = '',
    this.templateLanguage = '',
    this.previewSummary = '',
    required this.totalCount,
    required this.status,
    required this.createdAt,
    this.completedAt,
  });

  final String id;
  final String senderScope;
  final String mode; // 'demo' | 'live'
  final String messageType; // 'template' | 'text'
  final String templateName;
  final String templateLanguage;
  final String previewSummary;
  final int totalCount;
  final String status; // 'running' | 'completed' | 'stopped' | 'with_issues'
  final DateTime createdAt;
  final DateTime? completedAt;

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'sender_scope': senderScope,
    'mode': mode,
    'message_type': messageType,
    'template_name': templateName,
    'template_language': templateLanguage,
    'preview_summary': previewSummary,
    'total_count': totalCount,
    'status': status,
    'created_at': createdAt.toIso8601String(),
    'completed_at': completedAt?.toIso8601String(),
  };

  factory SendBatch.fromDbMap(Map<String, dynamic> map) {
    final compStr = map['completed_at'] as String?;
    return SendBatch(
      id: map['id'] as String,
      senderScope: map['sender_scope'] as String,
      mode: map['mode'] as String,
      messageType: map['message_type'] as String,
      templateName: map['template_name'] as String? ?? '',
      templateLanguage: map['template_language'] as String? ?? '',
      previewSummary: map['preview_summary'] as String? ?? '',
      totalCount: (map['total_count'] as int?) ?? 0,
      status: map['status'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      completedAt: compStr != null ? DateTime.parse(compStr) : null,
    );
  }

  /// Exports safe batch history CSV: timestamps, recipient, status, Meta message ID,
  /// and safe error details. Excludes tokens and message bodies by default.
  static String exportSafeCsv(List<SendAttempt> attempts) {
    final rows = <List<dynamic>>[
      [
        'timestamp_utc',
        'recipient_name',
        'recipient_phone',
        'status',
        'meta_message_id',
        'error_code',
        'error_message',
      ],
      for (final a in attempts)
        [
          a.updatedAt.toUtc().toIso8601String(),
          a.recipientName,
          a.recipientPhone,
          a.status.label,
          a.metaMessageId ?? '',
          a.errorCode ?? '',
          a.errorMessage ?? '',
        ],
    ];
    return CsvUtils.encode(rows);
  }
}

class SendAttempt {
  const SendAttempt({
    required this.id,
    required this.batchId,
    required this.contactId,
    required this.recipientName,
    required this.recipientPhone,
    required this.status,
    this.metaMessageId,
    this.errorCode,
    this.errorMessage,
    this.resolvedPayloadSummary = '',
    required this.updatedAt,
  });

  final String id;
  final String batchId;
  final String contactId;
  final String recipientName;
  final String recipientPhone;
  final AttemptStatus status;
  final String? metaMessageId;
  final String? errorCode;
  final String? errorMessage;
  final String resolvedPayloadSummary;
  final DateTime updatedAt;

  bool get isRetryable =>
      status == AttemptStatus.rejected || status == AttemptStatus.pending;

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'batch_id': batchId,
    'contact_id': contactId,
    'recipient_name': recipientName,
    'recipient_phone': recipientPhone,
    'status': status.dbValue,
    'meta_message_id': metaMessageId,
    'error_code': errorCode,
    'error_message': errorMessage,
    'resolved_payload_summary': resolvedPayloadSummary,
    'updated_at': updatedAt.toIso8601String(),
  };

  factory SendAttempt.fromDbMap(Map<String, dynamic> map) {
    return SendAttempt(
      id: map['id'] as String,
      batchId: map['batch_id'] as String,
      contactId: map['contact_id'] as String,
      recipientName: map['recipient_name'] as String,
      recipientPhone: map['recipient_phone'] as String,
      status: AttemptStatus.fromDb(map['status'] as String),
      metaMessageId: map['meta_message_id'] as String?,
      errorCode: map['error_code'] as String?,
      errorMessage: map['error_message'] as String?,
      resolvedPayloadSummary: map['resolved_payload_summary'] as String? ?? '',
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}
