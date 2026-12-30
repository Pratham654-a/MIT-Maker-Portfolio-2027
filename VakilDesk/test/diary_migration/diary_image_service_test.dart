import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:vakildesk/diary_migration/diary_image_service.dart';

void main() {
  late Directory directory;
  late Uint8List pngBytes;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('diary-image-test-');
    pngBytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 8, height: 6)),
    );
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('accepts supported, correctly signed images', () {
    expect(DiaryImageService.validateBytes(pngBytes, 'png'), isNull);
  });

  test('rejects unsupported, oversized, malformed and misnamed images', () {
    expect(DiaryImageService.validateBytes(pngBytes, 'gif'), isNotNull);
    expect(
      DiaryImageService.validateBytes(pngBytes, 'jpg'),
      contains('does not match'),
    );
    expect(
      DiaryImageService.validateBytes(
        List<int>.filled(DiaryImageService.maximumBytes + 1, 0),
        'png',
      ),
      contains('10 MB'),
    );
    expect(
      DiaryImageService.validateBytes([1, 2, 3], 'png'),
      contains('does not match'),
    );
  });

  test(
    'stages an image and removes its owned picker copy and operation dir',
    () async {
      final service = DiaryImageService(
        temporaryDirectoryProvider: () async => directory,
      );
      final (pickerRoot, operation, source) = await _createOwnedPickerCopy(
        directory,
        pngBytes,
      );

      final asset = await service.stage(
        XFile(source.path),
        removePickerTemporaryFile: true,
      );

      expect(asset.fingerprint, sha256.convert(pngBytes).toString());
      expect(await asset.original.readAsBytes(), pngBytes);
      expect(asset.processed.path, endsWith('ocr.jpg'));
      final processed = img.decodeImage(await asset.processed.readAsBytes());
      expect(processed, isNotNull);
      expect(
        processed!.width,
        lessThanOrEqualTo(DiaryImageService.maximumDimension),
      );
      expect(await source.exists(), isFalse);
      expect(await operation.exists(), isFalse);
      expect(
        await File(
          p.join(pickerRoot.path, DiaryImageService.pickerCacheOwnerMarkerName),
        ).exists(),
        isTrue,
      );

      await service.cleanup(asset);
      expect(await asset.workspace.exists(), isFalse);
    },
  );

  test(
    'does not delete a picker copy with an invalid ownership marker',
    () async {
      final pickerRoot = Directory(
        p.join(directory.path, DiaryImageService.pickerCacheDirectoryName),
      );
      await pickerRoot.create();
      await File(
        p.join(pickerRoot.path, DiaryImageService.pickerCacheOwnerMarkerName),
      ).writeAsString(DiaryImageService.pickerCacheOwnerMarkerValue);
      final operation = Directory(
        p.join(pickerRoot.path, 'gallery_00000000-0000-0000-0000-000000000002'),
      );
      await operation.create();
      await File(
        p.join(
          operation.path,
          DiaryImageService.pickerOperationOwnerMarkerName,
        ),
      ).writeAsString('not an ownership marker');
      final source = File(p.join(operation.path, 'picked.png'));
      await source.writeAsBytes(pngBytes);
      final service = DiaryImageService(
        temporaryDirectoryProvider: () async => directory,
      );

      final asset = await service.stage(
        XFile(source.path),
        removePickerTemporaryFile: true,
      );

      expect(await source.exists(), isTrue);
      await service.cleanup(asset);
    },
  );

  test(
    'does not delete an unowned gallery source in app temporary storage',
    () async {
      final source = File(p.join(directory.path, 'user-document.png'));
      await source.writeAsBytes(pngBytes);
      final service = DiaryImageService(
        temporaryDirectoryProvider: () async => directory,
      );

      final asset = await service.stage(
        XFile(source.path),
        removePickerTemporaryFile: true,
      );

      expect(await source.exists(), isTrue);
      await service.cleanup(asset);
    },
  );

  test('preserves active workspaces during recovery', () async {
    final source = File(p.join(directory.path, 'synthetic.png'));
    await source.writeAsBytes(pngBytes);
    final service = DiaryImageService(
      temporaryDirectoryProvider: () async => directory,
    );
    final asset = await service.stage(XFile(source.path));

    await service.recoverAbandonedTemporaryFiles();

    expect(await asset.workspace.exists(), isTrue);
    expect(await asset.original.exists(), isTrue);
    await service.cleanup(asset);
  });

  test('preserves a workspace protected by its process lock', () async {
    final workspace = await _createOwnedWorkspace(directory);
    final lock = await File(p.join(workspace.path, '.active'))
        .open(mode: FileMode.append);
    await lock.lock(FileLock.exclusive);
    final service = DiaryImageService(
      temporaryDirectoryProvider: () async => directory,
    );

    await service.recoverAbandonedTemporaryFiles();

    expect(await workspace.exists(), isTrue);
    await lock.close();
    await service.recoverAbandonedTemporaryFiles();
    expect(await workspace.exists(), isFalse);
  });

  test('preserves an active workspace protected by its process lock', () async {
    final workspace = await _createOwnedWorkspace(directory);
    final lock = await File(p.join(workspace.path, '.active'))
        .open(mode: FileMode.append);
    await lock.lock(FileLock.exclusive);
    final service = DiaryImageService(
      temporaryDirectoryProvider: () async => directory,
    );

    await service.recoverAbandonedTemporaryFiles();

    expect(await workspace.exists(), isTrue);
    await lock.close();
    await service.recoverAbandonedTemporaryFiles();
    expect(await workspace.exists(), isFalse);
  });

  test('recovery removes marked abandoned workspaces only', () async {
    final abandoned = await _createOwnedWorkspace(directory);
    final unrelated = Directory(p.join(directory.path, 'cache_uuid_plugin'));
    await unrelated.create();
    final unrelatedFile = File(p.join(unrelated.path, 'image.jpg'));
    await unrelatedFile.writeAsBytes(pngBytes);
    final unmarked = Directory(
      p.join(directory.path, 'vakildesk_diary_unmarked'),
    );
    await unmarked.create();
    final unmarkedFile = File(p.join(unmarked.path, 'keep.txt'));
    await unmarkedFile.writeAsString('not owned');
    final unrelatedTopLevel = File(p.join(directory.path, 'unrelated.bin'));
    await unrelatedTopLevel.writeAsBytes(<int>[1, 2, 3]);

    await DiaryImageService(temporaryDirectoryProvider: () async => directory)
        .recoverAbandonedTemporaryFiles();

    expect(await abandoned.exists(), isFalse);
    expect(await unrelatedFile.exists(), isTrue);
    expect(await unmarkedFile.exists(), isTrue);
    expect(await unrelatedTopLevel.exists(), isTrue);
  });

  test(
    'recovery removes interrupted picker copies, not generic UUID dirs',
    () async {
      final (pickerRoot, operation, source) = await _createOwnedPickerCopy(
        directory,
        pngBytes,
      );
      final genericUuid = Directory(
        p.join(pickerRoot.path, 'abcdef12-3456-7890-abcd-ef1234567890'),
      );
      await genericUuid.create();
      final unrelatedFile = File(p.join(genericUuid.path, 'image.jpg'));
      await unrelatedFile.writeAsBytes(pngBytes);

      await DiaryImageService(temporaryDirectoryProvider: () async => directory)
          .recoverAbandonedTemporaryFiles();

      expect(await operation.exists(), isFalse);
      expect(await source.exists(), isFalse);
      expect(await unrelatedFile.exists(), isTrue);
    },
  );

  test('rejects traversal cleanup paths without deleting the target', () async {
    final siblingName =
        'vakildesk_diary_escape_${DateTime.now().microsecondsSinceEpoch}';
    final sibling = Directory(p.join(directory.parent.path, siblingName));
    await sibling.create();
    await File(p.join(sibling.path, DiaryImageService.workspaceOwnerMarkerName))
        .writeAsString(DiaryImageService.workspaceOwnerMarkerValue);

    final traversal = Directory(p.join(directory.path, '..', siblingName));
    final asset = _assetFor(traversal);
    final service = DiaryImageService(
      temporaryDirectoryProvider: () async => directory,
    );
    await expectLater(service.cleanup(asset), throwsArgumentError);
    expect(await sibling.exists(), isTrue);
    await sibling.delete(recursive: true);
  });

  test('repeated and missing workspace cleanup is safe', () async {
    final source = File(p.join(directory.path, 'synthetic.png'));
    await source.writeAsBytes(pngBytes);
    final service = DiaryImageService(
      temporaryDirectoryProvider: () async => directory,
    );
    final asset = await service.stage(XFile(source.path));

    await service.cleanup(asset);
    await service.cleanup(asset);
    await service.cleanup(null);
    await service.cleanup(
      _assetFor(Directory(p.join(directory.path, 'vakildesk_diary_missing'))),
    );
  });

  test('cleanup failures remain visible and can be retried', () async {
    var failDeletion = true;
    final source = File(p.join(directory.path, 'synthetic.png'));
    await source.writeAsBytes(pngBytes);
    final service = DiaryImageService(
      temporaryDirectoryProvider: () async => directory,
      deleteDirectory: (target) async {
        if (failDeletion) {
          throw FileSystemException('synthetic deletion failure', target.path);
        }
        await target.delete(recursive: true);
      },
    );
    final asset = await service.stage(XFile(source.path));

    await expectLater(
      service.cleanup(asset),
      throwsA(isA<FileSystemException>()),
    );
    expect(await asset.workspace.exists(), isTrue);
    failDeletion = false;
    await service.cleanup(asset);
    expect(await asset.workspace.exists(), isFalse);
  });

  test('preprocessing leaves supplied original bytes unchanged', () async {
    final original = Uint8List.fromList(pngBytes);
    final copy = Uint8List.fromList(original);

    final processed = await DiaryImageService.preprocessBytes(original);

    expect(original, copy);
    expect(img.decodeImage(processed), isNotNull);
  });
}

Future<Directory> _createOwnedWorkspace(Directory root) async {
  final workspace = Directory(p.join(root.path, 'vakildesk_diary_abandoned'));
  await workspace.create();
  await File(p.join(workspace.path, DiaryImageService.workspaceOwnerMarkerName))
      .writeAsString(DiaryImageService.workspaceOwnerMarkerValue);
  await File(p.join(workspace.path, '.active')).create();
  await File(p.join(workspace.path, 'original.png')).writeAsBytes(<int>[1]);
  return workspace;
}

Future<(Directory, Directory, File)> _createOwnedPickerCopy(
  Directory temporaryRoot,
  Uint8List bytes,
) async {
  final pickerRoot = Directory(
    p.join(temporaryRoot.path, DiaryImageService.pickerCacheDirectoryName),
  );
  await pickerRoot.create();
  await File(
    p.join(pickerRoot.path, DiaryImageService.pickerCacheOwnerMarkerName),
  ).writeAsString(DiaryImageService.pickerCacheOwnerMarkerValue);
  final operation = Directory(
    p.join(pickerRoot.path, 'gallery_00000000-0000-0000-0000-000000000001'),
  );
  await operation.create();
  await File(
    p.join(operation.path, DiaryImageService.pickerOperationOwnerMarkerName),
  ).writeAsString(DiaryImageService.pickerOperationOwnerMarkerValue);
  final source = File(p.join(operation.path, 'picked.png'));
  await source.writeAsBytes(bytes);
  return (pickerRoot, operation, source);
}

DiaryImageAsset _assetFor(Directory workspace) => DiaryImageAsset(
  workspace: workspace,
  original: File(p.join(workspace.path, 'original.png')),
  processed: File(p.join(workspace.path, 'ocr.jpg')),
  fingerprint: '',
);
