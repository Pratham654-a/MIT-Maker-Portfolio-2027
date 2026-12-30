import '../cache/judicial_cache_entry.dart';
import '../cache/judicial_case_cache.dart';
import '../cache/persistent_api_credit_repository.dart';
import '../cache/persistent_judicial_case_cache.dart';
import '../cache/persistent_judicial_failure_repository.dart';
import '../models/api_failure.dart';
import '../models/judicial_failure_state.dart';
import '../models/judicial_retrieval_result.dart';
import '../policies/failure_aware_refresh_policy.dart';
import '../policies/hearing_aware_refresh_policy.dart';
import 'api_credit_budget.dart';
import 'judicial_api_client.dart';

class JudicialRetrievalService {
  final JudicialApiClient apiClient;
  final JudicialCaseCache cache;
  final PersistentJudicialCaseCache? persistentCache;
  final PersistentJudicialFailureRepository? failureRepository;
  final ApiCreditBudget? budget;
  final PersistentApiCreditRepository? creditRepository;
  final bool allowEmergencyCredits;
  final int requestCostUnits;
  final Duration maxStaleAge;
  final DateTime Function() clock;

  final HearingAwareRefreshPolicy hearingPolicy;
  final FailureAwareRefreshPolicy failurePolicy;

  final Map<String, JudicialFailureState> _failures = {};

  final Map<String, Future<JudicialRetrievalResult>> _inFlight = {};

  JudicialRetrievalService({
    required this.apiClient,
    required this.cache,
    this.persistentCache,
    PersistentJudicialFailureRepository? failureRepository,
    this.budget,
    this.creditRepository,
    this.allowEmergencyCredits = false,
    bool isSimulated = true,
    this.requestCostUnits = 1,
    this.maxStaleAge = const Duration(days: 7),
    this.hearingPolicy = const HearingAwareRefreshPolicy(),
    this.failurePolicy = const FailureAwareRefreshPolicy(),
    DateTime Function()? clock,
  }) : failureRepository =
           failureRepository ??
           (persistentCache != null && creditRepository != null
               ? PersistentJudicialFailureRepository(
                   databaseProvider: creditRepository.databaseProvider,
                   provider: creditRepository.provider,
                 )
               : null),
       clock = clock ?? DateTime.now {
    if ((budget == null) == (creditRepository == null)) {
      throw ArgumentError('Provide exactly one API credit budget');
    }
    if (isSimulated != (creditRepository?.isSimulated ?? true)) {
      throw ArgumentError('Request mode must match the credit budget');
    }
    if (requestCostUnits <= 0) {
      throw ArgumentError('Request cost must be positive');
    }
    if (maxStaleAge.inMicroseconds <= 0) {
      throw ArgumentError('Maximum stale age must be positive');
    }

    final cacheProvider = persistentCache?.provider;
    final failureProvider = this.failureRepository?.provider;
    final providers = {
      ?cacheProvider,
      ?failureProvider,
      ?creditRepository?.provider,
    };
    if (providers.length > 1) {
      throw ArgumentError('Judicial repository providers must match');
    }
    cache.bindProvider(providers.firstOrNull ?? 'local-simulation');
  }

  JudicialFailureState? getFailureState(String externalCaseId) {
    return _failures[externalCaseId.trim()];
  }

  Future<JudicialRetrievalResult> retrieveCase({
    required String externalCaseId,
  }) async {
    final id = externalCaseId.trim();

    if (id.isEmpty) {
      return const JudicialRetrievalResult(
        status: JudicialRetrievalStatus.blocked,
        message: 'External case ID is required',
        failure: ApiFailure(
          type: ApiFailureType.invalidRequest,
          message: 'Empty case identifier',
        ),
      );
    }

    final existing = _inFlight[id];

    if (existing != null) {
      return existing;
    }

    final request = _retrieve(id);

    _inFlight[id] = request;

    try {
      return await request;
    } finally {
      _inFlight.remove(id);
    }
  }

  bool _isUsableCache(JudicialCacheEntry entry, DateTime now) {
    if (now.isBefore(entry.cachedAt)) {
      return false;
    }

    return now.difference(entry.cachedAt) <= maxStaleAge;
  }

  bool _isFresh(JudicialCacheEntry entry, DateTime now) {
    if (!_isUsableCache(entry, now)) {
      return false;
    }

    final decision = hearingPolicy.evaluate(entry.record, referenceDate: now);

    final adaptiveExpiry = entry.cachedAt.add(decision.ttl);

    return entry.isFreshAt(now) && now.isBefore(adaptiveExpiry);
  }

  JudicialCacheEntry? _usableEntry(JudicialCacheEntry? entry, DateTime now) {
    if (entry != null && !_isUsableCache(entry, now)) {
      cache.invalidateIfCurrent(entry);
      return null;
    }
    return entry;
  }

  Future<JudicialRetrievalResult> _retrieve(String id) async {
    var now = clock();
    var cached = _usableEntry(cache.get(id), now);

    // L1: Check the in-memory cache.
    if (cached != null && _isFresh(cached, now)) {
      return JudicialRetrievalResult(
        status: JudicialRetrievalStatus.freshCache,
        record: cached.record,
        message: 'Fresh in-memory judicial data',
      );
    }

    // L2: Check the persistent SQLite cache.
    final persistent = persistentCache;

    if (persistent != null) {
      JudicialCacheEntry? stored;

      try {
        stored = await persistent.get(id);
      } catch (_) {
        cached = _usableEntry(cache.get(id), clock());

        return JudicialRetrievalResult(
          status: cached != null
              ? JudicialRetrievalStatus.staleCache
              : JudicialRetrievalStatus.blocked,
          record: cached?.record,
          message: 'Persistent cache unavailable. Refresh blocked.',
        );
      }

      now = clock();
      cached = _usableEntry(cache.get(id), now);
      if (stored != null &&
          _isUsableCache(stored, now) &&
          (cached == null || stored.cachedAt.isAfter(cached.cachedAt))) {
        cached = stored;
        cache.put(stored);
      }

      if (cached != null && _isFresh(cached, now)) {
        return JudicialRetrievalResult(
          status: JudicialRetrievalStatus.freshCache,
          record: cached.record,
          message: identical(cached, stored)
              ? 'Fresh persistent judicial data'
              : 'Fresh in-memory judicial data',
        );
      }
    }
    now = clock();

    cached = _usableEntry(cached, now);

    final repository = failureRepository;
    JudicialFailureAttempt? attempt;
    var failureState = _failures[id];
    if (repository != null) {
      try {
        final gate = await repository.beginAttempt(
          id,
          clock: clock,
          canSpend: () => budget?.canAfford(requestCostUnits) ?? true,
        );
        attempt = gate.attempt;
        failureState = gate.state;
        if (failureState == null) {
          _failures.remove(id);
        } else {
          _failures[id] = failureState;
        }
        now = clock();
        cached = _usableEntry(cache.get(id), now);
        if (failureState != null &&
            (gate.restricted || !failureState.canRetryAt(now))) {
          if (attempt != null) await repository.cancelAttempt(attempt);
          return _restricted(
            _usableEntry(cache.get(id), clock()),
            failureState,
          );
        }
        if (attempt == null) return _budgetBlocked(cached);
      } catch (_) {
        return _failureStorageBlocked(id);
      }
    } else if (failureState != null && !failureState.canRetryAt(now)) {
      return _restricted(cached, failureState);
    }

    final credits = creditRepository;
    int? requestId;
    var accountingFailed = false;
    var cacheCheckFailed = false;
    JudicialCacheEntry? freshAfterReservation;
    var authorized = false;
    if (credits == null) {
      authorized = budget!.tryConsume(requestCostUnits);
    } else {
      try {
        requestId = await credits.reserve(
          externalCaseId: id,
          requestType: 'fetchCase',
          costUnits: requestCostUnits,
          now: clock(),
          allowEmergency: allowEmergencyCredits,
        );
        if (requestId != null) {
          // Another instance may have cached a response after the initial read.
          if (persistent != null) {
            try {
              final stored = await persistent.get(id);
              if (stored != null && _isFresh(stored, clock())) {
                freshAfterReservation = stored;
              }
            } catch (_) {
              cacheCheckFailed = true;
            }
          }
          if (freshAfterReservation != null || cacheCheckFailed) {
            await credits.cancel(requestId, now: clock());
          } else {
            await credits.markDispatched(requestId);
            authorized = true;
          }
        }
      } catch (_) {
        accountingFailed = true;
      }
    }
    if (!authorized) {
      if (attempt != null) {
        try {
          await repository!.cancelAttempt(attempt);
          cached = _usableEntry(cache.get(id), clock());
        } catch (_) {
          return _failureStorageBlocked(id);
        }
      }
      if (!accountingFailed && freshAfterReservation != null) {
        cache.put(freshAfterReservation);
        return JudicialRetrievalResult(
          status: JudicialRetrievalStatus.freshCache,
          record: freshAfterReservation.record,
          message: 'Fresh persistent judicial data',
        );
      }
      if (!accountingFailed && cacheCheckFailed) {
        return JudicialRetrievalResult(
          status: cached == null
              ? JudicialRetrievalStatus.blocked
              : JudicialRetrievalStatus.staleCache,
          record: cached?.record,
          message: 'Persistent cache unavailable. Refresh blocked.',
        );
      }
      return accountingFailed
          ? _creditStorageBlocked(id)
          : _budgetBlocked(cached);
    }

    try {
      final record = await apiClient.fetchCase(externalCaseId: id);

      if (record.externalCaseId.trim() != id) {
        throw const ApiFailure(
          type: ApiFailureType.invalidResponse,
          message: 'Returned case identifier mismatch',
        );
      }

      final fetchedAt = clock();

      final decision = hearingPolicy.evaluate(record, referenceDate: fetchedAt);

      final entry = JudicialCacheEntry(
        record: record,
        cachedAt: fetchedAt,
        expiresAt: fetchedAt.add(decision.ttl),
      );

      if (requestId != null && !await _completeCredit(requestId)) {
        return _creditStorageBlocked(id, apiRequestAttempted: true);
      }
      if (attempt != null && requestId == null) {
        try {
          await repository!.completeSuccess(attempt);
        } catch (_) {
          return _failureStorageBlocked(id, apiRequestAttempted: true);
        }
      }
      _failures.remove(id);
      if (attempt != null && !_isUsableCache(entry, clock())) {
        if (requestId != null) {
          try {
            await repository!.completeSuccess(attempt);
          } catch (_) {
            return _failureStorageBlocked(id, apiRequestAttempted: true);
          }
        }
        return _expiredResponse(id);
      }
      cache.put(entry);

      var persistenceFailed = false;

      if (persistentCache != null) {
        try {
          await persistentCache!.put(entry);
        } catch (_) {
          persistenceFailed = true;
        }
      }

      if (requestId != null && attempt != null) {
        try {
          await repository!.completeSuccess(attempt);
        } catch (_) {
          return _failureStorageBlocked(id, apiRequestAttempted: true);
        }
      }

      if (attempt != null && _usableEntry(entry, clock()) == null) {
        return _expiredResponse(id);
      }
      return JudicialRetrievalResult(
        status: JudicialRetrievalStatus.apiSuccess,
        record: record,
        apiRequestAttempted: true,
        message: persistenceFailed
            ? 'Judicial data retrieved, but disk caching failed. '
                  'Human verification required.'
            : 'Judicial data retrieved. Human verification required.',
      );
    } on ApiFailure catch (failure) {
      return _handleFailure(id, cached, failure, attempt, requestId);
    } catch (_) {
      return _handleFailure(
        id,
        cached,
        const ApiFailure(
          type: ApiFailureType.unknown,
          message: 'Unexpected retrieval failure',
        ),
        attempt,
        requestId,
      );
    }
  }

  JudicialRetrievalResult _restricted(
    JudicialCacheEntry? cached,
    JudicialFailureState state,
  ) {
    return JudicialRetrievalResult(
      status: cached != null
          ? JudicialRetrievalStatus.staleCache
          : state.requiresIntervention
          ? JudicialRetrievalStatus.blocked
          : JudicialRetrievalStatus.retryDeferred,
      record: cached?.record,
      failure: state.lastFailure,
      nextRetryAt: state.decision.nextRetryAt,
      message: cached != null
          ? 'Outdated cached data. Refresh blocked or deferred.'
          : state.decision.reason,
    );
  }

  JudicialRetrievalResult _budgetBlocked(JudicialCacheEntry? cached) {
    return JudicialRetrievalResult(
      status: cached != null
          ? JudicialRetrievalStatus.staleCache
          : JudicialRetrievalStatus.blocked,
      record: cached?.record,
      failure: const ApiFailure(
        type: ApiFailureType.budgetExceeded,
        message: 'Insufficient available budget',
      ),
      message: cached != null
          ? 'Outdated cached data. Budget limit reached.'
          : 'API budget limit reached',
    );
  }

  JudicialRetrievalResult _failureStorageBlocked(
    String id, {
    bool apiRequestAttempted = false,
    ApiFailure? failure,
  }) {
    final cached = _usableEntry(cache.get(id), clock());
    return JudicialRetrievalResult(
      status: cached == null
          ? JudicialRetrievalStatus.blocked
          : JudicialRetrievalStatus.staleCache,
      record: cached?.record,
      apiRequestAttempted: apiRequestAttempted,
      failure: failure,
      message: 'Persistent failure state unavailable. Refresh blocked.',
    );
  }

  JudicialRetrievalResult _creditStorageBlocked(
    String id, {
    bool apiRequestAttempted = false,
  }) {
    final cached = _usableEntry(cache.get(id), clock());
    return JudicialRetrievalResult(
      status: cached == null
          ? JudicialRetrievalStatus.blocked
          : JudicialRetrievalStatus.staleCache,
      record: cached?.record,
      apiRequestAttempted: apiRequestAttempted,
      message: 'Persistent API credit accounting unavailable. Refresh blocked.',
    );
  }

  Future<bool> _completeCredit(int id, [ApiFailure? failure]) async {
    try {
      return await creditRepository!.complete(
        id,
        now: clock(),
        failureType: failure?.type.name,
      );
    } catch (_) {
      return false;
    }
  }

  JudicialRetrievalResult _expiredResponse(String id) {
    final cached = _usableEntry(cache.get(id), clock());
    return JudicialRetrievalResult(
      status: cached == null
          ? JudicialRetrievalStatus.failed
          : JudicialRetrievalStatus.staleCache,
      record: cached?.record,
      apiRequestAttempted: true,
      message: 'Retrieved data fell outside the eligible cache age window.',
    );
  }

  Future<JudicialRetrievalResult> _handleFailure(
    String id,
    JudicialCacheEntry? cached,
    ApiFailure failure,
    JudicialFailureAttempt? attempt,
    int? requestId,
  ) async {
    if (requestId != null && !await _completeCredit(requestId, failure)) {
      return _creditStorageBlocked(id, apiRequestAttempted: true);
    }
    final failedAt = clock();
    final JudicialFailureState state;
    if (attempt != null) {
      try {
        state = await failureRepository!.recordFailure(
          attempt,
          failure: failure,
          failedAt: failedAt,
          policy: failurePolicy,
        );
      } catch (_) {
        return _failureStorageBlocked(
          id,
          apiRequestAttempted: true,
          failure: failure,
        );
      }
    } else {
      final count = (_failures[id]?.consecutiveFailures ?? 0) + 1;
      state = JudicialFailureState(
        consecutiveFailures: count,
        lastFailure: failure,
        lastFailedAt: failedAt,
        decision: failurePolicy.evaluate(
          failure: failure,
          consecutiveFailures: count,
          failedAt: failedAt,
        ),
      );
    }
    _failures[id] = state;
    cached = _usableEntry(cached, clock());

    return JudicialRetrievalResult(
      status: cached != null
          ? JudicialRetrievalStatus.staleCache
          : JudicialRetrievalStatus.failed,
      record: cached?.record,
      failure: failure,
      nextRetryAt: state.decision.nextRetryAt,
      apiRequestAttempted: true,
      message: cached != null
          ? 'Refresh failed. Outdated cached data returned.'
          : 'Judicial data retrieval failed',
    );
  }
}
