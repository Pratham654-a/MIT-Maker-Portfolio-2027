import '../labels.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../edit_case_screen.dart';
import '../../add_case_screen.dart';
import '../data/workspace_snapshot.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';
import 'case_detail_screen.dart';

const calendarModes = ['Month', 'Week', 'Day'];
const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

DateTime startOfWeek(DateTime date) {
  final day = dateOnly(date);
  return day.subtract(Duration(days: day.weekday - 1));
}

DateTime startOfMonth(DateTime date) => DateTime(date.year, date.month);

DateTime addMonths(DateTime date, int delta) =>
    DateTime(date.year, date.month + delta, 1);

/// Six weeks of cells starting on the Monday on or before the first of the
/// month. Consecutive months share the same 42-cell grid.
List<DateTime> monthGridDays(DateTime month) {
  final first = startOfMonth(month);
  final start = startOfWeek(first);
  return [for (var i = 0; i < 42; i++) dateOnly(start.add(Duration(days: i)))];
}

List<HearingItem> hearingsForDay(WorkspaceSnapshot? snapshot, DateTime day) {
  if (snapshot == null) return const [];
  final target = dateOnly(day);
  return snapshot.hearings
      .where((item) => item.date == target)
      .toList(growable: false);
}

List<HearingConflict> conflictsInRange(
  WorkspaceSnapshot? snapshot,
  DateTime start,
  DateTime end,
) {
  if (snapshot == null) return const [];
  final from = dateOnly(start);
  final to = dateOnly(end);
  return snapshot.potentialConflicts
      .where(
        (conflict) =>
            !conflict.date.isBefore(from) && !conflict.date.isAfter(to),
      )
      .toList(growable: false);
}

class CalendarTab extends StatefulWidget {
  const CalendarTab({
    super.key,
    this.service = const WorkspaceDataService(),
    this.initialSnapshot,
    this.initialDate,
  });

  final WorkspaceDataService service;
  final WorkspaceSnapshot? initialSnapshot;
  final DateTime? initialDate;

  @override
  State<CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<CalendarTab> {
  late DateTime _anchor;
  String _source = 'All hearings';
  Map<DateTime, List<HearingItem>> _byDate = {};
  List<HearingItem> _items(DateTime date) => _byDate[date] ?? const [];
  Future<void> _addHearing() async {
    final cases = _snapshot?.activeCases ?? const <Map<String, dynamic>>[];
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView.builder(
          itemCount: cases.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) {
              return ListTile(
                title: Text('Add hearing · ${formatShortDate(_anchor)}'),
                subtitle: const Text(
                  'Choose a case to review its next hearing. Existing dates stay unchanged until you edit and save.',
                ),
              );
            }
            if (i == 1) {
              return ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: const Text('Add a new case'),
                onTap: () => Navigator.pop(context, -1),
              );
            }
            final row = cases[i - 2];
            return ListTile(
              title: Text('${row['caseNumber']} · ${row['clientName']}'),
              subtitle: Text(
                '${row['courtName']} · ${row['hearingDate'] ?? 'No hearing date'}',
              ),
              onTap: () => Navigator.pop(context, i - 2),
            );
          },
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final row = choice < 0 ? null : cases[choice];
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => row == null
            ? const AddCaseScreen()
            : EditCaseScreen(
                caseData: {
                  ...row,
                  if ((row['hearingDate']?.toString() ?? '').trim().isEmpty)
                    'hearingDate':
                        '${_anchor.day}/${_anchor.month}/${_anchor.year}',
                },
              ),
      ),
    );
    if (mounted) await _load();
  }

  String _mode = 'Month';
  bool _restored = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    final saved = PageStorage.maybeOf(context)
        ?.readState(context, identifier: 'calendarSelection');
    if (saved is (DateTime, String, String) && widget.initialDate == null) {
      _anchor = saved.$1;
      _mode = saved.$2;
      _source = saved.$3;
    }
  }

  void _change(VoidCallback change) {
    setState(change);
    PageStorage.maybeOf(context)?.writeState(context, (
      _anchor,
      _mode,
      _source,
    ), identifier: 'calendarSelection');
  }

  WorkspaceSnapshot? _snapshot;
  bool _loading = true;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _anchor = dateOnly(widget.initialDate ?? DateTime.now());
    final initial = widget.initialSnapshot;
    if (initial != null) {
      _snapshot = initial;
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final snapshot = await widget.service.load();
      if (!mounted || generation != _generation) return;
      setState(() {
        _snapshot = snapshot;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = 'Hearing dates could not be read from local storage.';
      });
    }
  }

  void _shift(int direction) {
    _change(() {
      _anchor = switch (_mode) {
        'Day' => dateOnly(_anchor.add(Duration(days: direction))),
        'Week' => dateOnly(_anchor.add(Duration(days: 7 * direction))),
        _ => addMonths(_anchor, direction),
      };
    });
  }

  void _selectDay(DateTime date) {
    _change(() => _anchor = dateOnly(date));
  }

  Future<void> _openHearing(HearingItem item) async {
    final caseId = item.caseId;
    if (caseId == null) {
      await showVdSheet<void>(
        context,
        title: 'Diary hearing',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VdValueRow(
              label: 'Case',
              value: item.caseNumber.isEmpty
                  ? 'Unlinked diary entry'
                  : item.caseNumber,
            ),
            VdValueRow(
              label: 'Date',
              value: item.date == null
                  ? item.rawDate
                  : formatLongDate(item.date!),
            ),
            VdValueRow(
              label: 'Court',
              value: item.courtName.isEmpty ? 'Not recorded' : item.courtName,
            ),
            VdValueRow(label: 'Recorded date', value: item.rawDate),
            const SizedBox(height: 12),
            const VdInfoBanner(
              message: 'This diary entry is not linked to a case file. Expand or edit it from the diary migration workspace.',
              icon: Icons.menu_book_rounded,
            ),
          ],
        ),
      );
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => CaseDetailScreen(caseId: caseId)),
    );
    if (mounted && widget.initialSnapshot == null) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    _byDate = {};
    for (final item in snapshot?.hearings ?? const <HearingItem>[]) {
      if (item.date == null ||
          (_source == 'Diary only' && !item.isDiaryEntry) ||
          (_source == 'Cases only' && item.isDiaryEntry)) {
        continue;
      }
      (_byDate[item.date!] ??= []).add(item);
    }
    final today = snapshot == null ? dateOnly(DateTime.now()) : snapshot.today;
    final (rangeStart, rangeEnd) = switch (_mode) {
      'Day' => (_anchor, _anchor),
      'Week' => (
        startOfWeek(_anchor),
        dateOnly(startOfWeek(_anchor).add(const Duration(days: 6))),
      ),
      _ => (
        startOfMonth(_anchor),
        DateTime(_anchor.year, _anchor.month + 1, 0),
      ),
    };
    final conflicts = conflictsInRange(snapshot, rangeStart, rangeEnd);

    final largeType = MediaQuery.textScalerOf(context).scale(14) > 19;
    final addInHeader = _mode == 'Week' || largeType;
    final compact = largeType || MediaQuery.sizeOf(context).width < 370;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(PracticeLabels.of(context, 'Hearing Calendar')),
        ),
        actions: [
          if (compact)
            IconButton(
              tooltip: PracticeLabels.of(context, 'Today'),
              onPressed: () => _change(() => _anchor = today),
              icon: const Icon(Icons.today_outlined),
            )
          else
            TextButton(
              onPressed: () => _change(() => _anchor = today),
              child: Text(PracticeLabels.of(context, 'Today')),
            ),
          if (addInHeader)
            IconButton(
              tooltip: PracticeLabels.of(context, 'Add hearing'),
              onPressed: _addHearing,
              icon: const Icon(Icons.add_circle, color: VdColors.primary),
            ),
          PopupMenuButton<String>(
            tooltip: PracticeLabels.of(context, 'Filter hearings'),
            icon: Icon(
              _source == 'All hearings'
                  ? Icons.filter_alt_outlined
                  : Icons.filter_alt,
              color: VdColors.primary,
            ),
            initialValue: _source,
            onSelected: (v) => _change(() => _source = v),
            itemBuilder: (_) => [
              for (final v in ['All hearings', 'Cases only', 'Diary only'])
                CheckedPopupMenuItem(
                  value: v,
                  checked: v == _source,
                  child: Text(PracticeLabels.of(context, v)),
                ),
            ],
          ),
        ],
      ),
      floatingActionButton: addInHeader
          ? null
          : _mode == 'Day'
          ? FloatingActionButton.extended(
              tooltip: PracticeLabels.of(context, 'Add hearing'),
              onPressed: _addHearing,
              icon: const Icon(Icons.add),
              label: Text(PracticeLabels.of(context, 'Add hearing')),
            )
          : FloatingActionButton(
              tooltip: PracticeLabels.of(context, 'Add hearing'),
              onPressed: _addHearing,
              shape: const CircleBorder(),
              backgroundColor: VdColors.primary,
              foregroundColor: Colors.white,
              child: const Icon(Icons.add),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const PageStorageKey('master_c_calendar_tab'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 92),
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: VdColors.lavender,
                borderRadius: BorderRadius.circular(24),
              ),
              child: LayoutBuilder(
                builder: (context, b) {
                  final wide =
                      MediaQuery.textScalerOf(context).scale(285) < b.maxWidth;
                  return Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      for (final m in calendarModes)
                        SizedBox(
                          width: wide ? b.maxWidth / 3 : null,
                          child: ChoiceChip(
                            showCheckmark: false,
                            label: Center(
                              widthFactor: wide ? null : 1,
                              child: Text(
                                PracticeLabels.of(context, m),
                                style: TextStyle(
                                  color: m == _mode
                                      ? Colors.white
                                      : VdColors.textPrimary,
                                ),
                              ),
                            ),
                            selected: _mode == m,
                            shape: const StadiumBorder(),
                            backgroundColor: VdColors.lavender,
                            selectedColor: VdColors.primary,
                            side: BorderSide.none,
                            onSelected: (_) => _change(() => _mode = m),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            _monthHeader(context, today),
            if (_source != 'All hearings')
              Center(
                child: InputChip(
                  label: Text(PracticeLabels.of(context, _source)),
                  onDeleted: () => _change(() => _source = 'All hearings'),
                ),
              ),
            if (conflicts.isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: VdColors.warning,
                    size: 17,
                  ),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      PracticeLabels.of(context, 'Potential same-day conflict'),
                      style: const TextStyle(
                        color: VdColors.warning,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            if (_loading && snapshot == null)
              const VdCard(
                child: VdLoadingState(message: 'Loading hearing dates…'),
              )
            else if (_error != null && snapshot == null)
              VdCard(
                child: VdErrorState(message: _error!, onRetry: _load),
              )
            else ...[
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: VdInfoBanner(
                    message: _error!,
                    tone: VdTone.error,
                    icon: Icons.error_outline_rounded,
                  ),
                ),
              if (_mode == 'Day')
                _dayView(snapshot, _anchor, today, conflicts)
              else if (_mode == 'Week')
                _weekView(snapshot, today)
              else
                _monthView(snapshot, today, conflicts),
            ],
            const SizedBox(height: 14),
            Padding(
              padding: EdgeInsets.only(right: addInHeader ? 0 : 72),
              child: Text(
                PracticeLabels.of(
                  context,
                  'Hearings come from stored case dates and diary entries. Local records do not contain hearing times or live court listings.',
                ),
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: VdColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _monthHeader(BuildContext context, DateTime today) {
    final title = _mode == 'Day'
        ? PracticeLabels.date(context, _anchor, long: true)
        : _mode == 'Week'
        ? '${PracticeLabels.date(context, startOfWeek(_anchor))} – ${PracticeLabels.date(context, startOfWeek(_anchor).add(const Duration(days: 6)))}'
        : '${PracticeLabels.month(context, _anchor)} ${_anchor.year}';
    return Row(
      children: [
        IconButton(
          tooltip: PracticeLabels.of(context, 'Previous period'),
          onPressed: () => _shift(-1),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        IconButton(
          tooltip: PracticeLabels.of(context, 'Next period'),
          onPressed: () => _shift(1),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }

  Widget _dayView(
    WorkspaceSnapshot? snapshot,
    DateTime date,
    DateTime today,
    List<HearingConflict> conflicts,
  ) {
    final items = _items(date);
    final isToday = date == today;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VdSectionHeader(
          title: isToday
              ? '${PracticeLabels.of(context, 'Today')} · ${PracticeLabels.date(context, date)}'
              : PracticeLabels.date(context, date),
          subtitle:
              '${items.length} ${PracticeLabels.of(context, items.length == 1 ? 'hearing recorded' : 'hearings recorded')}',
        ),
        if (conflicts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: VdInfoBanner(
              message:
                  '${conflicts.first.items.map((item) => item.caseNumber).join(', ')} share this date. Times are not stored, so verify the daily cause list.',
              tone: VdTone.warning,
              icon: Icons.warning_amber_rounded,
            ),
          ),
        if (items.isEmpty)
          VdCard(
            child: VdEmptyState(
              icon: Icons.event_busy_rounded,
              title: PracticeLabels.of(context, 'No hearings on this date'),
              message: PracticeLabels.of(
                context,
                'Use the arrows or Today to browse another date. New hearings appear from case hearing dates and diary entries.',
              ),
            ),
          )
        else
          for (final item in items) ...[
            _HearingCard(item: item, onTap: () => _openHearing(item)),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _weekView(WorkspaceSnapshot? snapshot, DateTime today) {
    final start = startOfWeek(_anchor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < 7; i++) ...[
          Builder(
            builder: (context) {
              final date = dateOnly(start.add(Duration(days: i)));
              final items = _items(date);
              final selected = date == _anchor;
              return VdCard(
                onTap: () => _selectDay(date),
                borderColor: selected ? VdColors.primary : VdColors.border,
                color: selected ? VdColors.lavenderSoft : VdColors.surface,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${PracticeLabels.of(context, _weekdayShort[i])} · ${PracticeLabels.date(context, date)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: selected
                                  ? VdColors.deep
                                  : VdColors.textPrimary,
                            ),
                          ),
                        ),
                        if (date == today)
                          VdStatusBadge(
                            label: PracticeLabels.of(context, 'Today'),
                            tone: VdTone.primary,
                          )
                        else
                          VdStatusBadge(
                            label: items.isEmpty
                                ? PracticeLabels.of(context, 'Free')
                                : '${items.length} ${items.length == 1 ? 'hearing' : 'hearings'}',
                            tone: items.isEmpty
                                ? VdTone.neutral
                                : VdTone.primary,
                          ),
                      ],
                    ),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          PracticeLabels.of(context, 'No listed hearings'),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: VdColors.textSecondary,
                          ),
                        ),
                      )
                    else
                      for (final item in items)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.gavel_rounded,
                                size: 14,
                                color: VdColors.primary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${item.caseNumber}${item.clientName.trim().isEmpty ? '' : ' · ${item.clientName}'}${item.isDiaryEntry ? ' · ${PracticeLabels.of(context, 'Diary')}' : ''}\n${PracticeLabels.of(context, 'Time not specified')}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: VdColors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _monthView(
    WorkspaceSnapshot? snapshot,
    DateTime today,
    List<HearingConflict> conflicts,
  ) {
    final days = monthGridDays(_anchor);
    final todayTextScale = MediaQuery.textScalerOf(context).scale(1);
    final cellHeight = 48 + ((todayTextScale - 1).clamp(0.0, 1.5)) * 18;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final label in _weekdayShort)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 3,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      PracticeLabels.of(context, label),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: VdColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        VdCard(
          padding: const EdgeInsets.all(2),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: days[35].month == _anchor.month ? 42 : 35,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 0,
              crossAxisSpacing: 0,
              mainAxisExtent: cellHeight,
            ),
            itemBuilder: (context, index) {
              final date = days[index];
              final inMonth = date.month == _anchor.month;
              final items = _items(date);
              final hasConflict = conflicts.any(
                (conflict) => conflict.date == date,
              );
              final selected = date == _anchor;
              final isToday = date == today;
              return Semantics(
                key: ValueKey('day_${date.year}_${date.month}_${date.day}'),
                button: true,
                selected: selected,
                label:
                    '${formatLongDate(date)}${isToday ? ', today' : ''}, ${items.length} ${items.length == 1 ? 'hearing' : 'hearings'}${hasConflict ? ', potential conflict' : ''}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _selectDay(date),
                  child: AnimatedContainer(
                    duration: VdMotion.of(context, 180),
                    decoration: BoxDecoration(
                      color: selected
                          ? VdColors.primary
                          : isToday
                          ? VdColors.lavender
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: isToday && !selected
                          ? Border.all(color: VdColors.primary)
                          : null,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 3,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${date.day}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? VdColors.onPrimary
                                  : inMonth
                                  ? VdColors.textPrimary
                                  : VdColors.disabled,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          height: 5,
                          width: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: items.isEmpty
                                ? Colors.transparent
                                : selected
                                ? Colors.white
                                : hasConflict
                                ? VdColors.warning
                                : VdColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        _dayView(
          snapshot,
          _anchor,
          today,
          conflicts.where((conflict) => conflict.date == _anchor).toList(),
        ),
      ],
    );
  }
}

String formatMonthYear(DateTime date) {
  const names = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${names[date.month - 1]} ${date.year}';
}

class _HearingCard extends StatelessWidget {
  const _HearingCard({required this.item, required this.onTap});

  final HearingItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return VdCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      semanticLabel:
          'Hearing for ${item.caseNumber}${item.clientName.trim().isEmpty ? '' : ', ${item.clientName}'}${item.courtName.trim().isEmpty ? '' : ', ${item.courtName}'}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: item.isDiaryEntry
                  ? const Color(0xFFF1F0F7)
                  : VdColors.lavender,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              item.isDiaryEntry ? Icons.menu_book_rounded : Icons.gavel_rounded,
              size: 20,
              color: item.isDiaryEntry
                  ? VdColors.textSecondary
                  : VdColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.caseNumber.isEmpty ? 'Diary hearing' : item.caseNumber,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  item.clientName.trim().isEmpty
                      ? 'Client not linked'
                      : item.clientName,
                  style: const TextStyle(
                    fontSize: 13,
                    color: VdColors.textPrimary,
                  ),
                ),
                if (item.courtName.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.courtName,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: VdColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    VdStatusBadge(
                      label: PracticeLabels.of(context, 'Time not specified'),
                      icon: Icons.schedule,
                      tone: VdTone.neutral,
                    ),
                    VdStatusBadge(
                      label: PracticeLabels.of(context, item.status),
                      tone: item.status.toLowerCase() == 'disposed'
                          ? VdTone.neutral
                          : VdTone.primary,
                    ),
                    if (item.isDiaryEntry)
                      VdStatusBadge(
                        label: PracticeLabels.of(context, 'Diary entry'),
                        tone: VdTone.warning,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: VdColors.textSecondary,
          ),
        ],
      ),
    );
  }
}
