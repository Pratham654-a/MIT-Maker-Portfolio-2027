import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class PaymentReceiptService {
  static String formatDate(String value) {
    final date = DateTime.tryParse(value);

    if (date == null) return value;

    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  static String formatAmount(int amount) {
    final absolute = amount.abs();
    final rupees = absolute ~/ 100;
    final paise = absolute % 100;
    final sign = amount < 0 ? '-' : '';

    return '${sign}INR $rupees.${paise.toString().padLeft(2, '0')}';
  }

  static Future<Uint8List> generateReceipt({
    required Map<String, dynamic> fee,
    required Map<String, dynamic> payment,
  }) async {
    final pdf = pw.Document();

    final receiptNumber = 'VD-${payment['id'].toString().padLeft(6, '0')}';

    final totalFee = fee['amount'] as int;
    final paymentAmount = payment['amount'] as int;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (context) => [
          pw.Center(
            child: pw.Text(
              'VakilDesk',
              style: pw.TextStyle(
                fontSize: 30,
                fontWeight: pw.FontWeight.bold,
                color: PdfColor.fromHex('#173B63'),
              ),
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Center(
            child: pw.Text(
              'PAYMENT RECEIPT',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.SizedBox(height: 20),
          pw.Divider(),

          _detailRow('Receipt Number', receiptNumber),
          _detailRow(
            'Payment Date',
            formatDate(payment['paymentDate'].toString()),
          ),

          pw.Divider(),

          _detailRow('Client Name', fee['clientName'].toString()),
          _detailRow('Case Number', fee['caseNumber'].toString()),
          _detailRow('Description', fee['description'].toString()),
          _detailRow('Payment Method', payment['paymentMethod'].toString()),

          pw.SizedBox(height: 20),

          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              border: pw.Border.all(color: PdfColors.grey400),
            ),
            child: pw.Column(
              children: [
                _detailRow('Total Fee', formatAmount(totalFee)),
                pw.Divider(),
                _detailRow(
                  'Payment Received',
                  formatAmount(paymentAmount),
                  bold: true,
                ),
              ],
            ),
          ),

          if ((payment['notes'] ?? '').toString().trim().isNotEmpty) ...[
            pw.SizedBox(height: 20),
            pw.Text('Notes: ${payment['notes']}'),
          ],

          pw.SizedBox(height: 50),

          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Column(
              children: [
                pw.Container(width: 150, height: 1, color: PdfColors.grey700),
                pw.SizedBox(height: 6),
                pw.Text("Advocate's Signature"),
              ],
            ),
          ),

          pw.SizedBox(height: 30),
          pw.Divider(),
          pw.Center(
            child: pw.Text(
              'Generated using VakilDesk',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
            ),
          ),
        ],
      ),
    );

    return pdf.save();
  }

  static pw.Widget _detailRow(String label, String value, {bool bold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 7),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(child: pw.Text(label)),
          pw.SizedBox(width: 16),
          pw.Expanded(
            child: pw.Text(
              value,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
