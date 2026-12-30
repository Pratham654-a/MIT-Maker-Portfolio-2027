/// Canonical typed-command examples shown when voice input is unsupported or
/// ambiguous. These strings are data only; nothing is executed.
final class CommandSuggestions {
  const CommandSuggestions._();

  static const String hearingToday = '/hearing today';
  static const String hearingTomorrow = '/hearing tomorrow';
  static const String hearingWeek = '/hearing week';
  static const String pendingTasks = '/tasks pending';
  static const String caseLookup = '/case <case-number>';
  static const String caseSearch = '/search <name or keyword>';
  static const String createTask =
      '/task create due tomorrow case <case-number> <task title>';
  static const String payments = '/payments';
  static const String help = '/help';

  static const List<String> all = <String>[
    hearingToday,
    hearingTomorrow,
    hearingWeek,
    '/hearing upcoming',
    pendingTasks,
    '/tasks overdue',
    '/tasks upcoming',
    caseLookup,
    caseSearch,
    createTask,
    payments,
    help,
  ];

  static const List<String> fallback = <String>[
    hearingToday,
    pendingTasks,
    caseSearch,
    payments,
    help,
  ];
}
