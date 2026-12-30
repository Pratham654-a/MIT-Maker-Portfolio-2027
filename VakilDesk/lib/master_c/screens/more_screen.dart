import 'package:material_ui/material_ui.dart';

import '../../accounting_screen.dart';
import '../../app_config.dart';
import '../../diary_migration/diary_migration_screen.dart';
import '../../clients_screen.dart';
import '../../documents_screen.dart';
import '../../hearings_screen.dart';
import '../../judicial_search_screen.dart';
import '../../my_cases_screen.dart';
import '../../practice_analytics_screen.dart';
import '../../tasks_screen.dart';
import '../../voice/voice_assistant_screen.dart';
import '../../voice_notes_screen.dart';
import '../../workflow_lab_screen.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';
import 'client360_screen.dart';
import 'evaluation_info_screen.dart';
import 'guided_demo_screen.dart';
import 'insights_screen.dart';
import 'privacy_security_screen.dart';

class MoreTab extends StatelessWidget {
  const MoreTab({
    super.key,
    required this.onOpenSettings,
    required this.onSwitchToAssistant,
    required this.onSwitchToCalendar,
    required this.onSwitchToCases,
  });

  final Future<void> Function() onOpenSettings;
  final VoidCallback onSwitchToAssistant;
  final VoidCallback onSwitchToCalendar;
  final VoidCallback onSwitchToCases;

  Future<void> _push(BuildContext context, Widget screen) async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  @override
  Widget build(BuildContext context) {
    final evaluation = AppConfig.initialized && AppConfig.current.isEvaluation;
    return ListView(
      key: const PageStorageKey('master_c_more_tab'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFECE5FF), Color(0xFFF6F3FF)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(VdRadii.cardLarge),
          ),
          child: Row(
            children: [
              const VdBrandMark(size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'VakilDesk',
                      style: TextStyle(
                        color: VdColors.deep,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Legal intelligence workspace',
                      style: TextStyle(
                        color: VdColors.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (evaluation) ...[
                      const SizedBox(height: 6),
                      const VdStatusBadge(
                        label: 'Evaluation build · synthetic only',
                        tone: VdTone.warning,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        VdSectionHeader(
          title: 'Navigate',
          subtitle: 'Jump to the main workspace areas',
        ),
        VdCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            children: [
              VdActionTile(
                icon: Icons.folder_copy_rounded,
                title: 'Case board',
                subtitle: 'Active, pending, disposed and archived matters',
                onTap: onSwitchToCases,
              ),
              const Divider(height: 1),
              VdActionTile(
                icon: Icons.auto_awesome_rounded,
                title: 'Ask VakilDesk',
                subtitle:
                    'Local rule-based assistant and reviewed task creation',
                onTap: onSwitchToAssistant,
              ),
              const Divider(height: 1),
              VdActionTile(
                icon: Icons.calendar_month_rounded,
                title: 'Hearing calendar',
                subtitle: 'Day, week and month views with conflict review',
                onTap: onSwitchToCalendar,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        VdSectionHeader(
          title: 'Your Workspace',
          subtitle: 'Every existing tool remains available alongside the new workspace',
        ),
        WorkspaceGrid(onOpen: (screen) => _push(context, screen)),
        const SizedBox(height: 18),
        VdSectionHeader(
          title: 'Legal intelligence',
          subtitle: 'Synthetic judicial workflows and transparent simulation',
        ),
        VdCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            children: [
              if (evaluation &&
                  AppConfig.current.databaseName ==
                      AppConfig.evaluationDatabaseName)
                VdActionTile(
                  icon: Icons.manage_search_rounded,
                  title: 'Judicial search',
                  subtitle: 'Match a local case with the synthetic register',
                  onTap: () => _push(context, const JudicialSearchScreen()),
                ),
              VdActionTile(
                icon: Icons.science_outlined,
                title: 'Workflow simulation lab',
                subtitle: 'Compare deterministic fictional refresh policies',
                onTap: () => _push(context, const WorkflowLabScreen()),
              ),
              const Divider(height: 1),
              VdActionTile(
                icon: Icons.auto_stories_outlined,
                title: 'Guided fictional demo',
                subtitle: 'Eight steps with Aarav Test and Meera Demo',
                onTap: () => _push(context, const GuidedDemoScreen()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        VdSectionHeader(
          title: 'Clients & insights',
          subtitle: 'Relationship context and observed practice indicators',
        ),
        VdCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            children: [
              VdActionTile(
                icon: Icons.people_alt_rounded,
                title: 'Client 360',
                subtitle: 'Matters, documents, tasks and balances by client',
                onTap: () => _push(context, const Client360ListScreen()),
              ),
              const Divider(height: 1),
              VdActionTile(
                icon: Icons.insights_rounded,
                title: 'Practice insights',
                subtitle: 'Observed case, task and collection indicators',
                onTap: () => _push(context, const InsightsScreen()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        VdSectionHeader(
          title: 'Trust & settings',
          subtitle: 'Security posture, evaluation identity and preferences',
        ),
        VdCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            children: [
              VdActionTile(
                icon: Icons.shield_outlined,
                title: 'Privacy & security',
                subtitle: 'What is configured, what is not implemented',
                onTap: () => _push(context, const PrivacySecurityScreen()),
              ),
              const Divider(height: 1),
              VdActionTile(
                icon: Icons.fact_check_outlined,
                title: 'Evaluation & build info',
                subtitle: 'Isolation, database identity and limitations',
                onTap: () => _push(context, const EvaluationInfoScreen()),
              ),
              const Divider(height: 1),
              VdActionTile(
                icon: Icons.settings_outlined,
                title: 'Open Settings',
                subtitle: 'Advocate profile, language, diary and notifications',
                onTap: onOpenSettings,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Independent student prototype · No official judicial approval · No live court data or legal advice',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            height: 1.4,
            color: VdColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _LegacyWorkspaceTile extends StatelessWidget {
  const _LegacyWorkspaceTile({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 132),
      child: VdCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: VdColors.lavender,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 22, color: VdColors.primary),
            ),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14.5,
                color: VdColors.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: VdColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class WorkspaceGrid extends StatelessWidget {
  const WorkspaceGrid({
    super.key,
    required this.onOpen,
    this.quickActionsVisible = false,
  });
  final ValueChanged<Widget> onOpen;
  final bool quickActionsVisible;
  bool get _judicialAvailable =>
      AppConfig.initialized &&
      AppConfig.current.isEvaluation &&
      AppConfig.current.databaseName == AppConfig.evaluationDatabaseName;

  @override
  Widget build(BuildContext context) {
    final features = [
      ('My Cases', 'Manage cases', Icons.folder_open_rounded),
      ('Clients', 'Client records', Icons.people_alt_rounded),
      ('Hearings', 'Court dates', Icons.calendar_month_rounded),
      if (!quickActionsVisible)
        ('Documents', 'Case files', Icons.description_rounded),
      if (!quickActionsVisible)
        ('Accounting', 'Fees & payments', Icons.account_balance_wallet_rounded),
      ('Task Manager', 'Manage deadlines', Icons.task_alt_rounded),
      ('Diary Migration', 'Scan paper diaries', Icons.document_scanner_rounded),
      ('Analytics', 'Practice insights', Icons.insights_rounded),
      ('Voice Notes', 'Dictate and save notes', Icons.sticky_note_2_rounded),
      ('Voice Assistant', 'Speak or type', Icons.mic_none_rounded),
      if (quickActionsVisible && _judicialAvailable)
        ('Judicial search', 'Synthetic register', Icons.manage_search_rounded),
    ];
    final destinations = <String, Widget Function()>{
      'My Cases': () => const MyCasesScreen(),
      'Clients': () => const ClientsScreen(),
      'Hearings': () => const HearingsScreen(),
      'Documents': () => const DocumentsScreen(),
      'Accounting': () => const AccountingScreen(),
      'Task Manager': () => const TasksScreen(),
      'Diary Migration': () => const DiaryMigrationScreen(),
      'Analytics': () => const PracticeAnalyticsScreen(),
      'Voice Notes': () => const VoiceNotesScreen(),
      'Voice Assistant': () => const VoiceAssistantScreen(),
      'Judicial search': () => const JudicialSearchScreen(),
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaledTitle = MediaQuery.textScalerOf(context).scale(15);
        final singleColumn = constraints.maxWidth < scaledTitle * 19;
        final width = singleColumn
            ? constraints.maxWidth
            : (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final feature in features)
              SizedBox(
                width: width,
                child: _LegacyWorkspaceTile(
                  label: feature.$1,
                  subtitle: feature.$2,
                  icon: feature.$3,
                  onTap: () {
                    final destination = destinations[feature.$1];
                    if (destination != null) onOpen(destination());
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
