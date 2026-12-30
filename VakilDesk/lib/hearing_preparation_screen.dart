import 'package:material_ui/material_ui.dart';

import 'hearing_preparation_service.dart';

class HearingPreparationScreen extends StatefulWidget {
  final int caseId;

  const HearingPreparationScreen({super.key, required this.caseId});

  @override
  State<HearingPreparationScreen> createState() =>
      _HearingPreparationScreenState();
}

class _HearingPreparationScreenState extends State<HearingPreparationScreen> {
  static const Color navy = Color(0xFF173B63);

  Map<String, dynamic>? _brief;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBrief();
  }

  Future<void> _loadBrief() async {
    if (_brief != null || _error != null) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final brief = await HearingPreparationService.instance.buildHearingBrief(
        widget.caseId,
      );

      if (!mounted) return;

      setState(() {
        _brief = brief;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _error = 'Unable to prepare the hearing brief.';
        _isLoading = false;
      });
    }
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.bold,
          color: navy,
        ),
      ),
    );
  }

  Widget _statCard(String label, dynamic value, IconData icon, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(height: 10),
            Text(
              '${value ?? 0}',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(label),
          ],
        ),
      ),
    );
  }

  Widget _buildBrief(Map<String, dynamic> brief) {
    final caseInfo = Map<String, dynamic>.from(brief['caseInformation'] as Map);

    final hearingInfo = Map<String, dynamic>.from(
      brief['hearingInformation'] as Map,
    );

    final taskAnalysis = Map<String, dynamic>.from(
      brief['taskAnalysis'] as Map,
    );

    final documentAnalysis = Map<String, dynamic>.from(
      brief['documentAnalysis'] as Map,
    );

    final warnings = List<String>.from(brief['warnings'] as List);

    final checklist = List<String>.from(brief['preparationChecklist'] as List);

    final judicialHistory = Map<String, dynamic>.from(
      brief['judicialHistory'] as Map,
    );

    final conflictAnalysis = Map<String, dynamic>.from(
      brief['conflictAnalysis'] as Map,
    );

    final pendingTasks = List<Map<String, dynamic>>.from(
      taskAnalysis['pendingTasks'] as List,
    );

    final documents = List<Map<String, dynamic>>.from(
      documentAnalysis['documents'] as List,
    );

    final recentEvents = List<Map<String, dynamic>>.from(
      judicialHistory['recentEvents'] as List,
    );

    final conflicts = List<Map<String, dynamic>>.from(
      conflictAnalysis['conflicts'] as List,
    );

    final days = brief['daysUntilHearing'] as int?;

    String hearingStatus;

    if (days == null) {
      hearingStatus = 'Hearing date unavailable';
    } else if (days == 0) {
      hearingStatus = 'Hearing scheduled for today';
    } else if (days < 0) {
      hearingStatus = 'Recorded hearing date has passed';
    } else {
      hearingStatus = '$days day(s) remaining';
    }

    return RefreshIndicator(
      onRefresh: _loadBrief,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Case No. ${caseInfo['caseNumber']}',
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: navy,
            ),
          ),
          const SizedBox(height: 8),
          Text(caseInfo['clientName']?.toString() ?? 'Client not set'),
          Text(caseInfo['courtName']?.toString() ?? 'Court not set'),
          const SizedBox(height: 8),
          const Text(
            'Local Judicial Digital Twin records',
            style: TextStyle(color: Colors.grey),
          ),
          _sectionTitle('Next Hearing'),

          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.calendar_month, color: navy, size: 32),
                  const SizedBox(height: 12),
                  Text(
                    hearingInfo['nextHearingDate']?.toString() ??
                        'Not available',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: navy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(hearingStatus),
                  const SizedBox(height: 8),
                  Text(
                    'Case status: '
                    '${caseInfo['status'] ?? 'Unknown'}',
                  ),
                  if (caseInfo['archivedAt'] != null)
                    const Text(
                      'Archived case',
                      style: TextStyle(
                        color: Colors.orange,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'Court confirmation required.',
                    style: TextStyle(color: Colors.orange),
                  ),
                ],
              ),
            ),
          ),

          _sectionTitle('Preparation Overview'),

          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 1.15,
            children: [
              _statCard(
                'Pending Tasks',
                taskAnalysis['pendingCount'],
                Icons.pending_actions,
                navy,
              ),
              _statCard(
                'Urgent Tasks',
                taskAnalysis['urgentCount'],
                Icons.priority_high,
                Colors.orange,
              ),
              _statCard(
                'Overdue Tasks',
                taskAnalysis['overdueCount'],
                Icons.warning_amber,
                Colors.red,
              ),
              _statCard(
                'Documents',
                documentAnalysis['totalDocuments'],
                Icons.folder_open,
                Colors.teal,
              ),
            ],
          ),

          _sectionTitle('Important Warnings'),

          ...warnings.map(
            (warning) => Card(
              color: Colors.orange.shade50,
              child: ListTile(
                leading: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.deepOrange,
                ),
                title: Text(
                  warning,
                  style: const TextStyle(color: Colors.black87),
                ),
              ),
            ),
          ),

          _sectionTitle('Pending Case Tasks'),

          if (pendingTasks.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.check_circle_outline, color: Colors.green),
                title: Text('No pending tasks recorded'),
              ),
            ),

          ...pendingTasks.map(
            (task) => Card(
              child: ListTile(
                leading: Icon(
                  Icons.task_alt,
                  color: task['priority'] == 'High' ? Colors.red : navy,
                ),
                title: Text(task['title']?.toString() ?? 'Untitled task'),
                subtitle: Text(
                  'Due: ${task['dueDate'] ?? 'Not set'}\n'
                  'Priority: ${task['priority'] ?? 'Not set'}',
                ),
                isThreeLine: true,
              ),
            ),
          ),

          _sectionTitle('Case Documents'),

          if (documents.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.folder_off_outlined, color: Colors.orange),
                title: Text('No linked documents'),
              ),
            ),

          ...documents.map(
            (document) => Card(
              child: ListTile(
                leading: const Icon(Icons.description_outlined, color: navy),
                title: Text(document['name']?.toString() ?? 'Unnamed document'),
                subtitle: Text('Category: ${document['category'] ?? 'Other'}'),
              ),
            ),
          ),

          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'Document contents and file availability '
              'require manual verification.',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ),

          _sectionTitle('Judicial History'),

          Card(
            child: ListTile(
              leading: const Icon(Icons.hub, color: navy),
              title: Text(
                'Twin version: '
                '${judicialHistory['latestSnapshotVersion'] ?? 'Unavailable'}',
              ),
              subtitle: Text(
                'Recorded events: '
                '${judicialHistory['totalEvents']}\n'
                'Data source records: '
                '${judicialHistory['totalDataSources']}',
              ),
              isThreeLine: true,
            ),
          ),

          if (recentEvents.isEmpty)
            const Card(
              child: ListTile(title: Text('No judicial events recorded')),
            ),

          ...recentEvents.map(
            (event) => Card(
              child: ListTile(
                leading: const Icon(Icons.history, color: navy),
                title: Text(event['title']?.toString() ?? 'Judicial event'),
                subtitle: Text(
                  '${event['description'] ?? ''}\n'
                  '${event['eventTime'] ?? ''}',
                ),
              ),
            ),
          ),

          _sectionTitle('Data Conflicts'),

          if (conflicts.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline, color: navy),
                title: Text('No recorded conflicts detected'),
                subtitle: Text(
                  'This does not establish official verification.',
                ),
              ),
            ),

          ...conflicts.map(
            (conflict) => Card(
              color: Colors.orange.shade50,
              child: ListTile(
                leading: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.deepOrange,
                ),
                title: Text(
                  conflict['fieldName']?.toString() ?? 'Conflicting field',
                  style: const TextStyle(color: Colors.black87),
                ),
                subtitle: Text(
                  'Recorded values: '
                  '${(conflict['conflictingValues'] as List).join(' / ')}\n'
                  'Human review required.',
                  style: const TextStyle(color: Colors.black87),
                ),
              ),
            ),
          ),

          _sectionTitle('Preparation Checklist'),

          ...checklist.map(
            (item) => Card(
              child: ListTile(
                leading: const Icon(Icons.assignment_outlined, color: navy),
                title: Text(item),
              ),
            ),
          ),

          const SizedBox(height: 12),

          const Text(
            'This checklist provides preparation guidance '
            'and does not confirm legal or procedural readiness.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),

          const SizedBox(height: 20),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hearing Preparation'),
        backgroundColor: navy,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh hearing brief',
            onPressed: _isLoading ? null : _loadBrief,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 12),
                  Text(_error!),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: _loadBrief,
                    child: const Text('Try Again'),
                  ),
                ],
              ),
            )
          : _buildBrief(_brief!),
    );
  }
}
