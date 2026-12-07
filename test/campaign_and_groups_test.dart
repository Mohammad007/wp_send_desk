import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wa_send_desk/core/database/app_database.dart';
import 'package:wa_send_desk/core/evolution_api/evolution_api_client.dart';
import 'package:wa_send_desk/core/security/secret_storage.dart';
import 'package:wa_send_desk/features/campaigns/campaign_models.dart';
import 'package:wa_send_desk/features/campaigns/campaign_repository.dart';
import 'package:wa_send_desk/features/campaigns/campaign_runner.dart';
import 'package:wa_send_desk/features/compose/compose_models.dart';
import 'package:wa_send_desk/features/contacts/contact_models.dart';
import 'package:wa_send_desk/features/contacts/contacts_repository.dart';
import 'package:wa_send_desk/features/groups/groups_repository.dart';
import 'package:wa_send_desk/features/send_history/send_pacing.dart';

class _FakeClient implements EvolutionApiClient {
  final List<EvolutionSendRequest> sent = [];

  /// How many upcoming calls fail with "no internet" (-1 = always).
  int offlineCalls = 0;
  int calls = 0;

  @override
  Future<EvolutionSendResponse> sendMessage({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
    required EvolutionSendRequest request,
  }) async {
    calls++;
    if (offlineCalls != 0) {
      if (offlineCalls > 0) offlineCalls--;
      return EvolutionSendResponse.networkUnavailable(message: 'offline');
    }
    sent.add(request);
    return EvolutionSendResponse.accepted(messageId: 'm${sent.length}');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  sqfliteFfiInit();

  late AppDatabase db;
  late InMemorySecretStorage secrets;

  setUp(() async {
    db = await AppDatabase.openForTest(databaseFactoryFfi);
    secrets = InMemorySecretStorage();
    await secrets.writeToken('key');
    for (final e in {
      'api_base_url': 'https://evo.test',
      'instance_name': 'Zubi',
      'is_verified': 'true',
    }.entries) {
      await db.raw.insert('settings', {'key': e.key, 'value': e.value});
    }
  });

  tearDown(() => db.close());

  test('group campaign sends to eligible members once and completes', () async {
    final contacts = ContactsRepository(db);
    final a = await contacts.findOrCreateByPhone(
      e164: '+919876543210',
      name: 'Rahul',
    );
    final b = await contacts.findOrCreateByPhone(
      e164: '+919123456789',
      name: 'Priya',
    );
    final c = await contacts.findOrCreateByPhone(
      e164: '+919812345678',
      name: 'Opted Out',
    );
    await contacts.upsertContact(c.copyWith(optInStatus: OptInStatus.optedOut));

    final groups = GroupsRepository(db);
    final g = await groups.create('Customers');
    expect(await groups.addMembers(g.id, [a.id, b.id, c.id]), 3);
    expect(await groups.addMembers(g.id, [a.id]), 0, reason: 'no duplicates');

    final repo = CampaignRepository(db);
    final now = DateTime.now();
    await repo.save(
      Campaign(
        id: 'c1',
        senderScope: 'evo:https://evo.test:Zubi',
        name: 'Test',
        kind: ComposeKind.text,
        messageText: 'Hi {name}',
        target: CampaignTarget.group,
        targetGroupId: g.id,
        scheduledAt: now.subtract(const Duration(minutes: 1)),
        status: CampaignStatus.scheduled,
        createdAt: now,
      ),
    );

    final client = _FakeClient();
    final runner = CampaignRunner(
      db: db,
      secrets: secrets,
      client: client,
      pauseBetweenSends: () => Duration.zero,
    );
    final report = await runner.runDue();

    expect(report.finished, 1);
    expect(client.sent.map((r) => r.textBody).toSet(), {
      'Hi Rahul',
      'Hi Priya',
    });

    final done = await repo.getById('c1');
    expect(done!.sentCount, 2);
    expect(done.failedCount, 1); // opted-out member skipped
    expect(done.skippedCount, 1);
    expect(done.unknownCount, 0);
    expect(done.pendingContactIds, isEmpty);
    expect(done.status, CampaignStatus.withIssues);

    // A second pass must not resend.
    await runner.runDue();
    expect(client.sent.length, 2);
  });

  test('future campaign is not claimed and cancelled one never runs', () async {
    final repo = CampaignRepository(db);
    final now = DateTime.now();
    Campaign make(String id, DateTime at) => Campaign(
      id: id,
      senderScope: 'evo:https://evo.test:Zubi',
      name: id,
      kind: ComposeKind.text,
      messageText: 'Hi',
      target: CampaignTarget.multiple,
      scheduledAt: at,
      status: CampaignStatus.scheduled,
      createdAt: now,
    );
    await repo.save(make('future', now.add(const Duration(hours: 1))));
    await repo.save(
      make('cancelled', now.subtract(const Duration(minutes: 1))),
    );
    await repo.cancel('cancelled');

    expect(await repo.claim('future'), isFalse);
    expect(await repo.claim('cancelled'), isFalse);
    expect(await repo.getDue(now), isEmpty);
  });

  Future<String> twoPersonCampaign() async {
    final contacts = ContactsRepository(db);
    final a = await contacts.findOrCreateByPhone(
      e164: '+919876543210',
      name: 'Rahul',
    );
    final b = await contacts.findOrCreateByPhone(
      e164: '+919123456789',
      name: 'Priya',
    );
    final now = DateTime.now();
    await CampaignRepository(db).save(
      Campaign(
        id: 'net',
        senderScope: 'evo:https://evo.test:Zubi',
        name: 'Net',
        kind: ComposeKind.text,
        messageText: 'Hi',
        target: CampaignTarget.multiple,
        targetContactIds: [a.id, b.id],
        scheduledAt: now.subtract(const Duration(minutes: 1)),
        status: CampaignStatus.scheduled,
        createdAt: now,
      ),
    );
    return 'net';
  }

  test('a short network drop is waited out, nobody is skipped', () async {
    final id = await twoPersonCampaign();
    final client = _FakeClient()..offlineCalls = 2;
    final report = await CampaignRunner(
      db: db,
      secrets: secrets,
      client: client,
      pauseBetweenSends: () => Duration.zero,
      networkRetryDelays: const [Duration.zero, Duration.zero, Duration.zero],
    ).runDue();

    expect(report.finished, 1);
    expect(client.sent.length, 2);
    final c = (await CampaignRepository(db).getById(id))!;
    expect(c.sentCount, 2);
    expect(c.failedCount, 0);
    expect(c.status, CampaignStatus.completed);
  });

  test('no internet at all stops without touching the numbers', () async {
    final id = await twoPersonCampaign();
    final client = _FakeClient()..offlineCalls = -1;
    final report = await CampaignRunner(
      db: db,
      secrets: secrets,
      client: client,
      pauseBetweenSends: () => Duration.zero,
      networkRetryDelays: const [Duration.zero, Duration.zero],
    ).runDue();

    expect(report.yielded, 1);
    expect(client.calls, 3); // first try + 2 retries, then it stops
    final c = (await CampaignRepository(db).getById(id))!;
    expect(c.sentCount, 0);
    expect(c.failedCount, 0);
    expect(c.pendingContactIds!.length, 2);
    expect(c.liveNotice, contains('No internet'));

    // Internet is back: the next pass sends to both.
    client.offlineCalls = 0;
    await CampaignRunner(
      db: db,
      secrets: secrets,
      client: client,
      pauseBetweenSends: () => Duration.zero,
    ).runDue();
    final after = (await CampaignRepository(db).getById(id))!;
    expect(client.sent.length, 2);
    expect(after.status, CampaignStatus.completed);
    expect(after.liveNotice, isNull);
  });

  test('pacing: 3 sec after each, or 5 sec after every 5th', () {
    final one = SendPacing.oneByOne.schedule();
    expect([for (var i = 0; i < 3; i++) one().inSeconds], [3, 3, 3]);
    final five = SendPacing.groupsOfFive.schedule();
    expect(
      [for (var i = 0; i < 10; i++) five().inSeconds],
      [
        0, 0, 0, 0, 5, 0, 0, 0, 0, 5, //
      ],
    );
  });

  test('connection failures are recognised as not sent', () {
    expect(
      isConnectFailure(
        Exception(
          'ClientException with SocketException: Failed host lookup: '
          "'evo.example' (OS Error: No address associated with hostname)",
        ),
      ),
      isTrue,
    );
    expect(isConnectFailure(Exception('Connection reset by peer')), isFalse);
  });
}
