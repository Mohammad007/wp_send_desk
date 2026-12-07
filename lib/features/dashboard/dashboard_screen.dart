import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/widgets/premium.dart';
import '../../core/widgets/status_pill.dart';
import '../campaigns/campaign_models.dart';
import '../campaigns/campaigns_screen.dart';
import '../chats/chats_screen.dart';
import '../compose/compose_screen.dart';
import '../contacts/contacts_screen.dart';
import '../contacts/csv_import_screen.dart';
import '../groups/groups_screen.dart';
import '../send_history/batch_detail_screen.dart';
import '../send_history/send_history_screen.dart';
import '../settings/settings_screen.dart';
import '../test_numbers/test_numbers_screen.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    // Sends due campaigns while the app is open.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(campaignTickerProvider).start(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardTab(onNavigateTab: (idx) => setState(() => _tabIndex = idx)),
      const ContactsScreen(),
      const ChatsScreen(),
      const SendHistoryScreen(),
      const SettingsScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _tabIndex, children: pages),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: Theme.of(context).dividerTheme.color ?? Colors.black12,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _tabIndex,
          onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.people_outline_rounded),
              selectedIcon: Icon(Icons.people_rounded),
              label: 'Contacts',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline_rounded),
              selectedIcon: Icon(Icons.chat_bubble_rounded),
              label: 'Chats',
            ),
            NavigationDestination(
              icon: Icon(Icons.history_rounded),
              selectedIcon: Icon(Icons.history_rounded),
              label: 'History',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}

class DashboardTab extends ConsumerWidget {
  const DashboardTab({super.key, required this.onNavigateTab});

  final void Function(int tabIndex) onNavigateTab;

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider).valueOrNull;
    final contacts = ref.watch(contactsControllerProvider).valueOrNull ?? [];
    final drafts = ref.watch(draftsProvider).valueOrNull ?? [];
    final batches = ref.watch(sendBatchesProvider).valueOrNull ?? [];
    final groups = ref.watch(groupsProvider).valueOrNull ?? const [];
    final campaigns = ref.watch(campaignsProvider).valueOrNull ?? const [];
    final theme = Theme.of(context);
    final fmt = DateFormat('d MMM · h:mm a');

    final eligibleCount = contacts.where((c) => c.isEligibleForOutreach).length;
    final activeCampaigns = campaigns
        .where(
          (c) =>
              c.status == CampaignStatus.scheduled ||
              c.status == CampaignStatus.running,
        )
        .length;
    final connected = settings?.isConfigured ?? false;

    final actions = <_QuickAction>[
      _QuickAction(
        Icons.send_rounded,
        'Compose',
        'Text or poster',
        () => _push(context, const ComposeScreen()),
      ),
      _QuickAction(
        Icons.campaign_rounded,
        'Campaigns',
        'Schedule & background',
        () => _push(context, const CampaignsScreen()),
      ),
      _QuickAction(
        Icons.groups_rounded,
        'Groups',
        'Send to many at once',
        () => _push(context, const GroupsScreen()),
      ),
      _QuickAction(
        Icons.forum_rounded,
        'WhatsApp Chats',
        'All chats on your number',
        () => onNavigateTab(2),
      ),
      _QuickAction(
        Icons.upload_file_rounded,
        'Import Contacts',
        'CSV: name, mobile',
        () => _push(context, const CsvImportScreen()),
      ),
      _QuickAction(
        Icons.science_rounded,
        'Test Numbers',
        'Demo-only generator',
        () => _push(context, const TestNumbersScreen()),
      ),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            // Top bar
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _greeting(),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        'WA Send Desk',
                        style: theme.textTheme.headlineSmall,
                      ),
                    ],
                  ),
                ),
                if (settings != null)
                  StatusPill(
                    label: connected ? 'Connected' : 'Disconnected',
                    tone: connected ? PillTone.success : PillTone.warning,
                    icon: connected ? Icons.circle : Icons.link_off_rounded,
                  ),
              ],
            ),
            const SizedBox(height: 20),

            // Hero
            GradientCard(
              onTap: () => onNavigateTab(connected ? 1 : 4),
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              connected
                                  ? Icons.verified_rounded
                                  : Icons.link_off_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              connected
                                  ? (settings?.instanceName ?? '')
                                  : 'Tap to connect Evolution API',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      const Icon(
                        Icons.arrow_outward_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Ready to message',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$eligibleCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 44,
                          height: 1.05,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1.5,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'contacts',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        _HeroStat(label: 'Total', value: '${contacts.length}'),
                        const _HeroDivider(),
                        _HeroStat(label: 'Groups', value: '${groups.length}'),
                        const _HeroDivider(),
                        _HeroStat(
                          label: 'Active campaigns',
                          value: '$activeCampaigns',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SectionHeader(title: 'Quick actions'),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: actions.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.35,
              ),
              itemBuilder: (_, i) => _QuickActionCard(action: actions[i]),
            ),

            SectionHeader(
              title: 'Recent drafts',
              actionLabel: drafts.isEmpty ? null : 'New',
              onAction: () => _push(context, const ComposeScreen()),
            ),
            if (drafts.isEmpty)
              const _HintCard(
                icon: Icons.drafts_outlined,
                text: 'No saved drafts yet.',
              )
            else
              for (final d in drafts.take(3)) ...[
                Card(
                  child: ListTile(
                    leading: const IconBadge(icon: Icons.drafts_rounded),
                    title: Text(
                      d.isTemplate
                          ? (d.templateName.isEmpty
                                ? 'Untitled template'
                                : d.templateName)
                          : '${d.kind.label} draft',
                    ),
                    subtitle: Text('Updated ${fmt.format(d.updatedAt)}'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _push(context, ComposeScreen(initialDraft: d)),
                  ),
                ),
                const SizedBox(height: 8),
              ],

            SectionHeader(
              title: 'Latest sends',
              actionLabel: batches.isEmpty ? null : 'See all',
              onAction: () => onNavigateTab(3),
            ),
            if (batches.isEmpty)
              const _HintCard(
                icon: Icons.outbox_outlined,
                text: 'No messages sent yet from this instance.',
              )
            else
              for (final b in batches.take(3)) ...[
                Card(
                  child: ListTile(
                    leading: const IconBadge(icon: Icons.outbox_rounded),
                    title: Text(
                      b.templateName.isNotEmpty
                          ? b.templateName
                          : (b.previewSummary.trim().isEmpty
                                ? 'Text message'
                                : b.previewSummary.trim()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${fmt.format(b.createdAt)} · ${b.totalCount} recipients',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _push(context, BatchDetailScreen(batch: b)),
                  ),
                ),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }
}

class _QuickAction {
  const _QuickAction(this.icon, this.title, this.subtitle, this.onTap);
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({required this.action});

  final _QuickAction action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: action.onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(icon: action.icon, size: 42),
              const Spacer(),
              Text(
                action.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                action.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroDivider extends StatelessWidget {
  const _HeroDivider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 28,
    color: Colors.white.withValues(alpha: 0.2),
  );
}

class _HintCard extends StatelessWidget {
  const _HintCard({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            IconBadge(icon: icon, size: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
        ),
      ),
    );
  }
}
