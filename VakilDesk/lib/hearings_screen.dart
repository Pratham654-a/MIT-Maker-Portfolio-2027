import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'case_details_screen.dart';
import 'hearing_preparation_service.dart';
import 'hearing_schedule_service.dart';

class HearingsScreen extends StatefulWidget {
  const HearingsScreen({super.key});

  @override
  State<HearingsScreen> createState() => _HearingsScreenState();
}

class _HearingsScreenState extends State<HearingsScreen> {
  List<Map<String, dynamic>> _hearings = [];
  bool _isLoading = true;
  bool _hasLoadError = false;

  String _selectedFilter = 'All Hearings';

  @override
  void initState() {
    super.initState();
    _loadHearings();
  }

  String _getHearingCategory(String date) {
    return HearingPreparationService.instance.classifyHearing(date);
  }

  Color _getHearingColor(String category) {
    switch (category) {
      case 'Today':
        return Colors.blue;
      case 'Upcoming':
        return Colors.green;
      case 'Past':
        return Colors.orange;
      case 'Needs Review':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  Future<void> _loadHearings() async {
    if (!mounted || (_isLoading && _hasLoadError)) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final data = await HearingScheduleService.read(
        await DatabaseHelper.instance.database,
      );
      if (!mounted) return;

      final service = HearingPreparationService.instance;
      final hearings = HearingScheduleService.build(
        cases: data.cases,
        diary: data.diary,
        referenceDate: DateTime.now(),
      );

      hearings.sort((a, b) {
        final dateA = service.parseDate(a['hearingDate']);
        final dateB = service.parseDate(b['hearingDate']);

        if (dateA == null && dateB == null) return 0;
        if (dateA == null) return -1;
        if (dateB == null) return 1;

        return dateA.compareTo(dateB);
      });

      setState(() {
        _hearings = hearings;
        _isLoading = false;
        _hasLoadError = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _hasLoadError = true;
      });
    }
  }

  Widget _summaryCard(String label, int count, Color color) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                count.toString(),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayCount = _hearings
        .where(
          (hearing) =>
              _getHearingCategory(hearing['hearingDate'].toString()) == 'Today',
        )
        .length;

    final upcomingCount = _hearings
        .where(
          (hearing) =>
              _getHearingCategory(hearing['hearingDate'].toString()) ==
              'Upcoming',
        )
        .length;

    final pastCount = _hearings
        .where(
          (hearing) =>
              _getHearingCategory(hearing['hearingDate'].toString()) == 'Past',
        )
        .length;

    final filteredHearings = _hearings.where((hearing) {
      final category = _getHearingCategory(hearing['hearingDate'].toString());

      return _selectedFilter == 'All Hearings' || category == _selectedFilter;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hearings'),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,

        bottom: (_hasLoadError || _isLoading)
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(180),
                child: Padding(
                  padding: const EdgeInsets.all(12),

                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          _summaryCard('Today', todayCount, Colors.blue),
                          _summaryCard('Upcoming', upcomingCount, Colors.green),
                          _summaryCard('Past', pastCount, Colors.orange),
                        ],
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedFilter,
                        dropdownColor: Colors.white,
                        decoration: const InputDecoration(
                          filled: true,
                          fillColor: Colors.white,
                          prefixIcon: Icon(Icons.filter_list),
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'All Hearings',
                            child: Text('All Hearings'),
                          ),
                          DropdownMenuItem(
                            value: 'Today',
                            child: Text('Today'),
                          ),
                          DropdownMenuItem(
                            value: 'Upcoming',
                            child: Text('Upcoming'),
                          ),
                          DropdownMenuItem(value: 'Past', child: Text('Past')),
                          DropdownMenuItem(
                            value: 'Needs Review',
                            child: Text('Needs Review'),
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
                    ],
                  ),
                ),
              ),
      ),

      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasLoadError
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.red,
                      size: 56,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Hearing schedule unavailable',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Unable to load hearing records. '
                      'Do not assume that no hearings are scheduled. '
                      'Please retry or verify the court schedule.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: _loadHearings,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : filteredHearings.isEmpty
          ? const Center(child: Text('No hearings scheduled'))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: filteredHearings.length,
              itemBuilder: (context, index) {
                final hearing = filteredHearings[index];

                return Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.calendar_month,
                      color: Color(0xFF173B63),
                    ),
                    title: Text('Case No. ${hearing['caseNumber']}'),

                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Client: ${hearing['clientName']}'),
                        Text('Court: ${hearing['courtName']}'),

                        Text('Hearing: ${hearing['hearingDate'] ?? 'Not set'}'),
                        if (hearing['diaryEntryId'] != null)
                          const Text(
                            'Imported from an approved diary entry',
                            style: TextStyle(color: Color(0xFF173B63)),
                          ),

                        if (hearing['archivedAt'] != null)
                          const Text(
                            'Archived case — verify hearing obligations',
                            style: TextStyle(
                              color: Colors.deepOrange,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                        if (_getHearingCategory(
                              hearing['hearingDate']?.toString() ?? '',
                            ) ==
                            'Needs Review')
                          const Text(
                            'Missing or invalid hearing date. Manual review required.',
                            style: TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                        const SizedBox(height: 5),
                        Text(
                          'Category: ${_getHearingCategory(hearing['hearingDate'].toString())}',
                          style: TextStyle(
                            color: _getHearingColor(
                              _getHearingCategory(
                                hearing['hearingDate'].toString(),
                              ),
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
                          builder: (context) => CaseDetailsScreen(
                            caseData: hearing['canonicalCase'] ?? hearing,
                          ),
                        ),
                      );

                      if (!mounted) return;

                      if (updated == true) {
                        await _loadHearings();
                      }
                    },
                  ),
                );
              },
            ),
    );
  }
}
