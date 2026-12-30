import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vakildesk/diary_migration/diary_migration_screen.dart';
import 'package:vakildesk/diary_migration/diary_models.dart';
import 'package:vakildesk/diary_migration/diary_ocr_provider.dart';

void main() {
  testWidgets(
    'shows the private OCR review and manual transcription workflow',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DiaryMigrationScreen(
            existingCases: const <DiaryCaseRecord>[],
            existingClients: const <DiaryClientRecord>[],
            ocrProvider: MockDiaryOcrProvider(),
          ),
        ),
      );

      expect(find.text('Diary Migration'), findsOneWidget);
      expect(find.text('Take photo'), findsOneWidget);
      expect(find.text('Choose from gallery'), findsOneWidget);
      expect(find.text('Run offline OCR'), findsOneWidget);
      expect(
        find.text('Recognized text (editable; manual transcription supported)'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Handwriting recognition is not guaranteed'),
        findsOneWidget,
      );
      expect(
        find.textContaining('nothing is imported until you approve it'),
        findsOneWidget,
      );
    },
  );

  testWidgets('camera cancellation leaves the workflow unchanged', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DiaryMigrationScreen(
          existingCases: const <DiaryCaseRecord>[],
          existingClients: const <DiaryClientRecord>[],
          imagePicker: _CancelingImagePicker(),
        ),
      ),
    );

    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();

    expect(find.text('Take photo'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Run offline OCR'), findsOneWidget);
  });
}

class _CancelingImagePicker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => null;
}
