import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:vakildesk/diary_migration/diary_image_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/diary_migration/diary_migration_screen.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';
import 'package:vakildesk/diary_migration/diary_ocr_provider.dart';
import 'package:vakildesk/settings_service.dart';

class _MemorySettingsService extends SettingsService {
  _MemorySettingsService(this.value)
    : super(databaseProvider: () async => throw StateError('unused'));

  AppSettings value;

  @override
  Future<AppSettings> load() async => value;

  @override
  Future<void> save(AppSettings settings) async {
    value = settings;
  }
}

class _Picker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => XFile('synthetic.png');
}

class _Preview extends DiaryImageService {
  @override
  Future<DiaryImageAsset> stage(
    XFile picked, {
    bool removePickerTemporaryFile = false,
    bool autoCrop = true,
  }) async => DiaryImageAsset(
    workspace: Directory('synthetic'),
    original: File('synthetic.png'),
    processed: File('preview.jpg'),
    fingerprint: 'a' * 64,
    analysis: const DiaryImageAnalysis(
      sharpnessScore: 45,
      lowResolution: false,
      lowContrast: false,
      possiblyBlurry: false,
      unevenLighting: false,
      warnings: [],
      retakeRecommended: false,
      cropAttempted: true,
      cropApplied: true,
      cropLeft: 0.1,
      cropTop: 0.1,
      cropRight: 0.9,
      cropBottom: 0.9,
      originalWidth: 500,
      originalHeight: 500,
      processedWidth: 400,
      processedHeight: 400,
    ),
  );
  @override
  Future<void> cleanup(DiaryImageAsset? asset) async {}
}

void main() {
  testWidgets('gallery crop requires review even with warnings disabled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: DiaryMigrationScreen(
          existingCases: const [],
          existingClients: const [],
          imagePicker: _Picker(),
          imageService: _Preview(),
          ocrProvider: MockDiaryOcrProvider(text: 'Synthetic draft'),
          settingsService: _MemorySettingsService(
            const AppSettings(qualityWarnings: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from gallery'));
    await tester.pumpAndSettle();
    FilledButton ocr() => tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Run offline OCR'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(ocr().onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('confirm-diary-crop')));
    await tester.pumpAndSettle();
    expect(ocr().onPressed, isNotNull);
    await tester.tap(find.text('Run offline OCR'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic draft'), findsOneWidget);
    expect(find.text('Diary import complete'), findsNothing);
  });
  testWidgets(
    'diary loads saved input type and shows handwriting review notice',
    (tester) async {
      final settings = _MemorySettingsService(
        const AppSettings(
          diaryInputMode: 'handwritten',
          diaryScript: 'devanagari',
          autoCrop: false,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: DiaryMigrationScreen(
            existingCases: const <DiaryCaseRecord>[],
            existingClients: const <DiaryClientRecord>[],
            ocrProvider: MockDiaryOcrProvider(),
            settingsService: settings,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('input-mode-handwritten')),
        findsOneWidget,
      );
      expect(find.text('Devanagari (Hindi / Marathi)'), findsOneWidget);
      expect(
        find.textContaining(
          'Handwriting recognition is not reliable on this device',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Nothing is imported without approval'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Use OCR only as a rough draft'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('input-mode-handwritten')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Printed text').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('input-mode-printed')), findsOneWidget);
      expect(
        find.textContaining(
          'Handwriting recognition is not reliable on this device',
        ),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('input-mode-printed')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Handwriting (manual review workflow)').last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('input-mode-handwritten')),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Handwriting recognition is not reliable on this device',
        ),
        findsOneWidget,
      );
    },
  );
}
