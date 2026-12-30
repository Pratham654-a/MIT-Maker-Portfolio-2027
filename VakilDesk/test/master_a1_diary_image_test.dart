import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:vakildesk/diary_migration/diary_image_service.dart';

Uint8List _grayscale(int width, int height, int Function(int x, int y) shade) {
  final image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final value = shade(x, y);
      image.setPixelRgb(x, y, value, value, value);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _croppablePage() => _grayscale(600, 600, (x, y) {
  final onPage = x >= 100 && x < 500 && y >= 100 && y < 500;
  if (!onPage) return 60;
  if (x >= 150 && x < 450 && y % 24 >= 8 && y % 24 < 14) return 20;
  return 220;
});

Uint8List _textPage() => _grayscale(600, 400, (x, y) {
  if (x >= 40 && x < 560 && y >= 30 && y < 370 && y % 22 < 7) return 15;
  return 235;
});

void main() {
  test(
    'reprocessing refuses altered original and keeps last good preview',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'synthetic_reprocess_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = await File('${directory.path}/source.png')
          .writeAsBytes(_textPage());
      final service = DiaryImageService(
        temporaryDirectoryProvider: () async => directory,
      );
      final asset = await service.stage(XFile(file.path));
      addTearDown(() => service.cleanup(asset));
      final preview = await asset.processed.readAsBytes();
      await asset.original.writeAsBytes(_croppablePage());
      await expectLater(
        service.reprocess(asset, quarterTurns: 3, applyAutoCrop: true),
        throwsFormatException,
      );
      expect(await asset.processed.readAsBytes(), preview);
      expect(
        sha256.convert(await file.readAsBytes()).toString(),
        asset.fingerprint,
      );
    },
  );
  test('low resolution images carry a warning and retake advice', () async {
    final bytes = _grayscale(120, 120, (x, y) => 255);
    final analysis = await DiaryImageService.analyzeBytes(bytes);
    expect(analysis.originalWidth, 120);
    expect(analysis.originalHeight, 120);
    expect(analysis.lowResolution, isTrue);
    expect(
      analysis.warnings.any((text) => text.contains('Low resolution')),
      isTrue,
    );
    expect(analysis.retakeRecommended, isTrue);
    expect(analysis.possiblyBlurry, isFalse);
  });

  test('uniform images report low contrast and possible blur', () async {
    final bytes = _grayscale(600, 600, (x, y) => 140);
    final analysis = await DiaryImageService.analyzeBytes(
      bytes,
      applyAutoCrop: false,
    );
    expect(analysis.lowResolution, isFalse);
    expect(analysis.lowContrast, isTrue);
    expect(analysis.possiblyBlurry, isTrue);
    expect(analysis.sharpnessScore, lessThan(18));
    expect(analysis.cropAttempted, isFalse);
    expect(analysis.cropApplied, isFalse);
    expect(analysis.retakeRecommended, isTrue);
    expect(analysis.warnings, hasLength(greaterThanOrEqualTo(2)));
    expect(analysis.primaryWarning, contains('blurry'));
    expect(analysis.qualityLabel, contains('quality warning'));
  });

  test('uneven lighting is detected without claiming OCR certainty', () async {
    final bytes = _grayscale(600, 600, (x, y) => x < 300 ? 245 : 25);
    final analysis = await DiaryImageService.analyzeBytes(
      bytes,
      applyAutoCrop: false,
    );
    expect(analysis.unevenLighting, isTrue);
    expect(analysis.lowContrast, isFalse);
    expect(analysis.lowResolution, isFalse);
    expect(analysis.possiblyBlurry, isFalse);
    expect(analysis.retakeRecommended, isFalse);
    expect(
      analysis.warnings.any((text) => text.contains('Uneven lighting')),
      isTrue,
    );
  });

  test('conservative crop preview can be applied or skipped', () async {
    final bytes = _croppablePage();
    final preview = await DiaryImageService.analyzeBytes(
      bytes,
      applyAutoCrop: false,
    );
    expect(preview.cropAttempted, isTrue);
    expect(preview.cropApplied, isFalse);
    expect(preview.cropRemovesArea, isFalse);
    expect(preview.cropLeft, 0);
    expect(preview.cropTop, 0);
    expect(preview.cropRight, 1);
    expect(preview.cropBottom, 1);
    expect(preview.originalWidth, 600);
    expect(preview.processedWidth, 600);
    expect(preview.processedHeight, 600);
    expect(
      preview.warnings.any((text) => text.contains('Page boundary detected')),
      isTrue,
    );

    final applied = await DiaryImageService.analyzeBytes(
      bytes,
      applyAutoCrop: true,
    );
    expect(applied.cropAttempted, isTrue);
    expect(applied.cropApplied, isTrue);
    expect(applied.cropRemovesArea, isTrue);
    expect(applied.cropLeft, greaterThan(0));
    expect(applied.cropTop, greaterThan(0));
    expect(applied.cropRight, lessThan(1));
    expect(applied.cropBottom, lessThan(1));
    expect(applied.originalWidth, 600);
    expect(applied.processedWidth, lessThan(600));
    expect(applied.processedHeight, lessThan(600));
    expect(applied.processedWidth, greaterThan(300));
    expect(applied.processedHeight, greaterThan(300));
  });

  test(
    'quarter-turn rotation swaps oriented dimensions and leaves input intact',
    () async {
      final original = _textPage();
      final copy = Uint8List.fromList(original);
      final straight = await DiaryImageService.analyzeBytes(
        original,
        applyAutoCrop: false,
      );
      expect(straight.originalWidth, 600);
      expect(straight.originalHeight, 400);

      final rotated = await DiaryImageService.analyzeBytes(
        original,
        quarterTurns: 1,
        applyAutoCrop: false,
      );
      expect(rotated.originalWidth, 400);
      expect(rotated.originalHeight, 600);
      expect(rotated.processedWidth, 400);
      expect(rotated.processedHeight, 600);
      expect(original, copy);

      final wrapped = await DiaryImageService.analyzeBytes(
        original,
        quarterTurns: 4,
        applyAutoCrop: false,
      );
      expect(wrapped.originalWidth, 600);
      expect(wrapped.originalHeight, 400);

      final processed = await DiaryImageService.preprocessBytes(
        original,
        quarterTurns: 3,
        applyAutoCrop: false,
      );
      final decoded = img.decodeImage(processed);
      expect(decoded, isNotNull);
      expect(decoded!.width, 400);
      expect(decoded.height, 600);
      expect(original, copy);
    },
  );

  test(
    'reprocessing updates only the processed copy and keeps fingerprint',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'master_a1_diary_',
      );
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final original = _textPage();
      final file = File('${directory.path}/synthetic-source.png');
      await file.writeAsBytes(original);
      final service = DiaryImageService(
        temporaryDirectoryProvider: () async => directory,
      );
      final asset = await service.stage(XFile(file.path));
      addTearDown(() => service.cleanup(asset));
      final fingerprint = sha256.convert(original).toString();
      expect(asset.fingerprint, fingerprint);
      expect(await asset.original.readAsBytes(), original);

      final analysis = await service.reprocess(
        asset,
        quarterTurns: 1,
        applyAutoCrop: false,
      );
      expect(analysis.originalWidth, 400);
      expect(analysis.originalHeight, 600);
      expect(analysis.processedWidth, 400);
      expect(analysis.processedHeight, 600);
      expect(asset.fingerprint, fingerprint);
      expect(await asset.original.readAsBytes(), original);
      final decoded = img.decodeImage(await asset.processed.readAsBytes());
      expect(decoded, isNotNull);
      expect(decoded!.width, 400);
      expect(decoded.height, 600);

      final reset = await service.reprocess(
        asset,
        quarterTurns: 0,
        applyAutoCrop: false,
      );
      expect(reset.originalWidth, 600);
      expect(reset.originalHeight, 400);
      expect(asset.fingerprint, fingerprint);
      expect(await asset.original.readAsBytes(), original);
      await service.cleanup(asset);
    },
  );
}
