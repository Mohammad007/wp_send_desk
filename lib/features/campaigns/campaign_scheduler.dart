import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/database/app_database.dart';
import '../../core/security/secret_storage.dart';
import 'campaign_models.dart';
import 'campaign_repository.dart';
import 'campaign_runner.dart';

const String _runTask = 'wa_send_desk.run_campaigns';
const String _sweeperName = 'wa_send_desk.campaign_sweeper';

/// Entry point for WorkManager's background isolate.
@pragma('vm:entry-point')
void campaignCallbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      // Not closed afterwards: sqflite shares one native connection per
      // path, and this task may run on the app's own engine.
      final db = await AppDatabase.openDefault();
      final report = await CampaignRunner(
        db: db,
        secrets: FlutterSecretStorage(),
      ).runDue();
      if (report.yielded > 0) {
        // More recipients left: continue shortly in a fresh worker.
        await CampaignScheduler._enqueue(
          'campaign_continue',
          const Duration(seconds: 30),
        );
      }
      return true;
    } catch (_) {
      return false; // WorkManager retries with backoff.
    }
  });
}

/// Schedules campaign runs with Android WorkManager so they fire even when
/// the app is closed. Inside the app a light timer also checks every minute.
class CampaignScheduler {
  CampaignScheduler._();

  static bool get _supported => Platform.isAndroid || Platform.isIOS;
  static bool _initialized = false;

  static Future<void> initialize() async {
    if (!_supported || _initialized) return;
    await Workmanager().initialize(campaignCallbackDispatcher);
    _initialized = true;
    // Safety net: wakes every ~15 min to catch anything missed (reboot,
    // battery saver, killed worker).
    await Workmanager().registerPeriodicTask(
      _sweeperName,
      _runTask,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }

  static Future<void> _enqueue(String uniqueName, Duration delay) async {
    if (!_supported) return;
    await Workmanager().registerOneOffTask(
      uniqueName,
      _runTask,
      initialDelay: delay.isNegative ? Duration.zero : delay,
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingWorkPolicy.replace,
    );
  }

  static Future<void> schedule(Campaign c) async {
    await initialize();
    await _enqueue(
      'campaign_${c.id}',
      c.scheduledAt.difference(DateTime.now()),
    );
  }

  static Future<void> cancel(String campaignId) async {
    if (!_supported || !_initialized) return;
    await Workmanager().cancelByUniqueName('campaign_$campaignId');
  }

  /// Re-registers every upcoming campaign (e.g. after app update/restart).
  static Future<void> rescheduleAll(AppDatabase db) async {
    await initialize();
    for (final c in await CampaignRepository(db).getUpcoming()) {
      await _enqueue(
        'campaign_${c.id}',
        c.scheduledAt.difference(DateTime.now()),
      );
    }
  }
}

/// While the app is open, runs due campaigns once a minute on the main
/// isolate. [CampaignRepository.claim] guarantees the background worker and
/// this ticker never send the same campaign twice.
class InAppCampaignTicker {
  InAppCampaignTicker({required this.db, required this.secrets, this.onChange});

  final AppDatabase db;
  final SecretStorage secrets;
  final void Function()? onChange;
  Timer? _timer;
  bool _busy = false;

  void start() {
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) => tick());
    unawaited(tick());
  }

  Future<void> tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final due = await CampaignRepository(db).getDue(DateTime.now());
      if (due.isEmpty) return;
      final report = await CampaignRunner(db: db, secrets: secrets).runDue();
      if (report.finished + report.yielded > 0) onChange?.call();
    } catch (_) {
      // Ignore; the background worker or next tick will retry.
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
