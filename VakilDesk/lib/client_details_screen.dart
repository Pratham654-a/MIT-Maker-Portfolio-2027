import 'app_config.dart';
import 'fee_balance.dart';
import 'hearing_schedule_service.dart';
import 'hearing_preparation_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import 'financial_pdf_service.dart';
import 'financial_export_service.dart';

import 'document_access.dart';

import 'edit_client_screen.dart';
import 'database_helper.dart';
import 'case_details_screen.dart';
import 'payment_history_screen.dart';
import 'record_payment_screen.dart';

class ClientDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> clientData;

  const ClientDetailsScreen({super.key, required this.clientData});

  @override
  State<ClientDetailsScreen> createState() => _ClientDetailsScreenState();
}

class _ClientDetailsScreenState extends State<ClientDetailsScreen> {
  Map<String, dynamic> get clientData => widget.clientData;

  Future<HearingRows> _loadUpcomingHearings() async =>
      HearingScheduleService.clientCalendar(
        await DatabaseHelper.instance.database,
        clientData['id'] as int,
        DateTime.now(),
      );

  Future<Map<String, dynamic>> _loadFinancialSummary() async {
    final reports = await DatabaseHelper.instance.getClientFinancialReports();

    final clientId = clientData['id'] as int;

    for (final report in reports) {
      if (report['clientId'] == clientId) {
        return report;
      }
    }

    return {
      'caseCount': 0,
      'feeCount': 0,
      'totalFees': 0,
      'totalReceived': 0,
      'totalOutstanding': 0,
      'totalOverpayments': 0,
      'netBalance': 0,
    };
  }

  String _formatAmount(int amount) => FeeBalance.currency(amount);

  Future<void> _deleteClient(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Client'),
        content: const Text(
          'Are you sure you want to delete this client? '
          'This action cannot be undone.',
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
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      final deletedRows = await DatabaseHelper.instance.deleteClient(
        clientData['id'] as int,
      );

      if (!context.mounted) return;

      if (deletedRows == 0) {
        throw Exception('Client not found');
      }

      Navigator.pop(context, true);
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Unable to delete client')));
    }
  }

  Future<void> _exportClientStatement() async {
    final format = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              const Text(
                'Export Client Statement',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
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
              if (!AppConfig.current.isEvaluation)
                ListTile(
                  leading: const Icon(Icons.table_chart, color: Colors.green),
                  title: const Text('Export as CSV'),
                  subtitle: const Text('Open in Excel or Google Sheets'),
                  onTap: () {
                    Navigator.pop(sheetContext, 'csv');
                  },
                ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );

    if (format == null || !mounted) return;

    try {
      final clientId = clientData['id'] as int;
      final clientName = clientData['name']?.toString() ?? 'Client';

      final fees = await DatabaseHelper.instance.getFeesByClient(clientId);

      if (!mounted) return;

      if (fees.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No financial records available to export'),
          ),
        );
        return;
      }

      if (format == 'csv') {
        await FinancialExportService.shareCsv(fees);
      } else if (format == 'pdf') {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => Scaffold(
              appBar: AppBar(
                title: const Text('Client Statement'),
                backgroundColor: const Color(0xFF173B63),
                foregroundColor: Colors.white,
              ),
              body: PdfPreview(
                build: (format) => FinancialPdfService.generateReport(
                  fees,
                  clientName: clientName,
                ),
                pdfFileName: 'Client-Statement-$clientId.pdf',
                allowPrinting: !AppConfig.current.isEvaluation,
                allowSharing: !AppConfig.current.isEvaluation,
                canChangePageFormat: false,
                canChangeOrientation: false,
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to export client statement')),
      );
    }
  }

  Widget _clientDocuments() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: DatabaseHelper.instance.getDocumentsByClient(
        clientData['id'] as int,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return const Text('Unable to load client documents');
        }

        final documents = snapshot.data ?? [];

        if (documents.isEmpty) {
          return const Text('No documents linked to this client yet');
        }

        return Column(
          children: documents.map((document) {
            return Card(
              child: ListTile(
                leading: const Icon(
                  Icons.description,
                  color: Color(0xFF173B63),
                  size: 32,
                ),
                title: Text(
                  document['name']?.toString() ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${document['category'] ?? 'General'}\n'
                  'Case: ${document['caseNumber'] ?? ''}',
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.open_in_new),
                onTap: () => openVaultDocument(
                  context,
                  document['filePath']?.toString() ?? '',
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _upcomingHearings() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadUpcomingHearings(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return const Text('Unable to load upcoming hearings');
        }

        final hearings = snapshot.data ?? [];

        if (hearings.isEmpty) {
          return const Text('No upcoming hearings scheduled');
        }

        final now = DateTime.now();

        final today = DateTime.utc(now.year, now.month, now.day);

        return Column(
          children: hearings.map((hearing) {
            final date = HearingPreparationService.instance.parseDate(
              hearing['hearingDate'],
            )!;

            final daysRemaining = DateTime.utc(
              date.year,
              date.month,
              date.day,
            ).difference(today).inDays;

            final String remainingText;

            if (daysRemaining == 0) {
              remainingText = 'Today';
            } else if (daysRemaining == 1) {
              remainingText = 'Tomorrow';
            } else {
              remainingText = '$daysRemaining days remaining';
            }

            return Card(
              child: ListTile(
                leading: const Icon(
                  Icons.calendar_month,
                  color: Color(0xFF173B63),
                ),
                title: Text('Case: ${hearing['caseNumber']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Court: ${hearing['courtName']}'),
                    Text('Hearing: ${hearing['hearingDate']}'),
                    const SizedBox(height: 6),
                    Text(
                      remainingText,
                      style: TextStyle(
                        color: daysRemaining <= 1 ? Colors.red : Colors.green,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => CaseDetailsScreen(
                        caseData: hearing['canonicalCase'] ?? hearing,
                      ),
                    ),
                  );

                  if (mounted) {
                    setState(() {});
                  }
                },
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _clientFeeRecords() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: DatabaseHelper.instance.getFeesByClient(clientData['id'] as int),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return const Text('Unable to load client fee records');
        }

        final fees = snapshot.data ?? [];

        if (fees.isEmpty) {
          return const Text('No fee records for this client yet');
        }

        return Column(
          children: fees.map((fee) {
            return _clientFeeCard(fee);
          }).toList(),
        );
      },
    );
  }

  Widget _clientFeeCard(Map<String, dynamic> fee) {
    final total = (fee['amount'] as num?)?.toInt() ?? 0;

    final received = (fee['paidAmount'] as num?)?.toInt() ?? 0;

    final balance = FeeBalance.forFee(total, received);
    final outstanding = balance.outstanding;

    final String status;
    final Color statusColor;

    if (received >= total) {
      status = balance.overpayments > 0 ? 'Overpaid' : 'Fully Paid';
      statusColor = Colors.green;
    } else if (received > 0) {
      status = 'Partial';
      statusColor = Colors.orange;
    } else {
      status = 'Unpaid';
      statusColor = Colors.red;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    fee['description']?.toString() ?? '',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Chip(
                  label: Text(
                    status,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            Text('Case: ${fee['caseNumber'] ?? ''}'),
            const Divider(),
            Text('Total Fee: ${_formatAmount(total)}'),
            const SizedBox(height: 6),
            Text(
              'Received: ${_formatAmount(received)}',
              style: const TextStyle(color: Colors.green),
            ),
            const SizedBox(height: 6),

            Text(
              'Outstanding: ${_formatAmount(outstanding)}',
              style: TextStyle(
                color: outstanding > 0 ? Colors.red : Colors.green,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (balance.overpayments > 0) ...[
              Text('Overpayment: ${_formatAmount(balance.overpayments)}'),
              Text('Net balance: ${_formatAmount(balance.net)}'),
            ],

            const SizedBox(height: 12),

            const SizedBox(height: 12),

            if (outstanding > 0) ...[
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => RecordPaymentScreen(
                          fee: fee,
                          outstanding: outstanding,
                        ),
                      ),
                    );

                    if (mounted) {
                      setState(() {});
                    }
                  },
                  icon: const Icon(Icons.payments),
                  label: const Text('Record Payment'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF173B63),
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => PaymentHistoryScreen(fee: fee),
                    ),
                  );

                  if (mounted) {
                    setState(() {});
                  }
                },
                icon: const Icon(Icons.history),
                label: const Text('View Payment History'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF173B63),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _financialSummary() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _loadFinancialSummary(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError || !snapshot.hasData) {
          return const Text('Unable to load financial summary');
        }

        final data = snapshot.data!;

        final caseCount = (data['caseCount'] as num?)?.toInt() ?? 0;

        final totalFees = (data['totalFees'] as num?)?.toInt() ?? 0;

        final received = (data['totalReceived'] as num?)?.toInt() ?? 0;

        final outstanding = (data['totalOutstanding'] as num?)?.toInt() ?? 0;

        final collectionRate = totalFees == 0 ? 0.0 : received / totalFees;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Financial Overview',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF173B63),
              ),
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: _summaryCard(
                    'Associated Cases',
                    caseCount.toString(),
                    Icons.folder_open,
                    const Color(0xFF173B63),
                  ),
                ),
                Expanded(
                  child: _summaryCard(
                    'Total Fees',
                    _formatAmount(totalFees),
                    Icons.account_balance_wallet,
                    const Color(0xFF173B63),
                  ),
                ),
              ],
            ),

            Row(
              children: [
                Expanded(
                  child: _summaryCard(
                    'Received',
                    _formatAmount(received),
                    Icons.check_circle,
                    Colors.green,
                  ),
                ),
                Expanded(
                  child: _summaryCard(
                    'Outstanding',
                    _formatAmount(outstanding),
                    Icons.pending_actions,
                    outstanding == 0 ? Colors.green : Colors.red,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            Text(
              "Overpayments: ${_formatAmount(data['totalOverpayments'] as int)}",
            ),
            Text("Net balance: ${_formatAmount(data['netBalance'] as int)}"),
            Text(
              'Collection Rate: '
              '${(collectionRate * 100).toStringAsFixed(2)}%',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 8),

            LinearProgressIndicator(
              value: collectionRate.clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
              backgroundColor: Colors.grey.shade300,
              color: Colors.green,
            ),

            const SizedBox(height: 24),
          ],
        );
      },
    );
  }

  Widget _summaryCard(String label, String value, IconData icon, Color color) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 10),
            Text(
              label,
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailTile(IconData icon, String label, String? value) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF173B63)),
        title: Text(label),
        subtitle: Text(
          value == null || value.trim().isEmpty ? 'Not provided' : value,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Client Profile'),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Profile',
            onPressed: () {
              setState(() {});
            },
          ),
        ],
      ),

      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CircleAvatar(
            radius: 45,
            backgroundColor: Color(0xFF173B63),
            child: Icon(Icons.person, size: 50, color: Colors.white),
          ),
          const SizedBox(height: 12),
          Text(
            clientData['name'] ?? '',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 24),

          _financialSummary(),

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _exportClientStatement,
              icon: const Icon(Icons.download),
              label: const Text('Export Client Statement'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF173B63),
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: const BorderSide(color: Color(0xFF173B63)),
              ),
            ),
          ),

          const Text(
            'Personal Information',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF173B63),
            ),
          ),

          const SizedBox(height: 12),

          _detailTile(Icons.phone, 'Mobile Number', clientData['phone']),

          _detailTile(Icons.email, 'Email Address', clientData['email']),
          _detailTile(
            Icons.location_on,
            'Residential Address',
            clientData['address'],
          ),
          _detailTile(Icons.notes, 'Additional Notes', clientData['notes']),

          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () async {
              final updated = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      EditClientScreen(clientData: clientData),
                ),
              );

              if (!context.mounted) return;

              if (updated == true) {
                Navigator.pop(context, true);
              }
            },
            icon: const Icon(Icons.edit),
            label: const Text('Edit Client'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF173B63),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.all(16),
            ),
          ),

          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _deleteClient(context),
            icon: const Icon(Icons.delete),
            label: const Text('Delete Client'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red,
              side: const BorderSide(color: Colors.red),
              padding: const EdgeInsets.all(16),
            ),
          ),

          const SizedBox(height: 24),
          const Divider(),

          const Text(
            'Upcoming Hearings',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF173B63),
            ),
          ),

          const SizedBox(height: 12),

          _upcomingHearings(),

          const SizedBox(height: 24),
          const Divider(),

          const Text(
            'Client Documents',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF173B63),
            ),
          ),

          const SizedBox(height: 12),

          _clientDocuments(),

          const SizedBox(height: 24),
          const Divider(),

          const Text(
            'Client Fee Records',

            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF173B63),
            ),
          ),

          const SizedBox(height: 12),

          _clientFeeRecords(),

          const SizedBox(height: 24),
          const Divider(),

          const Text(
            'Associated Cases',

            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF173B63),
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: DatabaseHelper.instance.getCasesByClient(
              clientData['id'] as int,
            ),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snapshot.hasError) {
                return const Text('Unable to load associated cases');
              }

              final cases = snapshot.data ?? [];

              if (cases.isEmpty) {
                return const Text('No associated cases yet');
              }

              return Column(
                children: cases.map((caseData) {
                  return Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.folder_open,
                        color: Color(0xFF173B63),
                      ),
                      title: Text(caseData['caseNumber'].toString()),
                      subtitle: Text(
                        '${caseData['courtName']}\n'
                        'Hearing: ${caseData['hearingDate'] ?? ''}\n'
                        'Status: ${caseData['status']}',
                      ),
                      isThreeLine: true,

                      trailing: const Icon(Icons.chevron_right),

                      onTap: () async {
                        final updated = await Navigator.push<bool>(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                CaseDetailsScreen(caseData: caseData),
                          ),
                        );

                        if (updated == true && mounted) {
                          setState(() {});
                        }
                      },
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}
