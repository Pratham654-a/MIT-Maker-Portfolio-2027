import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vakildesk/diary_migration/diary_ocr_provider.dart';

void main() {
  final image = File('synthetic-diary.jpg');

  test(
    'mock OCR returns scripted text without invoking a cloud service',
    () async {
      final provider = MockDiaryOcrProvider(text: 'Case No: 17/2024');

      expect(
        await provider.recognize(image, script: DiaryOcrScript.latin),
        'Case No: 17/2024',
      );
    },
  );

  test('mock OCR failures propagate to the manual transcription fallback', () {
    final provider = MockDiaryOcrProvider(
      error: StateError('synthetic OCR failure'),
    );

    expect(
      () => provider.recognize(image, script: DiaryOcrScript.devanagari),
      throwsA(isA<StateError>()),
    );
  });
}
