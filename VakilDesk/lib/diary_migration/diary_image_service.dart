import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class DiaryImageAnalysis {
  const DiaryImageAnalysis({
    required this.sharpnessScore,
    required this.lowResolution,
    required this.lowContrast,
    required this.possiblyBlurry,
    required this.unevenLighting,
    required this.warnings,
    required this.retakeRecommended,
    required this.cropAttempted,
    required this.cropApplied,
    required this.cropLeft,
    required this.cropTop,
    required this.cropRight,
    required this.cropBottom,
    required this.originalWidth,
    required this.originalHeight,
    required this.processedWidth,
    required this.processedHeight,
  });

  /// Variance of a Laplacian-style luminance response on a bounded sample.
  /// This is a heuristic only, never an OCR confidence or accuracy score.
  final double sharpnessScore;
  final bool lowResolution;
  final bool lowContrast;
  final bool possiblyBlurry;
  final bool unevenLighting;
  final List<String> warnings;
  final bool retakeRecommended;
  final bool cropAttempted;
  final bool cropApplied;
  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;
  final int originalWidth;
  final int originalHeight;
  final int processedWidth;
  final int processedHeight;

  bool get cropRemovesArea =>
      cropApplied &&
      (cropLeft > 0 || cropTop > 0 || cropRight < 1 || cropBottom < 1);

  String? get primaryWarning => warnings.isEmpty ? null : warnings.first;

  String get qualityLabel {
    if (warnings.isEmpty) return 'No obvious image quality warning';
    return '${warnings.length} quality warning${warnings.length == 1 ? '' : 's'}';
  }
}

class DiaryImageAsset {
  const DiaryImageAsset({
    required this.workspace,
    required this.original,
    required this.processed,
    required this.fingerprint,
    this.readabilityWarning,
    this.analysis,
  });

  final Directory workspace;
  final File original;
  final File processed;
  final String fingerprint;
  final String? readabilityWarning;
  final DiaryImageAnalysis? analysis;
}

class _CropSuggestion {
  const _CropSuggestion(
    this.suggested,
    this.left,
    this.top,
    this.right,
    this.bottom,
  );

  final bool suggested;
  final double left;
  final double top;
  final double right;
  final double bottom;
}

class _ProcessRequest {
  const _ProcessRequest(
    this.bytes, {
    this.quarterTurns = 0,
    this.applyAutoCrop = true,
  });

  final Uint8List bytes;
  final int quarterTurns;
  final bool applyAutoCrop;
}

class _ProcessResult {
  const _ProcessResult(this.processedBytes, this.fingerprint, this.analysis);
  final String fingerprint;

  final Uint8List processedBytes;
  final DiaryImageAnalysis analysis;
}

class DiaryImageService {
  DiaryImageService({
    Future<Directory> Function()? temporaryDirectoryProvider,
    Future<void> Function(Directory)? deleteDirectory,
  }) : _temporaryDirectoryProvider =
           temporaryDirectoryProvider ?? getTemporaryDirectory,
       _deleteDirectoryCallback = deleteDirectory ?? _deleteRecursively;

  final Future<Directory> Function() _temporaryDirectoryProvider;
  final Future<void> Function(Directory) _deleteDirectoryCallback;

  static const maximumBytes = 10 * 1024 * 1024;
  static const maximumPixels = 16 * 1000 * 1000;
  static const maximumDimension = 2200;
  static const pickerCacheDirectoryName = 'vakildesk_diary_picker';
  static const pickerCacheOwnerMarkerName = '.vakildesk_picker_owner';
  static const pickerCacheOwnerMarkerValue = 'vakildesk diary picker cache v1';
  static const pickerOperationOwnerMarkerName = '.vakildesk_picker_operation';
  static const pickerOperationOwnerMarkerValue =
      'vakildesk diary picker operation v1';
  static const _supportedExtensions = {'jpg', 'jpeg', 'png', 'webp'};
  @visibleForTesting
  static const workspaceOwnerMarkerName = '.vakildesk_diary_owner';
  @visibleForTesting
  static const workspaceOwnerMarkerValue = 'vakildesk diary workspace v1';
  static const _workspacePrefix = 'vakildesk_diary_';
  static final _workspaceNamePattern = RegExp(
    r'^vakildesk_diary_[A-Za-z0-9]+$',
  );
  static final _pickerOperationPattern = RegExp(
    r'^(gallery|camera)_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final _pickerFilePattern = RegExp(
    r'^(picked\.(jpg|jpeg|png|webp)|capture\.jpg)$',
    caseSensitive: false,
  );
  static final Set<String> _activeWorkspacePaths = {};
  static final Map<String, RandomAccessFile> _activeWorkspaceLocks = {};
  static final Set<String> _activePickerOperationPaths = {};

  static Future<void> _deleteRecursively(Directory directory) async {
    await directory.delete(recursive: true);
  }

  Future<void> recoverAbandonedTemporaryFiles() async {
    final temporaryDirectory = await _temporaryDirectoryProvider();
    if (!await temporaryDirectory.exists()) return;
    final temporaryRoot = await temporaryDirectory.resolveSymbolicLinks();

    await for (final entity in temporaryDirectory.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (!_workspaceNamePattern.hasMatch(name) ||
          name == pickerCacheDirectoryName ||
          await FileSystemEntity.type(entity.path, followLinks: false) !=
              FileSystemEntityType.directory) {
        continue;
      }

      final workspace = Directory(entity.path);
      final workspacePath = await workspace.resolveSymbolicLinks();
      if (!_isDirectChild(temporaryRoot, workspacePath) ||
          _activeWorkspacePaths.contains(workspacePath)) {
        continue;
      }
      final hasMarker = await _hasMarker(
        File(p.join(workspacePath, workspaceOwnerMarkerName)),
        workspaceOwnerMarkerValue,
      );
      if (!hasMarker) {
        if (await _isEmpty(workspace)) {
          await _deleteDirectoryCallback(workspace);
        }
        continue;
      }

      final lockFile = File(p.join(workspacePath, '.active'));
      final lockType = await FileSystemEntity.type(
        lockFile.path,
        followLinks: false,
      );
      if (lockType == FileSystemEntityType.file) {
        final lock = await lockFile.open(mode: FileMode.append);
        try {
          await lock.lock(FileLock.exclusive);
        } on FileSystemException {
          await lock.close();
          continue;
        }
        await lock.close();
      } else if (lockType != FileSystemEntityType.notFound) {
        continue;
      }

      await _deleteDirectoryCallback(Directory(workspacePath));
    }

    await _recoverPickerOperations(temporaryRoot);
  }

  Future<void> _recoverPickerOperations(String temporaryRoot) async {
    final pickerDirectory = Directory(
      p.join(temporaryRoot, pickerCacheDirectoryName),
    );
    if (await FileSystemEntity.type(pickerDirectory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return;
    }
    final pickerPath = await pickerDirectory.resolveSymbolicLinks();
    if (!_isDirectChild(temporaryRoot, pickerPath)) {
      return;
    }
    if (!await _hasMarker(
      File(p.join(pickerPath, pickerCacheOwnerMarkerName)),
      pickerCacheOwnerMarkerValue,
    )) {
      if (await _isEmpty(pickerDirectory)) {
        await _deleteDirectoryCallback(pickerDirectory);
      }
      return;
    }

    await for (final entity in pickerDirectory.list(followLinks: false)) {
      if (await FileSystemEntity.type(entity.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        continue;
      }
      final name = p.basename(entity.path);
      if (!_pickerOperationPattern.hasMatch(name)) continue;
      final operation = Directory(entity.path);
      final operationPath = await operation.resolveSymbolicLinks();
      if (!_isDirectChild(pickerPath, operationPath) ||
          _activePickerOperationPaths.contains(operationPath)) {
        continue;
      }
      final marker = File(
        p.join(operationPath, pickerOperationOwnerMarkerName),
      );
      if (await _hasMarker(marker, pickerOperationOwnerMarkerValue)) {
        await _deleteDirectoryCallback(operation);
      } else if (await _isEmpty(operation)) {
        await _deleteDirectoryCallback(operation);
      }
    }
  }

  Future<String?> _ownedPickerOperationFor(File source) async {
    final temporaryDirectory = await _temporaryDirectoryProvider();
    final temporaryRoot = await temporaryDirectory.resolveSymbolicLinks();
    final pickerDirectory = Directory(
      p.join(temporaryRoot, pickerCacheDirectoryName),
    );
    if (await FileSystemEntity.type(pickerDirectory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return null;
    }
    final pickerPath = await pickerDirectory.resolveSymbolicLinks();
    if (!_isDirectChild(temporaryRoot, pickerPath) ||
        !await _hasMarker(
          File(p.join(pickerPath, pickerCacheOwnerMarkerName)),
          pickerCacheOwnerMarkerValue,
        )) {
      return null;
    }

    final operationPath = p.normalize(p.dirname(source.absolute.path));
    if (operationPath.split(RegExp(r'[\\/]')).contains('..') ||
        !_pickerOperationPattern.hasMatch(p.basename(operationPath)) ||
        !_pickerFilePattern.hasMatch(p.basename(source.path)) ||
        await FileSystemEntity.type(operationPath, followLinks: false) !=
            FileSystemEntityType.directory) {
      return null;
    }
    final operation = Directory(operationPath);
    final resolvedOperation = await operation.resolveSymbolicLinks();
    if (!_isDirectChild(pickerPath, resolvedOperation) ||
        !await _hasMarker(
          File(p.join(resolvedOperation, pickerOperationOwnerMarkerName)),
          pickerOperationOwnerMarkerValue,
        )) {
      return null;
    }

    final sourceType = await FileSystemEntity.type(
      source.path,
      followLinks: false,
    );
    if (sourceType != FileSystemEntityType.notFound &&
        sourceType != FileSystemEntityType.file) {
      return null;
    }
    if (sourceType == FileSystemEntityType.file &&
        !_samePath(
          await source.resolveSymbolicLinks(),
          p.join(resolvedOperation, p.basename(source.path)),
        )) {
      return null;
    }
    return resolvedOperation;
  }

  Future<void> discardPickerCopy(XFile picked) =>
      _deletePickerTemporaryFile(File(picked.path));

  Future<void> _deletePickerTemporaryFile(File source) async {
    final operationPath = await _ownedPickerOperationFor(source);
    if (operationPath == null) return;
    _activePickerOperationPaths.add(operationPath);
    try {
      await _deleteDirectoryCallback(Directory(operationPath));
    } finally {
      _activePickerOperationPaths.remove(operationPath);
    }
  }

  static bool _isDirectChild(String parent, String child) =>
      p.isWithin(parent, child) && _samePath(p.dirname(child), parent);

  static bool _samePath(String left, String right) {
    final normalizedLeft = p.normalize(left);
    final normalizedRight = p.normalize(right);
    return normalizedLeft == normalizedRight ||
        (Platform.isWindows &&
            normalizedLeft.toLowerCase() == normalizedRight.toLowerCase());
  }

  static Future<bool> _hasMarker(File marker, String expected) async {
    if (await FileSystemEntity.type(marker.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    return await marker.readAsString() == expected;
  }

  static Future<bool> _isEmpty(Directory directory) async {
    await for (final _ in directory.list(followLinks: false)) {
      return false;
    }
    return true;
  }

  static Future<Uint8List> _readBounded(File file) async {
    final reader = await file.open();
    try {
      final size = await reader.length();
      if (size > maximumBytes) {
        throw const FormatException('Images must be 10 MB or smaller.');
      }
      final bytes = await reader.read(size);
      if (bytes.length != size) {
        throw const FormatException('Incomplete image.');
      }
      return bytes;
    } finally {
      await reader.close();
    }
  }

  static Future<String?> validateFile(File file) async {
    final extension = p
        .extension(file.path)
        .replaceFirst('.', '')
        .toLowerCase();
    if (!_supportedExtensions.contains(extension)) {
      return 'Choose a JPEG, PNG, or WebP image.';
    }
    final length = await file.length();
    if (length == 0) return 'The selected image is empty.';
    if (length > maximumBytes) {
      return 'Images must be 10 MB or smaller.';
    }
    final bytes = await _readBounded(file);
    return compute(_validateImageArguments, <Object>[bytes, extension]);
  }

  static String? validateBytes(List<int> bytes, String extension) {
    if (!_supportedExtensions.contains(extension.toLowerCase())) {
      return 'Choose a JPEG, PNG, or WebP image.';
    }
    if (bytes.isEmpty) return 'The selected image is empty.';
    if (bytes.length > maximumBytes) {
      return 'Images must be 10 MB or smaller.';
    }
    final format = _formatFromSignature(bytes);
    if (format == null || !_extensionMatches(extension, format)) {
      return 'The image format does not match its file type.';
    }
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final decoded = img.findDecoderForData(data)?.startDecode(data);
    if (decoded == null) return 'The image could not be decoded.';
    if (decoded.numFrames > 1) return 'Select a single still image.';
    if (decoded.width <= 0 ||
        decoded.height <= 0 ||
        decoded.width > 10000 ||
        decoded.height > 10000 ||
        decoded.width * decoded.height > maximumPixels) {
      return 'The image dimensions are too large to process safely.';
    }
    return null;
  }

  Future<DiaryImageAsset> stage(
    XFile picked, {
    bool removePickerTemporaryFile = false,
    bool autoCrop = true,
  }) async {
    final source = File(picked.path);
    Directory? workspace;
    String? workspacePath;
    String? pickerOperationPath;
    try {
      if (removePickerTemporaryFile) {
        pickerOperationPath = await _ownedPickerOperationFor(source);
        if (pickerOperationPath != null) {
          _activePickerOperationPaths.add(pickerOperationPath);
        }
      }

      final sourceBytes = await _readBounded(source);
      final suffix = p
          .extension(picked.path)
          .replaceFirst('.', '')
          .toLowerCase();
      final validation = await compute(_validateImageArguments, <Object>[
        sourceBytes,
        suffix,
      ]);
      if (validation != null) throw FormatException(validation);
      workspace = await (await _temporaryDirectoryProvider()).createTemp(
        _workspacePrefix,
      );
      workspacePath = await workspace.resolveSymbolicLinks();
      _activeWorkspacePaths.add(workspacePath);
      await File(p.join(workspacePath, workspaceOwnerMarkerName))
          .writeAsString(workspaceOwnerMarkerValue, flush: true);
      final lock = await File(p.join(workspacePath, '.active'))
          .open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.exclusive);
      } on FileSystemException {
        await lock.close();
        rethrow;
      }
      _activeWorkspaceLocks[workspacePath] = lock;

      final extension = p.extension(picked.path).toLowerCase();
      final original = File(p.join(workspacePath, 'original$extension'));
      await original.writeAsBytes(sourceBytes, flush: true);
      final processed = File(p.join(workspacePath, 'ocr.jpg'));
      final result = await compute(
        _processForOcr,
        _ProcessRequest(sourceBytes, applyAutoCrop: autoCrop),
      );
      await processed.writeAsBytes(result.processedBytes, flush: true);
      if (removePickerTemporaryFile) {
        await _deletePickerTemporaryFile(source);
        pickerOperationPath = null;
      }
      return DiaryImageAsset(
        workspace: workspace,
        original: original,
        processed: processed,
        fingerprint: result.fingerprint,
        readabilityWarning: result.analysis.primaryWarning,
        analysis: result.analysis,
      );
    } catch (error, stackTrace) {
      if (workspace != null) {
        await _discardNewWorkspace(workspace, workspacePath);
      }
      if (removePickerTemporaryFile && pickerOperationPath != null) {
        await _deletePickerTemporaryFile(source);
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> _discardNewWorkspace(
    Directory workspace,
    String? workspacePath,
  ) async {
    final path = workspacePath ?? p.normalize(workspace.absolute.path);
    final lock = _activeWorkspaceLocks.remove(path);
    if (lock != null) await lock.close();
    try {
      if (await workspace.exists()) await _deleteDirectoryCallback(workspace);
      _activeWorkspacePaths.remove(path);
    } catch (error, stackTrace) {
      _activeWorkspacePaths.add(path);
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> cleanup(DiaryImageAsset? asset) async {
    if (asset == null) return;
    final workspacePath = await _validatedWorkspacePath(asset.workspace);
    final lock = _activeWorkspaceLocks.remove(workspacePath);
    if (lock != null) await lock.close();
    if (await FileSystemEntity.type(workspacePath, followLinks: false) ==
        FileSystemEntityType.notFound) {
      _activeWorkspacePaths.remove(workspacePath);
      return;
    }

    try {
      await _deleteDirectoryCallback(Directory(workspacePath));
      _activeWorkspacePaths.remove(workspacePath);
    } catch (error, stackTrace) {
      _activeWorkspacePaths.add(workspacePath);
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<String> _validatedWorkspacePath(Directory workspace) async {
    final rawPath = workspace.absolute.path;
    if (rawPath.split(RegExp(r'[\\/]')).contains('..') ||
        !_samePath(rawPath, p.normalize(rawPath))) {
      throw ArgumentError.value(workspace.path, 'workspace', 'Unsafe path.');
    }
    final temporaryDirectory = await _temporaryDirectoryProvider();
    final temporaryRoot = await temporaryDirectory.resolveSymbolicLinks();
    if (p.basename(rawPath) == pickerCacheDirectoryName ||
        !_workspaceNamePattern.hasMatch(p.basename(rawPath)) ||
        !_samePath(
          await Directory(p.dirname(rawPath)).resolveSymbolicLinks(),
          temporaryRoot,
        )) {
      throw ArgumentError.value(workspace.path, 'workspace', 'Unsafe path.');
    }

    final type = await FileSystemEntity.type(rawPath, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      return p.join(temporaryRoot, p.basename(rawPath));
    }
    if (type != FileSystemEntityType.directory) {
      throw ArgumentError.value(workspace.path, 'workspace', 'Unsafe path.');
    }
    final resolvedPath = await Directory(rawPath).resolveSymbolicLinks();
    if (!_samePath(rawPath, resolvedPath) ||
        !_isDirectChild(temporaryRoot, resolvedPath) ||
        !await _hasMarker(
          File(p.join(resolvedPath, workspaceOwnerMarkerName)),
          workspaceOwnerMarkerValue,
        )) {
      throw ArgumentError.value(workspace.path, 'workspace', 'Unsafe path.');
    }
    return resolvedPath;
  }

  /// Re-renders the processed OCR copy from the untouched original bytes.
  /// The original file and its SHA-256 fingerprint never change.
  Future<DiaryImageAnalysis> reprocess(
    DiaryImageAsset asset, {
    required int quarterTurns,
    required bool applyAutoCrop,
  }) async {
    final workspace = await _validatedWorkspacePath(asset.workspace);
    if (!_samePath(
          asset.processed.absolute.path,
          p.join(workspace, 'ocr.jpg'),
        ) ||
        !_isDirectChild(
          workspace,
          await asset.original.resolveSymbolicLinks(),
        )) {
      throw StateError('Unsafe diary preview path');
    }
    final bytes = await _readBounded(asset.original);
    final result = await compute(
      _processForOcr,
      _ProcessRequest(
        bytes,
        quarterTurns: quarterTurns % 4,
        applyAutoCrop: applyAutoCrop,
      ),
    );
    if (result.fingerprint != asset.fingerprint) {
      throw const FormatException('Original image changed.');
    }
    final next = File(p.join(workspace, 'ocr.next'));
    try {
      await next.create(exclusive: true);
      await next.writeAsBytes(result.processedBytes, flush: true);
      await next.rename(asset.processed.path);
    } finally {
      if (await next.exists()) await next.delete();
    }
    return result.analysis;
  }

  static Future<Uint8List> preprocessBytes(
    Uint8List bytes, {
    int quarterTurns = 0,
    bool applyAutoCrop = true,
  }) async => (await compute(
    _processForOcr,
    _ProcessRequest(
      bytes,
      quarterTurns: quarterTurns % 4,
      applyAutoCrop: applyAutoCrop,
    ),
  )).processedBytes;

  static Future<DiaryImageAnalysis> analyzeBytes(
    Uint8List bytes, {
    int quarterTurns = 0,
    bool applyAutoCrop = true,
  }) async => (await compute(
    _processForOcr,
    _ProcessRequest(
      bytes,
      quarterTurns: quarterTurns % 4,
      applyAutoCrop: applyAutoCrop,
    ),
  )).analysis;

  static _ProcessResult _processForOcr(_ProcessRequest request) {
    final bytes = request.bytes;
    final format = _formatFromSignature(bytes);
    if (format == null || validateBytes(bytes, format) != null) {
      throw const FormatException(
        'Choose a supported single image within the size limit.',
      );
    }
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('Unsupported image data.');
    if (decoded.width * decoded.height > maximumPixels) {
      throw const FormatException('The image dimensions are too large.');
    }
    final orientation = decoded.exif.imageIfd.orientation;
    var oriented = orientation == null || orientation == 1
        ? decoded
        : img.bakeOrientation(decoded);
    if (oriented.width > maximumDimension ||
        oriented.height > maximumDimension) {
      oriented = img.copyResize(
        oriented,
        width: oriented.width >= oriented.height ? maximumDimension : null,
        height: oriented.height > oriented.width ? maximumDimension : null,
        interpolation: img.Interpolation.average,
      );
    }

    final turns = request.quarterTurns % 4;
    if (turns != 0) {
      oriented = img.copyRotate(oriented, angle: turns * 90);
    }
    final originalWidth = oriented.width;
    final originalHeight = oriented.height;
    final analysis = _analyze(oriented);
    var output = oriented;
    var cropLeft = 0.0;
    var cropTop = 0.0;
    var cropRight = 1.0;
    var cropBottom = 1.0;
    var cropApplied = false;
    if (request.applyAutoCrop && analysis.cropAttempted) {
      cropLeft = analysis.cropLeft;
      cropTop = analysis.cropTop;
      cropRight = analysis.cropRight;
      cropBottom = analysis.cropBottom;
      final left = (cropLeft * oriented.width).round().clamp(
        0,
        oriented.width - 1,
      );
      final top = (cropTop * oriented.height).round().clamp(
        0,
        oriented.height - 1,
      );
      final right = (cropRight * oriented.width).round().clamp(
        left + 1,
        oriented.width,
      );
      final bottom = (cropBottom * oriented.height).round().clamp(
        top + 1,
        oriented.height,
      );
      output = img.copyCrop(
        oriented,
        x: left,
        y: top,
        width: right - left,
        height: bottom - top,
      );
      cropApplied = true;
    } else if (!request.applyAutoCrop) {
      cropLeft = 0;
      cropTop = 0;
      cropRight = 1;
      cropBottom = 1;
    }
    final enhanced = img.adjustColor(output, contrast: 1.08);
    return _ProcessResult(
      img.encodeJpg(enhanced, quality: 90),
      sha256.convert(bytes).toString(),
      DiaryImageAnalysis(
        sharpnessScore: analysis.sharpnessScore,
        lowResolution: analysis.lowResolution,
        lowContrast: analysis.lowContrast,
        possiblyBlurry: analysis.possiblyBlurry,
        unevenLighting: analysis.unevenLighting,
        warnings: analysis.warnings,
        retakeRecommended: analysis.retakeRecommended,
        cropAttempted: analysis.cropAttempted,
        cropApplied: cropApplied,
        cropLeft: cropLeft,
        cropTop: cropTop,
        cropRight: cropRight,
        cropBottom: cropBottom,
        originalWidth: originalWidth,
        originalHeight: originalHeight,
        processedWidth: output.width,
        processedHeight: output.height,
      ),
    );
  }

  /// Bounded-size luminance analysis and conservative page-boundary estimate.
  static DiaryImageAnalysis _analyze(img.Image oriented) {
    final width = oriented.width;
    final height = oriented.height;
    final lowResolution = width < 480 || height < 480;
    const analysisDimension = 900;
    final small = width > analysisDimension || height > analysisDimension
        ? img.copyResize(
            oriented,
            width: width >= height ? analysisDimension : null,
            height: height > width ? analysisDimension : null,
            interpolation: img.Interpolation.average,
          )
        : oriented;
    final sw = small.width;
    final sh = small.height;
    final luma = Float64List(sw * sh);
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        luma[y * sw + x] = small.getPixel(x, y).luminanceNormalized * 255;
      }
    }

    // Centre contrast sample.
    num low = 255;
    num high = 0;
    for (var y = sh ~/ 10; y < sh * 0.9; y += 7) {
      for (var x = sw ~/ 10; x < sw * 0.9; x += 7) {
        final value = luma[y * sw + x];
        if (value < low) low = value;
        if (value > high) high = value;
      }
    }
    final lowContrast = !lowResolution && (high - low) < 35;

    // Laplacian-style sharpness heuristic, sampled to bound CPU.
    var laplacianSum = 0.0;
    var laplacianSquares = 0.0;
    var samples = 0;
    final stepY = (sh ~/ 450).clamp(1, 1000);
    final stepX = (sw ~/ 450).clamp(1, 1000);
    for (var y = 1; y < sh - 1; y += stepY) {
      for (var x = 1; x < sw - 1; x += stepX) {
        final center = luma[y * sw + x];
        final response =
            (luma[(y - 1) * sw + x] +
                    luma[(y + 1) * sw + x] +
                    luma[y * sw + x - 1] +
                    luma[y * sw + x + 1] -
                    4 * center)
                .abs();
        laplacianSum += response;
        laplacianSquares += response * response;
        samples++;
      }
    }
    final mean = samples == 0 ? 0.0 : laplacianSum / samples;
    final variance = samples == 0
        ? 0.0
        : (laplacianSquares / samples) - mean * mean;
    final sharpness = variance < 0 ? 0.0 : variance;
    final canAssessBlur = width >= 200 && height >= 200 && samples > 10;
    final possiblyBlurry = canAssessBlur && sharpness < 18;

    // Uneven lighting: compare quadrant means.
    final quadrants = List<double>.filled(4, 0);
    final counts = List<int>.filled(4, 0);
    final sampleStepX = (sw ~/ 180).clamp(1, 1000);
    final sampleStepY = (sh ~/ 180).clamp(1, 1000);
    for (var y = 0; y < sh; y += sampleStepY) {
      for (var x = 0; x < sw; x += sampleStepX) {
        final index = (y >= sh ~/ 2 ? 2 : 0) + (x >= sw ~/ 2 ? 1 : 0);
        quadrants[index] += luma[y * sw + x];
        counts[index]++;
      }
    }
    final means = [
      for (var i = 0; i < 4; i++)
        counts[i] == 0 ? 0.0 : quadrants[i] / counts[i],
    ];
    final spread =
        means.reduce((a, b) => a > b ? a : b) -
        means.reduce((a, b) => a < b ? a : b);
    final unevenLighting = spread > 70;

    // Conservative page boundary suggestion. We only crop when the border is
    // a distinct background and the page region is plausibly filled. Text on
    // a full-page background is deliberately left uncropped.
    final crop = _suggestCrop(luma, sw, sh);

    final warnings = <String>[];
    if (lowResolution) {
      warnings.add('Low resolution. Retake closer or verify every line.');
    }
    if (possiblyBlurry) {
      warnings.add(
        'Image may be blurry. Hold steady, improve focus, or retake the photo.',
      );
    }
    if (lowContrast) {
      warnings.add(
        'Low contrast in the page centre. Try even lighting or type the entry.',
      );
    }
    if (unevenLighting) {
      warnings.add(
        'Uneven lighting detected. Avoid shadows and retake in even light.',
      );
    }
    if (crop.suggested) {
      warnings.add(
        'Page boundary detected. Check the crop preview and verify edge text.',
      );
    }
    final retake =
        lowResolution || possiblyBlurry || (lowContrast && unevenLighting);

    return DiaryImageAnalysis(
      sharpnessScore: sharpness,
      lowResolution: lowResolution,
      lowContrast: lowContrast,
      possiblyBlurry: possiblyBlurry,
      unevenLighting: unevenLighting,
      warnings: warnings,
      retakeRecommended: retake,
      cropAttempted: crop.suggested,
      cropApplied: false,
      cropLeft: crop.left,
      cropTop: crop.top,
      cropRight: crop.right,
      cropBottom: crop.bottom,
      originalWidth: width,
      originalHeight: height,
      processedWidth: width,
      processedHeight: height,
    );
  }

  static _CropSuggestion _suggestCrop(Float64List luma, int width, int height) {
    const none = _CropSuggestion(false, 0, 0, 1, 1);
    if (width < 80 || height < 80) return none;
    final borderWidth = (width * 0.02).ceil().clamp(2, 20);
    final borderHeight = (height * 0.02).ceil().clamp(2, 20);
    final border = <double>[];
    final borderStepX = (width ~/ 120).clamp(1, 1000);
    final borderStepY = (height ~/ 120).clamp(1, 1000);
    for (var y = 0; y < height; y += borderStepY) {
      for (var x = 0; x < width; x += borderStepX) {
        if (x < borderWidth ||
            x >= width - borderWidth ||
            y < borderHeight ||
            y >= height - borderHeight) {
          border.add(luma[y * width + x]);
        }
      }
    }
    if (border.isEmpty) return none;
    border.sort();
    final background = border[border.length ~/ 2];
    final threshold = 20.0;
    final rowCounts = List<int>.filled(height, 0);
    final columnCounts = List<int>.filled(width, 0);
    var maskCount = 0;
    final stepX = (width ~/ 300).clamp(1, 1000);
    final stepY = (height ~/ 300).clamp(1, 1000);
    var sampled = 0;
    for (var y = 0; y < height; y += stepY) {
      for (var x = 0; x < width; x += stepX) {
        sampled++;
        if ((luma[y * width + x] - background).abs() > threshold) {
          maskCount++;
          rowCounts[y]++;
          columnCounts[x]++;
        }
      }
    }
    if (sampled == 0) return none;
    final coverage = maskCount / sampled;
    // Text on a full page is sparse; a real page on a distinct desk is dense.
    if (coverage < 0.28 || coverage > 0.94) return none;

    final rowMin = (sampled / (height / stepY) * 0.06).ceil();
    final colMin = (sampled / (width / stepX) * 0.06).ceil();
    var top = -1, bottom = -1, left = -1, right = -1;
    for (var y = 0; y < height; y += stepY) {
      if (rowCounts[y] >= rowMin) {
        if (top == -1) top = y;
        bottom = y;
      }
    }
    for (var x = 0; x < width; x += stepX) {
      if (columnCounts[x] >= colMin) {
        if (left == -1) left = x;
        right = x;
      }
    }
    if (top < 0 || left < 0 || bottom <= top || right <= left) return none;

    final padX = (width * 0.035).ceil();
    final padY = (height * 0.035).ceil();
    var cropLeft = (left - padX).clamp(0, width - 1);
    var cropTop = (top - padY).clamp(0, height - 1);
    var cropRight = (right + stepX + padX).clamp(1, width);
    var cropBottom = (bottom + stepY + padY).clamp(1, height);
    if (cropRight <= cropLeft || cropBottom <= cropTop) return none;

    final edgeMarginX = (width * 0.015).ceil();
    final edgeMarginY = (height * 0.015).ceil();
    // If the detected region touches the frame, keep the full image to avoid
    // cutting handwriting or annotations near the page edge.
    if (left <= edgeMarginX ||
        top <= edgeMarginY ||
        right >= width - edgeMarginX - stepX ||
        bottom >= height - edgeMarginY - stepY) {
      return none;
    }
    final cropArea =
        ((cropRight - cropLeft) / width) * ((cropBottom - cropTop) / height);
    if (cropArea > 0.94 || cropArea < 0.25) return none;
    if (1 - cropArea < 0.05) return none;
    return _CropSuggestion(
      true,
      cropLeft / width,
      cropTop / height,
      cropRight / width,
      cropBottom / height,
    );
  }

  static String? _formatFromSignature(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'webp';
    }
    return null;
  }

  static bool _extensionMatches(String extension, String format) =>
      extension.toLowerCase() == format ||
      (format == 'jpeg' && extension.toLowerCase() == 'jpg');
}

String? _validateImageArguments(List<Object> arguments) =>
    DiaryImageService.validateBytes(
      arguments[0] as List<int>,
      arguments[1] as String,
    );
