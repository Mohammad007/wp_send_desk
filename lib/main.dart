import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/debug/send_probe.dart';
import 'core/providers.dart';
import 'features/campaigns/campaign_repository.dart';
import 'features/campaigns/campaign_scheduler.dart';
import 'features/send_history/send_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await AppDatabase.openDefault();
  // Mark any in-progress attempts from a prior interrupted run as unknown.
  // Never auto-resend on startup.
  // Skip while a background campaign is mid-send, so its live attempt is
  // not mislabelled.
  if (!await CampaignRepository(database).hasActiveRun()) {
    await SendRepository(database).recoverInterruptedAttempts();
  }
  // Register background work for scheduled campaigns.
  try {
    await CampaignScheduler.rescheduleAll(database);
  } catch (_) {
    // The in-app ticker still runs campaigns while the app is open.
  }

  runApp(
    ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
      child: const WaSendDeskApp(),
    ),
  );
  // Debug builds only, and only when built with WA_PROBE_NUMBER.
  unawaited(runSendProbeIfRequested(database));
}
