import 'fee_balance.dart';

import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';

class ClientFinancialReportsScreen extends StatefulWidget {
  const ClientFinancialReportsScreen({super.key});

  @override
  State<ClientFinancialReportsScreen> createState() =>
      _ClientFinancialReportsScreenState();
}

class _ClientFinancialReportsScreenState
    extends State<ClientFinancialReportsScreen> {
  List<Map<String, dynamic>> _reports = [];
  bool _isLoading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  Future<void> _loadReports() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final reports = List<Map<String, dynamic>>.from(
        await DatabaseHelper.instance.getClientFinancialReports(),
      );

      final unlinked = await DatabaseHelper.instance
          .getUnlinkedFinancialReport();

      if ((unlinked['caseCount'] as int) > 0) {
        reports.add({
          ...unlinked,
          'clientId': 'Not linked',
          'clientName': 'Unlinked Cases',
        });
      }

      if (!mounted) return;

      setState(() {
        _reports = reports;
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

  String _formatAmount(int amount) => FeeBalance.currency(amount);

  Widget _amountRow(String label, int amount, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            _formatAmount(amount),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClientCard(Map<String, dynamic> report) {
    final totalFees = report['totalFees'] as int;
    final received = report['totalReceived'] as int;
    final outstanding = report['totalOutstanding'] as int;

    final double collectionRate = totalFees == 0 ? 0.0 : received / totalFees;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFF173B63),
                  foregroundColor: Colors.white,
                  child: Icon(Icons.person),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    report['clientName'].toString(),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF173B63),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Client ID: ${report['clientId']}'),
            Text('Total Cases: ${report['caseCount']}'),
            Text('Fee Records: ${report['feeCount']}'),
            const Divider(height: 24),
            _amountRow('Total Fees', totalFees, const Color(0xFF173B63)),
            _amountRow('Total Received', received, Colors.green),
            _amountRow('Outstanding', outstanding, Colors.red),
            _amountRow(
              'Overpayments',
              report['totalOverpayments'] as int,
              Colors.blue,
            ),
            _amountRow(
              'Net balance',
              report['netBalance'] as int,
              Colors.black87,
            ),
            const SizedBox(height: 12),
            Text(
              'Collection Rate: '
              '${(collectionRate * 100).toStringAsFixed(2)}%',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: collectionRate.clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
              color: Colors.green,
              backgroundColor: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(10),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Client Reports'),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: _isLoading ? null : _loadReports,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Reports',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? Center(
              child: ElevatedButton(
                onPressed: _loadReports,
                child: const Text('Retry Loading Reports'),
              ),
            )
          : _reports.isEmpty
          ? const Center(child: Text('No clients found'))
          : RefreshIndicator(
              onRefresh: _loadReports,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                itemCount: _reports.length,
                itemBuilder: (context, index) {
                  return _buildClientCard(_reports[index]);
                },
              ),
            ),
    );
  }
}
