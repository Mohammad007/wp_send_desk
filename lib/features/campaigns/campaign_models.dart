import 'dart:convert';

import '../compose/compose_models.dart';

enum CampaignTarget {
  single('single', 'One number'),
  multiple('multiple', 'Multiple numbers'),
  group('group', 'Group');

  const CampaignTarget(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static CampaignTarget fromDb(String raw) => CampaignTarget.values.firstWhere(
    (t) => t.dbValue == raw,
    orElse: () => CampaignTarget.multiple,
  );
}

enum CampaignStatus {
  scheduled('scheduled', 'Scheduled'),
  running('running', 'Sending'),
  completed('completed', 'Completed'),
  withIssues('with_issues', 'Completed with issues'),
  failed('failed', 'Failed'),
  cancelled('cancelled', 'Cancelled');

  const CampaignStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isFinished =>
      this == completed ||
      this == withIssues ||
      this == failed ||
      this == cancelled;

  static CampaignStatus fromDb(String raw) => CampaignStatus.values.firstWhere(
    (s) => s.dbValue == raw,
    orElse: () => CampaignStatus.failed,
  );
}

class Campaign {
  const Campaign({
    required this.id,
    required this.senderScope,
    required this.name,
    required this.kind,
    required this.messageText,
    this.mediaPath = '',
    this.mediaMime = '',
    required this.target,
    this.targetGroupId,
    this.targetContactIds = const [],
    this.pendingContactIds,
    required this.scheduledAt,
    required this.status,
    this.lastError,
    this.sentCount = 0,
    this.failedCount = 0,
    this.skippedCount = 0,
    this.unknownCount = 0,
    this.liveNotice,
    required this.createdAt,
    this.startedAt,
    this.heartbeatAt,
    this.completedAt,
  });

  final String id;
  final String senderScope;
  final String name;

  /// [ComposeKind.text] or [ComposeKind.poster].
  final ComposeKind kind;
  final String messageText;

  /// Copy of the image inside app storage (readable in the background).
  final String mediaPath;
  final String mediaMime;
  final CampaignTarget target;
  final String? targetGroupId;

  /// Contacts chosen for [CampaignTarget.single] / [CampaignTarget.multiple].
  final List<String> targetContactIds;

  /// Recipients still to send to; `null` until the campaign first starts
  /// (group members are resolved at that moment).
  final List<String>? pendingContactIds;
  final DateTime scheduledAt;
  final CampaignStatus status;
  final String? lastError;
  final int sentCount;

  /// Every number that did not get the message (skipped + unknown + rejected).
  final int failedCount;

  /// Part of [failedCount]: not sent on purpose ("Don't message" etc.).
  final int skippedCount;

  /// Part of [failedCount]: the server never confirmed (timeouts).
  final int unknownCount;

  /// Live status while running, e.g. "No internet, retrying in 10s".
  final String? liveNotice;
  final DateTime createdAt;
  final DateTime? startedAt;
  final DateTime? heartbeatAt;
  final DateTime? completedAt;

  bool get hasImage => kind.hasImage && mediaPath.isNotEmpty;

  static List<String> _decodeIds(Object? raw) {
    if (raw == null) return const [];
    try {
      final d = jsonDecode(raw as String);
      if (d is List) return d.map((e) => e.toString()).toList();
    } catch (_) {}
    return const [];
  }

  static DateTime? _date(Object? v) =>
      v == null ? null : DateTime.tryParse(v as String);

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'sender_scope': senderScope,
    'name': name,
    'kind': kind.storageKey,
    'message_text': messageText,
    'media_path': mediaPath,
    'media_mime': mediaMime,
    'target_type': target.dbValue,
    'target_group_id': targetGroupId,
    'target_contact_ids': jsonEncode(targetContactIds),
    'pending_contact_ids': pendingContactIds == null
        ? null
        : jsonEncode(pendingContactIds),
    'scheduled_at': scheduledAt.toIso8601String(),
    'status': status.dbValue,
    'last_error': lastError,
    'sent_count': sentCount,
    'failed_count': failedCount,
    'created_at': createdAt.toIso8601String(),
    'started_at': startedAt?.toIso8601String(),
    'heartbeat_at': heartbeatAt?.toIso8601String(),
    'completed_at': completedAt?.toIso8601String(),
  };

  factory Campaign.fromDbMap(Map<String, dynamic> m) => Campaign(
    id: m['id'] as String,
    senderScope: m['sender_scope'] as String,
    name: m['name'] as String,
    kind: ComposeKind.fromStorage(m['kind'] as String?),
    messageText: m['message_text'] as String? ?? '',
    mediaPath: m['media_path'] as String? ?? '',
    mediaMime: m['media_mime'] as String? ?? '',
    target: CampaignTarget.fromDb(m['target_type'] as String),
    targetGroupId: m['target_group_id'] as String?,
    targetContactIds: _decodeIds(m['target_contact_ids']),
    pendingContactIds: m['pending_contact_ids'] == null
        ? null
        : _decodeIds(m['pending_contact_ids']),
    scheduledAt: DateTime.parse(m['scheduled_at'] as String),
    status: CampaignStatus.fromDb(m['status'] as String),
    lastError: m['last_error'] as String?,
    sentCount: (m['sent_count'] as int?) ?? 0,
    failedCount: (m['failed_count'] as int?) ?? 0,
    skippedCount: (m['skipped_count'] as int?) ?? 0,
    unknownCount: (m['unknown_count'] as int?) ?? 0,
    liveNotice: m['live_notice'] as String?,
    createdAt: DateTime.parse(m['created_at'] as String),
    startedAt: _date(m['started_at']),
    heartbeatAt: _date(m['heartbeat_at']),
    completedAt: _date(m['completed_at']),
  );
}
