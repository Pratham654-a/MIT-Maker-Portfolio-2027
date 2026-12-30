import 'master_c/data/workspace_snapshot.dart' show formatIndianCurrency;
import 'master_c/labels.dart';
import 'master_c/theme/vd_theme.dart';
import 'app_config.dart';
import 'fee_balance.dart';

import 'package:material_ui/material_ui.dart';

import 'payment_history_screen.dart';
import 'add_fee_screen.dart';
import 'database_helper.dart';
import 'record_payment_screen.dart';
import 'client_financial_reports_screen.dart';
import 'financial_export_service.dart';

import 'package:printing/printing.dart';

import 'financial_pdf_service.dart';

class AccountingScreen extends StatefulWidget {
  const AccountingScreen({super.key});

  @override
  State<AccountingScreen> createState() => _AccountingScreenState();
}

class _AccountingScreenState extends State<AccountingScreen> {
  List<Map<String, dynamic>> _fees = [];
  bool _isLoading = true;
  bool _hasError = false;

  String _selectedFilter = 'All';

  List<Map<String, dynamic>> get _filteredFees {
    return _fees.where((fee) {
      final amount = fee['amount'] as int;
      final paid = fee['paidAmount'] as int;

      switch (_selectedFilter) {
        case 'Settled':
          return paid >= amount;
        case 'Partial':
          return paid > 0 && paid < amount;
        case 'Unpaid':
          return paid == 0 && amount > 0;
        default:
          return true;
      }
    }).toList();
  }

  FeeBalance _totals = FeeBalance.fromFees(const []);
  double get _collectionRate {
    if (_totals.billed == 0) return 0;
    return _totals.received / _totals.billed;
  }

  int get _fullyPaidCount {
    return _fees.where((fee) {
      return (fee['paidAmount'] as int) >= (fee['amount'] as int);
    }).length;
  }

  int get _partiallyPaidCount {
    return _fees.where((fee) {
      final paid = fee['paidAmount'] as int;
      final amount = fee['amount'] as int;

      return paid > 0 && paid < amount;
    }).length;
  }

  int get _unpaidCount {
    return _fees.where((fee) {
      return (fee['paidAmount'] as int) == 0;
    }).length;
  }

  Widget _buildFilters() {
    final filters = ['All', 'Settled', 'Partial', 'Unpaid'];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: filters.map((filter) {
          return ChoiceChip(
            label: Text(PracticeLabels.of(context, filter)),
            selected: _selectedFilter == filter,
            selectedColor: VdColors.primary,
            labelStyle: TextStyle(
              fontFamily: 'Roboto',
              color: _selectedFilter == filter ? Colors.white : Colors.black87,
            ),
            showCheckmark: true,
            checkmarkColor: Colors.white,
            onSelected: (selected) {
              setState(() {
                _selectedFilter = filter;
              });
            },
          );
        }).toList(),
      ),
    );
  }

  Widget _buildDashboard() {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              PracticeLabels.of(context, 'Financial Overview'),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: VdColors.deep,
              ),
            ),
            const SizedBox(height: 16),
            _summaryRow(
              'Total Fees',
              _formatAmount(_totals.billed),
              VdColors.primary,
            ),
            _summaryRow(
              'Total Received',
              _formatAmount(_totals.received),
              const Color(0xff146447),
            ),
            _summaryRow(
              'Total Outstanding',
              _formatAmount(_totals.outstanding),
              const Color(0xffa32a43),
            ),
            _summaryRow(
              'Total Overpayments',
              _formatAmount(_totals.overpayments),
              VdColors.deep,
            ),
            _summaryRow(
              'Net Balance',
              _formatAmount(_totals.net),
              Colors.black87,
            ),
            const Divider(height: 24),
            Text(
              '${PracticeLabels.of(context, 'Collection Rate')}: '
              '${(_collectionRate * 100).toStringAsFixed(2)}%',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: _collectionRate.clamp(0.0, 1.0).toDouble(),
              minHeight: 10,
              backgroundColor: Colors.grey.shade300,
              color: const Color(0xff146447),
              borderRadius: BorderRadius.circular(10),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                _statusCount(
                  'Settled',
                  _fullyPaidCount,
                  const Color(0xff146447),
                ),
                _statusCount('Partial', _partiallyPaidCount, VdColors.warning),
                _statusCount('Unpaid', _unpaidCount, VdColors.error),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(
        builder: (context, b) {
          final caption = Text(PracticeLabels.of(context, label));
          final amount = Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          );
          if (b.maxWidth <
              MediaQuery.textScalerOf(context).scale(16) *
                  (value.length * .59 + 9)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [caption, amount],
            );
          }
          return Row(
            children: [
              Expanded(child: caption),
              const SizedBox(width: 8),
              Expanded(child: amount),
            ],
          );
        },
      ),
    );
  }

  Widget _statusCount(String label, int count, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            count.toString(),
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            PracticeLabels.of(context, label),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  String _formatAmount(int amount) => formatIndianCurrency(amount);

  Future<void> _loadFees() async {
    try {
      final fees = await DatabaseHelper.instance.getFees();

      if (!mounted) return;

      setState(() {
        _fees = fees;
        _totals = FeeBalance.fromFees(fees);
        _isLoading = false;
        _hasError = false;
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
    _loadFees();
  }

  Future<void> _exportFinancialReport() async {
    final format = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              const Text(
                'Export Financial Report',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              if (!AppConfig.current.isEvaluation)
                ListTile(
                  leading: const Icon(
                    Icons.table_chart,
                    color: Color(0xff146447),
                  ),
                  title: const Text('Export as CSV'),
                  subtitle: const Text('Microsoft Excel and Google Sheets'),
                  onTap: () {
                    Navigator.pop(sheetContext, 'csv');
                  },
                ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
                title: const Text('Export as PDF'),
                subtitle: Text(
                  AppConfig.current.isEvaluation
                      ? 'Local preview only'
                      : 'Preview, print and share',
                ),
                onTap: () {
                  Navigator.pop(sheetContext, 'pdf');
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );

    if (!mounted || format == null) return;

    try {
      final fees = await DatabaseHelper.instance.getFees();

      if (!mounted) return;

      if (fees.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No financial records to export')),
        );
        return;
      }

      if (format == 'csv') {
        await FinancialExportService.shareCsv(fees);
      } else if (format == 'pdf') {
        final pdfBytes = await FinancialPdfService.generateReport(fees);

        if (!mounted) return;

        final date = DateTime.now().toIso8601String().substring(0, 10);

        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => Scaffold(
              appBar: AppBar(
                title: const Text('Financial Report'),
                backgroundColor: VdColors.primary,
                foregroundColor: Colors.white,
              ),
              body: PdfPreview(
                build: (format) => pdfBytes,
                pdfFileName: 'VakilDesk_Financial_Report_$date.pdf',
                canChangePageFormat: false,
                canChangeOrientation: false,
                allowPrinting: !AppConfig.current.isEvaluation,
                allowSharing: !AppConfig.current.isEvaluation,
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to export financial report')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _filteredFees;
    return Scaffold(
      appBar: AppBar(
        title: Text(PracticeLabels.of(context, 'Accounting')),

        actions: [
          IconButton(
            icon: const Icon(Icons.download),
            tooltip: 'Export Financial Report',
            onPressed: _exportFinancialReport,
          ),

          IconButton(
            icon: const Icon(Icons.bar_chart),
            tooltip: 'Client Financial Reports',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const ClientFinancialReportsScreen(),
                ),
              );
            },
          ),
        ],
      ),

      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final saved = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (context) => const AddFeeScreen()),
          );

          if (saved == true && mounted) {
            await _loadFees();
          }
        },
        backgroundColor: VdColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(PracticeLabels.of(context, 'Add Fee')),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? Center(
              child: ElevatedButton(
                onPressed: _loadFees,
                child: const Text('Retry Loading Fees'),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),

              itemCount: visible.isEmpty ? 3 : visible.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _buildDashboard();
                }

                if (index == 1) {
                  return _buildFilters();
                }

                if (visible.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        PracticeLabels.of(context, 'No matching fee records'),
                      ),
                    ),
                  );
                }

                final fee = visible[index - 2];

                final amount = fee['amount'] as int;
                final paid = fee['paidAmount'] as int;
                final balance = FeeBalance.forFee(amount, paid);
                final outstanding = balance.outstanding;

                return Card(
                  child: ListTile(
                    trailing: IconButton(
                      icon: const Icon(Icons.history, color: VdColors.deep),
                      tooltip: PracticeLabels.of(context, 'Payment History'),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                PaymentHistoryScreen(fee: fee),
                          ),
                        );
                      },
                    ),
                    onTap: outstanding > 0
                        ? () async {
                            final saved = await Navigator.push<bool>(
                              context,
                              MaterialPageRoute(
                                builder: (context) => RecordPaymentScreen(
                                  fee: fee,
                                  outstanding: outstanding,
                                ),
                              ),
                            );

                            if (saved == true && mounted) {
                              await _loadFees();
                            }
                          }
                        : null,
                    leading: const Icon(
                      Icons.account_balance_wallet,
                      color: VdColors.deep,
                    ),
                    title: Text(
                      fee['description'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Chip(
                            avatar: Icon(
                              outstanding == 0
                                  ? Icons.check_circle_outline
                                  : Icons.payments_outlined,
                              size: 16,
                            ),
                            label: Text(
                              PracticeLabels.of(
                                context,
                                outstanding == 0
                                    ? 'Settled'
                                    : paid > 0
                                    ? 'Partial'
                                    : 'Unpaid',
                              ),
                            ),
                          ),
                        ),
                        Text(
                          '${PracticeLabels.of(context, 'Case')}: ${fee['caseNumber']}',
                        ),
                        Text(
                          '${PracticeLabels.of(context, 'Client')}: ${fee['clientName']}',
                        ),
                        Text(
                          '${PracticeLabels.of(context, 'Total Fee')}: ${_formatAmount(amount)}',
                        ),
                        Text(
                          '${PracticeLabels.of(context, 'Received')}: ${_formatAmount(paid)}',
                          style: const TextStyle(color: Color(0xff146447)),
                        ),
                        Text(
                          '${PracticeLabels.of(context, 'Outstanding')}: ${_formatAmount(outstanding)}',
                          style: const TextStyle(
                            color: Color(0xffa32a43),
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
                );
              },
            ),
    );
  }
}
