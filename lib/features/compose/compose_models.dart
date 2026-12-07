import 'dart:convert';
import 'dart:typed_data';

import '../contacts/contact_models.dart';

/// What the operator is composing: plain text, a poster image with a
/// caption, or an approved template.
enum ComposeKind {
  text('Text', 'text'),
  poster('Poster + Text', 'poster'),
  template('Template', 'template');

  const ComposeKind(this.label, this.storageKey);
  final String label;
  final String storageKey;

  bool get hasImage => this == poster;

  /// Preview aspect ratio for the picked image.
  double get previewAspectRatio => 4 / 5;

  static ComposeKind fromStorage(String? key) {
    // "banner" was merged into poster; old drafts and campaigns keep working.
    if (key == 'banner') return ComposeKind.poster;
    return ComposeKind.values.firstWhere(
      (k) => k.storageKey == key,
      orElse: () => ComposeKind.text,
    );
  }
}

/// An image picked in Compose, sent through `/message/sendMedia`.
class ComposeMedia {
  const ComposeMedia({
    required this.kind,
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  /// WhatsApp rejects images above 5 MB.
  static const int maxBytes = 5 * 1024 * 1024;

  final ComposeKind kind;
  final Uint8List bytes;
  final String fileName;
  final String mimeType;

  String get sizeLabel {
    final kb = bytes.length / 1024;
    return kb < 1024
        ? '${kb.toStringAsFixed(0)} KB'
        : '${(kb / 1024).toStringAsFixed(1)} MB';
  }

  static String? mimeTypeFor(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
  }
}

class MessageDraft {
  const MessageDraft({
    required this.id,
    required this.senderScope,
    required this.mode,
    required this.isTemplate,
    this.templateName = '',
    this.templateLanguage = 'en_US',
    this.templateBodyPreview = '',
    this.freeformText = '',
    this.parameterValues = const [],
    required this.updatedAt,
    ComposeKind? kind,
    this.mediaPath = '',
  }) : kind = kind ?? (isTemplate ? ComposeKind.template : ComposeKind.text);

  final String id;
  final String senderScope;
  final String mode;
  final bool isTemplate;
  final String templateName;
  final String templateLanguage;
  final String templateBodyPreview;
  final String freeformText;
  final List<String> parameterValues;
  final DateTime updatedAt;
  final ComposeKind kind;

  /// Local path of the poster image, if any (may no longer exist).
  final String mediaPath;

  Map<String, dynamic> toDbMap() => {
    'id': id,
    'sender_scope': senderScope,
    'mode': mode,
    'message_type': isTemplate ? 'template' : 'text',
    'template_name': templateName,
    'template_language': templateLanguage,
    'template_components_json': jsonEncode({
      'body': templateBodyPreview,
      'kind': kind.storageKey,
      'mediaPath': mediaPath,
    }),
    'freeform_text': freeformText,
    'variable_values_json': jsonEncode(parameterValues),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory MessageDraft.fromDbMap(Map<String, dynamic> map) {
    final compRaw = map['template_components_json'] as String? ?? '{}';
    var bodyPreview = '';
    String? kindKey;
    var mediaPath = '';
    try {
      final decoded = jsonDecode(compRaw);
      if (decoded is Map<String, dynamic>) {
        bodyPreview = decoded['body'] as String? ?? '';
        kindKey = decoded['kind'] as String?;
        mediaPath = decoded['mediaPath'] as String? ?? '';
      }
    } catch (_) {}
    final isTemplate = map['message_type'] == 'template';

    final varsRaw = map['variable_values_json'] as String? ?? '[]';
    var params = <String>[];
    try {
      final decoded = jsonDecode(varsRaw);
      if (decoded is List<dynamic>) {
        params = decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}

    return MessageDraft(
      id: map['id'] as String,
      senderScope: map['sender_scope'] as String,
      mode: map['mode'] as String,
      isTemplate: isTemplate,
      kind: kindKey == null
          ? (isTemplate ? ComposeKind.template : ComposeKind.text)
          : ComposeKind.fromStorage(kindKey),
      mediaPath: mediaPath,
      templateName: map['template_name'] as String? ?? '',
      templateLanguage: map['template_language'] as String? ?? 'en_US',
      templateBodyPreview: bodyPreview,
      freeformText: map['freeform_text'] as String? ?? '',
      parameterValues: params,
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

class PersonalizationResult {
  const PersonalizationResult({
    required this.resolvedText,
    required this.unresolvedTokens,
  });

  final String resolvedText;
  final List<String> unresolvedTokens;

  bool get isValid => unresolvedTokens.isEmpty;
}

/// Resolves allowlisted personalization placeholders (`{name}`, `{phone}`)
/// and detects any unresolved `{...}` tokens so sends are blocked safely.
class PersonalizationEngine {
  const PersonalizationEngine._();

  static final RegExp _singleBraceToken = RegExp(r'(?<!\{)\{([^{}]+)\}(?!\})');
  static final RegExp _doubleBraceToken = RegExp(r'\{\{(\d+)\}\}');

  static PersonalizationResult resolveText(
    String templateText, {
    required String recipientName,
    required String recipientPhone,
  }) {
    final replaced = templateText.replaceAllMapped(_singleBraceToken, (match) {
      final key = match.group(1)?.trim().toLowerCase() ?? '';
      return switch (key) {
        'name' => recipientName.trim(),
        'phone' => recipientPhone.trim(),
        _ => match.group(0)!,
      };
    });

    final unresolved = _singleBraceToken
        .allMatches(replaced)
        .map((m) => m.group(0)!)
        .toSet()
        .toList();

    return PersonalizationResult(
      resolvedText: replaced,
      unresolvedTokens: unresolved,
    );
  }

  static List<String> resolveTemplateParameters(
    List<String> rawParameters, {
    required String recipientName,
    required String recipientPhone,
  }) {
    return rawParameters
        .map(
          (p) => resolveText(
            p,
            recipientName: recipientName,
            recipientPhone: recipientPhone,
          ).resolvedText,
        )
        .toList();
  }

  static List<String> findUnresolvedInParameters(
    List<String> rawParameters, {
    required String recipientName,
    required String recipientPhone,
  }) {
    final issues = <String>[];
    for (var i = 0; i < rawParameters.length; i++) {
      final raw = rawParameters[i].trim();
      if (raw.isEmpty) {
        issues.add('Parameter {{${i + 1}}} is empty');
        continue;
      }
      final res = resolveText(
        raw,
        recipientName: recipientName,
        recipientPhone: recipientPhone,
      );
      if (!res.isValid) {
        issues.addAll(res.unresolvedTokens);
      }
    }
    return issues;
  }

  static String renderTemplatePreview({
    required String templateBody,
    required List<String> resolvedParameters,
  }) {
    if (templateBody.trim().isEmpty) {
      if (resolvedParameters.isEmpty) {
        return '(Template without local body preview)';
      }
      return 'Parameters: ${resolvedParameters.join(' | ')}';
    }
    return templateBody.replaceAllMapped(_doubleBraceToken, (match) {
      final idx = int.tryParse(match.group(1) ?? '');
      if (idx == null || idx < 1 || idx > resolvedParameters.length) {
        return match.group(0)!;
      }
      return resolvedParameters[idx - 1];
    });
  }

  static String contactSummary(Contact contact) =>
      '${contact.name} (${contact.phoneE164})';
}
