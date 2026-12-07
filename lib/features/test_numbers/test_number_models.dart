enum NumberVerificationStatus {
  unverified('unverified', 'Unverified'),
  registered('registered', 'On WhatsApp'),
  notRegistered('not_registered', 'Not on WhatsApp');

  const NumberVerificationStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static NumberVerificationStatus fromDb(String? raw) {
    return NumberVerificationStatus.values.firstWhere(
      (s) => s.dbValue == raw,
      orElse: () => NumberVerificationStatus.unverified,
    );
  }
}

class SyntheticTestNumber {
  const SyntheticTestNumber({
    required this.id,
    required this.batchId,
    required this.fullDigits,
    required this.formattedDisplay,
    this.verificationStatus = NumberVerificationStatus.unverified,
    this.whatsappJid,
    required this.createdAt,
  });

  static const String statusLabel =
      'Synthetic test number · WhatsApp status unverified';

  final String id;
  final String batchId;
  final String fullDigits;
  final String formattedDisplay;
  final NumberVerificationStatus verificationStatus;
  final String? whatsappJid;
  final DateTime createdAt;

  String get effectiveStatusLabel => switch (verificationStatus) {
    NumberVerificationStatus.unverified => statusLabel,
    NumberVerificationStatus.registered =>
      'Registered on WhatsApp${whatsappJid != null ? " ($whatsappJid)" : ""}',
    NumberVerificationStatus.notRegistered => 'Not registered on WhatsApp',
  };

  SyntheticTestNumber copyWith({
    NumberVerificationStatus? verificationStatus,
    String? whatsappJid,
  }) {
    return SyntheticTestNumber(
      id: id,
      batchId: batchId,
      fullDigits: fullDigits,
      formattedDisplay: formattedDisplay,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      whatsappJid: whatsappJid ?? this.whatsappJid,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'batch_id': batchId,
    'full_digits': fullDigits,
    'formatted_display': formattedDisplay,
    'verification_status': verificationStatus.dbValue,
    'whatsapp_jid': whatsappJid,
    'created_at': createdAt.toIso8601String(),
  };

  factory SyntheticTestNumber.fromDbMap(Map<String, dynamic> map) {
    return SyntheticTestNumber(
      id: map['id'] as String,
      batchId: map['batch_id'] as String,
      fullDigits: map['full_digits'] as String,
      formattedDisplay: map['formatted_display'] as String,
      verificationStatus: NumberVerificationStatus.fromDb(
        map['verification_status'] as String?,
      ),
      whatsappJid: map['whatsapp_jid'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class TestNumberBatch {
  const TestNumberBatch({
    required this.id,
    required this.prefixSix,
    required this.requestedCount,
    required this.excludedOriginal,
    required this.createdAt,
  });

  final String id;
  final String prefixSix;
  final int requestedCount;
  final bool excludedOriginal;
  final DateTime createdAt;

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'prefix_six': prefixSix,
    'requested_count': requestedCount,
    'excluded_original': excludedOriginal ? 1 : 0,
    'created_at': createdAt.toIso8601String(),
  };

  factory TestNumberBatch.fromDbMap(Map<String, dynamic> map) {
    return TestNumberBatch(
      id: map['id'] as String,
      prefixSix: map['prefix_six'] as String,
      requestedCount: map['requested_count'] as int,
      excludedOriginal: (map['excluded_original'] as int? ?? 1) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
