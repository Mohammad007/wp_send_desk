import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/campaigns/campaign_models.dart';
import '../features/campaigns/campaign_repository.dart';
import '../features/campaigns/campaign_scheduler.dart';
import '../features/chats/chat_models.dart';
import '../features/chats/chats_controller.dart';
import '../features/chats/chats_repository.dart';
import '../features/compose/compose_models.dart';
import '../features/compose/compose_repository.dart';
import '../features/contacts/contact_models.dart';
import '../features/contacts/contacts_controller.dart';
import '../features/contacts/contacts_repository.dart';
import '../features/groups/groups_repository.dart';
import '../features/send_history/send_models.dart';
import '../features/send_history/send_repository.dart';
import '../features/settings/settings_controller.dart';
import '../features/settings/settings_models.dart';
import '../features/test_numbers/test_numbers_repository.dart';
import 'database/app_database.dart';
import 'evolution_api/evolution_api_client.dart';
import 'evolution_api/evolution_chat_api.dart';
import 'security/secret_storage.dart';
import '../features/send_history/send_pacing.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('appDatabaseProvider must be overridden at startup');
});

final secretStorageProvider = Provider<SecretStorage>((ref) {
  return FlutterSecretStorage();
});

final evolutionApiClientProvider = Provider<EvolutionApiClient>((ref) {
  return HttpEvolutionApiClient();
});

final evolutionChatApiProvider = Provider<EvolutionChatApi>((ref) {
  return EvolutionChatApi();
});

/// Live chats on the connected WhatsApp number, read from Evolution API.
final liveChatsProvider = FutureProvider.autoDispose<List<LiveChat>>((
  ref,
) async {
  final settings = ref.watch(settingsControllerProvider).valueOrNull;
  if (settings == null ||
      settings.instanceName.trim().isEmpty ||
      !settings.hasApiKey) {
    throw const EvolutionApiException(
      kind: EvolutionErrorKind.instanceNotFound,
      message:
          'Evolution API is not set up. Add Base URL, API Key and Instance in Settings.',
    );
  }
  final apiKey = await ref.read(secretStorageProvider).readToken() ?? '';
  return ref
      .read(evolutionChatApiProvider)
      .fetchChats(
        baseUrl: settings.apiBaseUrl,
        instanceName: settings.instanceName,
        apiKey: apiKey,
      );
});

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AsyncValue<AppSettingsState>>(
      (ref) => SettingsController(
        database: ref.watch(appDatabaseProvider),
        secretStorage: ref.watch(secretStorageProvider),
        evolutionClient: ref.watch(evolutionApiClientProvider),
      ),
    );

final contactsRepositoryProvider = Provider<ContactsRepository>((ref) {
  return ContactsRepository(ref.watch(appDatabaseProvider));
});

final contactsControllerProvider =
    StateNotifierProvider<ContactsController, AsyncValue<List<Contact>>>(
      (ref) => ContactsController(ref.watch(contactsRepositoryProvider)),
    );

final chatsRepositoryProvider = Provider<ChatsRepository>((ref) {
  return ChatsRepository(ref.watch(appDatabaseProvider));
});

final chatsControllerProvider =
    StateNotifierProvider<ChatsController, AsyncValue<List<ChatThread>>>(
      (ref) => ChatsController(ref.watch(chatsRepositoryProvider)),
    );

final composeRepositoryProvider = Provider<ComposeRepository>((ref) {
  return ComposeRepository(ref.watch(appDatabaseProvider));
});

final draftsProvider = FutureProvider<List<MessageDraft>>((ref) async {
  final settings = ref.watch(settingsControllerProvider).valueOrNull;
  final scope = settings?.senderScope ?? 'unconfigured';
  return ref.watch(composeRepositoryProvider).getDraftsForSender(scope);
});

final sendRepositoryProvider = Provider<SendRepository>((ref) {
  return SendRepository(ref.watch(appDatabaseProvider));
});

final sendBatchesProvider = FutureProvider<List<SendBatch>>((ref) async {
  final settings = ref.watch(settingsControllerProvider).valueOrNull;
  final scope = settings?.senderScope ?? 'unconfigured';
  return ref.watch(sendRepositoryProvider).getBatchesForSender(scope);
});

final testNumbersRepositoryProvider = Provider<TestNumbersRepository>((ref) {
  return TestNumbersRepository(ref.watch(appDatabaseProvider));
});

final groupsRepositoryProvider = Provider<GroupsRepository>((ref) {
  return GroupsRepository(ref.watch(appDatabaseProvider));
});

final groupsProvider = FutureProvider<List<ContactGroup>>((ref) async {
  // Refresh member counts when contacts change.
  ref.watch(contactsControllerProvider);
  return ref.watch(groupsRepositoryProvider).getAll();
});

final groupMembersProvider = FutureProvider.family<List<Contact>, String>((
  ref,
  groupId,
) async {
  ref.watch(contactsControllerProvider);
  return ref.watch(groupsRepositoryProvider).getMembers(groupId);
});

final campaignRepositoryProvider = Provider<CampaignRepository>((ref) {
  return CampaignRepository(ref.watch(appDatabaseProvider));
});

final campaignsProvider = FutureProvider<List<Campaign>>((ref) async {
  final settings = ref.watch(settingsControllerProvider).valueOrNull;
  final scope = settings?.senderScope ?? 'unconfigured';
  return ref.watch(campaignRepositoryProvider).getAll(scope);
});

/// Runs due campaigns while the app is open (see [InAppCampaignTicker]).
final campaignTickerProvider = Provider<InAppCampaignTicker>((ref) {
  final ticker = InAppCampaignTicker(
    db: ref.watch(appDatabaseProvider),
    secrets: ref.watch(secretStorageProvider),
    onChange: () {
      ref.invalidate(campaignsProvider);
      ref.invalidate(sendBatchesProvider);
    },
  );
  ref.onDispose(ticker.dispose);
  return ticker;
});

/// Gap between messages, chosen in Settings.
final sendPacingProvider = FutureProvider<SendPacing>(
  (ref) => SendPacing.load(ref.watch(appDatabaseProvider)),
);
