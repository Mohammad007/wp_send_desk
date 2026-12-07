import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../security/secret_storage.dart';

enum EvolutionErrorKind {
  invalidApiKey,
  instanceNotFound,
  instanceDisconnected,
  rateLimited,
  networkError,
  unknownOutcome,
  serverError,
}

class EvolutionApiException implements Exception {
  const EvolutionApiException({
    required this.kind,
    required this.message,
    this.httpStatus,
  });

  final EvolutionErrorKind kind;
  final String message;
  final int? httpStatus;

  @override
  String toString() =>
      'EvolutionApiException($kind, status=$httpStatus): $message';
}

class EvolutionInstanceSummary {
  const EvolutionInstanceSummary({
    required this.instanceName,
    required this.connectionStatus,
    this.ownerJid,
  });

  final String instanceName;
  final String connectionStatus;
  final String? ownerJid;

  factory EvolutionInstanceSummary.fromJson(Map<String, dynamic> json) {
    final instanceObj = json['instance'] is Map<String, dynamic>
        ? json['instance'] as Map<String, dynamic>
        : json;
    return EvolutionInstanceSummary(
      instanceName: (instanceObj['instanceName'] ?? instanceObj['name'] ?? '')
          .toString(),
      connectionStatus:
          (instanceObj['connectionStatus'] ??
                  instanceObj['state'] ??
                  instanceObj['status'] ??
                  'unknown')
              .toString(),
      ownerJid: instanceObj['ownerJid']?.toString(),
    );
  }
}

class EvolutionConnectionResult {
  const EvolutionConnectionResult({
    required this.baseUrl,
    required this.instanceName,
    required this.state,
  });

  final String baseUrl;
  final String instanceName;
  final String state;

  bool get isOpen => state.toLowerCase() == 'open';
}

class EvolutionTemplate {
  const EvolutionTemplate({
    required this.name,
    required this.language,
    required this.status,
    required this.category,
    this.bodyText = '',
    this.bodyParameterCount = 0,
  });

  final String name;
  final String language;
  final String status;
  final String category;
  final String bodyText;
  final int bodyParameterCount;

  factory EvolutionTemplate.fromJson(Map<String, dynamic> json) {
    final components = json['components'] as List<dynamic>? ?? const [];
    var body = '';
    var paramCount = 0;
    for (final c in components) {
      if (c is Map<String, dynamic> &&
          (c['type']?.toString().toUpperCase() == 'BODY')) {
        body = c['text']?.toString() ?? '';
        paramCount = RegExp(
          r'\{\{\d+\}\}',
        ).allMatches(body).map((m) => m.group(0)).toSet().length;
        break;
      }
    }
    return EvolutionTemplate(
      name: json['name']?.toString() ?? '',
      language: json['language']?.toString() ?? 'en_US',
      status: json['status']?.toString() ?? 'APPROVED',
      category: json['category']?.toString() ?? 'UTILITY',
      bodyText: body,
      bodyParameterCount: paramCount,
    );
  }
}

class EvolutionSendRequest {
  const EvolutionSendRequest({
    required this.numberDigits,
    required this.isTemplate,
    this.textBody,
    this.templateName,
    this.languageCode,
    this.bodyParameters = const [],
    this.delayMs = 1200,
    this.mediaBase64,
    this.mediaMimeType,
    this.mediaFileName,
  });

  final String numberDigits;
  final bool isTemplate;
  final String? textBody;
  final String? templateName;
  final String? languageCode;
  final List<String> bodyParameters;
  final int delayMs;

  /// Raw base64 image (no `data:` prefix). When set, the request is sent to
  /// `/message/sendMedia` with [textBody] as the caption.
  final String? mediaBase64;
  final String? mediaMimeType;
  final String? mediaFileName;

  bool get isMedia => !isTemplate && (mediaBase64?.isNotEmpty ?? false);

  String get endpointPath => isTemplate
      ? 'message/sendTemplate'
      : (isMedia ? 'message/sendMedia' : 'message/sendText');

  Map<String, dynamic> toPayload() {
    if (isTemplate) {
      final components = <Map<String, dynamic>>[];
      if (bodyParameters.isNotEmpty) {
        components.add({
          'type': 'body',
          'parameters': bodyParameters
              .map((p) => {'type': 'text', 'text': p})
              .toList(),
        });
      }
      return {
        'number': numberDigits,
        'name': templateName ?? '',
        'language': languageCode ?? 'en_US',
        'components': components,
      };
    }

    if (isMedia) {
      return {
        'number': numberDigits,
        'mediatype': 'image',
        'mimetype': mediaMimeType ?? 'image/jpeg',
        'caption': textBody ?? '',
        'media': mediaBase64,
        'fileName': mediaFileName ?? 'image.jpg',
        'delay': delayMs,
      };
    }

    return {
      'number': numberDigits,
      'text': textBody ?? '',
      'delay': delayMs,
      'linkPreview': false,
    };
  }
}

/// True when [error] means the connection was never made (DNS lookup failed,
/// network unreachable, connection refused), so nothing was sent.
bool isConnectFailure(Object error) {
  final text = error.toString().toLowerCase();
  const markers = [
    'failed host lookup',
    'no address associated with hostname',
    'network is unreachable',
    'connection refused',
    'no route to host',
    'connection failed',
    'software caused connection abort',
  ];
  return markers.any(text.contains);
}

class EvolutionSendResponse {
  const EvolutionSendResponse({
    required this.accepted,
    this.messageId,
    this.errorKind,
    this.errorCode,
    this.errorMessage,
    this.notSent = false,
  });

  final bool accepted;
  final String? messageId;
  final EvolutionErrorKind? errorKind;
  final String? errorCode;
  final String? errorMessage;

  bool get isOutcomeUnknown => errorKind == EvolutionErrorKind.unknownOutcome;

  /// The request never reached the server (no internet, DNS failure), so
  /// the message was certainly not sent and can be retried safely.
  final bool notSent;
  bool get isAuthFailure => errorKind == EvolutionErrorKind.invalidApiKey;
  bool get isRateLimited => errorKind == EvolutionErrorKind.rateLimited;

  factory EvolutionSendResponse.accepted({required String messageId}) {
    return EvolutionSendResponse(accepted: true, messageId: messageId);
  }

  factory EvolutionSendResponse.rejected({
    required EvolutionErrorKind kind,
    required String message,
    String? errorCode,
  }) {
    return EvolutionSendResponse(
      accepted: false,
      errorKind: kind,
      errorCode: errorCode,
      errorMessage: message,
    );
  }

  factory EvolutionSendResponse.networkUnavailable({required String message}) {
    return EvolutionSendResponse(
      accepted: false,
      errorKind: EvolutionErrorKind.networkError,
      errorMessage: message,
      notSent: true,
    );
  }

  factory EvolutionSendResponse.unknownOutcome({required String message}) {
    return EvolutionSendResponse(
      accepted: false,
      errorKind: EvolutionErrorKind.unknownOutcome,
      errorMessage: message,
    );
  }
}

abstract class EvolutionApiClient {
  Future<List<EvolutionInstanceSummary>> fetchInstances({
    required String baseUrl,
    required String apiKey,
  });

  Future<EvolutionConnectionResult> verifyConnection({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  });

  Future<List<EvolutionTemplate>> fetchTemplates({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  });

  Future<EvolutionSendResponse> sendMessage({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required EvolutionSendRequest request,
  });

  Future<List<WhatsAppNumberCheckResult>> checkWhatsAppNumbers({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required List<String> numbers,
  });
}

class WhatsAppNumberCheckResult {
  const WhatsAppNumberCheckResult({
    required this.number,
    required this.exists,
    this.jid,
  });

  final String number;
  final bool exists;
  final String? jid;

  factory WhatsAppNumberCheckResult.fromJson(Map<String, dynamic> json) {
    return WhatsAppNumberCheckResult(
      number: (json['number'] ?? '').toString(),
      exists: json['exists'] == true,
      jid: json['jid']?.toString(),
    );
  }
}

class HttpEvolutionApiClient implements EvolutionApiClient {
  HttpEvolutionApiClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 25),
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Duration timeout;

  String _cleanBase(String baseUrl) {
    var trimmed = baseUrl.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  @override
  Future<List<EvolutionInstanceSummary>> fetchInstances({
    required String baseUrl,
    required String apiKey,
  }) async {
    final base = _cleanBase(baseUrl);
    final uri = Uri.parse('$base/instance/fetchInstances');
    try {
      final res = await _http
          .get(
            uri,
            headers: {'apikey': apiKey.trim(), 'Accept': 'application/json'},
          )
          .timeout(timeout);

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .map(EvolutionInstanceSummary.fromJson)
              .where((i) => i.instanceName.isNotEmpty)
              .toList();
        }
        return const [];
      }
      throw _parseHttpError(res.statusCode, res.body, apiKey);
    } on EvolutionApiException {
      rethrow;
    } on TimeoutException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Timed out connecting to Evolution API server.',
      );
    } on SocketException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Network unavailable or invalid Evolution API URL.',
      );
    } catch (e) {
      throw EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: redactSecret('Failed to fetch instances: $e', apiKey),
      );
    }
  }

  @override
  Future<EvolutionConnectionResult> verifyConnection({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  }) async {
    final base = _cleanBase(baseUrl);
    final inst = Uri.encodeComponent(instanceName.trim());
    final uri = Uri.parse('$base/instance/connectionState/$inst');

    try {
      final res = await _http
          .get(
            uri,
            headers: {'apikey': apiKey.trim(), 'Accept': 'application/json'},
          )
          .timeout(timeout);

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        var state = 'unknown';
        if (decoded is Map<String, dynamic>) {
          final instObj = decoded['instance'];
          if (instObj is Map<String, dynamic>) {
            state = (instObj['state'] ?? instObj['connectionStatus'] ?? 'open')
                .toString();
          } else {
            state = (decoded['state'] ?? 'open').toString();
          }
        }
        return EvolutionConnectionResult(
          baseUrl: base,
          instanceName: instanceName.trim(),
          state: state,
        );
      }
      throw _parseHttpError(res.statusCode, res.body, apiKey);
    } on EvolutionApiException {
      rethrow;
    } on TimeoutException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Connection timed out while contacting Evolution API.',
      );
    } on SocketException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Network unavailable. Check API Base URL and internet.',
      );
    } catch (e) {
      throw EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: redactSecret('Verification failed: $e', apiKey),
      );
    }
  }

  @override
  Future<List<EvolutionTemplate>> fetchTemplates({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  }) async {
    final base = _cleanBase(baseUrl);
    final inst = Uri.encodeComponent(instanceName.trim());
    final uri = Uri.parse('$base/template/find/$inst');

    try {
      final res = await _http
          .get(
            uri,
            headers: {'apikey': apiKey.trim(), 'Accept': 'application/json'},
          )
          .timeout(timeout);

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .map(EvolutionTemplate.fromJson)
              .toList();
        }
        if (decoded is Map<String, dynamic> && decoded['data'] is List) {
          return (decoded['data'] as List)
              .whereType<Map<String, dynamic>>()
              .map(EvolutionTemplate.fromJson)
              .toList();
        }
        return const [];
      }
      throw _parseHttpError(res.statusCode, res.body, apiKey);
    } on EvolutionApiException {
      rethrow;
    } on TimeoutException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Timed out loading templates.',
      );
    } on SocketException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Network error while loading templates.',
      );
    } catch (e) {
      throw EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: redactSecret('Failed to load templates: $e', apiKey),
      );
    }
  }

  @override
  Future<EvolutionSendResponse> sendMessage({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required EvolutionSendRequest request,
  }) async {
    final base = _cleanBase(baseUrl);
    final inst = Uri.encodeComponent(instanceName.trim());
    final uri = Uri.parse('$base/${request.endpointPath}/$inst');

    try {
      final res = await _http
          .post(
            uri,
            headers: {
              'apikey': apiKey.trim(),
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(request.toPayload()),
          )
          .timeout(request.isMedia ? timeout * 3 : timeout);

      if (res.statusCode >= 200 && res.statusCode < 300) {
        String msgId = 'evo.accepted';
        try {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic>) {
            final key = decoded['key'];
            if (key is Map<String, dynamic> && key['id'] != null) {
              msgId = key['id'].toString();
            } else if (decoded['id'] != null) {
              msgId = decoded['id'].toString();
            }
          }
        } catch (_) {}
        return EvolutionSendResponse.accepted(messageId: msgId);
      }

      final err = _parseHttpError(res.statusCode, res.body, apiKey);
      if (kDebugMode) {
        debugPrint(
          'WA_SEND ${request.endpointPath} -> HTTP ${res.statusCode}: '
          '${redactSecret(err.message, apiKey)}',
        );
      }
      return EvolutionSendResponse.rejected(
        kind: err.kind,
        message: err.message,
        errorCode: res.statusCode.toString(),
      );
    } on TimeoutException {
      if (kDebugMode) debugPrint('WA_SEND ${request.endpointPath} -> timeout');
      return EvolutionSendResponse.unknownOutcome(
        message:
            'Request timed out after submission. Outcome is unknown; do not auto-resend.',
      );
    } catch (e) {
      // package:http wraps socket errors in ClientException, so classify by
      // message. These happen before anything is sent: safe to retry.
      if (isConnectFailure(e)) {
        if (kDebugMode) debugPrint('WA_SEND no network: $e');
        return EvolutionSendResponse.networkUnavailable(
          message: 'No internet connection. The message was not sent.',
        );
      }
      if (kDebugMode) debugPrint('WA_SEND ambiguous: $e');
      if (e is SocketException) {
        return EvolutionSendResponse.unknownOutcome(
          message:
              'Connection interrupted during submission. Outcome is unknown.',
        );
      }
      return EvolutionSendResponse.unknownOutcome(
        message: redactSecret('Ambiguous send error: $e', apiKey),
      );
    }
  }

  @override
  Future<List<WhatsAppNumberCheckResult>> checkWhatsAppNumbers({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required List<String> numbers,
  }) async {
    final base = _cleanBase(baseUrl);
    final inst = Uri.encodeComponent(instanceName.trim());
    final uri = Uri.parse('$base/chat/whatsappNumbers/$inst');

    try {
      final res = await _http
          .post(
            uri,
            headers: {
              'apikey': apiKey.trim(),
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'numbers': numbers}),
          )
          .timeout(timeout);

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .map(WhatsAppNumberCheckResult.fromJson)
              .toList();
        }
        return const [];
      }
      throw _parseHttpError(res.statusCode, res.body, apiKey);
    } on EvolutionApiException {
      rethrow;
    } on TimeoutException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Timed out verifying WhatsApp numbers.',
      );
    } on SocketException {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Network error while verifying WhatsApp numbers.',
      );
    } catch (e) {
      throw EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: redactSecret('Number verification failed: $e', apiKey),
      );
    }
  }

  EvolutionApiException _parseHttpError(
    int statusCode,
    String body,
    String apiKey,
  ) {
    var message = 'Evolution API returned HTTP $statusCode.';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final raw =
            decoded['message'] ?? decoded['error'] ?? decoded['response'];
        if (raw != null && raw.toString().isNotEmpty) {
          message = redactSecret(raw.toString(), apiKey);
        }
      }
    } catch (_) {}

    if (statusCode == 401 || statusCode == 403) {
      return EvolutionApiException(
        kind: EvolutionErrorKind.invalidApiKey,
        message: 'Invalid or unauthorized API Key. ($message)',
        httpStatus: statusCode,
      );
    }
    if (statusCode == 404) {
      return EvolutionApiException(
        kind: EvolutionErrorKind.instanceNotFound,
        message: 'Instance or endpoint not found. ($message)',
        httpStatus: statusCode,
      );
    }
    if (statusCode == 429) {
      return EvolutionApiException(
        kind: EvolutionErrorKind.rateLimited,
        message: 'Rate limit reached. Pause and retry later. ($message)',
        httpStatus: statusCode,
      );
    }
    return EvolutionApiException(
      kind: EvolutionErrorKind.serverError,
      message: message,
      httpStatus: statusCode,
    );
  }
}
