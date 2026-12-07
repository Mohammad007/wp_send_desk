import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/providers.dart';
import '../compose/compose_models.dart';
import '../settings/settings_models.dart';
import 'campaign_models.dart';
import 'campaign_scheduler.dart';

/// Saves a campaign and starts it (now or at [scheduledAt]). Sending runs in
/// the background, so it keeps going when the app is closed.
class CampaignLauncher {
  CampaignLauncher._();

  static const Uuid _uuid = Uuid();

  static Future<Campaign> launch({
    required WidgetRef ref,
    required AppSettingsState settings,
    required String name,
    required ComposeKind kind,
    required String text,
    ComposeMedia? media,
    required CampaignTarget target,
    String? groupId,
    List<String> contactIds = const [],
    DateTime? scheduledAt,
  }) async {
    final id = _uuid.v4();
    var mediaPath = '';
    if (kind.hasImage && media != null) {
      // Keep a private copy so the background worker can read it later.
      final dir = Directory(
        p.join(
          (await getApplicationDocumentsDirectory()).path,
          'campaign_media',
        ),
      );
      await dir.create(recursive: true);
      final ext = p.extension(media.fileName).isEmpty
          ? '.jpg'
          : p.extension(media.fileName);
      final file = File(p.join(dir.path, '$id$ext'));
      await file.writeAsBytes(media.bytes, flush: true);
      mediaPath = file.path;
    }

    final now = DateTime.now();
    final campaign = Campaign(
      id: id,
      senderScope: settings.senderScope,
      name: name.trim().isEmpty
          ? 'Campaign ${DateFormat('d MMM, HH:mm').format(now)}'
          : name.trim(),
      kind: kind,
      messageText: text.trim(),
      mediaPath: mediaPath,
      mediaMime: media?.mimeType ?? '',
      target: target,
      targetGroupId: target == CampaignTarget.group ? groupId : null,
      targetContactIds: contactIds,
      scheduledAt: scheduledAt ?? now,
      status: CampaignStatus.scheduled,
      createdAt: now,
    );
    await ref.read(campaignRepositoryProvider).save(campaign);
    try {
      await CampaignScheduler.schedule(campaign);
    } catch (_) {
      // The in-app ticker still sends it while the app is open.
    }
    ref.invalidate(campaignsProvider);
    if (scheduledAt == null) {
      // Start right away on this device; the claim prevents doubles.
      ref.read(campaignTickerProvider).tick();
    }
    return campaign;
  }
}
