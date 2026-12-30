import '../labels.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../documents_screen.dart';
import '../../accounting_screen.dart';
import '../data/workspace_snapshot.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';
import 'case_detail_screen.dart';

class Client360ListScreen extends StatefulWidget {
  const Client360ListScreen({
    super.key,
    this.service = const WorkspaceDataService(),
    this.initialSnapshot,
  });

  final WorkspaceDataService service;
  final WorkspaceSnapshot? initialSnapshot;

  @override
  State<Client360ListScreen> createState() => _Client360ListScreenState();
}

class _Client360ListScreenState extends State<Client360ListScreen> {
  final _search = TextEditingController();
  WorkspaceSnapshot? _snapshot;
  bool _loading = true;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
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
        _error = 'Client records could not be read from local storage.';
      });
    }
  }

  Future<void> _openClient(int clientId) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Client360DetailScreen(clientId: clientId),
      ),
    );
    if (mounted) await _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final needle = _search.text.trim().toLowerCase();
    final clients = [
      for (final client in snapshot?.clients ?? const <Map<String, dynamic>>[])
        if (needle.isEmpty ||
            [client['name'], client['phone'], client['email']].any(
              (value) =>
                  (value?.toString() ?? '').toLowerCase().contains(needle),
            ))
          client,
    ];
    final balances = snapshot?.clientBalances ?? const {};
    final activeCounts = <int, int>{};
    for (final row in snapshot?.activeCases ?? const <Map<String, dynamic>>[]) {
      final clientId = row['clientId'];
      if (clientId is int) {
        activeCounts.update(clientId, (value) => value + 1, ifAbsent: () => 1);
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Client 360'),
        actions: [
          IconButton(
            tooltip: 'Open Accounting',
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => const AccountingScreen()),
            ),
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            VdSectionHeader(
              title: '${clients.length} clients',
              subtitle: 'One view of cases, documents, tasks and balances',
            ),
            VdSearchField(
              key: const ValueKey('client360Search'),
              controller: _search,
              hintText: 'Search client name, phone or email',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            if (_loading && snapshot == null)
              const VdCard(child: VdLoadingState(message: 'Loading clients…'))
            else if (_error != null && snapshot == null)
              VdCard(
                child: VdErrorState(message: _error!, onRetry: _load),
              )
            else if (clients.isEmpty)
              VdCard(
                child: VdEmptyState(
                  icon: Icons.people_outline_rounded,
                  title: snapshot != null && snapshot.clients.isNotEmpty
                      ? 'No matching clients'
                      : 'No clients yet',
                  message: snapshot != null && snapshot.clients.isNotEmpty
                      ? 'Try a shorter name, phone number or email fragment.'
                      : 'Add clients from the client workspace to build a 360° view of their matters and accounts.',
                ),
              )
            else
              for (final client in clients) ...[
                _ClientCard(
                  client: client,
                  activeCases: activeCounts[client['id']] ?? 0,
                  outstanding: client['id'] is int
                      ? (balances[client['id']]?.outstanding ?? 0)
                      : 0,
                  onTap: client['id'] is int
                      ? () => _openClient(client['id'] as int)
                      : null,
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }
}

class _ClientCard extends StatelessWidget {
  const _ClientCard({
    required this.client,
    required this.activeCases,
    required this.outstanding,
    this.onTap,
  });

  final Map<String, dynamic> client;
  final int activeCases;
  final int outstanding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = (client['name']?.toString() ?? 'Unnamed client').trim();
    final initial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    return VdCard(
      onTap: onTap,
      semanticLabel:
          'Client $name. $activeCases active cases. Outstanding ${formatIndianCurrency(outstanding)}',
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: VdColors.lavender,
              shape: BoxShape.circle,
            ),
            child: Text(
              initial,
              style: const TextStyle(
                color: VdColors.deep,
                fontWeight: FontWeight.w800,
                fontSize: 17,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  [
                    if ((client['phone']?.toString() ?? '').trim().isNotEmpty)
                      client['phone'].toString().trim(),
                    if ((client['email']?.toString() ?? '').trim().isNotEmpty)
                      client['email'].toString().trim(),
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: VdColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    VdStatusBadge(
                      label: '$activeCases active',
                      tone: activeCases > 0 ? VdTone.primary : VdTone.neutral,
                    ),
                    VdStatusBadge(
                      label: outstanding > 0
                          ? 'Due ${formatIndianCurrency(outstanding)}'
                          : PracticeLabels.of(context, 'No dues'),
                      tone: outstanding > 0 ? VdTone.error : VdTone.success,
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

class Client360DetailScreen extends StatefulWidget {
  const Client360DetailScreen({
    super.key,
    required this.clientId,
    this.dataService = const MasterCDataService(),
  });

  final int clientId;
  final MasterCDataService dataService;

  @override
  State<Client360DetailScreen> createState() => _Client360DetailScreenState();
}

class _Client360DetailScreenState extends State<Client360DetailScreen> {
  Client360Data? _data;
  bool _loading = true;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.dataService.loadClient360(widget.clientId);
      if (!mounted || generation != _generation) return;
      setState(() {
        _data = data;
        _loading = false;
        if (data == null) {
          _error = 'This client is not available in the local workspace.';
        }
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = 'Client details could not be read from local storage.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Client 360'),
        actions: [
          IconButton(
            tooltip: 'Open Accounting',
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => const AccountingScreen()),
            ),
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (_loading && data == null)
              const VdCard(child: VdLoadingState(message: 'Loading client…'))
            else if (data == null)
              VdCard(
                child: VdErrorState(
                  title: 'Client unavailable',
                  message:
                      _error ??
                      'This client could not be found in the local workspace.',
                  onRetry: _load,
                ),
              )
            else ...[
              _header(context, data),
              const SizedBox(height: 16),
              _financialGrid(context, data),
              OutlinedButton.icon(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          DocumentsScreen(clientId: widget.clientId),
                    ),
                  );
                  if (mounted) await _load();
                },
                icon: const Icon(Icons.folder_open),
                label: const Text('Client documents'),
              ),
              const SizedBox(height: 22),
              VdSectionHeader(
                title: 'Matters',
                subtitle:
                    '${data.cases.length} ${PracticeLabels.of(context, data.cases.length == 1 ? 'linked case' : 'linked cases')}',
              ),
              if (data.cases.isEmpty)
                const VdCard(
                  child: _EmptyLine('No cases linked to this client.'),
                )
              else
                for (final row in data.cases) ...[
                  VdCard(
                    onTap: row['id'] is int
                        ? () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  CaseDetailScreen(caseId: row['id'] as int),
                            ),
                          )
                        : null,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row['caseNumber']?.toString() ?? 'Unnumbered',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                      row['courtName']?.toString() ?? '',
                                      if (parseWorkspaceDate(row['hearingDate'])
                                          case final DateTime date)
                                        'Hearing ${formatShortDate(date)}',
                                    ]
                                    .where((part) => part.trim().isNotEmpty)
                                    .join(' · '),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: VdColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        VdStatusBadge(
                          label: row['archivedAt'] != null
                              ? 'Archived'
                              : (row['status']?.toString() ?? 'Pending'),
                          tone:
                              (row['status']?.toString().toLowerCase() ??
                                      'pending') ==
                                  'disposed'
                              ? VdTone.neutral
                              : VdTone.primary,
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: VdColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              const SizedBox(height: 14),
              VdSectionHeader(
                title: 'Upcoming hearings',
                subtitle:
                    '${data.upcomingHearings.length} scheduled from stored dates',
              ),
              VdCard(
                child: data.upcomingHearings.isEmpty
                    ? const _EmptyLine(
                        'No upcoming hearing dates for this client.',
                      )
                    : VdTimeline(
                        items: [
                          for (final hearing in data.upcomingHearings)
                            VdTimelineItemData(
                              title: hearing.caseNumber,
                              subtitle:
                                  [
                                        hearing.courtName,
                                        if (hearing.isDiaryEntry) 'Diary entry',
                                      ]
                                      .where((part) => part.trim().isNotEmpty)
                                      .join(' · '),
                              trailing: hearing.date == null
                                  ? null
                                  : formatShortDate(hearing.date!),
                              icon: Icons.gavel_rounded,
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 22),
              VdSectionHeader(
                title: 'Fees & payments',
                subtitle: data.fees.isEmpty
                    ? 'No fee records'
                    : '${data.fees.length} fee records · read-only ledger summary',
              ),
              VdCard(
                child: data.fees.isEmpty
                    ? const _EmptyLine('No fee records for this client.')
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final fee in data.fees) ...[
                            Builder(
                              builder: (context) {
                                final amount = fee['amount'] is int
                                    ? fee['amount'] as int
                                    : 0;
                                final paid = fee['paidAmount'] is int
                                    ? fee['paidAmount'] as int
                                    : 0;
                                final due = amount - paid;
                                final feeId = fee['id'];
                                final payments = feeId is int
                                    ? data.paymentsByFee[feeId] ?? const []
                                    : const [];
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            fee['description']?.toString() ??
                                                'Fee record',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                              color: VdColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          formatIndianCurrency(
                                            due > 0 ? due : 0,
                                          ),
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13,
                                            color: due > 0
                                                ? VdColors.error
                                                : VdColors.success,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Billed ${formatIndianCurrency(amount)} · Received ${formatIndianCurrency(paid)}${due < 0 ? ' · Overpaid ${formatIndianCurrency(-due)}' : ''}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: VdColors.textSecondary,
                                      ),
                                    ),
                                    for (final payment in payments)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          'Payment ${formatIndianCurrency(payment['amount'] is int ? payment['amount'] as int : 0)} · ${PracticeLabels.timestamp(context, payment['paymentDate'])} · ${payment['paymentMethod'] ?? ''}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: VdColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                    const SizedBox(height: 10),
                                  ],
                                );
                              },
                            ),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: 22),
              VdSectionHeader(
                title: 'Pending tasks',
                subtitle:
                    '${data.pendingTasks.length} open items across matters',
              ),
              VdCard(
                child: data.pendingTasks.isEmpty
                    ? const _EmptyLine('No pending tasks for this client.')
                    : Column(
                        children: [
                          for (final task in data.pendingTasks)
                            VdValueRow(
                              label: task['title']?.toString() ?? 'Task',
                              value:
                                  task['dueDate']?.toString() ?? 'No due date',
                              icon: Icons.task_alt_rounded,
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 22),
              VdSectionHeader(
                title: 'Documents',
                subtitle:
                    '${data.documents.length} vault items linked to matters',
              ),
              VdCard(
                child: data.documents.isEmpty
                    ? const _EmptyLine('No documents linked to this client.')
                    : Column(
                        children: [
                          for (final doc in data.documents)
                            VdValueRow(
                              label: doc['name']?.toString() ?? 'Document',
                              value: (doc['category']?.toString() ?? 'File')
                                  .toUpperCase(),
                              icon: Icons.description_outlined,
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 16),
              const VdSectionHeader(title: 'Activity timeline'),
              _activity(data),
              OutlinedButton.icon(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const AccountingScreen()),
                ),
                icon: const Icon(Icons.account_balance_wallet_outlined),
                label: const Text('Open Accounting'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _activity(Client360Data data) {
    final entries = <({DateTime at, String title, IconData icon})>[];
    void add(Object? raw, String title, IconData icon) {
      final at = parseWorkspaceMoment(raw);
      if (at != null) entries.add((at: at, title: title, icon: icon));
    }

    for (final p in data.paymentsByFee.values.expand((p) => p)) {
      add(
        p['paymentDate'],
        'Received ${formatIndianCurrency(p['amount'] as int)}',
        Icons.payments_outlined,
      );
    }
    for (final d in data.documents) {
      add(d['addedAt'], 'Added ${d['name']}', Icons.description_outlined);
    }
    for (final t in data.tasks) {
      add(t['createdAt'], 'Created ${t['title']}', Icons.task_alt);
    }
    entries.sort((a, b) => b.at.compareTo(a.at));
    return VdCard(
      child: entries.isEmpty
          ? const Text('No dated activity yet.')
          : VdTimeline(
              items: [
                for (final item in entries.take(10))
                  VdTimelineItemData(
                    title: item.title,
                    subtitle: formatShortDate(item.at),
                    icon: item.icon,
                  ),
              ],
            ),
    );
  }

  Widget _header(BuildContext context, Client360Data data) {
    final client = data.client;
    final name = (client['name']?.toString() ?? 'Unnamed client').trim();
    final initial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    return VdCard(
      color: VdColors.lavenderSoft,
      borderColor: const Color(0xFFDCD3FF),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: VdColors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: VdColors.onPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    Text(
                      '${data.cases.length} ${PracticeLabels.of(context, data.cases.length == 1 ? 'linked case' : 'linked cases')}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: VdColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          VdValueRow(
            label: 'Phone',
            value: (client['phone']?.toString() ?? '').trim().isEmpty
                ? 'Not recorded'
                : client['phone'].toString(),
            icon: Icons.call_outlined,
          ),
          VdValueRow(
            label: 'Email',
            value: (client['email']?.toString() ?? '').trim().isEmpty
                ? 'Not recorded'
                : client['email'].toString(),
            icon: Icons.mail_outline_rounded,
          ),
          VdValueRow(
            label: 'Address',
            value: (client['address']?.toString() ?? '').trim().isEmpty
                ? 'Not recorded'
                : client['address'].toString(),
            icon: Icons.location_on_outlined,
          ),
          if ((client['notes']?.toString() ?? '').trim().isNotEmpty)
            VdValueRow(
              label: 'Notes',
              value: client['notes'].toString(),
              icon: Icons.sticky_note_2_outlined,
            ),
        ],
      ),
    );
  }

  Widget _financialGrid(BuildContext context, Client360Data data) {
    final balance = data.balance;
    return LayoutBuilder(
      builder: (context, constraints) {
        final single =
            constraints.maxWidth <
            2 * (48 + MediaQuery.textScalerOf(context).scale(14) * 8) + 10;
        final width = single
            ? constraints.maxWidth
            : (constraints.maxWidth - 10) / 2;
        final cards = [
          VdStatCard(
            label: PracticeLabels.of(context, 'Total billed'),
            value: formatIndianCurrency(balance.billed),
            icon: Icons.receipt_long_rounded,
            caption:
                '${data.fees.length} ${PracticeLabels.of(context, data.fees.length == 1 ? 'fee record' : 'fee records')}',
          ),
          VdStatCard(
            label: PracticeLabels.of(context, 'Received'),
            value: formatIndianCurrency(balance.received),
            icon: Icons.south_west_rounded,
            tone: VdTone.success,
          ),
          VdStatCard(
            label: PracticeLabels.of(context, 'Outstanding'),
            value: formatIndianCurrency(balance.outstanding),
            icon: Icons.hourglass_bottom_rounded,
            tone: balance.outstanding > 0 ? VdTone.error : VdTone.success,
            caption: balance.outstanding == 0
                ? PracticeLabels.of(context, 'No dues')
                : PracticeLabels.of(context, 'Client balance due'),
          ),
          if (balance.billed > 0)
            VdStatCard(
              label: PracticeLabels.of(context, 'Collection Rate'),
              value:
                  '${(100 * balance.received / balance.billed).toStringAsFixed(2)}%',
              icon: Icons.percent,
              caption: PracticeLabels.of(context, 'Received / billed'),
            ),
          if (balance.overpayments > 0)
            VdStatCard(
              label: PracticeLabels.of(context, 'Overpayments'),
              value: formatIndianCurrency(balance.overpayments),
              icon: Icons.info_outline_rounded,
              tone: VdTone.warning,
              caption: 'Credit on record',
            ),
        ];
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.bodyMedium);
}
