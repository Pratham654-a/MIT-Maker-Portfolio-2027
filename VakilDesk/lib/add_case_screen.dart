import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';

class AddCaseScreen extends StatefulWidget {
  const AddCaseScreen({super.key});

  @override
  State<AddCaseScreen> createState() => _AddCaseScreenState();
}

class _AddCaseScreenState extends State<AddCaseScreen> {
  final _formKey = GlobalKey<FormState>();

  final _caseNumber = TextEditingController();
  final _clientName = TextEditingController();
  final _courtName = TextEditingController();
  final _hearingDate = TextEditingController();

  String _selectedStatus = 'Pending';

  List<Map<String, dynamic>> _clients = [];
  int? _selectedClientId;
  bool _isLoadingClients = true;

  @override
  void initState() {
    super.initState();
    _loadClients();
  }

  Future<void> _loadClients() async {
    try {
      final clients = await DatabaseHelper.instance.getClients();

      if (!mounted) return;

      setState(() {
        _clients = clients;
        _isLoadingClients = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoadingClients = false;
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Unable to load clients')));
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add New Case')),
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
              initialValue: _selectedClientId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Select Client',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person),
              ),
              hint: Text(
                _isLoadingClients
                    ? 'Loading clients...'
                    : _clients.isEmpty
                    ? 'Add a client first'
                    : 'Choose a client',
              ),
              items: _clients.map((client) {
                return DropdownMenuItem<int>(
                  value: client['id'] as int,
                  child: Text(
                    '${client['name']} (${client['phone'] ?? ''})',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: _isLoadingClients
                  ? null
                  : (value) {
                      setState(() {
                        _selectedClientId = value;

                        if (value != null) {
                          final client = _clients.firstWhere(
                            (client) => client['id'] == value,
                          );
                          _clientName.text = client['name'].toString();
                        } else {
                          _clientName.clear();
                        }
                      });
                    },
              validator: (value) =>
                  value == null ? 'Please select a client' : null,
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
              onPressed: () {
                if (_formKey.currentState!.validate()) {
                  Navigator.pop(context, {
                    'caseNumber': _caseNumber.text.trim(),
                    'clientName': _clientName.text.trim(),
                    'clientId': _selectedClientId!.toString(),
                    'courtName': _courtName.text.trim(),
                    'hearingDate': _hearingDate.text.trim(),
                    'status': _selectedStatus,
                  });
                }
              },
              child: const Text('Save Case'),
            ),
          ],
        ),
      ),
    );
  }
}
