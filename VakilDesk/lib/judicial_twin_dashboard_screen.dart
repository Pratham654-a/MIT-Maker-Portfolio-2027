import 'reminder_scheduling.dart';
import 'fee_balance.dart';

import 'package:material_ui/material_ui.dart';

import 'dart:convert';

import 'judicial_twin_service.dart';
import 'judicial_sync_card.dart';

class JudicialTwinDashboardScreen extends StatefulWidget {
  final int caseId;

  const JudicialTwinDashboardScreen({super.key, required this.caseId});

  @override
  State<JudicialTwinDashboardScreen> createState() =>
      _JudicialTwinDashboardScreenState();
}

class _JudicialTwinDashboardScreenState
    extends State<JudicialTwinDashboardScreen> {
  final JudicialTwinService _service = JudicialTwinService.instance;

  Map<String, dynamic>? _caseState;

  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      await _service.initializeTwin(widget.caseId);

      await _service.refreshTwinState(widget.caseId);

      await _service.captureLocalProvenance(widget.caseId);

      final state = await _service.buildCaseState(widget.caseId);

      if (!mounted) return;

      setState(() {
        _caseState = state;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = 'Unable to load case information.';
        _isLoading = false;
      });
    }
  }

  Widget _buildCaseOverview() {
    final caseInfo = _caseState!['caseInformation'] as Map<String, dynamic>;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'CASE OVERVIEW',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              caseInfo['caseNumber']?.toString() ?? 'Unknown',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              caseInfo['clientName']?.toString() ?? 'No client',
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(caseInfo['courtName']?.toString() ?? 'Unknown court'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                Chip(label: Text(caseInfo['status']?.toString() ?? 'Unknown')),
                const Chip(
                  avatar: Icon(Icons.storage, size: 16),
                  label: Text('Local data'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHearingCard() {
    final hearingInfo =
        _caseState!['hearingInformation'] as Map<String, dynamic>;

    final hearingDate = hearingInfo['nextHearingDate']?.toString() ?? '';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 26,
              child: Icon(Icons.calendar_month, size: 28),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'NEXT HEARING',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hearingDate.trim().isEmpty ? 'Not scheduled' : hearingDate,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text('Recorded in local case database'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatCurrency(dynamic amount) {
    final paise = (amount as num?) ?? 0;
    return FeeBalance.currency(paise.toInt());
  }

  Widget _buildStatistics() {
    final documents =
        _caseState!['documentInformation'] as Map<String, dynamic>;

    final tasks = _caseState!['taskInformation'] as Map<String, dynamic>;

    final finances =
        _caseState!['financialInformation'] as Map<String, dynamic>;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildStatCard(
                title: 'Documents',
                value: '${documents['totalDocuments'] ?? 0}',
                icon: Icons.folder,
                color: Colors.blue,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildStatCard(
                title: 'Pending tasks',
                value: '${tasks['pendingTasks'] ?? 0}',
                icon: Icons.assignment,
                color: Colors.orange,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildStatCard(
                title: 'Total fees',
                value: _formatCurrency(finances['totalFees']),
                icon: Icons.account_balance_wallet,
                color: Colors.green,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildStatCard(
                title: 'Outstanding',
                value: _formatCurrency(finances['totalOutstanding']),
                icon: Icons.currency_rupee,
                color: Colors.red,
              ),
            ),
          ],
        ),
        Text("Overpayments: ${_formatCurrency(finances['totalOverpayments'])}"),
        Text("Net balance: ${_formatCurrency(finances['netBalance'])}"),
      ],
    );
  }

  Future<void> _openTimeline() async {
    try {
      final events = await _service.getCaseTimeline(widget.caseId);

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Case Event Timeline')),
            body: events.isEmpty
                ? const Center(child: Text('No recorded events yet'))
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: events.length,
                    separatorBuilder: (_, index) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final event = events[index];

                      return Card(
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.history),
                          ),
                          title: Text(
                            event['title']?.toString() ?? 'Case event',
                          ),
                          subtitle: Text(
                            '${event['description'] ?? ''}\n'
                            '${event['eventTime'] ?? ''}\n'
                            'Source: ${event['sourceType'] ?? 'Unknown'}\n'
                            'Verification: ${event['verificationStatus'] ?? 'Unverified'}',
                          ),
                          isThreeLine: true,
                        ),
                      );
                    },
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load case timeline')),
      );
    }
  }

  Future<void> _openReconciliationHistory() async {
    try {
      final history = await _service.getReconciliationHistory(widget.caseId);

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (pageContext) => Scaffold(
            appBar: AppBar(title: const Text('Reconciliation History')),
            body: history.isEmpty
                ? const Center(child: Text('No reconciliation requests yet'))
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: history.length,
                    separatorBuilder: (_, index) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final request = history[index];

                      final status =
                          request['decisionStatus']?.toString() ?? 'Pending';

                      final color = status == 'Approved'
                          ? Colors.green
                          : status == 'Rejected'
                          ? Colors.red
                          : Colors.orange;

                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${request['fieldName']}',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  Chip(
                                    label: Text(
                                      status,
                                      style: TextStyle(color: color),
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(),
                              Text('Previous: ${request['previousValue']}'),
                              const SizedBox(height: 8),
                              Text('Proposed: ${request['proposedValue']}'),
                              const SizedBox(height: 8),
                              Text(
                                'Source: ${request['sourceName'] ?? 'Unknown'}',
                              ),
                              Text(
                                'Reference: ${request['sourceReference'] ?? 'None'}',
                              ),
                              if (request['reviewedBy'] != null)
                                Text('Reviewer: ${request['reviewedBy']}'),
                              if (request['decisionReason'] != null)
                                Text('Reason: ${request['decisionReason']}'),
                              const Divider(),
                              Text(
                                'Created: ${request['createdAt']}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              if (status == 'Pending') ...[
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    icon: const Icon(Icons.fact_check),
                                    label: const Text('Review Decision'),
                                    onPressed: () async {
                                      final updated =
                                          await _reviewReconciliation(request);

                                      if (!mounted ||
                                          !pageContext.mounted ||
                                          !updated) {
                                        return;
                                      }

                                      Navigator.of(pageContext).pop();

                                      await _loadDashboard();

                                      if (!mounted) return;

                                      await _openReconciliationHistory();
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load reconciliation history')),
      );
    }
  }

  Future<void> _createCorrectionRequest(
    Map<String, dynamic> recommendation,
  ) async {
    final sourceId = recommendation['selectedSourceId'];

    if (sourceId is! int) return;

    try {
      await _service.createReconciliationRequest(
        caseId: widget.caseId,
        selectedSourceId: sourceId,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Correction request ready for review')),
      );

      await _openReconciliationHistory();
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to create request. Review the case and retry.'),
        ),
      );
    }
  }

  Future<bool> _reviewReconciliation(Map<String, dynamic> request) async {
    String decision = 'Deferred';
    String reviewer = '';
    String reason = '';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Review Correction'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Field: ${request['fieldName']}'),
                    const SizedBox(height: 8),
                    Text('Previous: ${request['previousValue']}'),
                    Text('Proposed: ${request['proposedValue']}'),
                    const Divider(),
                    DropdownButton<String>(
                      isExpanded: true,
                      value: decision,
                      items: const [
                        DropdownMenuItem(
                          value: 'Approved',
                          child: Text('Approve correction'),
                        ),
                        DropdownMenuItem(
                          value: 'Rejected',
                          child: Text('Reject correction'),
                        ),
                        DropdownMenuItem(
                          value: 'Deferred',
                          child: Text('Defer decision'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() {
                            decision = value;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Reviewer name',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) {
                        setDialogState(() {
                          reviewer = value;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Decision reason',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) {
                        setDialogState(() {
                          reason = value;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    if (decision == 'Approved')
                      const Text(
                        'Approval will update the local hearing '
                        'date and preserve its previous state. '
                        'Confirm the supporting evidence first.',
                        style: TextStyle(color: Colors.orange, fontSize: 12),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: reviewer.trim().isEmpty || reason.trim().isEmpty
                      ? null
                      : () => Navigator.pop(dialogContext, true),
                  child: const Text('Confirm Decision'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true || !mounted) return false;

    try {
      final reconciliationId = request['id'] as int;

      if (decision == 'Approved') {
        await _service.approveReconciliation(
          // May change the hearing date.
          caseId: widget.caseId,
          reconciliationId: reconciliationId,
          reason: reason.trim(),
          reviewedBy: reviewer.trim(),
        );
        await safeSyncLocalReminders();
      } else {
        await _service.recordReconciliationDecision(
          caseId: widget.caseId,
          reconciliationId: reconciliationId,
          decision: decision,
          reason: reason.trim(),
          reviewedBy: reviewer.trim(),
        );
      }

      if (!mounted) return true;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Decision recorded: $decision')));

      return true;
    } catch (error) {
      if (!mounted) return false;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Decision could not be applied. Reload the case and review.',
          ),
        ),
      );

      return false;
    }
  }

  Future<void> _openReconciliation() async {
    try {
      final recommendations = await _service.generateRecommendations(
        widget.caseId,
      );

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('State Reconciliation')),
            body: recommendations.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          color: Colors.green,
                          size: 72,
                        ),
                        SizedBox(height: 16),
                        Text(
                          'No conflicts detected',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text('Based on currently recorded sources'),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: recommendations.length,
                    separatorBuilder: (_, index) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final item = recommendations[index];

                      final sources =
                          item['supportingSources']
                              as List<Map<String, dynamic>>;

                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber,
                                    color: Colors.orange,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Information Conflict',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text('Field: ${item['fieldName']}'),
                              const Divider(),
                              Text(
                                'Current value: '
                                '${item['currentValue'] ?? 'Not available'}',
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Proposed value: '
                                '${item['proposedValue'] ?? 'Manual investigation required'}',
                              ),
                              const SizedBox(height: 12),
                              Text('${item['reason']}'),
                              const Divider(),
                              const Text(
                                'Supporting Sources',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              ...sources.map(
                                (source) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(
                                    Icons.description_outlined,
                                  ),
                                  title: Text('${source['sourceName']}'),
                                  subtitle: Text(
                                    'Value: ${source['fieldValue']}\n'
                                    'Review status: '
                                    '${source['verificationStatus'] == 'Verified' ? 'Locally reviewed' : source['verificationStatus']}',
                                  ),
                                ),
                              ),
                              const Divider(),
                              const Text(
                                'Human review is required. '
                                'No automatic correction will be made.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.orange,
                                ),
                              ),
                              if (item['recommendationType'] ==
                                      'ReviewProposedCorrection' &&
                                  item['selectedSourceId'] is int) ...[
                                const SizedBox(height: 16),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    icon: const Icon(Icons.rate_review),
                                    label: const Text('Review Correction'),
                                    onPressed: () async {
                                      await _createCorrectionRequest(item);
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load reconciliation')),
      );
    }
  }

  Future<bool> _reviewDataSource(Map<String, dynamic> source) async {
    String selectedStatus =
        source['verificationStatus']?.toString() ?? 'Unverified';

    String reviewer = '';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Review Data Source'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Field: ${source['fieldName']}'),
                    Text('Value: ${source['fieldValue']}'),
                    Text('Source: ${source['sourceName']}'),
                    const SizedBox(height: 16),
                    DropdownButton<String>(
                      isExpanded: true,
                      value: selectedStatus,
                      items: const [
                        DropdownMenuItem(
                          value: 'Unverified',
                          child: Text('Unverified'),
                        ),
                        DropdownMenuItem(
                          value: 'Verified',
                          child: Text('Locally reviewed'),
                        ),
                        DropdownMenuItem(
                          value: 'Disputed',
                          child: Text('Disputed'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() {
                            selectedStatus = value;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      onChanged: (value) {
                        setDialogState(() {
                          reviewer = value;
                        });
                      },
                      decoration: const InputDecoration(
                        labelText: 'Reviewer name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Manual review does not constitute '
                      'official court verification.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: reviewer.trim().isEmpty
                      ? null
                      : () => Navigator.pop(dialogContext, true),
                  child: const Text('Save Review'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true || !mounted) return false;

    try {
      await _service.updateSourceVerification(
        caseId: widget.caseId,
        sourceId: source['id'] as int,
        status: selectedStatus,
        verifiedBy: reviewer.trim(),
      );

      return true;
    } catch (error) {
      if (!mounted) return false;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to save source review')),
      );

      return false;
    }
  }

  Future<void> _openDataProvenance() async {
    try {
      final sources = await _service.getCaseDataSources(widget.caseId);

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Data Provenance')),
            body: sources.isEmpty
                ? const Center(child: Text('No recorded data sources yet'))
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: sources.length,
                    separatorBuilder: (_, index) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final source = sources[index];

                      final status =
                          source['verificationStatus']?.toString() ??
                          'Unverified';

                      final color = status == 'Verified'
                          ? Colors.green
                          : status == 'Disputed'
                          ? Colors.red
                          : Colors.orange;

                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.fact_check,
                                    color: Colors.blue,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '${source['fieldName']}',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '${source['fieldValue'] ?? 'Not available'}',
                                style: const TextStyle(fontSize: 20),
                              ),
                              const Divider(),
                              Text('Source: ${source['sourceName']}'),
                              Text('Type: ${source['sourceType']}'),
                              Text(
                                'Reference: ${source['sourceReference'] ?? 'None'}',
                              ),
                              const SizedBox(height: 8),
                              Chip(
                                label: Text(
                                  status == 'Verified'
                                      ? 'Locally reviewed'
                                      : status,
                                  style: TextStyle(color: color),
                                ),
                              ),
                              if (source['verifiedBy'] != null)
                                Text('Reviewed by: ${source['verifiedBy']}'),
                              Text(
                                'Recorded: ${source['recordedAt']}',
                                style: const TextStyle(fontSize: 12),
                              ),

                              const SizedBox(height: 12),
                              Align(
                                alignment: Alignment.centerRight,
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.fact_check),
                                  label: const Text('Review Source'),
                                  onPressed: () async {
                                    final updated = await _reviewDataSource(
                                      source,
                                    );

                                    if (!mounted || !updated) return;

                                    Navigator.of(context).pop();
                                    await _openDataProvenance();
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load data provenance')),
      );
    }
  }

  Future<void> _openSnapshots() async {
    try {
      final snapshots = await _service.getCaseSnapshots(widget.caseId);

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('State Snapshots')),
            body: snapshots.isEmpty
                ? const Center(child: Text('No saved snapshots yet'))
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: snapshots.length,
                    separatorBuilder: (_, index) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final snapshot = snapshots[index];

                      final state = jsonDecode(
                        snapshot['stateData'] as String,
                      ) as Map<String, dynamic>;

                      final hearing = state['hearingInformation'];

                      final documents = state['documentInformation'];

                      final tasks = state['taskInformation'];

                      final finances = state['financialInformation'];

                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.layers, color: Colors.blue),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Version ${snapshot['stateVersion']}',
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  if (index == 0)
                                    const Chip(label: Text('Latest')),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                snapshot['changeSummary']?.toString() ??
                                    'Saved case state',
                              ),
                              const Divider(),
                              Text(
                                'Hearing: ${hearing['nextHearingDate'] ?? 'Not scheduled'}',
                              ),
                              const SizedBox(height: 8),
                              Text('Documents: ${documents['totalDocuments']}'),
                              const SizedBox(height: 8),
                              Text('Pending tasks: ${tasks['pendingTasks']}'),
                              const SizedBox(height: 8),
                              Text(
                                'Total fees: ${_formatCurrency(finances['totalFees'])}',
                              ),
                              const SizedBox(height: 8),
                              if (finances['totalOverpayments'] == null)
                                Text(
                                  "Net balance (legacy): ${_formatCurrency(finances['totalOutstanding'])}",
                                )
                              else ...[
                                Text(
                                  "Outstanding: ${_formatCurrency(finances['totalOutstanding'])}",
                                ),
                                Text(
                                  "Overpayments: ${_formatCurrency(finances['totalOverpayments'])}",
                                ),
                                Text(
                                  "Net balance: ${_formatCurrency(finances['netBalance'])}",
                                ),
                              ],
                              const Divider(),
                              Text('Source: ${snapshot['sourceType']}'),
                              Text(
                                'Recorded: ${snapshot['createdAt']}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load state snapshots')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Judicial Digital Twin'),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _loadDashboard,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh local case information',
          ),
        ],
      ),

      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: _loadDashboard,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  _buildCaseOverview(),
                  const SizedBox(height: 16),
                  _buildHearingCard(),
                  const SizedBox(height: 16),
                  JudicialSyncCard(caseId: widget.caseId),
                  const SizedBox(height: 16),
                  const Text(
                    'Case Statistics',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  _buildStatistics(),

                  const SizedBox(height: 24),
                  const Text(
                    'Judicial Intelligence',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.history, color: Colors.blue),
                      title: const Text('Case Event Timeline'),
                      subtitle: const Text('View historical case changes'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openTimeline,
                    ),
                  ),

                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.layers, color: Colors.indigo),
                      title: const Text('State Snapshots'),
                      subtitle: const Text('Inspect historical case states'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openSnapshots,
                    ),
                  ),

                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.fact_check, color: Colors.teal),
                      title: const Text('Data Provenance'),
                      subtitle: const Text('Inspect sources and verification'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openDataProvenance,
                    ),
                  ),

                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.compare_arrows,
                        color: Colors.orange,
                      ),
                      title: const Text('State Reconciliation'),
                      subtitle: const Text(
                        'Detect and review conflicting information',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openReconciliation,
                    ),
                  ),

                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.manage_history,
                        color: Colors.indigo,
                      ),
                      title: const Text('Reconciliation History'),
                      subtitle: const Text(
                        'Review requests and recorded decisions',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openReconciliationHistory,
                    ),
                  ),

                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }
}
