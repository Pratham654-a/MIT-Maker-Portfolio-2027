import 'package:material_ui/material_ui.dart';

import 'add_case_screen.dart';
import 'database_helper.dart';
import 'case_details_screen.dart';
import 'reminder_scheduling.dart';

class MyCasesScreen extends StatefulWidget {
  const MyCasesScreen({super.key});

  @override
  State<MyCasesScreen> createState() => _MyCasesScreenState();
}

class _MyCasesScreenState extends State<MyCasesScreen> {
  List<Map<String, dynamic>> _cases = [];
  String _searchQuery = '';
  String _selectedFilter = 'All Cases';
  bool _showArchived = false;
  bool _isLoading = true;
  bool _loadFailed = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadCases();
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'Pending':
        return Colors.orange;
      case 'Ongoing':
        return Colors.blue;
      case 'Disposed':
        return Colors.green;
      case 'Stayed':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  Future<void> _loadCases() async {
    try {
      final cases = await DatabaseHelper.instance.getCases();

      if (!mounted) return;

      setState(() {
        _cases = cases;
        _loadFailed = false;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _addNewCase() async {
    final newCase = await Navigator.push<Map<String, String>>(
      context,
      MaterialPageRoute(builder: (context) => const AddCaseScreen()),
    );

    if (!mounted || newCase == null) return;

    setState(() {
      _isSaving = true;
    });

    try {
      await DatabaseHelper.instance.insertCase(newCase);
      await safeSyncLocalReminders();
      await _loadCases();

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Case saved successfully!')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save case. Review the details and retry.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchQuery.trim().toLowerCase();
    final filteredCases = _cases.where((caseData) {
      final status = caseData['status']?.toString() ?? 'Pending';

      final matchesSearch =
          [
            'caseNumber',
            'caseYear',
            'caseType',
            'cnrNumber',
            'clientName',
            'courtName',
          ].any(
            (key) =>
                (caseData[key]?.toString() ?? '').toLowerCase().contains(query),
          );

      final matchesStatus =
          _selectedFilter == 'All Cases' || status == _selectedFilter;

      final isArchived = caseData['archivedAt'] != null;

      final matchesArchiveStatus = isArchived == _showArchived;

      return matchesSearch && matchesStatus && matchesArchiveStatus;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Cases'),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
          ? Center(
              child: FilledButton(
                onPressed: _loadCases,
                child: const Text('Unable to load cases. Retry'),
              ),
            )
          : CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: SliverList.list(
                    children: [
                      const Text(
                        'Manage Your Court Cases',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        onChanged: (value) {
                          setState(() {
                            _searchQuery = value;
                          });
                        },
                        decoration: InputDecoration(
                          hintText: 'Case, client, court or CNR',
                          prefixIcon: const Icon(Icons.search),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),

                      const SizedBox(height: 16),
                      SwitchListTile(
                        title: const Text('Show Archived Cases'),
                        subtitle: Text(
                          _showArchived
                              ? 'Viewing archived cases'
                              : 'Viewing active cases',
                        ),
                        secondary: Icon(
                          _showArchived
                              ? Icons.archive_outlined
                              : Icons.folder_open,
                        ),
                        value: _showArchived,
                        onChanged: (value) {
                          setState(() {
                            _showArchived = value;
                            _selectedFilter = 'All Cases';
                          });
                        },
                      ),

                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey(_showArchived),
                        initialValue: _selectedFilter,
                        decoration: const InputDecoration(
                          labelText: 'Filter by Status',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.filter_list),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'All Cases',
                            child: Text('All Cases'),
                          ),
                          DropdownMenuItem(
                            value: 'Pending',
                            child: Text('Pending'),
                          ),
                          DropdownMenuItem(
                            value: 'Ongoing',
                            child: Text('Ongoing'),
                          ),
                          DropdownMenuItem(
                            value: 'Disposed',
                            child: Text('Disposed'),
                          ),
                          DropdownMenuItem(
                            value: 'Stayed',
                            child: Text('Stayed'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _selectedFilter = value;
                            });
                          }
                        },
                      ),

                      const SizedBox(height: 20),
                      if (filteredCases.isEmpty)
                        const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('No cases found'),
                          ),
                        ),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                  sliver: SliverList.builder(
                    itemCount: filteredCases.length,
                    itemBuilder: (context, index) {
                      final caseData = filteredCases[index];
                      return Card(
                        child: ListTile(
                          leading: const Icon(
                            Icons.gavel,
                            color: Color(0xFF173B63),
                          ),
                          title: Text('Case No. ${caseData['caseNumber']}'),

                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${caseData['courtName']}'),
                              Text('Client: ${caseData['clientName']}'),
                              Text(
                                'Case hearing: ${caseData['hearingDate'] == null || caseData['hearingDate'] == '' ? 'Not set' : caseData['hearingDate']}',
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'Status: ${caseData['status'] ?? 'Pending'}',
                                style: TextStyle(
                                  color: _getStatusColor(
                                    caseData['status']?.toString() ?? 'Pending',
                                  ),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),

                          isThreeLine: true,
                          trailing: const Icon(Icons.arrow_forward_ios),

                          onTap: () async {
                            final updated = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    CaseDetailsScreen(caseData: caseData),
                              ),
                            );

                            if (!mounted) return;

                            if (updated == true) {
                              await _loadCases();
                            }
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isSaving ? null : _addNewCase,
        icon: const Icon(Icons.add),
        label: const Text('Add Case'),
      ),
    );
  }
}
