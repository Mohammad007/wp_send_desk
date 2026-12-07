enum OptInStatus {
  optedIn('opted_in', 'Opted-in'),
  consentUnknown('consent_unknown', 'Consent unknown'),
  optedOut('opted_out', 'Opted-out');

  const OptInStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isEligibleForOutreach => this == OptInStatus.optedIn;

  static OptInStatus fromDb(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll('-', '_');
    return switch (normalized) {
      'opted_in' || 'optedin' || 'yes' || 'true' => OptInStatus.optedIn,
      'opted_out' ||
      'optedout' ||
      'no' ||
      'false' ||
      'unsubscribed' => OptInStatus.optedOut,
      _ => OptInStatus.consentUnknown,
    };
  }
}

class Contact {
  const Contact({
    required this.id,
    required this.name,
    required this.phoneE164,
    required this.optInStatus,
    this.optInSource = '',
    this.optInDate = '',
    this.tags = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String phoneE164;
  final OptInStatus optInStatus;
  final String optInSource;
  final String optInDate;
  final List<String> tags;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isEligibleForOutreach => optInStatus.isEligibleForOutreach;

  String get exclusionReason {
    return switch (optInStatus) {
      OptInStatus.optedIn => '',
      OptInStatus.optedOut => 'Opted out',
      OptInStatus.consentUnknown => 'Consent unknown',
    };
  }

  Contact copyWith({
    String? id,
    String? name,
    String? phoneE164,
    OptInStatus? optInStatus,
    String? optInSource,
    String? optInDate,
    List<String>? tags,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Contact(
      id: id ?? this.id,
      name: name ?? this.name,
      phoneE164: phoneE164 ?? this.phoneE164,
      optInStatus: optInStatus ?? this.optInStatus,
      optInSource: optInSource ?? this.optInSource,
      optInDate: optInDate ?? this.optInDate,
      tags: tags ?? this.tags,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'name': name,
    'phone_e164': phoneE164,
    'opt_in_status': optInStatus.dbValue,
    'opt_in_source': optInSource,
    'opt_in_date': optInDate,
    'tags': tags.join(','),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory Contact.fromDbMap(Map<String, dynamic> map) {
    final rawTags = (map['tags'] as String? ?? '').trim();
    final tags = rawTags.isEmpty
        ? <String>[]
        : rawTags
              .split(',')
              .map((t) => t.trim())
              .where((t) => t.isNotEmpty)
              .toList();
    return Contact(
      id: map['id'] as String,
      name: map['name'] as String,
      phoneE164: map['phone_e164'] as String,
      optInStatus: OptInStatus.fromDb(map['opt_in_status'] as String),
      optInSource: map['opt_in_source'] as String? ?? '',
      optInDate: map['opt_in_date'] as String? ?? '',
      tags: tags,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

enum CsvRowValidationStatus { valid, duplicate, invalid }

class CsvContactRowPreview {
  const CsvContactRowPreview({
    required this.rowNumber,
    required this.rawName,
    required this.rawPhone,
    this.normalizedPhone,
    required this.optInStatus,
    this.optInSource = '',
    this.optInDate = '',
    this.tags = const [],
    required this.status,
    this.errorMessage,
  });

  final int rowNumber;
  final String rawName;
  final String rawPhone;
  final String? normalizedPhone;
  final OptInStatus optInStatus;
  final String optInSource;
  final String optInDate;
  final List<String> tags;
  final CsvRowValidationStatus status;
  final String? errorMessage;
}

class CsvImportPreviewResult {
  const CsvImportPreviewResult({required this.rows, this.headerError});

  final List<CsvContactRowPreview> rows;
  final String? headerError;

  List<CsvContactRowPreview> get validRows =>
      rows.where((r) => r.status == CsvRowValidationStatus.valid).toList();
  List<CsvContactRowPreview> get duplicateRows =>
      rows.where((r) => r.status == CsvRowValidationStatus.duplicate).toList();
  List<CsvContactRowPreview> get invalidRows =>
      rows.where((r) => r.status == CsvRowValidationStatus.invalid).toList();
}
