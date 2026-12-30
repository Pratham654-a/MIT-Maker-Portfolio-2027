import 'master_c/data/workspace_snapshot.dart' show formatIndianCurrency;
import 'master_c/labels.dart';
import 'fee_balance.dart';

import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';

class RecordPaymentScreen extends StatefulWidget {
  final Map<String, dynamic> fee;
  final int outstanding;

  const RecordPaymentScreen({
    super.key,
    required this.fee,
    required this.outstanding,
  });

  @override
  State<RecordPaymentScreen> createState() => _RecordPaymentScreenState();
}

class _RecordPaymentScreenState extends State<RecordPaymentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();

  String _paymentMethod = 'Cash';
  DateTime _paymentDate = DateTime.now();
  bool _isSaving = false;

  final List<String> _paymentMethods = [
    'Cash',
    'UPI',
    'Bank Transfer',
    'Cheque',
    'Other',
  ];

  String _formatAmount(int amount) => formatIndianCurrency(amount);

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _paymentDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );

    if (selected != null && mounted) {
      setState(() {
        _paymentDate = selected;
      });
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Future<void> _savePayment() async {
    if (_isSaving) return;

    if (!_formKey.currentState!.validate()) return;

    final amount = FeeBalance.parseRupees(_amountController.text);

    if (amount == null || amount > widget.outstanding) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final data = <String, dynamic>{
        'feeId': widget.fee['id'],
        'amount': amount,
        'paymentDate': _paymentDate.toIso8601String(),
        'paymentMethod': _paymentMethod,
        'notes': _notesController.text.trim(),
      };
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(PracticeLabels.of(context, 'Confirm payment')),
          scrollable: true,
          content: Text(
            'Record ${_formatAmount(amount)} by $_paymentMethod on ${_formatDate(_paymentDate)} for ${widget.fee["clientName"]}, case ${widget.fee["caseNumber"]}, fee #${widget.fee["id"]}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Review again'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Record payment'),
            ),
          ],
        ),
      );
      if (!mounted || approved != true) return;
      await DatabaseHelper.instance.insertPayment(
        data,
        expectedOutstanding: widget.outstanding,
      );

      if (!mounted) return;

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Payment not saved. Check payment history and refresh the balance.',
          ),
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
  void dispose() {
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(PracticeLabels.of(context, 'Record Payment'))),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Case: ${widget.fee['caseNumber']}'),
                      const SizedBox(height: 8),
                      Text('Client: ${widget.fee['clientName']}'),
                      const SizedBox(height: 12),
                      Text(
                        'Outstanding: '
                        '${_formatAmount(widget.outstanding)}',
                        style: const TextStyle(
                          color: Colors.red,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Payment Amount',
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final amount = FeeBalance.parseRupees(value ?? '');

                  if (amount == null) {
                    return PracticeLabels.of(
                      context,
                      'Enter a valid positive amount',
                    );
                  }

                  if (amount > widget.outstanding) {
                    return PracticeLabels.of(
                      context,
                      'Payment exceeds outstanding balance',
                    );
                  }

                  return null;
                },
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: _paymentMethod,
                decoration: const InputDecoration(
                  labelText: 'Payment Method',
                  border: OutlineInputBorder(),
                ),
                items: _paymentMethods.map((method) {
                  return DropdownMenuItem(value: method, child: Text(method));
                }).toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _paymentMethod = value;
                    });
                  }
                },
              ),
              const SizedBox(height: 20),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.calendar_today),
                  title: const Text('Payment Date'),
                  subtitle: Text(_formatDate(_paymentDate)),
                  trailing: const Icon(Icons.edit),
                  onTap: _selectDate,
                ),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _notesController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Notes (Optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _isSaving ? null : _savePayment,
                icon: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save),
                label: Text(_isSaving ? 'Saving Payment...' : 'Save Payment'),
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
