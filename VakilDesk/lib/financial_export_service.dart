import 'app_config.dart';
import 'fee_balance.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

class FinancialExportService {
  static String _formatAmount(int amount) {
    return FeeBalance.decimal(amount);
  }

  static String _escapeCsv(dynamic value) {
    var text = value?.toString() ?? '';

    // Prevent spreadsheet formula injection.
    if (RegExp(r'^\s*[=+\-@]').hasMatch(text)) {
      text = "'$text";
    }

    return '"${text.replaceAll('"', '""')}"';
  }

  static String generateCsv(List<Map<String, dynamic>> fees) {
    final buffer = StringBuffer();

    buffer.writeln(
      'Client Name,Case Number,Description,'
      'Total Fee (INR),Received (INR),'
      'Outstanding (INR),Payment Status,Overpayment (INR),Net Balance (INR)',
    );

    for (final fee in fees) {
      final total = (fee['amount'] as num).toInt();

      final received = (fee['paidAmount'] as num?)?.toInt() ?? 0;

      final balance = FeeBalance.forFee(total, received);

      final String status;

      if (received > total) {
        status = 'Overpaid';
      } else if (received == total) {
        status = 'Fully Paid';
      } else if (received == 0) {
        status = 'Unpaid';
      } else {
        status = 'Partial';
      }

      buffer.writeln(
        [
          _escapeCsv(fee['clientName']),
          _escapeCsv(fee['caseNumber']),
          _escapeCsv(fee['description']),
          _formatAmount(total),
          _formatAmount(received),
          _formatAmount(balance.outstanding),
          _escapeCsv(status),
          _formatAmount(balance.overpayments),
          _formatAmount(balance.net),
        ].join(','),
      );
    }

    return buffer.toString();
  }

  static Future<void> shareCsv(List<Map<String, dynamic>> fees) async {
    if (AppConfig.current.isEvaluation) {
      throw StateError('External sharing disabled');
    }
    final csv = generateCsv(fees);

    final bytes = Uint8List.fromList(utf8.encode('\uFEFF$csv'));

    final date = DateTime.now().toIso8601String().substring(0, 10);

    final fileName = 'VakilDesk_Financial_Report_$date.csv';

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'text/csv')],
        fileNameOverrides: [fileName],
        subject: 'VakilDesk Financial Report',
      ),
    );
  }
}
