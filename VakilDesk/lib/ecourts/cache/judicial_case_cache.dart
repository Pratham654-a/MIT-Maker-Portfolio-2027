import 'judicial_cache_entry.dart';

class JudicialCaseCache {
  final Map<String, JudicialCacheEntry> _entries = {};

  final int maxEntries;
  String? _provider;

  String? get provider => _provider;

  void bindProvider(String provider) {
    final normalized = provider.trim();

    if (normalized.isEmpty) {
      throw ArgumentError('Provider name is required');
    }

    if (_provider != null && _provider != normalized) {
      throw StateError('Memory cache is already bound to another provider');
    }

    if (_provider == null && _entries.isNotEmpty) {
      throw StateError('Cannot bind a populated unscoped cache');
    }

    _provider = normalized;
  }

  JudicialCaseCache({this.maxEntries = 500}) {
    if (maxEntries <= 0) {
      throw ArgumentError('Cache capacity must be positive');
    }
  }

  int get size => _entries.length;

  void put(JudicialCacheEntry entry) {
    final key = entry.externalCaseId.trim();

    _entries.remove(key);

    while (_entries.length >= maxEntries) {
      _entries.remove(_entries.keys.first);
    }

    _entries[key] = entry;
  }

  JudicialCacheEntry? get(String externalCaseId) {
    final key = externalCaseId.trim();

    final entry = _entries.remove(key);

    if (entry != null) {
      _entries[key] = entry;
    }

    return entry;
  }

  bool contains(String externalCaseId) {
    return _entries.containsKey(externalCaseId.trim());
  }

  void invalidate(String externalCaseId) {
    _entries.remove(externalCaseId.trim());
  }

  void invalidateIfCurrent(JudicialCacheEntry entry) {
    final key = entry.externalCaseId.trim();
    if (identical(_entries[key], entry)) {
      _entries.remove(key);
    }
  }

  void clear() {
    _entries.clear();
  }
}
