import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/security/secret_storage.dart';
import '../../core/theme/app_theme.dart';
import '../send_history/send_pacing.dart';
import 'setup_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsControllerProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (settings) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Evolution API Connection',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: Text(
                    settings.isConfigured
                        ? 'Instance: ${settings.instanceName}'
                        : 'Not Connected',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'URL: ${settings.apiBaseUrl}\n'
                    'State: ${settings.connectionState} · API Key: ${settings.hasApiKey ? maskToken("configured-key") : "None"}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const EvolutionSetupScreen(),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Theme',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: Icon(Icons.light_mode_outlined),
                        label: Text('Light'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: Icon(Icons.brightness_auto_outlined),
                        label: Text('System'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: Icon(Icons.dark_mode_outlined),
                        label: Text('Dark'),
                      ),
                    ],
                    selected: {settings.themeMode},
                    onSelectionChanged: (selected) {
                      ref
                          .read(settingsControllerProvider.notifier)
                          .setThemeMode(selected.first);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Sending speed',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              const _PacingCard(),
              const SizedBox(height: 20),
              Text(
                'Privacy and Data',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.power_outlined),
                      title: const Text('Update URL & API Key'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const EvolutionSetupScreen(),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.lock_outline_rounded),
                      title: const Text('Remove Credentials'),
                      subtitle: const Text(
                        'Delete the saved API Key and instance name',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _confirmRemoveCredentials(context, ref),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(
                        Icons.delete_forever_outlined,
                        color: AppColors.errorFg,
                      ),
                      title: const Text(
                        'Clear Local Data',
                        style: TextStyle(color: AppColors.errorFg),
                      ),
                      subtitle: const Text(
                        'Remove contacts, imported chats, drafts, and send history',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _confirmClearLocalData(context, ref),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmRemoveCredentials(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Credentials?'),
        content: const Text(
          'This will delete your stored Evolution API Key and instance configuration from secure storage.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref
          .read(settingsControllerProvider.notifier)
          .disconnectAndRemoveCredentials();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Credentials removed.')));
      }
    }
  }

  Future<void> _confirmClearLocalData(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Local Data?'),
        content: const Text(
          'This will permanently remove all contacts, imported chats, drafts, send history, test numbers, and credentials.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.errorFg),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear Data'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(settingsControllerProvider.notifier).clearAllLocalData();
      ref.invalidate(contactsControllerProvider);
      ref.invalidate(chatsControllerProvider);
      ref.invalidate(draftsProvider);
      ref.invalidate(sendBatchesProvider);
    }
  }
}

/// Pick how fast Compose and Campaigns send.
class _PacingCard extends ConsumerWidget {
  const _PacingCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(sendPacingProvider).valueOrNull;
    final primary = Theme.of(context).colorScheme.primary;
    return Card(
      child: Column(
        children: [
          for (final p in SendPacing.values)
            ListTile(
              leading: Icon(
                p == SendPacing.oneByOne
                    ? Icons.timer_outlined
                    : Icons.view_module_outlined,
              ),
              title: Text(
                p.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(p.description),
              trailing: Icon(
                current == p
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: current == p ? primary : null,
              ),
              onTap: () async {
                await p.save(ref.read(appDatabaseProvider));
                ref.invalidate(sendPacingProvider);
              },
            ),
        ],
      ),
    );
  }
}
