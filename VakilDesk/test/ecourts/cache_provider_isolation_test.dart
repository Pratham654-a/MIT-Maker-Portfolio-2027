import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/ecourts/cache/judicial_case_cache.dart';

void main() {
  group('Memory cache provider isolation', () {
    test('New cache has no provider', () {
      final cache = JudicialCaseCache();

      expect(cache.provider, isNull);
    });

    test('Cache binds to a provider', () {
      final cache = JudicialCaseCache();

      cache.bindProvider('provider-a');

      expect(cache.provider, 'provider-a');
    });

    test('Provider whitespace is normalized', () {
      final cache = JudicialCaseCache();

      cache.bindProvider('  provider-a  ');

      expect(cache.provider, 'provider-a');
    });

    test('Empty provider is rejected', () {
      final cache = JudicialCaseCache();

      expect(() => cache.bindProvider('   '), throwsArgumentError);
    });

    test('Binding the same provider again is allowed', () {
      final cache = JudicialCaseCache();

      cache.bindProvider('provider-a');
      cache.bindProvider('provider-a');

      expect(cache.provider, 'provider-a');
    });

    test('Binding a different provider is rejected', () {
      final cache = JudicialCaseCache();

      cache.bindProvider('provider-a');

      expect(() => cache.bindProvider('provider-b'), throwsStateError);

      expect(cache.provider, 'provider-a');
    });
  });
}
