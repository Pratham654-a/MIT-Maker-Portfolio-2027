import '../models/judicial_case_record.dart';

class JudicialCacheEntry {
  final JudicialCaseRecord record;
  final DateTime cachedAt;
  final DateTime expiresAt;

  JudicialCacheEntry({
    required this.record,
    required this.cachedAt,
    required this.expiresAt,
  }) {
    if (!expiresAt.isAfter(cachedAt)) {
      throw ArgumentError('Cache expiry must be after cache creation');
    }
  }

  bool isFreshAt(DateTime referenceTime) {
    return !referenceTime.isBefore(cachedAt) &&
        referenceTime.isBefore(expiresAt);
  }

  Duration ageAt(DateTime referenceTime) {
    final age = referenceTime.difference(cachedAt);

    return age.isNegative ? Duration.zero : age;
  }

  String get externalCaseId => record.externalCaseId;
}
