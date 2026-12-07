import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;

import '../../core/database/app_database.dart';
import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/security/secret_storage.dart';
import '../compose/compose_models.dart';
import '../contacts/contacts_repository.dart';
import '../groups/groups_repository.dart';
import '../send_history/send_engine.dart';
import '../send_history/send_pacing.dart';
import '../send_history/send_repository.dart';
import '../settings/settings_models.dart';
import 'campaign_models.dart';
import 'campaign_repository.dart';

/// Outcome of one [CampaignRunner.runDue] pass.
class CampaignRunReport {
  CampaignRunReport();
  int finished = 0;

  /// Campaigns that ran out of time and need another pass soon.
  int yielded = 0;
}

/// Sends due campaigns. Works both inside the app and in a WorkManager
/// background isolate, so it reads everything it needs from the database
/// and secure storage instead of from Riverpod.
class CampaignRunner {
  CampaignRunner({
    required this.db,
    required this.secrets,
    EvolutionApiClient? client,
    this.timeBudget = const Duration(minutes: 8),
    this.pauseBetweenSends,
    this.networkRetryDelays,
  }) : _client = client ?? HttpEvolutionApiClient();

  final AppDatabase db;
  final SecretStorage secrets;
  final EvolutionApiClient _client;

  /// Android gives background work about 10 minutes; stop before that and
  /// let the next pass continue where this one left off.
  final Duration timeBudget;

  /// Gap between messages; defaults to the Settings choice (see [SendPacing]).
  final Duration Function()? pauseBetweenSends;

  /// Overrides the engine's wait-for-internet schedule (tests use zero).
  final List<Duration>? networkRetryDelays;

  static Future<AppSettingsState> loadSettings(
    AppDatabase db,
    SecretStorage secrets,
  ) async {
    final rows = await db.raw.query('settings');
    final map = <String, String>{
      for (final r in rows) r['key'] as String: r['value'] as String,
    };
    final key = await secrets.readToken();
    return AppSettingsState(
      apiBaseUrl: map['api_base_url'] ?? AppSettingsState.defaultBaseUrl,
      instanceName: map['instance_name'] ?? '',
      connectionState: map['connection_state'] ?? 'disconnected',
      hasApiKey: key != null && key.isNotEmpty,
      isVerified: map['is_verified'] == 'true',
      hasCompletedOnboarding: map['has_completed_onboarding'] == 'true',
      themeMode: ThemeMode.system,
    );
  }

  Future<CampaignRunReport> runDue() async {
    final report = CampaignRunReport();
    final repo = CampaignRepository(db);
    final deadline = DateTime.now().add(timeBudget);

    for (final c in await repo.getDue(DateTime.now())) {
      if (DateTime.now().isAfter(deadline)) {
        report.yielded++;
        break;
      }
      if (!await repo.claim(c.id)) continue;
      final done = await _runOne(repo, c.id, deadline);
      if (done) {
        report.finished++;
      } else {
        report.yielded++;
      }
    }
    return report;
  }

  /// Returns true when the campaign reached a final state.
  Future<bool> _runOne(
    CampaignRepository repo,
    String id,
    DateTime deadline,
  ) async {
    final campaign = await repo.getById(id);
    if (campaign == null) return true;

    final settings = await loadSettings(db, secrets);
    final apiKey = await secrets.readToken() ?? '';
    if (!settings.isConfigured || apiKey.isEmpty) {
      await repo.finish(
        id: id,
        status: CampaignStatus.failed,
        error: 'Evolution API is not configured. Open Settings and verify.',
      );
      return true;
    }
    if (settings.senderScope != campaign.senderScope) {
      await repo.finish(
        id: id,
        status: CampaignStatus.failed,
        error:
            'The connected WhatsApp instance changed since this campaign was created.',
      );
      return true;
    }

    // Resolve recipients the first time the campaign starts.
    var pending = campaign.pendingContactIds;
    if (pending == null) {
      pending = campaign.target == CampaignTarget.group
          ? [
              for (final c in await GroupsRepository(
                db,
              ).getMembers(campaign.targetGroupId ?? ''))
                c.id,
            ]
          : List<String>.of(campaign.targetContactIds);
      await repo.setPending(id, pending);
    }
    if (pending.isEmpty) {
      await repo.finish(
        id: id,
        status: campaign.sentCount > 0 || campaign.failedCount > 0
            ? (campaign.failedCount > 0
                  ? CampaignStatus.withIssues
                  : CampaignStatus.completed)
            : CampaignStatus.failed,
        error: campaign.sentCount == 0 && campaign.failedCount == 0
            ? 'No recipients to send to.'
            : null,
      );
      return true;
    }

    ComposeMedia? media;
    if (campaign.hasImage) {
      final file = File(campaign.mediaPath);
      if (!await file.exists()) {
        await repo.finish(
          id: id,
          status: CampaignStatus.failed,
          error: 'The campaign image is missing from app storage.',
        );
        return true;
      }
      media = ComposeMedia(
        kind: campaign.kind,
        bytes: await file.readAsBytes(),
        fileName: file.uri.pathSegments.last,
        mimeType: campaign.mediaMime.isEmpty
            ? 'image/jpeg'
            : campaign.mediaMime,
      );
    }

    final contactsRepo = ContactsRepository(db);
    final recipients = <SendRecipientInput>[];
    final remaining = <String>[];
    for (final cid in pending) {
      final c = await contactsRepo.getById(cid);
      if (c == null) continue; // deleted contact: drop it
      recipients.add(
        SendRecipientInput(
          contactId: c.id,
          name: c.name,
          phoneE164: c.phoneE164,
        ),
      );
      remaining.add(c.id);
    }

    final engine = ForegroundSendEngine(
      sendRepo: SendRepository(db),
      contactsRepo: contactsRepo,
      evolutionClient: _client,
    );
    if (networkRetryDelays != null) {
      engine.networkRetryDelays = networkRetryDelays!;
    }

    var acceptedTotal = 0;
    var lastAccepted = 0;
    var lastProblems = 0;
    var lastSkipped = 0;
    var lastUnknown = 0;
    String? lastNotice;
    var cancelled = false;
    SendProgressSnapshot? latest;

    final result = await engine.executeBatch(
      settings: settings,
      apiKey: apiKey,
      recipients: recipients,
      isTemplate: false,
      freeformText: campaign.messageText,
      media: media,
      summaryPrefix: '[Campaign: ${campaign.name}] ',
      // Gap chosen in Settings: 3 sec after each, or 5 sec after every 5.
      pauseBetweenSends:
          pauseBetweenSends ?? (await SendPacing.load(db)).schedule(),
      onProgress: (s) {
        latest = s;
        if (s.notice != lastNotice) {
          lastNotice = s.notice;
          unawaited(repo.setLiveNotice(id, s.notice));
        }
      },
      onRecipientDone: (r) {
        remaining.remove(r.contactId);
        final s = latest;
        if (s != null) {
          final problems = s.rejected + s.skipped + s.unknown;
          final sentDelta = s.accepted - lastAccepted;
          final failedDelta = problems - lastProblems;
          final skippedDelta = s.skipped - lastSkipped;
          final unknownDelta = s.unknown - lastUnknown;
          lastAccepted = s.accepted;
          lastProblems = problems;
          lastSkipped = s.skipped;
          lastUnknown = s.unknown;
          acceptedTotal = s.accepted;
          unawaited(
            repo.recordProgress(
              id: id,
              pending: List.of(remaining),
              sentDelta: sentDelta,
              failedDelta: failedDelta,
              skippedDelta: skippedDelta,
              unknownDelta: unknownDelta,
            ),
          );
        }
        // Stop at the time budget, or when the operator cancelled.
        if (DateTime.now().isAfter(deadline)) engine.requestStop();
        unawaited(
          repo.currentStatus(id).then((st) {
            if (st == CampaignStatus.cancelled) {
              cancelled = true;
              engine.requestStop();
            }
          }),
        );
      },
    );

    // Let the last progress write land before deciding the final state.
    final s = result;
    final problems = s.rejected + s.skipped + s.unknown;
    await repo.recordProgress(
      id: id,
      pending: List.of(remaining),
      sentDelta: s.accepted - lastAccepted,
      failedDelta: problems - lastProblems,
      skippedDelta: s.skipped - lastSkipped,
      unknownDelta: s.unknown - lastUnknown,
    );
    if (s.stopReason == ForegroundSendEngine.noInternetStopReason) {
      await repo.setLiveNotice(
        id,
        'No internet connection. Will try again in a moment.',
      );
    }
    acceptedTotal = s.accepted;

    if (cancelled || await repo.currentStatus(id) == CampaignStatus.cancelled) {
      return true;
    }

    final stop = s.stopReason;
    if (stop != null && stop.contains('API Key')) {
      await repo.finish(id: id, status: CampaignStatus.failed, error: stop);
      return true;
    }
    if (remaining.isNotEmpty) {
      // Time budget used up or rate limited: continue in the next pass.
      await repo.yieldRun(id);
      return false;
    }

    final updated = await repo.getById(id);
    final failed = updated?.failedCount ?? problems;
    final sent = updated?.sentCount ?? acceptedTotal;
    await repo.finish(
      id: id,
      status: failed == 0
          ? CampaignStatus.completed
          : (sent == 0 ? CampaignStatus.failed : CampaignStatus.withIssues),
      error: failed == 0 ? null : '$failed recipient(s) skipped or failed.',
    );
    return true;
  }
}
