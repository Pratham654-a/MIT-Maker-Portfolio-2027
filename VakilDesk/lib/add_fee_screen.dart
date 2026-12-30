import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'fee_balance.dart';

class AddFeeScreen extends StatefulWidget {
  const AddFeeScreen({super.key});

  @override
  State<AddFeeScreen> createState() => _AddFeeScreenState();
}

class _AddFeeScreenState extends State<AddFeeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  final _amountController = TextEditingController();

  List<Map<String, dynamic>> _cases = [];
  int? _selectedCaseId;
  String _clientName = '';
  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _loadCases();
  }

  Future<void> _loadCases() async {
    try {
      final cases = await DatabaseHelper.instance.getActiveCases();

      if (!mounted) return;

      setState(() {
        _cases = cases;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  Future<void> _saveFee() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final amount = FeeBalance.parseRupees(_amountController.text);

    if (amount == null || _selectedCaseId == null) return;

    setState(() {
      _isSaving = true;
    });

    try {
      await DatabaseHelper.instance.insertFee({
        'caseId': _selectedCaseId,
        'description': _descriptionController.text.trim(),
        'amount': amount,
        'createdAt': DateTime.now().toIso8601String(),
      });

      if (!mounted) return;

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Unable to save fee')));
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add Legal Fee')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? const Center(child: Text('Unable to load cases'))
          : _cases.isEmpty
          ? const Center(child: Text('Please add a case first'))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue: _selectedCaseId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Case',
                        border: OutlineInputBorder(),
                      ),
                      items: _cases.map((item) {
                        return DropdownMenuItem<int>(
                          value: item['id'] as int,
                          child: Text(item['caseNumber'].toString()),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value == null) return;

                        final selectedCase = _cases.firstWhere(
                          (item) => item['id'] == value,
                        );

                        setState(() {
                          _selectedCaseId = value;
                          _clientName = selectedCase['clientName'].toString();
                        });
                      },
                      validator: (value) {
                        if (value == null) {
                          return 'Please select a case';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.person),
                        title: const Text('Client Name'),
                        subtitle: Text(
                          _clientName.isEmpty
                              ? 'Select a case first'
                              : _clientName,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _descriptionController,
                      decoration: const InputDecoration(
                        labelText: 'Fee Description',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.description),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter fee description';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Fee Amount',
                        prefixText: '₹ ',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        if (FeeBalance.parseRupees(value ?? '') == null) {
                          return 'Enter a valid positive amount';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: _isSaving ? null : _saveFee,
                      icon: const Icon(Icons.save),
                      label: Text(_isSaving ? 'Saving...' : 'Save Fee'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6952CE),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.all(16),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
