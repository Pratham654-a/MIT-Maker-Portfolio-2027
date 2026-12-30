/// Amounts in integer paise. Only the signed net may offset a credit.
class FeeBalance {
  const FeeBalance(
    this.billed,
    this.received,
    this.outstanding,
    this.overpayments,
  );

  factory FeeBalance.forFee(int billed, int received) {
    final net = billed - received;
    return FeeBalance(billed, received, net > 0 ? net : 0, net < 0 ? -net : 0);
  }

  factory FeeBalance.fromFees(Iterable<Map<String, dynamic>> fees) {
    var total = const FeeBalance(0, 0, 0, 0);
    for (final fee in fees) {
      final item = FeeBalance.forFee(
        fee['amount'] as int,
        fee['paidAmount'] as int? ?? 0,
      );
      total = FeeBalance(
        total.billed + item.billed,
        total.received + item.received,
        total.outstanding + item.outstanding,
        total.overpayments + item.overpayments,
      );
    }
    return total;
  }

  /// Parse a rupee amount without conversion through floating point.
  static int? parseRupees(String input) {
    final text = input.trim();
    if (!RegExp(r'^\d{1,9}(?:\.\d{1,2})?$').hasMatch(text)) return null;
    final parts = text.split('.');
    final value =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
    return value > 0 ? value : null;
  }

  static void validatePaise(Object? amount) {
    if (amount is! int || amount <= 0 || amount > 99999999999) {
      throw ArgumentError(
        'Enter a positive amount within the supported range.',
      );
    }
  }

  final int billed;
  final int received;
  final int outstanding;
  final int overpayments;
  int get net => billed - received;

  static String decimal(int amount) {
    final digits = amount.abs().toString().padLeft(3, '0');
    final split = digits.length - 2;
    return "${amount < 0 ? '-' : ''}${digits.substring(0, split)}.${digits.substring(split)}";
  }

  static String currency(int amount) => '\u20B9${decimal(amount)}';

  // paymentTotals must contain at most one row per fee.
  static const sqlTotals = '''
    COALESCE(SUM(fees.amount), 0) AS totalFees,
    COALESCE(SUM(paymentTotals.paidAmount), 0) AS totalReceived,
    COALESCE(SUM(MAX(fees.amount - COALESCE(paymentTotals.paidAmount, 0), 0)), 0) AS totalOutstanding,
    COALESCE(SUM(MAX(COALESCE(paymentTotals.paidAmount, 0) - fees.amount, 0)), 0) AS totalOverpayments,
    COALESCE(SUM(fees.amount - COALESCE(paymentTotals.paidAmount, 0)), 0) AS netBalance
  ''';
}
