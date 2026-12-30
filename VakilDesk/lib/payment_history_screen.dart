import 'master_c/labels.dart';
import 'master_c/data/workspace_snapshot.dart' show formatIndianCurrency;
import 'app_config.dart';
import 'fee_balance.dart';

import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';

import 'package:printing/printing.dart';

import 'payment_receipt_service.dart';

class PaymentHistoryScreen extends StatefulWidget {
  final Map<String, dynamic> fee;

  const PaymentHistoryScreen({super.key, required this.fee});

  @override
  State<PaymentHistoryScreen> createState() => _PaymentHistoryScreenState();
}

class _PaymentHistoryScreenState extends State<PaymentHistoryScreen> {
  List<Map<String, dynamic>> _payments = [];

  bool _isLoading = true;
  bool _hasError = false;

  String _formatAmount(int amount) => formatIndianCurrency(amount);

  String _formatDate(String value) {
    final date = DateTime.tryParse(value);

    if (date == null) return value;

    return PracticeLabels.date(context, date);
  }

  Future<void> _previewReceipt(Map<String, dynamic> payment) async {
    try {
      final pdfBytes = await PaymentReceiptService.generateReceipt(
        fee: widget.fee,
        payment: payment,
      );

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: AppBar(
              title: const Text('Payment Receipt'),
              backgroundColor: const Color(0xFF6952CE),
              foregroundColor: Colors.white,
            ),
            body: PdfPreview(
              build: (format) => pdfBytes,
              pdfFileName: 'Receipt-${payment['id']}.pdf',
              canChangePageFormat: false,
              canChangeOrientation: false,
              allowPrinting: !AppConfig.current.isEvaluation,
              allowSharing: !AppConfig.current.isEvaluation,
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to generate payment receipt')),
      );
    }
  }

  Future<void> _loadPayments() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final payments = await DatabaseHelper.instance.getPayments(
        widget.fee['id'] as int,
      );

      if (!mounted) return;

      setState(() {
        _payments = payments;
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

  @override
  void initState() {
    super.initState();
    _loadPayments();
  }

  @override
  Widget build(BuildContext context) {
    final totalFee = widget.fee['amount'] as int;

    final received = _payments.fold<int>(
      0,
      (total, payment) => total + (payment['amount'] as int),
    );

    final balance = FeeBalance.forFee(totalFee, received);
    final outstanding = balance.outstanding;

    return Scaffold(
      appBar: AppBar(
        title: Text(PracticeLabels.of(context, 'Payment History')),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? Center(
              child: ElevatedButton(
                onPressed: _loadPayments,
                child: const Text('Retry Loading Payments'),
              ),
            )
          : ListView(
              children: [
                Card(
                  margin: const EdgeInsets.all(16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          widget.fee['description'].toString(),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${PracticeLabels.of(context, 'Case')}: ${widget.fee['caseNumber']}',
                        ),
                        Text(
                          '${PracticeLabels.of(context, 'Client')}: ${widget.fee['clientName']}',
                        ),
                        const Divider(height: 24),
                        Text(
                          '${PracticeLabels.of(context, 'Total Fee')}: ${_formatAmount(totalFee)}',
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${PracticeLabels.of(context, 'Received')}: ${_formatAmount(received)}',
                          style: const TextStyle(
                            color: Color(0xff146447),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${PracticeLabels.of(context, 'Outstanding')}: ${_formatAmount(outstanding)}',
                          style: TextStyle(
                            color: outstanding == 0
                                ? const Color(0xff146447)
                                : Colors.red,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (balance.overpayments > 0) ...[
                          Text(
                            'Overpayment: ${_formatAmount(balance.overpayments)}',
                          ),
                          Text('Net balance: ${_formatAmount(balance.net)}'),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_payments.isEmpty)
                  Center(
                    child: Text(
                      PracticeLabels.of(context, 'No payments recorded yet'),
                    ),
                  )
                else
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _payments.length,
                    itemBuilder: (context, index) {
                      final payment = _payments[index];

                      final notes = payment['notes']?.toString() ?? '';

                      return Card(
                        child: ListTile(
                          leading: const Icon(
                            Icons.payments,
                            color: Color(0xFF6952CE),
                          ),
                          title: Text(
                            payment['paymentMethod'].toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _formatDate(payment['paymentDate'].toString()),
                              ),
                              Text(
                                _formatAmount(payment['amount'] as int),
                                style: const TextStyle(
                                  color: Color(0xff146447),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              if (notes.isNotEmpty) Text(notes),
                            ],
                          ),

                          trailing: IconButton(
                            icon: const Icon(
                              Icons.picture_as_pdf,
                              color: Color(0xFF6952CE),
                            ),
                            tooltip: 'Payment Receipt',
                            onPressed: () => _previewReceipt(payment),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
    );
  }
}
