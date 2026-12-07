/// Result of normalizing a raw phone number to E.164 format.
class PhoneNormalizationResult {
  const PhoneNormalizationResult({
    required this.isValid,
    this.e164,
    this.error,
  });

  final bool isValid;
  final String? e164;
  final String? error;
}

/// Normalizes phone numbers to E.164 format (`+<digits>`) and validates syntax.
///
/// Format validation does NOT imply that a number is registered on WhatsApp.
class PhoneNormalizer {
  const PhoneNormalizer._();

  static final RegExp _nonDigitExceptPlus = RegExp(r'[^\d+]');
  static final RegExp _e164Pattern = RegExp(r'^\+[1-9]\d{6,14}$');

  /// Normalizes [rawPhone] using an explicit [explicitCountryCode] (e.g. "+1" or "91")
  /// or [defaultCountryCode] when [rawPhone] does not already include a `+` prefix.
  static PhoneNormalizationResult normalize(
    String rawPhone, {
    String? explicitCountryCode,
    String defaultCountryCode = '+1',
  }) {
    final trimmed = rawPhone.trim();
    if (trimmed.isEmpty) {
      return const PhoneNormalizationResult(
        isValid: false,
        error: 'Phone number is empty',
      );
    }

    var cleaned = trimmed.replaceAll(_nonDigitExceptPlus, '');
    if (cleaned.startsWith('00')) {
      cleaned = '+${cleaned.substring(2)}';
    }

    if (cleaned.startsWith('+')) {
      // Strip any stray '+' after index 0
      final digits = cleaned.substring(1).replaceAll('+', '');
      final candidate = '+$digits';
      return _validateCandidate(candidate);
    }

    // No '+' prefix: use explicitCountryCode if provided, else defaultCountryCode
    final ccSource =
        (explicitCountryCode != null && explicitCountryCode.trim().isNotEmpty)
        ? explicitCountryCode.trim()
        : defaultCountryCode.trim();
    final ccDigits = ccSource.replaceAll(RegExp(r'\D'), '');
    if (ccDigits.isEmpty || ccDigits.length > 3) {
      return const PhoneNormalizationResult(
        isValid: false,
        error: 'Invalid country code',
      );
    }

    var localDigits = cleaned.replaceAll('+', '');
    // Strip single leading trunk '0' when combining with a country code
    if (localDigits.startsWith('0') && localDigits.length > 1) {
      localDigits = localDigits.substring(1);
    }

    // If the operator pasted full digits already starting with ccDigits and total > 10
    final candidate = '+$ccDigits$localDigits';
    return _validateCandidate(candidate);
  }

  static final RegExp _indianMobile = RegExp(r'^[6-9]\d{9}$');

  /// Normalizes an Indian mobile number to `+91XXXXXXXXXX`.
  ///
  /// Accepts `98765 43210`, `09876543210`, `919876543210`, `+91-98765-43210`.
  static PhoneNormalizationResult normalizeIndia(String rawPhone) {
    var digits = rawPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      return const PhoneNormalizationResult(
        isValid: false,
        error: 'Mobile number is empty',
      );
    }
    if (digits.startsWith('0091')) digits = digits.substring(4);
    if (digits.length == 12 && digits.startsWith('91')) {
      digits = digits.substring(2);
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (!_indianMobile.hasMatch(digits)) {
      return const PhoneNormalizationResult(
        isValid: false,
        error: 'Enter a valid 10-digit Indian mobile number',
      );
    }
    return PhoneNormalizationResult(isValid: true, e164: '+91$digits');
  }

  /// `+919876543210` -> `98765 43210` for display.
  static String displayIndia(String e164) {
    final d = e164.replaceAll(RegExp(r'\D'), '');
    final local = d.length == 12 && d.startsWith('91') ? d.substring(2) : d;
    if (local.length != 10) return e164;
    return '+91 ${local.substring(0, 5)} ${local.substring(5)}';
  }

  static PhoneNormalizationResult _validateCandidate(String candidate) {
    if (!_e164Pattern.hasMatch(candidate)) {
      return const PhoneNormalizationResult(
        isValid: false,
        error: 'Must be a valid E.164 number (7 to 15 digits, no leading 0)',
      );
    }
    return PhoneNormalizationResult(isValid: true, e164: candidate);
  }

  /// Strips the leading `+` for Meta Cloud API `to` field if needed,
  /// or keeps E.164 digits only. Meta Cloud API accepts digits with country code.
  static String toMetaRecipient(String e164) {
    return e164.replaceAll(RegExp(r'\D'), '');
  }
}
