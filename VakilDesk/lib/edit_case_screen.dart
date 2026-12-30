import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'reminder_scheduling.dart';

class EditCaseScreen extends StatefulWidget {
  final Map<String, dynamic> caseData;

  const EditCaseScreen({super.key, required this.caseData});

  @override
  State<EditCaseScreen> createState() => _EditCaseScreenState();
}

class _EditCaseScreenState extends State<EditCaseScreen> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _caseNumber;
  late TextEditingController _clientName;
  late TextEditingController _courtName;
  late TextEditingController _hearingDate;
  late String _selectedStatus;

  bool _isSaving = false;

  List<Map<String, dynamic>> _clients = [];
  int? _selectedClientId;

  @override
  void initState() {
    super.initState();

    _caseNumber = TextEditingController(
      text: widget.caseData['caseNumber']?.toString() ?? '',
    );

    _clientName = TextEditingController(
      text: widget.caseData['clientName']?.toString() ?? '',
    );

    _courtName = TextEditingController(
      text: widget.caseData['courtName']?.toString() ?? '',
    );

    _hearingDate = TextEditingController(
      text: widget.caseData['hearingDate']?.toString() ?? '',
    );
    _selectedStatus = widget.caseData['status']?.toString() ?? 'Pending';

    _selectedClientId = widget.caseData['clientId'] as int?;
    _loadClients();
  }

  Future<void> _loadClients() async {
    try {
      final clients = await DatabaseHelper.instance.getClients();

      if (!mounted) return;

      setState(() {
        _clients = clients;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to load clients. Reopen this case to retry.'),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _caseNumber.dispose();
    _clientName.dispose();
    _courtName.dispose();
    _hearingDate.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSaving = true;
    });

    try {
      final updatedRows = await DatabaseHelper.instance.updateCase(
        widget.caseData['id'] as int,
        {
          'caseNumber': _caseNumber.text.trim(),
          'clientName': _clientName.text.trim(),
          'courtName': _courtName.text.trim(),
          'hearingDate': _hearingDate.text.trim(),
          'status': _selectedStatus,
          'clientId': _selectedClientId,
        },
      );

      if (updatedRows == 0) {
        throw StateError('Case not found');
      }

      await safeSyncLocalReminders();

      if (!mounted) return;

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not update case')));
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Case'),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              controller: _caseNumber,
              decoration: const InputDecoration(
                labelText: 'Case Number',
                border: OutlineInputBorder(),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter case number'
                  : null,
            ),

            const SizedBox(height: 16),

            DropdownButtonFormField<int>(
              key: ValueKey(_clients.length),
              initialValue:
                  _clients.any((client) => client['id'] == _selectedClientId)
                  ? _selectedClientId
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Select Existing Client',
                border: OutlineInputBorder(),
              ),
              items: _clients.map((client) {
                return DropdownMenuItem<int>(
                  value: client['id'] as int,
                  child: Text(client['name'].toString()),
                );
              }).toList(),
              onChanged: (value) {
                if (value == null) return;

                setState(() {
                  _selectedClientId = value;
                  final client = _clients.firstWhere(
                    (client) => client['id'] == value,
                  );
                  _clientName.text = client['name'].toString();
                });
              },
            ),
            const SizedBox(height: 16),

            TextFormField(
              controller: _clientName,
              readOnly: _selectedClientId != null,
              decoration: const InputDecoration(
                labelText: 'Client Name',
                border: OutlineInputBorder(),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter client name'
                  : null,
            ),

            const SizedBox(height: 16),

            TextFormField(
              controller: _courtName,
              decoration: const InputDecoration(
                labelText: 'Court Name',
                border: OutlineInputBorder(),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter court name'
                  : null,
            ),

            const SizedBox(height: 16),

            TextFormField(
              controller: _hearingDate,
              readOnly: true,
              decoration: const InputDecoration(
                labelText: 'Next Hearing Date',
                border: OutlineInputBorder(),
                suffixIcon: Icon(Icons.calendar_today),
              ),
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2100),
                );

                if (!mounted) return;

                if (date != null) {
                  _hearingDate.text = '${date.day}/${date.month}/${date.year}';
                }
              },
            ),

            const SizedBox(height: 16),

            DropdownButtonFormField<String>(
              initialValue: _selectedStatus,
              decoration: const InputDecoration(
                labelText: 'Case Status',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                DropdownMenuItem(value: 'Ongoing', child: Text('Ongoing')),
                DropdownMenuItem(value: 'Disposed', child: Text('Disposed')),
                DropdownMenuItem(value: 'Stayed', child: Text('Stayed')),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedStatus = value;
                  });
                }
              },
            ),

            const SizedBox(height: 24),

            ElevatedButton(
              onPressed: _isSaving ? null : _saveChanges,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF173B63),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.all(16),
              ),
              child: Text(_isSaving ? 'Saving...' : 'Save Changes'),
            ),
          ],
        ),
      ),
    );
  }
}
