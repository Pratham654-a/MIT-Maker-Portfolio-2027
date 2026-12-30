import 'master_c/labels.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'accounting_screen.dart';
import 'app_config.dart';
import 'diary_migration/diary_image_service.dart';
import 'documents_screen.dart';
import 'hearings_screen.dart';
import 'master_c/data/workspace_snapshot.dart';
import 'master_c/screens/assistant_screen.dart';
import 'master_c/screens/calendar_screen.dart';
import 'master_c/screens/case_detail_screen.dart';
import 'master_c/screens/cases_screen.dart';
import 'master_c/screens/client360_screen.dart';
import 'master_c/screens/guided_demo_screen.dart';
import 'master_c/screens/insights_screen.dart';
import 'master_c/screens/more_screen.dart';
import 'master_c/screens/today_dashboard.dart';
import 'master_c/theme/vd_theme.dart';
import 'master_c/widgets/vd_bottom_nav.dart';
import 'master_c/widgets/vd_widgets.dart';
import 'reminder_notifications.dart';
import 'reminder_scheduling.dart';
import 'settings_screen.dart';
import 'settings_service.dart';
import 'tasks_screen.dart';
import 'voice/voice_assistant_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await AppConfig.initialize();
  } catch (_) {
    runApp(const _ConfigurationErrorApp());
    return;
  }
  String? startupWarning;
  try {
    await DiaryImageService().recoverAbandonedTemporaryFiles();
  } catch (_) {
    startupWarning = 'Some temporary diary images could not be removed. They will be retried on the next app start.';
  }
  runApp(VakilDeskApp(startupWarning: startupWarning));
}

class _ReminderLifecycleSync extends StatefulWidget {
  const _ReminderLifecycleSync({required this.child});

  final Widget child;

  @override
  State<_ReminderLifecycleSync> createState() => _ReminderLifecycleSyncState();
}

class _ReminderLifecycleSyncState extends State<_ReminderLifecycleSync>
    with WidgetsBindingObserver {
  DateTime? _lastSync;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FlutterReminderGateway.onTap = _openList;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && AppConfig.initialized) {
        _lastSync = DateTime.now();
        unawaited(safeSyncLocalReminders());
      }
    });
  }

  // Route only to a list. A stale or spoofed ID cannot select or mutate a record.
  Future<void> _openList(ReminderKind kind) async {
    if (!mounted || _opening || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _opening = true;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => kind == ReminderKind.task
              ? const TasksScreen()
              : const HearingsScreen(),
        ),
      );
    } finally {
      _opening = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final now = DateTime.now();
    if (_lastSync != null &&
        now.difference(_lastSync!) < const Duration(seconds: 30)) {
      return;
    }
    _lastSync = now;
    unawaited(safeSyncLocalReminders());
  }

  @override
  void dispose() {
    FlutterReminderGateway.onTap = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _ConfigurationErrorApp extends StatelessWidget {
  const _ConfigurationErrorApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: VdTheme.light(),
      home: const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Application configuration could not be verified. '
              'No database was opened.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

class VakilDeskApp extends StatefulWidget {
  const VakilDeskApp({super.key, this.startupWarning});

  final String? startupWarning;

  @override
  State<VakilDeskApp> createState() => _VakilDeskState();
}

class _VakilDeskState extends State<VakilDeskApp> {
  String _language = 'en';
  @override
  Widget build(BuildContext context) {
    return PracticeLabels(
      language: _language,
      child: MaterialApp(
        title: 'VakilDesk',
        debugShowCheckedModeBanner: false,
        builder: (context, child) =>
            EvaluationModeBanner(child: child ?? const SizedBox.shrink()),
        navigatorObservers: [voiceRouteObserver],
        theme: VdTheme.light(),
        home: _ReminderLifecycleSync(
          child: HomeScreen(
            startupWarning: widget.startupWarning,
            onLanguage: (lang) {
              if (lang != _language) setState(() => _language = lang);
            },
          ),
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.startupWarning, this.onLanguage});
  final ValueChanged<String>? onLanguage;

  final String? startupWarning;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _workspaceService = WorkspaceDataService();

  AppSettings _profile = const AppSettings();
  WorkspaceSnapshot _snapshot = WorkspaceSnapshot.empty();
  bool _snapshotLoading = true;
  String? _snapshotNotice;
  int _tabIndex = 0;
  int _snapshotGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshProfile());
    unawaited(_loadSnapshot());
  }

  Future<void> _refreshProfile() async {
    if (!AppConfig.initialized) return;
    try {
      final value = await SettingsService.instance.load();
      if (mounted) {
        setState(() => _profile = value);
        widget.onLanguage?.call(value.displayLanguage);
      }
    } catch (_) {
      // The workspace stays accessible if storage is unavailable.
    }
  }

  Future<void> _loadSnapshot() async {
    final generation = ++_snapshotGeneration;
    if (mounted) {
      setState(() {
        _snapshotLoading = true;
        _snapshotNotice = null;
      });
    }
    try {
      final snapshot = await _workspaceService.load();
      if (!mounted || generation != _snapshotGeneration) return;
      setState(() {
        _snapshot = snapshot;
        _snapshotLoading = false;
      });
    } catch (_) {
      if (!mounted || generation != _snapshotGeneration) return;
      setState(() {
        _snapshotLoading = false;
        _snapshotNotice = 'The local workspace could not be read. Other tools remain available from the workspace grid.';
      });
    }
  }

  void _selectTab(int index) {
    if (index == _tabIndex) return;
    setState(() => _tabIndex = index);
    if (index == 0) unawaited(_loadSnapshot());
  }

  Future<void> _openSettings() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
    if (!mounted) return;
    await _refreshProfile();
    await _loadSnapshot();
  }

  void _openVoiceAssistant(BuildContext context) {
    // A double tap during the route transition must not create a second
    // owner of the microphone channel.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const VoiceAssistantScreen()),
    );
  }

  Future<void> _pushWorkspace(BuildContext context, Widget screen) async {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    if (mounted) await _loadSnapshot();
  }

  void _openReminderSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('Local reminders'),
              subtitle: Text(
                'Review dates in the app. Local notifications are scheduled only for enabled reminders with permission. Delivery can be delayed or missed.',
              ),
            ),
            for (final reminder in const [
              ('Hearings', HearingsScreen()),
              ('Tasks and deadlines', TasksScreen()),
            ])
              ListTile(
                title: Text(reminder.$1),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.pop(sheet);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => reminder.$2),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final evaluation = AppConfig.initialized && AppConfig.current.isEvaluation;
    final compact = MediaQuery.sizeOf(context).width < 370;

    return PopScope(
      canPop: _tabIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _tabIndex != 0) {
          setState(() => _tabIndex = 0);
          unawaited(_loadSnapshot());
        }
      },
      child: Scaffold(
        appBar: _tabIndex == 0
            ? AppBar(
                toolbarHeight: compact ? 72 : 60,
                backgroundColor: VdColors.surface,
                flexibleSpace: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFFF7F4FF), Color(0xFFFFFFFF)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
                bottom: const PreferredSize(
                  preferredSize: Size.fromHeight(1),
                  child: ColoredBox(
                    color: VdColors.border,
                    child: SizedBox(height: 1),
                  ),
                ),
                titleSpacing: compact ? 10 : 16,
                title: Row(
                  children: [
                    const VdBrandMark(size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'VakilDesk',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 21,
                                    letterSpacing: -0.4,
                                    color: VdColors.textPrimary,
                                    height: 1.1,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          if (compact)
                            SizedBox(
                              height: 30,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: 120,
                                  child: Text(
                                    PracticeLabels.of(
                                      context,
                                      'Legal Practice Operating System',
                                    ),
                                    softWrap: true,
                                    maxLines: 3,
                                    overflow: TextOverflow.visible,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: VdColors.inkMuted,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                PracticeLabels.of(
                                  context,
                                  'Legal Practice Operating System',
                                ),
                                style: TextStyle(
                                  fontSize: compact ? 11 : 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: VdColors.textSecondary,
                                  letterSpacing: compact ? 0 : 0.15,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    tooltip: 'Open Voice Assistant',
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                    onPressed: () => _openVoiceAssistant(context),
                    icon: const Icon(
                      Icons.mic_none_rounded,
                      color: VdColors.primary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Review hearings and deadlines',
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                    onPressed: () => _openReminderSheet(context),
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(Icons.notifications_none_rounded),
                        if (_snapshot.todayHearings.isNotEmpty ||
                            _snapshot.overdueTaskCount > 0)
                          Positioned(
                            right: 0,
                            top: 1,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: VdColors.error,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: VdColors.surface,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Open Settings',
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                    onPressed: _openSettings,
                    icon: Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: VdColors.lavender,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.person_rounded,
                        size: 19,
                        color: VdColors.primary,
                      ),
                    ),
                  ),
                  if (!compact) const SizedBox(width: 4),
                ],
              )
            : null,
        body: SafeArea(
          top: _tabIndex != 0,
          bottom: false,
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_tabIndex),
            duration: VdMotion.of(context, 180),
            tween: Tween(begin: 0.82, end: 1),
            builder: (_, value, child) => Opacity(opacity: value, child: child),
            child: switch (_tabIndex) {
              0 => RefreshIndicator(
                onRefresh: _loadSnapshot,
                child: SingleChildScrollView(
                  key: const PageStorageKey('master_c_today_tab'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.startupWarning != null) ...[
                        VdInfoBanner(
                          title: 'Temporary image cleanup incomplete',
                          message: widget.startupWarning!,
                          tone: VdTone.warning,
                          icon: Icons.warning_amber_outlined,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TodayDashboard(
                        snapshot: _snapshot,
                        profile: _profile,
                        loading: _snapshotLoading,
                        loadNotice: _snapshotNotice,
                        evaluation: evaluation,
                        onRefresh: _loadSnapshot,
                        onOpenCases: () => _selectTab(1),
                        onOpenCalendar: () => _selectTab(3),
                        onOpenAssistant: () => _selectTab(2),
                        onOpenInsights: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                InsightsScreen(initialSnapshot: _snapshot),
                          ),
                        ),
                        onOpenClients: () => _pushWorkspace(
                          context,
                          const Client360ListScreen(),
                        ),
                        onOpenGuidedDemo: () =>
                            _pushWorkspace(context, const GuidedDemoScreen()),
                        onOpenCase: (caseId) async {
                          await Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CaseDetailScreen(caseId: caseId),
                            ),
                          );
                          if (mounted) await _loadSnapshot();
                        },
                        onOpenVoice: () => _openVoiceAssistant(context),
                        onOpenTasks: () =>
                            _pushWorkspace(context, const TasksScreen()),
                        onOpenAccounting: () =>
                            _pushWorkspace(context, const AccountingScreen()),
                        onOpenDocuments: () =>
                            _pushWorkspace(context, const DocumentsScreen()),
                      ),
                      const SizedBox(height: 20),
                      const VdSectionHeader(title: 'Your Workspace'),
                      WorkspaceGrid(
                        quickActionsVisible: true,
                        onOpen: (screen) => _pushWorkspace(context, screen),
                      ),
                    ],
                  ),
                ),
              ),
              1 => const CasesTab(),
              2 => const AskVakilDeskTab(),
              3 => const CalendarTab(),
              _ => MoreTab(
                onOpenSettings: _openSettings,
                onSwitchToAssistant: () => _selectTab(2),
                onSwitchToCalendar: () => _selectTab(3),
                onSwitchToCases: () => _selectTab(1),
              ),
            },
          ),
        ),
        bottomNavigationBar: VdBottomNav(
          selectedIndex: _tabIndex,
          onSelected: _selectTab,
          onAssistantLongPress: () => _openVoiceAssistant(context),
        ),
      ),
    );
  }
}
