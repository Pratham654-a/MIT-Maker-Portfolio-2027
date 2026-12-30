class ApiCreditBudget {
  final int totalUnits;
  final int reserveUnits;

  int _consumedUnits = 0;

  ApiCreditBudget({required this.totalUnits, this.reserveUnits = 0}) {
    if (totalUnits < 0 || reserveUnits < 0 || reserveUnits > totalUnits) {
      throw ArgumentError('Invalid credit budget');
    }
  }

  int get consumedUnits => _consumedUnits;

  int get remainingUnits => totalUnits - _consumedUnits;

  int get availableUnits => remainingUnits - reserveUnits;

  bool canAfford(int costUnits) {
    if (costUnits <= 0) {
      throw ArgumentError('Request cost must be positive');
    }

    return availableUnits >= costUnits;
  }

  bool tryConsume(int costUnits) {
    if (!canAfford(costUnits)) {
      return false;
    }

    _consumedUnits += costUnits;

    return true;
  }
}
