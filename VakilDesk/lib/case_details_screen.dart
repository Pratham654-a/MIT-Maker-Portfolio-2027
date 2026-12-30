import 'package:material_ui/material_ui.dart';

import 'judicial_twin_dashboard_screen.dart';
import 'hearing_preparation_screen.dart';
import 'edit_case_screen.dart';
import 'database_helper.dart';
import 'reminder_scheduling.dart';
import 'documents_screen.dart';
import 'tasks_screen.dart';

class CaseDetailsScreen extends StatelessWidget {
  final Map<String, dynamic> caseData;

  const CaseDetailsScreen({super.key, required this.caseData});

  Widget _detailTile(IconData icon, String label, String value) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF173B63)),
        title: Text(label),
        subtitle: Text(
          value,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isArchived = caseData['archivedAt'] != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Case Details'),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,

        actions: [
          IconButton(
            icon: const Icon(Icons.hub),
            tooltip: 'Judicial Digital Twin',
            onPressed: () {
              final caseId = caseData['id'];

              if (caseId is! int) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Invalid case ID')),
                );
                return;
              }

              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => JudicialTwinDashboardScreen(caseId: caseId),
                ),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Case No. ${caseData['caseNumber']}',
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: Color(0xFF173B63),
            ),
          ),
          const SizedBox(height: 20),

          _detailTile(
            Icons.person,
            'Client Name',
            caseData['clientName']?.toString() ?? 'Not set',
          ),

          _detailTile(
            Icons.gavel,
            'Court Name',
            caseData['courtName']?.toString() ?? 'Not set',
          ),

          _detailTile(
            Icons.calendar_month,
            'Next Hearing Date',
            caseData['hearingDate'] == null || caseData['hearingDate'] == ''
                ? 'Not set'
                : caseData['hearingDate'].toString(),
          ),

          _detailTile(
            Icons.info_outline,
            'Case Status',
            caseData['status']?.toString() ?? 'Pending',
          ),

          const SizedBox(height: 24),

          ElevatedButton.icon(
            onPressed: () {
              final caseId = caseData['id'];

              if (caseId is! int) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Invalid case ID')),
                );
                return;
              }

              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => HearingPreparationScreen(caseId: caseId),
                ),
              );
            },
            icon: const Icon(Icons.assignment_outlined),
            label: const Text('Hearing Preparation Assistant'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF173B63),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.all(16),
            ),
          ),

          const SizedBox(height: 12),

          ElevatedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => DocumentsScreen(
                    caseId: caseData['id'] as int,
                    caseNumber: caseData['caseNumber'].toString(),
                  ),
                ),
              );
            },
            icon: const Icon(Icons.folder_open),
            label: const Text('View Case Documents'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF173B63),
              foregroundColor: Colors.white,
            ),
          ),

          const SizedBox(height: 12),

          ElevatedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => TasksScreen(
                    caseId: caseData['id'] as int,
                    caseNumber: caseData['caseNumber'].toString(),
                  ),
                ),
              );
            },
            icon: const Icon(Icons.task_alt),
            label: const Text('View Case Tasks'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF173B63),
              foregroundColor: Colors.white,
            ),
          ),

          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: () async {
              final updated = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (context) => EditCaseScreen(caseData: caseData),
                ),
              );

              if (!context.mounted) return;

              if (updated == true) {
                Navigator.pop(context, true);
              }
            },

            icon: const Icon(Icons.edit),
            label: const Text('Edit Case'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF173B63),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.all(16),
            ),
          ),

          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: Text(isArchived ? 'Restore Case?' : 'Archive Case?'),
                  content: Text(
                    isArchived
                        ? 'Restore Case No. ${caseData['caseNumber']} '
                              'to your active cases?'
                        : 'Archive Case No. ${caseData['caseNumber']}?\n\n'
                              'All documents, tasks, payments and judicial '
                              'history will be preserved.\n\n'
                              'WARNING: Upcoming hearings and dates requiring '
                              'review will remain visible in the hearing schedule '
                              'for non-disposed cases. Archiving does not remove '
                              'your hearing obligations.\n\n'
                              'Archiving does not change the legal status '
                              'of this case. You can restore it later.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () {
                        Navigator.pop(dialogContext, false);
                      },
                      child: const Text('Cancel'),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(dialogContext, true);
                      },
                      child: Text(isArchived ? 'Restore' : 'Archive'),
                    ),
                  ],
                ),
              );

              if (confirmed != true || !context.mounted) return;

              try {
                final caseId = caseData['id'] as int;

                final updatedRows = isArchived
                    ? await DatabaseHelper.instance.restoreCase(caseId)
                    : await DatabaseHelper.instance.archiveCase(caseId);

                if (updatedRows != 1) {
                  throw StateError('Case lifecycle update failed');
                }

                await safeSyncLocalReminders();

                if (!context.mounted) return;

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      isArchived
                          ? 'Case restored successfully'
                          : 'Case archived successfully',
                    ),
                  ),
                );

                Navigator.pop(context, true);
              } catch (e) {
                if (!context.mounted) return;

                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Could not update case archive status'),
                  ),
                );
              }
            },
            icon: Icon(isArchived ? Icons.unarchive : Icons.archive_outlined),
            label: Text(isArchived ? 'Restore Case' : 'Archive Case'),
            style: OutlinedButton.styleFrom(
              foregroundColor: isArchived
                  ? Colors.green
                  : Colors.orange.shade800,
              padding: const EdgeInsets.all(16),
            ),
          ),
        ],
      ),
    );
  }
}
