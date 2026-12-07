import 'package:flutter/material.dart';

class AppSettingsState {
  const AppSettingsState({
    this.apiBaseUrl = defaultBaseUrl,
    this.instanceName = '',
    this.connectionState = 'disconnected',
    this.hasApiKey = false,
    this.isVerified = false,
    this.hasCompletedOnboarding = false,
    this.themeMode = ThemeMode.system,
  });

  static const String defaultBaseUrl =
      'https://evolution-api-production-fbe20ed3.up.railway.app';

  final String apiBaseUrl;
  final String instanceName;
  final String connectionState;
  final bool hasApiKey;
  final bool isVerified;
  final bool hasCompletedOnboarding;
  final ThemeMode themeMode;

  /// Scopes drafts and send history to the active Evolution API instance.
  String get senderScope {
    if (instanceName.trim().isEmpty) return 'unconfigured';
    return 'evo:${apiBaseUrl.trim()}:${instanceName.trim()}';
  }

  String get senderLabel {
    if (instanceName.trim().isEmpty) return 'Not configured';
    return '$instanceName ($connectionState)';
  }

  bool get isConfigured =>
      apiBaseUrl.trim().isNotEmpty &&
      instanceName.trim().isNotEmpty &&
      hasApiKey &&
      isVerified;

  AppSettingsState copyWith({
    String? apiBaseUrl,
    String? instanceName,
    String? connectionState,
    bool? hasApiKey,
    bool? isVerified,
    bool? hasCompletedOnboarding,
    ThemeMode? themeMode,
  }) {
    return AppSettingsState(
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      instanceName: instanceName ?? this.instanceName,
      connectionState: connectionState ?? this.connectionState,
      hasApiKey: hasApiKey ?? this.hasApiKey,
      isVerified: isVerified ?? this.isVerified,
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
      themeMode: themeMode ?? this.themeMode,
    );
  }
}
