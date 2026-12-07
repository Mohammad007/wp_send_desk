import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import '../../core/evolution_api/evolution_api_client.dart';
import '../../core/security/secret_storage.dart';
import 'settings_models.dart';

class SettingsController extends StateNotifier<AsyncValue<AppSettingsState>> {
  SettingsController({
    required AppDatabase database,
    required SecretStorage secretStorage,
    required EvolutionApiClient evolutionClient,
  }) : _db = database,
       _secrets = secretStorage,
       _client = evolutionClient,
       super(const AsyncValue.loading()) {
    load();
  }

  final AppDatabase _db;
  final SecretStorage _secrets;
  final EvolutionApiClient _client;

  Future<void> load() async {
    try {
      final rows = await _db.raw.query('settings');
      final map = <String, String>{
        for (final r in rows) r['key'] as String: r['value'] as String,
      };
      final key = await _secrets.readToken();
      final themeStr = map['theme_mode'] ?? 'system';
      final themeMode = switch (themeStr) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

      state = AsyncValue.data(
        AppSettingsState(
          apiBaseUrl: map['api_base_url'] ?? AppSettingsState.defaultBaseUrl,
          instanceName: map['instance_name'] ?? '',
          connectionState: map['connection_state'] ?? 'disconnected',
          hasApiKey: key != null && key.isNotEmpty,
          isVerified: map['is_verified'] == 'true',
          hasCompletedOnboarding: map['has_completed_onboarding'] == 'true',
          themeMode: themeMode,
        ),
      );
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> _saveKv(String key, String value) async {
    await _db.raw.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> setThemeMode(ThemeMode themeMode) async {
    final value = switch (themeMode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _saveKv('theme_mode', value);
    final current = state.valueOrNull ?? const AppSettingsState();
    state = AsyncValue.data(current.copyWith(themeMode: themeMode));
  }

  Future<List<EvolutionInstanceSummary>> fetchInstances({
    required String baseUrl,
    required String apiKey,
  }) {
    return _client.fetchInstances(
      baseUrl: baseUrl.trim(),
      apiKey: apiKey.trim(),
    );
  }

  Future<EvolutionConnectionResult> verifyAndSaveCredentials({
    required String baseUrl,
    required String instanceName,
    required String apiKey,
  }) async {
    final cleanUrl = baseUrl.trim();
    final cleanInstance = instanceName.trim();
    final cleanKey = apiKey.trim();

    if (cleanUrl.isEmpty ||
        (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://'))) {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.networkError,
        message: 'Enter a valid http:// or https:// API Base URL.',
      );
    }
    if (cleanInstance.isEmpty) {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.instanceNotFound,
        message: 'Instance Name is required.',
      );
    }
    if (cleanKey.isEmpty) {
      throw const EvolutionApiException(
        kind: EvolutionErrorKind.invalidApiKey,
        message: 'API Key is required.',
      );
    }

    final result = await _client.verifyConnection(
      baseUrl: cleanUrl,
      instanceName: cleanInstance,
      apiKey: cleanKey,
    );

    await _secrets.writeToken(cleanKey);
    await _saveKv('api_base_url', result.baseUrl);
    await _saveKv('instance_name', result.instanceName);
    await _saveKv('connection_state', result.state);
    await _saveKv('is_verified', 'true');
    await _saveKv('has_completed_onboarding', 'true');

    final current = state.valueOrNull ?? const AppSettingsState();
    state = AsyncValue.data(
      current.copyWith(
        apiBaseUrl: result.baseUrl,
        instanceName: result.instanceName,
        connectionState: result.state,
        hasApiKey: true,
        isVerified: true,
        hasCompletedOnboarding: true,
      ),
    );
    return result;
  }

  Future<void> disconnectAndRemoveCredentials() async {
    await _secrets.deleteToken();
    await _saveKv('instance_name', '');
    await _saveKv('connection_state', 'disconnected');
    await _saveKv('is_verified', 'false');

    final current = state.valueOrNull ?? const AppSettingsState();
    state = AsyncValue.data(
      current.copyWith(
        instanceName: '',
        connectionState: 'disconnected',
        hasApiKey: false,
        isVerified: false,
      ),
    );
  }

  Future<void> clearAllLocalData() async {
    await _secrets.deleteToken();
    await _db.clearAllLocalData();
    state = const AsyncValue.data(AppSettingsState());
  }
}
