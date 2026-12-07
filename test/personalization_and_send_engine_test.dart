import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wa_send_desk/core/database/app_database.dart';
import 'package:wa_send_desk/core/evolution_api/evolution_api_client.dart';
import 'package:wa_send_desk/core/security/secret_storage.dart';
import 'package:wa_send_desk/features/compose/compose_models.dart';
import 'package:wa_send_desk/features/compose/compose_repository.dart';
import 'package:wa_send_desk/features/contacts/contact_models.dart';
import 'package:wa_send_desk/features/contacts/contacts_repository.dart';
import 'package:wa_send_desk/features/send_history/send_engine.dart';
import 'package:wa_send_desk/features/send_history/send_models.dart';
import 'package:wa_send_desk/features/send_history/send_repository.dart';
import 'package:wa_send_desk/features/settings/settings_controller.dart';
import 'package:wa_send_desk/features/settings/settings_models.dart';

class _RecordingEvolutionClient implements EvolutionApiClient {
  int verifyCalls = 0;
  int fetchInstanceCalls = 0;
  int templateCalls = 0;
  int sendCalls = 0;
  EvolutionSendResponse Function(EvolutionSendRequest req)? onSend;

  @override
  Future<List<EvolutionInstanceSummary>> fetchInstances({
    required String baseUrl,
    required String apiKey,
  }) async {
    fetchInstanceCalls++;
    return const [
      EvolutionInstanceSummary(
        instanceName: 'test_instance',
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
    verifyCalls++;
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
    templateCalls++;
    return const [];
  }

  @override
  Future<EvolutionSendResponse> sendMessage({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required EvolutionSendRequest request,
  }) async {
    sendCalls++;
    if (onSend != null) return onSend!(request);
    return EvolutionSendResponse.accepted(messageId: 'evo.msg.$sendCalls');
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

  group('PersonalizationEngine', () {
    test('resolves {name} and {phone} and flags unresolved tokens', () {
      final ok = PersonalizationEngine.resolveText(
        'Hi {name}, your number is {phone}.',
        recipientName: 'Ava Keller',
        recipientPhone: '+14155550134',
      );
      expect(ok.isValid, isTrue);
      expect(ok.resolvedText, 'Hi Ava Keller, your number is +14155550134.');

      final bad = PersonalizationEngine.resolveText(
        'Hi {name}, your code is {unknown_var}.',
        recipientName: 'Ava Keller',
        recipientPhone: '+14155550134',
      );
      expect(bad.isValid, isFalse);
      expect(bad.unresolvedTokens, ['{unknown_var}']);
    });
  });

  group('ForegroundSendEngine & Lifecycle Safety', () {
    late AppDatabase db;
    late ContactsRepository contactsRepo;
    late SendRepository sendRepo;
    late ComposeRepository composeRepo;
    late _RecordingEvolutionClient mockEvo;

    const configuredSettings = AppSettingsState(
      apiBaseUrl: 'https://example.invalid',
      instanceName: 'test_instance',
      connectionState: 'open',
      hasApiKey: true,
      isVerified: true,
      hasCompletedOnboarding: true,
    );

    setUp(() async {
      db = await AppDatabase.openForTest(databaseFactoryFfi);
      contactsRepo = ContactsRepository(db);
      sendRepo = SendRepository(db);
      composeRepo = ComposeRepository(db);
      mockEvo = _RecordingEvolutionClient();
    });

    tearDown(() async {
      await db.close();
    });

    Contact makeContact(
      String id,
      String name,
      String phone,
      OptInStatus status,
    ) {
      final now = DateTime.now();
      return Contact(
        id: id,
        name: name,
        phoneE164: phone,
        optInStatus: status,
        createdAt: now,
        updatedAt: now,
      );
    }

    test(
      'no sends occur on startup, draft save, or connection verify',
      () async {
        final secrets = InMemorySecretStorage();
        final settingsCtrl = SettingsController(
          database: db,
          secretStorage: secrets,
          evolutionClient: mockEvo,
        );
        await settingsCtrl.load();

        await composeRepo.saveDraft(
          MessageDraft(
            id: 'd1',
            senderScope: 'evo:https://example.invalid:test_instance',
            mode: 'evolution',
            isTemplate: false,
            freeformText: 'Hello {name}',
            updatedAt: DateTime.now(),
          ),
        );

        await settingsCtrl.verifyAndSaveCredentials(
          baseUrl: 'https://example.invalid',
          instanceName: 'test_instance',
          apiKey: 'secret-api-key',
        );

        expect(mockEvo.verifyCalls, 1);
        expect(mockEvo.sendCalls, 0);
      },
    );

    test(
      'excludes opted-out/consent-unknown and blocks synthetic numbers',
      () async {
        final c1 = makeContact(
          'c1',
          'Ava',
          '+14155550101',
          OptInStatus.optedIn,
        );
        final c2 = makeContact(
          'c2',
          'Ben',
          '+14155550102',
          OptInStatus.optedOut,
        );
        final c3 = makeContact(
          'c3',
          'Clara',
          '+14155550103',
          OptInStatus.consentUnknown,
        );
        await contactsRepo.upsertContact(c1);
        await contactsRepo.upsertContact(c2);
        await contactsRepo.upsertContact(c3);

        final engine = ForegroundSendEngine(
          sendRepo: sendRepo,
          contactsRepo: contactsRepo,
          evolutionClient: mockEvo,
        );

        final snap = await engine.executeBatch(
          settings: configuredSettings,
          apiKey: 'test-key',
          isTemplate: false,
          freeformText: 'Hi {name}',
          recipients: [
            SendRecipientInput(
              contactId: c1.id,
              name: c1.name,
              phoneE164: c1.phoneE164,
            ),
            SendRecipientInput(
              contactId: c2.id,
              name: c2.name,
              phoneE164: c2.phoneE164,
            ),
            SendRecipientInput(
              contactId: c3.id,
              name: c3.name,
              phoneE164: c3.phoneE164,
            ),
            const SendRecipientInput(
              contactId: 'syn1',
              name: 'Synthetic',
              phoneE164: '+15550109999',
              isSyntheticTestNumber: true,
            ),
          ],
        );

        expect(snap.accepted, 1);
        expect(snap.skipped, 3);
        expect(mockEvo.sendCalls, 1);
      },
    );

    test('stops batch on invalid API key and retains pending', () async {
      final c1 = makeContact('c1', 'Ava', '+14155550101', OptInStatus.optedIn);
      final c2 = makeContact('c2', 'Ben', '+14155550102', OptInStatus.optedIn);
      await contactsRepo.upsertContact(c1);
      await contactsRepo.upsertContact(c2);

      mockEvo.onSend = (_) => EvolutionSendResponse.rejected(
        kind: EvolutionErrorKind.invalidApiKey,
        message: 'Unauthorized',
        errorCode: '401',
      );

      final engine = ForegroundSendEngine(
        sendRepo: sendRepo,
        contactsRepo: contactsRepo,
        evolutionClient: mockEvo,
      );

      final snap = await engine.executeBatch(
        settings: configuredSettings,
        apiKey: 'bad-key',
        isTemplate: false,
        freeformText: 'Hi {name}',
        recipients: [
          SendRecipientInput(
            contactId: c1.id,
            name: c1.name,
            phoneE164: c1.phoneE164,
          ),
          SendRecipientInput(
            contactId: c2.id,
            name: c2.name,
            phoneE164: c2.phoneE164,
          ),
        ],
      );

      expect(snap.rejected, 1);
      expect(snap.remaining, 1);
      expect(snap.stopReason, contains('API Key'));
      expect(mockEvo.sendCalls, 1);

      final retryable = await sendRepo.getRetryableAttempts(snap.batchId);
      expect(retryable.length, 2);
    });

    test(
      'handles ambiguous timeout as unknown and excludes from retry',
      () async {
        final c1 = makeContact(
          'c1',
          'Ava',
          '+14155550101',
          OptInStatus.optedIn,
        );
        final c2 = makeContact(
          'c2',
          'Ben',
          '+14155550102',
          OptInStatus.optedIn,
        );
        await contactsRepo.upsertContact(c1);
        await contactsRepo.upsertContact(c2);

        var idx = 0;
        mockEvo.onSend = (_) {
          idx++;
          if (idx == 1) {
            return EvolutionSendResponse.unknownOutcome(message: 'Timed out');
          }
          return EvolutionSendResponse.accepted(messageId: 'evo.2');
        };

        final engine = ForegroundSendEngine(
          sendRepo: sendRepo,
          contactsRepo: contactsRepo,
          evolutionClient: mockEvo,
        );

        final snap = await engine.executeBatch(
          settings: configuredSettings,
          apiKey: 'test-key',
          isTemplate: true,
          templateName: 'hello_world',
          recipients: [
            SendRecipientInput(
              contactId: c1.id,
              name: c1.name,
              phoneE164: c1.phoneE164,
            ),
            SendRecipientInput(
              contactId: c2.id,
              name: c2.name,
              phoneE164: c2.phoneE164,
            ),
          ],
        );

        expect(snap.unknown, 1);
        expect(snap.accepted, 1);

        final retryable = await sendRepo.getRetryableAttempts(snap.batchId);
        expect(retryable, isEmpty);

        final attempts = await sendRepo.getAttemptsForBatch(snap.batchId);
        final csv = SendBatch.exportSafeCsv(attempts);
        expect(csv, contains('Accepted by WhatsApp'));
        expect(csv, contains('Unknown'));
        expect(csv, isNot(contains('test-key')));
      },
    );

    test(
      'recoverInterruptedAttempts marks in_progress as unknown on restart',
      () async {
        final now = DateTime.now();
        await sendRepo.createBatchWithAttempts(
          SendBatch(
            id: 'b1',
            senderScope: configuredSettings.senderScope,
            mode: 'evolution',
            messageType: 'text',
            totalCount: 1,
            status: 'running',
            createdAt: now,
          ),
          [
            SendAttempt(
              id: 'a1',
              batchId: 'b1',
              contactId: 'c1',
              recipientName: 'Ava',
              recipientPhone: '+14155550101',
              status: AttemptStatus.inProgress,
              updatedAt: now,
            ),
          ],
        );

        final recovered = await sendRepo.recoverInterruptedAttempts();
        expect(recovered, 1);

        final attempts = await sendRepo.getAttemptsForBatch('b1');
        expect(attempts.first.status, AttemptStatus.unknown);
      },
    );

    test('stops submitting when app leaves foreground', () async {
      final c1 = makeContact('c1', 'Ava', '+14155550101', OptInStatus.optedIn);
      final c2 = makeContact('c2', 'Ben', '+14155550102', OptInStatus.optedIn);
      await contactsRepo.upsertContact(c1);
      await contactsRepo.upsertContact(c2);

      final engine = ForegroundSendEngine(
        sendRepo: sendRepo,
        contactsRepo: contactsRepo,
        evolutionClient: mockEvo,
      );

      mockEvo.onSend = (_) {
        engine.setForeground(false);
        return EvolutionSendResponse.accepted(messageId: 'evo.1');
      };

      final snap = await engine.executeBatch(
        settings: configuredSettings,
        apiKey: 'test-key',
        isTemplate: false,
        freeformText: 'Hi {name}',
        recipients: [
          SendRecipientInput(
            contactId: c1.id,
            name: c1.name,
            phoneE164: c1.phoneE164,
          ),
          SendRecipientInput(
            contactId: c2.id,
            name: c2.name,
            phoneE164: c2.phoneE164,
          ),
        ],
      );

      expect(snap.accepted, 1);
      expect(snap.remaining, 1);
      expect(snap.stopReason, contains('foreground'));
    });

    test('prevents double-execution while batch is running', () async {
      final c1 = makeContact('c1', 'Ava', '+14155550101', OptInStatus.optedIn);
      await contactsRepo.upsertContact(c1);

      mockEvo.onSend = (_) =>
          EvolutionSendResponse.accepted(messageId: 'evo.1');

      final engine = ForegroundSendEngine(
        sendRepo: sendRepo,
        contactsRepo: contactsRepo,
        evolutionClient: mockEvo,
      );

      final firstRun = engine.executeBatch(
        settings: configuredSettings,
        apiKey: 'test-key',
        isTemplate: false,
        freeformText: 'Hello {name}',
        recipients: [
          SendRecipientInput(
            contactId: c1.id,
            name: c1.name,
            phoneE164: c1.phoneE164,
          ),
        ],
      );

      expect(
        () => engine.executeBatch(
          settings: configuredSettings,
          apiKey: 'test-key',
          isTemplate: false,
          freeformText: 'Hello {name}',
          recipients: [
            SendRecipientInput(
              contactId: c1.id,
              name: c1.name,
              phoneE164: c1.phoneE164,
            ),
          ],
        ),
        throwsStateError,
      );

      await firstRun;
    });
  });
}
