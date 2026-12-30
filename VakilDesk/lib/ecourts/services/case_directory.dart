import '../models/api_failure.dart';
import '../models/judicial_case_record.dart';
import 'judicial_api_client.dart';

String canonical(String s) =>
    s.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();

// For comparison only. Preserve the stored representation and all identity gates.
String localCaseNumber(Map<String, Object?> row) {
  final raw = row['caseNumber']?.toString() ?? '';
  final year = row['caseYear'];
  final q = CaseQuery.parse(raw);
  if (q == null || q.year != null || year is! int || year < 1000 || year > 9999) {
    return raw;
  }
  return '${raw.trim()}/$year';
}

class CaseQuery {
  final String original;
  final String? type;
  final int number;
  final int? year;
  const CaseQuery._(this.original, this.type, this.number, this.year);

  static CaseQuery? parse(String raw) {
    if (raw.length > 80) return null;
    final m = RegExp(r'^([A-Z]{1,12}\s+)?(\d{1,9})(?:\s*/\s*(\d{4}))?$')
        .firstMatch(canonical(raw));
    if (m == null) return null;
    final n = int.parse(m[2]!);
    final year = int.tryParse(m[3] ?? '');
    if (n == 0 || (year != null && year < 1000)) return null;
    return CaseQuery._(raw, m[1]?.trim(), n, year);
  }
}

enum MatchState { verified, strong, ambiguous, insufficient, conflicting, none }

enum Lookup {
  found,
  noMatch,
  ambiguous,
  invalid,
  incomplete,
  unavailable,
  network,
  limited,
  exhausted,
  stale,
  conflicting,
}

enum Capability { numberSearch, snapshot }

class RegistryCase {
  final String id, number, court, jurisdiction, type, party;
  final int day;
  const RegistryCase(
    this.id,
    this.number,
    this.court,
    this.jurisdiction,
    this.type,
    this.party,
    this.day,
  );
  CaseQuery get key => CaseQuery.parse(number)!;
  bool get complete =>
      id.trim().isNotEmpty &&
      court.trim().isNotEmpty &&
      CaseQuery.parse(number)?.year != null &&
      day >= 1 &&
      day <= 31;
  bool sameAs(RegistryCase other) =>
      id == other.id &&
      number == other.number &&
      court == other.court &&
      jurisdiction == other.jurisdiction &&
      type == other.type &&
      party == other.party &&
      day == other.day;

  MatchState compare(Map<String, Object?> local, {String? linked}) {
    final q = CaseQuery.parse(localCaseNumber(local));
    final place = canonical(local['courtName']?.toString() ?? '');
    final name = canonical(local['clientName']?.toString() ?? '');
    if (linked != null && linked != id) return MatchState.conflicting;
    if (!complete ||
        q == null ||
        q.year == null ||
        place.isEmpty ||
        name.isEmpty ||
        party.isEmpty) {
      return MatchState.insufficient;
    }
    for (final entry in {
      'caseType': type,
      'caseYear': key.year.toString(),
      'jurisdiction': jurisdiction,
    }.entries) {
      final supplied = canonical(local[entry.key]?.toString() ?? '');
      if (supplied.isNotEmpty && supplied != canonical(entry.value)) {
        return MatchState.conflicting;
      }
    }
    if (q.number != key.number ||
        q.year != key.year ||
        (q.type != null && q.type != canonical(type)) ||
        place != canonical(court) ||
        name != canonical(party)) {
      return MatchState.conflicting;
    }
    return linked == id ? MatchState.verified : MatchState.strong;
  }
}

const demoA = RegistryCase(
  'TEST-CASE-104-2026',
  '104/2026',
  'Dhule District Court (Test)',
  'Dhule',
  'RCC',
  'Aarav Test',
  30,
);
const demoB = RegistryCase(
  'TEST-CASE-205-2026',
  '205/2026',
  'Synthetic Civil Court',
  'Dhule',
  'CIV',
  'Meera Demo',
  30,
);
const syntheticRegister = [
  demoA,
  demoB,
  RegistryCase(
    'TEST-OTHER-104',
    '104/2026',
    'Sample Civil Court',
    'Pune',
    'CIV',
    'Example Party',
    29,
  ),
  RegistryCase(
    'TEST-OLD-104',
    '104/2025',
    'Dhule District Court (Test)',
    'Dhule',
    'RCC',
    'Example Party',
    22,
  ),
];

class Matches {
  final Lookup outcome;
  final List<RegistryCase> candidates;
  final String explanation;
  const Matches(this.outcome, this.explanation, [this.candidates = const []]);
  MatchState get identity => switch (outcome) {
    Lookup.ambiguous => MatchState.ambiguous,
    Lookup.conflicting => MatchState.conflicting,
    Lookup.found => MatchState.strong,
    Lookup.noMatch => MatchState.none,
    _ => MatchState.insufficient,
  };
}

abstract interface class CaseDirectory implements JudicialApiClient {
  String get provider;
  Set<Capability> get capabilities;
  Matches search(
    String input, {
    String jurisdiction = '',
    String court = '',
    String? preferredId,
  });
}

class SyntheticDirectory implements CaseDirectory {
  static const name = 'Synthetic case register';
  @override
  String get provider => name;
  @override
  Set<Capability> get capabilities => const {
    Capability.numberSearch,
    Capability.snapshot,
  };
  final List<RegistryCase> records;
  final DateTime Function() clock;
  final Lookup? fault;

  SyntheticDirectory({
    this.records = syntheticRegister,
    DateTime Function()? clock,
    this.fault,
  }) : clock = clock ?? DateTime.now;

  @override
  Matches search(
    String input, {
    String jurisdiction = '',
    String court = '',
    String? preferredId,
  }) {
    final q = CaseQuery.parse(input);
    if (q == null) {
      return const Matches(
        Lookup.invalid,
        'Enter a positive case number, optionally with type and four-digit year.',
      );
    }
    if (fault != null && fault != Lookup.found) {
      return Matches(
        fault!,
        'Simulated ${fault!.name} response. No linking available.',
      );
    }
    final unique = <String, RegistryCase>{};
    for (final c in records) {
      if (!c.complete) {
        return const Matches(
          Lookup.incomplete,
          'Incomplete source identity. Linking blocked.',
        );
      }
      if (unique.containsKey(c.id) && !c.sameAs(unique[c.id]!)) {
        return const Matches(
          Lookup.conflicting,
          'One identifier has competing source records. Review required.',
        );
      }
      unique[c.id] = c;
    }
    final rows = unique.values
        .where(
          (c) =>
              q.number == c.key.number &&
              (q.year == null || q.year == c.key.year) &&
              (q.type == null || q.type == canonical(c.type)) &&
              (court.trim().isEmpty ||
                  canonical(court) == canonical(c.court)) &&
              (jurisdiction.trim().isEmpty ||
                  canonical(jurisdiction) == canonical(c.jurisdiction)),
        )
        .toList();
    int rank(RegistryCase c) => c.id == preferredId ? 0 : 1;
    rows.sort((a, b) {
      final preference = rank(a).compareTo(rank(b));
      if (preference != 0) return preference;
      final year = b.key.year!.compareTo(a.key.year!);
      return year != 0 ? year : a.id.compareTo(b.id);
    });
    if (rows.isEmpty) {
      return const Matches(
        Lookup.noMatch,
        'No synthetic record matched these details.',
      );
    }
    final prompt = rows.map((c) => c.key.year).toSet().length > 1
        ? 'year'
        : rows.map((c) => c.court).toSet().length > 1
        ? 'court'
        : 'case type or source ID';
    return Matches(
      rows.length == 1 ? Lookup.found : Lookup.ambiguous,
      rows.length == 1
          ? 'Supplied fields match. Inspect the court and party before linking.'
          : 'Several records match. Check the $prompt. No automatic link.',
      rows,
    );
  }

  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    final matches = records.where((c) => c.id == externalCaseId).toList();
    final failure = switch (fault) {
      Lookup.network => ApiFailureType.network,
      Lookup.limited => ApiFailureType.rateLimited,
      Lookup.exhausted => ApiFailureType.budgetExceeded,
      Lookup.unavailable => ApiFailureType.serverError,
      Lookup.noMatch => ApiFailureType.notFound,
      Lookup.invalid => ApiFailureType.invalidRequest,
      Lookup.conflicting ||
      Lookup.ambiguous ||
      Lookup.incomplete => ApiFailureType.invalidResponse,
      _ => null,
    };
    if (failure != null || matches.isEmpty) {
      throw ApiFailure(
        type: failure ?? ApiFailureType.notFound,
        message: 'Synthetic source unavailable',
        retryAfter: failure == ApiFailureType.rateLimited
            ? const Duration(minutes: 2)
            : null,
      );
    }
    final c = matches.first;
    if (!c.complete || !matches.every(c.sameAs)) {
      throw const ApiFailure(
        type: ApiFailureType.invalidResponse,
        message: 'Conflicting synthetic identity',
      );
    }
    final now = clock().toUtc();
    final at = fault == Lookup.stale
        ? now.subtract(const Duration(days: 10))
        : now;
    return JudicialCaseRecord(
      externalCaseId: c.id,
      caseNumber: c.number,
      courtName: c.court,
      sourceName: name,
      sourceUpdatedAt: at,
      fetchedAt: at,
      caseStatus: 'Pending',
      courtroom: c.id == demoA.id ? 'Test room 2' : null,
      hearingPurpose: c.id == demoA.id ? 'Synthetic review' : null,
      nextHearingDate: DateTime(2026, 12, c.day),
    );
  }
}

// No live transport or credential lookup is provided by this build.
abstract interface class CredentialHandle {
  bool get configured;
}

abstract interface class ProviderMapping {
  JudicialCaseRecord normalize(Map<String, Object?> response);
  ApiFailure translate(int statusCode);
}

// Only the internal normalized fixture format is known. No vendor wire schema.
class SyntheticContract implements ProviderMapping {
  const SyntheticContract();
  @override
  JudicialCaseRecord normalize(Map<String, Object?> response) {
    if (response['sourceName'] != SyntheticDirectory.name) {
      throw const ApiFailure(
        type: ApiFailureType.invalidResponse,
        message: 'Unexpected simulation source',
      );
    }
    try {
      final record = JudicialCaseRecord.fromJson(response);
      if (record.sourceUpdatedAt?.isAfter(record.fetchedAt) ?? false) {
        throw const FormatException();
      }
      return record;
    } on FormatException {
      throw const ApiFailure(
        type: ApiFailureType.invalidResponse,
        message: 'Invalid normalized fixture',
      );
    }
  }

  @override
  ApiFailure translate(int statusCode) => ApiFailure(
    type: switch (statusCode) {
      401 => ApiFailureType.unauthorized,
      403 => ApiFailureType.forbidden,
      404 => ApiFailureType.notFound,
      429 => ApiFailureType.rateLimited,
      >= 500 && < 600 => ApiFailureType.serverError,
      _ => ApiFailureType.invalidResponse,
    },
    statusCode: statusCode,
    message: 'Simulated contract error',
    retryAfter: statusCode == 429 ? const Duration(minutes: 2) : null,
  );
}

class ECourtsBoundary implements JudicialApiClient {
  // Integration seams only. Never resolve credentials or construct a network client.
  final CredentialHandle? credentials;
  final ProviderMapping? mapping;
  const ECourtsBoundary({this.credentials, this.mapping});
  bool get enabled => false;
  @override
  Future<JudicialCaseRecord> fetchCase({required String externalCaseId}) async {
    throw const ApiFailure(
      type: ApiFailureType.forbidden,
      message: 'Live provider disabled',
    );
  }
}
