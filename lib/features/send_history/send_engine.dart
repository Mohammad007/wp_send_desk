import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/utils/phone_normalizer.dart';
import '../compose/compose_models.dart';
import '../contacts/contacts_repository.dart';
import '../settings/settings_models.dart';
import 'send_models.dart';
import 'send_repository.dart';

class SendRecipientInput {
  const SendRecipientInput({
    required this.contactId,
    required this.name,
    required this.phoneE164,
    this.isSyntheticTestNumber = false,
  });

  final String contactId;
  final String name;
  final String phoneE164;
  final bool isSyntheticTestNumber;
}

class SendProgressSnapshot {
  const SendProgressSnapshot({
    required this.batchId,
    required this.total,
    required this.accepted,
    required this.rejected,
    required this.skipped,
    required this.unknown,
    required this.remaining,
    required this.isRunning,
    this.stopReason,
    this.notice,
  });

  final String batchId;
  final int total;
  final int accepted;
  final int rejected;
  final int skipped;
  final int unknown;
  final int remaining;
  final bool isRunning;
  final String? stopReason;

  /// Temporary status, e.g. "No internet, retrying in 10s".
  final String? notice;

  double get progress => total == 0 ? 1.0 : (total - remaining) / total;
}

/// Foreground-only sequential sending engine for Evolution API.
///
/// - Never starts automatically; only runs when `executeBatch` is called from
///   explicit operator confirmation.
/// - Persists each attempt BEFORE submitting the HTTP request.
/// - Stops submitting further requests if cancelled or if the app leaves foreground.
/// - Rechecks contact opt-in eligibility immediately before each send.
class ForegroundSendEngine {
  ForegroundSendEngine({
    required SendRepository sendRepo,
    required ContactsRepository contactsRepo,
    required EvolutionApiClient evolutionClient,
  }) : _sendRepo = sendRepo,
       _contactsRepo = contactsRepo,
       _client = evolutionClient;

  final SendRepository _sendRepo;
  final ContactsRepository _contactsRepo;
  final EvolutionApiClient _client;
  static const Uuid _uuid = Uuid();

  bool _isRunning = false;
  bool _cancelRequested = false;

  /// How long to wait between retries when there is no internet (about
  /// two minutes in total) before stopping the batch.
  List<Duration> networkRetryDelays = const [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 30),
    Duration(seconds: 30),
    Duration(seconds: 30),
  ];

  static const String noInternetStopReason =
      'Stopped: no internet connection. Unsent numbers were not touched.';
  bool _isForeground = true;

  bool get isRunning => _isRunning;

  void requestStop() {
    _cancelRequested = true;
  }

  void setForeground(bool inForeground) {
    _isForeground = inForeground;
  }

  Future<SendProgressSnapshot> executeBatch({
    required AppSettingsState settings,
    required String apiKey,
    required List<SendRecipientInput> recipients,
    required bool isTemplate,
    String templateName = '',
    String templateLanguage = 'en_US',
    String templateBodyPreview = '',
    List<String> templateParameters = const [],
    String freeformText = '',
    ComposeMedia? media,
    void Function(SendProgressSnapshot snapshot)? onProgress,
    void Function(SendRecipientInput recipient)? onRecipientDone,
    Duration Function()? pauseBetweenSends,
    String? summaryPrefix,
  }) async {
    if (_isRunning) {
      throw StateError('A send batch is already running.');
    }
    if (!settings.isConfigured || apiKey.trim().isEmpty) {
      throw StateError(
        'Evolution API is not configured. Add Base URL, Instance, and API Key in Settings.',
      );
    }

    _isRunning = true;
    _cancelRequested = false;

    // Encode the poster once for the whole batch.
    final mediaBase64 = (!isTemplate && media != null)
        ? base64Encode(media.bytes)
        : null;

    final batchId = _uuid.v4();
    final now = DateTime.now();
    final attempts = recipients
        .map(
          (r) => SendAttempt(
            id: _uuid.v4(),
            batchId: batchId,
            contactId: r.contactId,
            recipientName: r.name,
            recipientPhone: r.phoneE164,
            status: AttemptStatus.pending,
            updatedAt: now,
          ),
        )
        .toList();

    final batch = SendBatch(
      id: batchId,
      senderScope: settings.senderScope,
      mode: 'evolution',
      messageType: isTemplate
          ? 'template'
          : (mediaBase64 != null ? media!.kind.storageKey : 'text'),
      templateName: templateName,
      templateLanguage: templateLanguage,
      previewSummary:
          (summaryPrefix ?? '') +
          (isTemplate
              ? templateName
              : (mediaBase64 != null
                    ? '[${media!.kind.label}] $freeformText'.trim()
                    : freeformText)),
      totalCount: attempts.length,
      status: 'running',
      createdAt: now,
    );

    await _sendRepo.createBatchWithAttempts(batch, attempts);

    var accepted = 0;
    var rejected = 0;
    var skipped = 0;
    var unknown = 0;
    String? stopReason;

    void emit({required bool running, String? notice}) {
      final processed = accepted + rejected + skipped + unknown;
      onProgress?.call(
        SendProgressSnapshot(
          batchId: batchId,
          total: attempts.length,
          accepted: accepted,
          rejected: rejected,
          skipped: skipped,
          unknown: unknown,
          remaining: attempts.length - processed,
          isRunning: running,
          stopReason: stopReason,
          notice: notice,
        ),
      );
    }

    emit(running: true);
    var sentOverNetwork = false;

    try {
      for (var i = 0; i < attempts.length; i++) {
        if (sentOverNetwork && pauseBetweenSends != null) {
          sentOverNetwork = false;
          await Future<void>.delayed(pauseBetweenSends());
        }
        if (_cancelRequested) {
          stopReason = 'Stopped by operator.';
          break;
        }
        if (!_isForeground) {
          stopReason = 'Paused because app left foreground.';
          break;
        }

        final recipient = recipients[i];
        final attempt = attempts[i];

        // Block synthetic test numbers unconditionally.
        if (recipient.isSyntheticTestNumber) {
          await _sendRepo.updateAttempt(
            SendAttempt(
              id: attempt.id,
              batchId: batchId,
              contactId: attempt.contactId,
              recipientName: attempt.recipientName,
              recipientPhone: attempt.recipientPhone,
              status: AttemptStatus.skipped,
              errorMessage: 'Synthetic test numbers cannot be sent.',
              updatedAt: DateTime.now(),
            ),
          );
          skipped++;
          emit(running: true);
          onRecipientDone?.call(recipient);
          continue;
        }

        // Recheck contact opt-in eligibility immediately before each send.
        final latestContact = await _contactsRepo.getById(recipient.contactId);
        if (latestContact == null || !latestContact.isEligibleForOutreach) {
          final reason = latestContact == null
              ? 'Contact removed before send'
              : 'Excluded: ${latestContact.exclusionReason}';
          await _sendRepo.updateAttempt(
            SendAttempt(
              id: attempt.id,
              batchId: batchId,
              contactId: attempt.contactId,
              recipientName: attempt.recipientName,
              recipientPhone: attempt.recipientPhone,
              status: AttemptStatus.skipped,
              errorMessage: reason,
              updatedAt: DateTime.now(),
            ),
          );
          skipped++;
          emit(running: true);
          onRecipientDone?.call(recipient);
          continue;
        }

        // Resolve personalization and block if unresolved variables exist.
        late final EvolutionSendRequest request;
        if (isTemplate) {
          final unresolved = PersonalizationEngine.findUnresolvedInParameters(
            templateParameters,
            recipientName: recipient.name,
            recipientPhone: recipient.phoneE164,
          );
          if (unresolved.isNotEmpty) {
            await _sendRepo.updateAttempt(
              SendAttempt(
                id: attempt.id,
                batchId: batchId,
                contactId: attempt.contactId,
                recipientName: attempt.recipientName,
                recipientPhone: attempt.recipientPhone,
                status: AttemptStatus.skipped,
                errorMessage:
                    'Unresolved template variables: ${unresolved.join(", ")}',
                updatedAt: DateTime.now(),
              ),
            );
            skipped++;
            emit(running: true);
            onRecipientDone?.call(recipient);
            continue;
          }
          final resolvedParams =
              PersonalizationEngine.resolveTemplateParameters(
                templateParameters,
                recipientName: recipient.name,
                recipientPhone: recipient.phoneE164,
              );
          request = EvolutionSendRequest(
            numberDigits: PhoneNormalizer.toMetaRecipient(recipient.phoneE164),
            isTemplate: true,
            templateName: templateName,
            languageCode: templateLanguage,
            bodyParameters: resolvedParams,
          );
        } else {
          final resolved = PersonalizationEngine.resolveText(
            freeformText,
            recipientName: recipient.name,
            recipientPhone: recipient.phoneE164,
          );
          if (!resolved.isValid) {
            await _sendRepo.updateAttempt(
              SendAttempt(
                id: attempt.id,
                batchId: batchId,
                contactId: attempt.contactId,
                recipientName: attempt.recipientName,
                recipientPhone: attempt.recipientPhone,
                status: AttemptStatus.skipped,
                errorMessage:
                    'Unresolved variables: ${resolved.unresolvedTokens.join(", ")}',
                updatedAt: DateTime.now(),
              ),
            );
            skipped++;
            emit(running: true);
            onRecipientDone?.call(recipient);
            continue;
          }
          request = EvolutionSendRequest(
            numberDigits: PhoneNormalizer.toMetaRecipient(recipient.phoneE164),
            isTemplate: false,
            textBody: resolved.resolvedText,
            mediaBase64: mediaBase64,
            mediaMimeType: media?.mimeType,
            mediaFileName: media?.fileName,
          );
        }

        // Persist in-progress attempt BEFORE making the network request.
        await _sendRepo.updateAttempt(
          SendAttempt(
            id: attempt.id,
            batchId: batchId,
            contactId: attempt.contactId,
            recipientName: attempt.recipientName,
            recipientPhone: attempt.recipientPhone,
            status: AttemptStatus.inProgress,
            updatedAt: DateTime.now(),
          ),
        );

        sentOverNetwork = true;
        Future<EvolutionSendResponse> send() => _client.sendMessage(
          baseUrl: settings.apiBaseUrl,
          instanceName: settings.instanceName,
          apiKey: apiKey,
          request: request,
        );
        var response = await send();

        // No internet: the message did not leave the phone. Wait and retry
        // the same number instead of burning through the list.
        for (final wait in networkRetryDelays) {
          if (!response.notSent || _cancelRequested) break;
          for (var left = wait.inSeconds; left > 0; left--) {
            if (_cancelRequested) break;
            emit(
              running: true,
              notice: 'No internet connection. Retrying in ${left}s…',
            );
            await Future<void>.delayed(const Duration(seconds: 1));
          }
          if (_cancelRequested) break;
          response = await send();
        }
        if (response.notSent) {
          // Leave this number untouched so it is sent on the next run.
          await _sendRepo.updateAttempt(
            SendAttempt(
              id: attempt.id,
              batchId: batchId,
              contactId: attempt.contactId,
              recipientName: attempt.recipientName,
              recipientPhone: attempt.recipientPhone,
              status: AttemptStatus.pending,
              errorMessage: response.errorMessage,
              updatedAt: DateTime.now(),
            ),
          );
          stopReason = _cancelRequested
              ? 'Stopped by operator.'
              : noInternetStopReason;
          break;
        }

        if (response.accepted) {
          await _sendRepo.updateAttempt(
            SendAttempt(
              id: attempt.id,
              batchId: batchId,
              contactId: attempt.contactId,
              recipientName: attempt.recipientName,
              recipientPhone: attempt.recipientPhone,
              status: AttemptStatus.accepted,
              metaMessageId: response.messageId,
              updatedAt: DateTime.now(),
            ),
          );
          accepted++;
          emit(running: true);
          onRecipientDone?.call(recipient);
        } else if (response.isOutcomeUnknown) {
          await _sendRepo.updateAttempt(
            SendAttempt(
              id: attempt.id,
              batchId: batchId,
              contactId: attempt.contactId,
              recipientName: attempt.recipientName,
              recipientPhone: attempt.recipientPhone,
              status: AttemptStatus.unknown,
              errorMessage: response.errorMessage,
              updatedAt: DateTime.now(),
            ),
          );
          unknown++;
          emit(running: true);
          onRecipientDone?.call(recipient);
        } else {
          await _sendRepo.updateAttempt(
            SendAttempt(
              id: attempt.id,
              batchId: batchId,
              contactId: attempt.contactId,
              recipientName: attempt.recipientName,
              recipientPhone: attempt.recipientPhone,
              status: AttemptStatus.rejected,
              errorCode: response.errorCode,
              errorMessage: response.errorMessage,
              updatedAt: DateTime.now(),
            ),
          );
          rejected++;
          emit(running: true);
          onRecipientDone?.call(recipient);

          // Stop batch on sender-wide auth or rate-limit failure.
          if (response.isAuthFailure || response.isRateLimited) {
            stopReason = response.isAuthFailure
                ? 'Batch stopped: invalid or unauthorized API Key.'
                : 'Batch stopped: API rate limit reached.';
            break;
          }
        }
      }

      final processed = accepted + rejected + skipped + unknown;
      final finalStatus = stopReason != null
          ? 'stopped'
          : (rejected > 0 || unknown > 0 || processed < attempts.length
                ? 'with_issues'
                : 'completed');
      await _sendRepo.updateBatchStatus(
        batchId: batchId,
        status: finalStatus,
        completedAt: DateTime.now(),
      );

      final finalSnapshot = SendProgressSnapshot(
        batchId: batchId,
        total: attempts.length,
        accepted: accepted,
        rejected: rejected,
        skipped: skipped,
        unknown: unknown,
        remaining: attempts.length - processed,
        isRunning: false,
        stopReason: stopReason,
      );
      onProgress?.call(finalSnapshot);
      return finalSnapshot;
    } finally {
      _isRunning = false;
    }
  }
}
