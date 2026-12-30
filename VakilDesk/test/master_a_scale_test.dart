import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/database_helper.dart';
import 'package:vakildesk/hearing_schedule_service.dart';
import 'package:vakildesk/fee_balance.dart';

import 'diary_migration/test_database.dart';

void main() {
  setUpAll(initializeDiaryTestDatabase);
  test(
    'Synthetic V13 case, hearing and fee reads remain complete at three sizes',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'master_a_scale_',
      );
      final db = await openSyntheticDatabase(directory);
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });
      var seeded = 0;
      for (final size in [100, 500, 1000]) {
        final batch = db.batch();
        for (var i = seeded + 1; i <= size; i++) {
          batch.insert('cases', {
            'id': i,
            'caseNumber': 'SYN/$i/2026',
            'clientName': 'Fixture $i',
            'courtName': 'Synthetic',
            'hearingDate': '21/12/2026',
          });
          batch.insert('fees', {
            'caseId': i,
            'id': i,
            'description': 'Fixture',
            'amount': 12345,
            'createdAt': '2026-12-20',
          });
          batch.insert('payments', {
            'feeId': i,
            'amount': 1234,
            'paymentDate': '2026-12-20',
            'paymentMethod': 'Fixture',
          });
        }
        await batch.commit(noResult: true);
        seeded = size;
        final schedules = <int>[], fees = <int>[];
        for (int pass = 0; pass < 4; pass++) {
          final watch = Stopwatch()..start();
          final data = await HearingScheduleService.read(db);
          final rows = HearingScheduleService.build(
            cases: data.cases,
            diary: data.diary,
            referenceDate: DateTime(2026, 12, 21),
          );
          if (pass > 0) schedules.add(watch.elapsedMicroseconds);
          expect(rows, hasLength(size));
          watch.reset();
          final total = FeeBalance.fromFees(
            await DatabaseHelper.instance.getFees(executor: db),
          );
          if (pass > 0) fees.add(watch.elapsedMicroseconds);
          expect(total.outstanding, 11111 * size);
        }
        schedules.sort();
        fees.sort();
        printOnFailure('Synthetic fixture size $size');
        // Emit only synthetic aggregate measurements in the test report.
        debugPrint(
          'SCALE $size median_us schedule=${schedules[1]} fees=${fees[1]}',
        );
      }
    },
  );
}
