import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wa_send_desk/app.dart';
import 'package:wa_send_desk/core/database/app_database.dart';
import 'package:wa_send_desk/core/evolution_api/evolution_api_client.dart';
import 'package:wa_send_desk/core/providers.dart';
import 'package:wa_send_desk/core/security/secret_storage.dart';

class _FakeEvolutionClient implements EvolutionApiClient {
  @override
  Future<List<EvolutionInstanceSummary>> fetchInstances({
    required String baseUrl,
    required String apiKey,
  }) async {
    return const [
      EvolutionInstanceSummary(
        instanceName: 'demo_instance',
        connectionStatus: 'open',
      ),
    ];
  }

  @override
  Future<EvolutionConnectionResult> verifyConnection({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  }) async {
    return EvolutionConnectionResult(
      baseUrl: baseUrl,
      instanceName: instanceName,
      state: 'open',
    );
  }

  @override
  Future<List<EvolutionTemplate>> fetchTemplates({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  }) async {
    return const [];
  }

  @override
  Future<EvolutionSendResponse> sendMessage({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required EvolutionSendRequest request,
  }) async {
    return EvolutionSendResponse.accepted(messageId: 'evo.test.1');
  }

  @override
  Future<List<WhatsAppNumberCheckResult>> checkWhatsAppNumbers({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required List<String> numbers,
  }) async {
    return const [];
  }
}

void main() {
  sqfliteFfiInit();

  late AppDatabase db;
  late InMemorySecretStorage secrets;

  setUp(() async {
    db = await AppDatabase.openForTest(databaseFactoryFfi);
    secrets = InMemorySecretStorage();
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('WelcomeScreen -> EvolutionSetupScreen navigation smoke test', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          secretStorageProvider.overrideWithValue(secrets),
          evolutionApiClientProvider.overrideWithValue(_FakeEvolutionClient()),
        ],
        child: const WaSendDeskApp(),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(find.text('WA Send Desk'), findsOneWidget);
    expect(find.text('Connect Evolution API'), findsOneWidget);

    await tester.tap(find.text('Connect Evolution API'));
    await tester.pumpAndSettle();

    expect(find.text('Evolution API Setup'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
