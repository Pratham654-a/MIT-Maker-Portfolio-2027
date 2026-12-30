import '../master_c/labels.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:crypto/crypto.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../database_helper.dart';
import '../reminder_scheduling.dart';
import '../settings_service.dart';
import 'diary_duplicate_detector.dart';
import 'diary_extractor.dart';
import 'diary_image_service.dart';
import 'diary_import_service.dart';
import 'diary_models.dart';
import 'diary_ocr_provider.dart';
import 'diary_platform_image_picker.dart';

class DiaryMigrationScreen extends StatefulWidget {
  const DiaryMigrationScreen({
    super.key,
    this.ocrProvider,
    this.imageService,
    this.importService,
    this.imagePicker,
    this.existingCases,
    this.existingClients,
    this.settingsService,
  });

  final DiaryOcrProvider? ocrProvider;
  final DiaryImageService? imageService;
  final DiaryImportService? importService;
  final ImagePicker? imagePicker;
  final List<DiaryCaseRecord>? existingCases;
  final List<DiaryClientRecord>? existingClients;
  final SettingsService? settingsService;

  @override
  State<DiaryMigrationScreen> createState() => _DiaryMigrationScreenState();
}

class _DiaryMigrationScreenState extends State<DiaryMigrationScreen> {
  static const _navy = Color(0xFF49369D);
  static const _gold = Color(0xFF49369D);

  late final DiaryPlatformImagePicker _platformPicker;
  final _textController = TextEditingController();
  final _extractor = DiaryExtractor();
  final _duplicateDetector = DiaryDuplicateDetector();
  late final DiaryImageService _imageService;
  late final DiaryOcrProvider _ocrProvider;
  late final DiaryImportService _importService;
  late final SettingsService _settingsService;

  DiaryImageAsset? _asset;
  AppSettings _settings = const AppSettings();
  DiaryOcrScript _script = DiaryOcrScript.latin;
  String _inputMode = 'printed';
  int _quarterTurns = 0;
  bool _autoCrop = true;
  bool _showOriginalPreview = false;
  bool _cropConfirmed = false;

  ResizeImage _preview(File file) => ResizeImage(
    FileImage(file),
    width: 1100,
    height: 1100,
    policy: ResizeImagePolicy.fit,
  );

  Future<void> _evictImages(DiaryImageAsset asset) async {
    await _preview(asset.processed).evict();
    await _preview(asset.original).evict();
  }

  bool _isReprocessing = false;
  int _previewRevision = 0;
  DiaryImageAnalysis? _analysis;
  List<DiaryEntryDraft> _drafts = [];
  List<int> _sourceIndexes = [];
  List<int?> _caseChoices = [];
  List<int?> _clientChoices = [];
  List<bool> _createClients = [];
  List<bool> _confirmDuplicates = [];
  List<bool> _selected = [];
  List<List<DiaryDuplicate>> _duplicateMatches = [];
  List<DiaryCaseRecord> _cases = [];
  List<DiaryClientRecord> _clients = [];
  bool _recordsReady = false;
  bool _recordsFailed = false;
  bool _isStaging = false;
  bool _isRecognizing = false;
  bool _isImporting = false;
  String? _ocrError;
  int _draftRevision = 0;

  @override
  void initState() {
    super.initState();
    _imageService = widget.imageService ?? DiaryImageService();
    _ocrProvider = widget.ocrProvider ?? GoogleMlKitOfflineOcrProvider();
    _importService = widget.importService ?? DiaryImportService();
    _settingsService = widget.settingsService ?? SettingsService.instance;
    _platformPicker = DiaryPlatformImagePicker();
    if (widget.existingCases != null && widget.existingClients != null) {
      _cases = widget.existingCases!;
      _clients = widget.existingClients!;
      _recordsReady = true;
    } else {
      unawaited(_loadRecords());
    }
    unawaited(_loadSettings());
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await _settingsService.load();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _autoCrop = settings.autoCrop;
        _inputMode = settings.diaryInputMode;
        _script = settings.diaryScript == 'devanagari'
            ? DiaryOcrScript.devanagari
            : DiaryOcrScript.latin;
      });
    } catch (_) {
      // Defaults keep the diary workflow usable if preferences are unavailable.
    }
  }

  Future<void> _loadRecords() async {
    try {
      final cases = await DatabaseHelper.instance.getCases();
      final clients = await DatabaseHelper.instance.getClients();
      if (!mounted) return;
      setState(() {
        _cases = cases.map(_caseRecord).toList();
        _clients = clients
            .map(
              (client) => DiaryClientRecord(
                id: client['id'] as int,
                name: client['name']?.toString() ?? '',
              ),
            )
            .toList();
        _recordsReady = true;
        _recordsFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _recordsReady = false;
        _recordsFailed = true;
      });
    }
  }

  DiaryCaseRecord _caseRecord(Map<String, Object?> row) => DiaryCaseRecord(
    id: row['id'] as int,
    caseNumber: row['caseNumber']?.toString() ?? '',
    clientName: row['clientName']?.toString() ?? '',
    courtName: row['courtName']?.toString() ?? '',
    caseType: row['caseType']?.toString(),
    caseYear: row['caseYear'] as int?,
    cnrNumber: row['cnrNumber']?.toString(),
    hearingDate: row['hearingDate']?.toString(),
    clientId: row['clientId'] as int?,
  );

  Future<void> _pickImage(ImageSource source) async {
    if (_isStaging || _isRecognizing || _isImporting || _isReprocessing) return;
    if (_textController.text.trim().isNotEmpty || _drafts.isNotEmpty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Replace this draft?'),
          content: const Text(
            'Choosing a new image will clear the current transcription and reviewed fields.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep draft'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Choose image'),
            ),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    setState(() => _isStaging = true);
    DiaryImageAsset? staged;
    try {
      final managedPickerCopy =
          widget.imagePicker == null && _platformPicker.ownsTemporaryCopies;
      final picked =
          await (widget.imagePicker?.pickImage(source: source) ??
              _platformPicker.pickImage(source));
      if (!mounted) {
        if (managedPickerCopy && picked != null) {
          await _imageService.discardPickerCopy(picked);
        }
        return;
      }
      if (picked == null) {
        setState(() => _isStaging = false);
        return;
      }
      setState(() {
        _isStaging = true;
        _ocrError = null;
      });
      staged = await _imageService.stage(
        picked,
        removePickerTemporaryFile: managedPickerCopy,
        autoCrop: _autoCrop,
      );
      if (!mounted) {
        await _imageService.cleanup(staged);
        return;
      }
      final previous = _asset;
      if (previous != null) {
        await _evictImages(previous);
      }
      await _imageService.cleanup(previous);
      if (!mounted) {
        await _imageService.cleanup(staged);
        return;
      }
      final ready = staged;
      setState(() {
        _asset = ready;
        _analysis = ready.analysis;
        _cropConfirmed = false;
        _quarterTurns = 0;
        _showOriginalPreview = false;
        _previewRevision++;
        _textController.clear();
        _clearDrafts();
        _isStaging = false;
      });
    } on PlatformException catch (error) {
      await _cleanupStagedImage(staged);
      if (!mounted) return;
      setState(() => _isStaging = false);
      _showMessage(switch (error.code) {
        'picker_denied' || 'image_access_denied' || 'camera_access_denied' =>
          'Access denied. Check device permissions or type the entry.',
        'no_picker' => 'No compatible camera or picker. Type the entry below.',
        _ => 'Image unavailable. Try again or type the entry.',
      });
    } on FormatException catch (error) {
      await _cleanupStagedImage(staged);
      if (!mounted) return;
      setState(() => _isStaging = false);
      _showMessage(error.message.toString());
    } catch (_) {
      await _cleanupStagedImage(staged);
      if (!mounted) return;
      setState(() => _isStaging = false);
      _showMessage('Unable to use that image. Choose a JPEG, PNG, or WebP.');
    }
  }

  Future<void> _cleanupStagedImage(DiaryImageAsset? asset) async {
    try {
      await _imageService.cleanup(asset);
    } catch (_) {
      debugPrint('Diary migration temporary image cleanup failed.');
    }
  }

  bool get _canAdjustImage =>
      _asset != null &&
      !_isStaging &&
      !_isReprocessing &&
      !_isRecognizing &&
      !_isImporting;

  Future<void> _applyAdjustments({
    required int quarterTurns,
    required bool autoCrop,
  }) async {
    final asset = _asset;
    if (asset == null || _isReprocessing) return;
    final previousTurns = _quarterTurns;
    final previousAutoCrop = _autoCrop;
    final previousAnalysis = _analysis;
    setState(() {
      _quarterTurns = quarterTurns;
      _autoCrop = autoCrop;
      _isReprocessing = true;
    });
    try {
      final analysis = await _imageService.reprocess(
        asset,
        quarterTurns: quarterTurns,
        applyAutoCrop: autoCrop,
      );
      if (!mounted || !identical(_asset, asset)) return;
      await _preview(asset.processed).evict();
      if (!mounted || !identical(_asset, asset)) return;
      setState(() {
        _analysis = analysis;
        _showOriginalPreview = false;
        _cropConfirmed = false;
        _previewRevision++;
        _isReprocessing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _quarterTurns = previousTurns;
        _autoCrop = previousAutoCrop;
        _analysis = previousAnalysis;
        _isReprocessing = false;
      });
      _showMessage(
        'Image adjustments could not be applied. Showing previous preview.',
      );
    }
  }

  Future<void> _rotateImage(int quarterTurns) async {
    if (!_canAdjustImage) return;
    await _applyAdjustments(
      quarterTurns: (_quarterTurns + quarterTurns) % 4,
      autoCrop: _autoCrop,
    );
  }

  Future<void> _resetImageAdjustments() async {
    if (!_canAdjustImage) return;
    if (!mounted) return;
    setState(() => _showOriginalPreview = false);
    await _applyAdjustments(quarterTurns: 0, autoCrop: false);
  }

  Future<void> _setAutoCrop(bool value) async {
    if (!_canAdjustImage) {
      setState(() => _autoCrop = value);
      return;
    }
    await _applyAdjustments(quarterTurns: _quarterTurns, autoCrop: value);
  }

  Future<void> _recognizeText() async {
    final asset = _asset;
    if (asset == null ||
        !_canAdjustImage ||
        (_analysis?.cropApplied == true && !_cropConfirmed)) {
      return;
    }
    if (_textController.text.trim().isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Replace transcription and field review?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep edits'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Run OCR'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    setState(() {
      _isRecognizing = true;
      _ocrError = null;
    });
    try {
      final text = await _ocrProvider.recognize(
        asset.processed,
        script: _script,
      );
      if (!mounted) return;
      if (text.trim().isNotEmpty) {
        _textController.text = text;
        _clearDrafts();
      }
      setState(() => _isRecognizing = false);
      if (text.trim().isEmpty) {
        setState(
          () => _ocrError =
              'No text was recognized. Enter a manual transcription below.',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRecognizing = false;
        _ocrError = 'On-device OCR could not read this image. You can enter a manual transcription.';
      });
    }
  }

  void _extractEntries() {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      _showMessage('Enter a transcription before extracting fields.');
      return;
    }
    final sections = text
        .split(RegExp(r'\r?\n\s*(?:-{3,}|={3,}|\*{3,})\s*\r?\n'))
        .where((section) => section.trim().isNotEmpty)
        .toList();
    final drafts = sections.map(_extractor.extract).toList();
    setState(() {
      _draftRevision++;
      _drafts = drafts;
      _sourceIndexes = List.generate(drafts.length, (index) => index);
      _selected = List.filled(drafts.length, true, growable: true);
      _caseChoices = List<int?>.generate(drafts.length, (index) {
        return _matches(drafts[index]).isEmpty ? -1 : null;
      });
      _clientChoices = List.filled(drafts.length, null, growable: true);
      _createClients = List.filled(drafts.length, false, growable: true);
      _confirmDuplicates = List.filled(drafts.length, false, growable: true);
      _duplicateMatches = List.generate(
        drafts.length,
        (index) => _matches(drafts[index]),
      );
    });
  }

  List<DiaryDuplicate> _matches(DiaryEntryDraft draft) =>
      _duplicateDetector.findMatches(draft, _cases);

  void _clearDrafts() {
    _drafts = [];
    _sourceIndexes = [];
    _caseChoices = [];
    _clientChoices = [];
    _createClients = [];
    _confirmDuplicates = [];
    _selected = [];
    _duplicateMatches = [];
  }

  void _addManualEntry() {
    final nextIndex = _sourceIndexes.isEmpty
        ? 0
        : _sourceIndexes.reduce((a, b) => a > b ? a : b) + 1;
    setState(() {
      _draftRevision++;
      _drafts.add(_extractor.extract(''));
      _sourceIndexes.add(nextIndex);
      _caseChoices.add(-1);
      _clientChoices.add(null);
      _createClients.add(false);
      _confirmDuplicates.add(false);
      _selected.add(true);
      _duplicateMatches.add(const []);
    });
  }

  void _removeEntry(int index) {
    setState(() {
      _drafts.removeAt(index);
      _sourceIndexes.removeAt(index);
      _caseChoices.removeAt(index);
      _clientChoices.removeAt(index);
      _createClients.removeAt(index);
      _confirmDuplicates.removeAt(index);
      _selected.removeAt(index);
      _duplicateMatches.removeAt(index);
    });
  }

  void _refreshMatches(int index) {
    final matches = _matches(_drafts[index]);
    final newMatch = matches.any(
      (m) => !_duplicateMatches[index].any(
        (prior) => prior.record.id == m.record.id,
      ),
    );
    setState(() {
      _confirmDuplicates[index] = false;
      _duplicateMatches[index] = matches;
      if (newMatch && _caseChoices[index] == -1) {
        _caseChoices[index] = null;
        _confirmDuplicates[index] = false;
      } else if (matches.isEmpty && _caseChoices[index] == null) {
        _caseChoices[index] = -1;
      }
    });
  }

  bool get _canImport {
    if (!_recordsReady ||
        _recordsFailed ||
        _isStaging ||
        _isImporting ||
        _isRecognizing ||
        _isReprocessing) {
      return false;
    }
    for (var index = 0; index < _drafts.length; index++) {
      if (!_selected[index]) continue;
      final choice = _caseChoices[index];
      if (choice == null ||
          (_drafts[index].taskDeadline != null &&
              _drafts[index].taskTitle.trim().isEmpty)) {
        return false;
      }
      if (choice == -1) {
        if (_drafts[index].caseNumber.trim().isEmpty ||
            _drafts[index].courtName.trim().isEmpty ||
            (_drafts[index].cnrNumber.trim().isNotEmpty &&
                !RegExp(r'^[A-Z0-9]{16}$')
                    .hasMatch(_drafts[index].cnrNumber.toUpperCase())) ||
            (_drafts[index].caseYearText.trim().isNotEmpty &&
                _drafts[index].caseYear == null) ||
            (!_createClients[index] && _clientChoices[index] == null) ||
            (_createClients[index] &&
                _drafts[index].clientName.trim().isEmpty) ||
            (_duplicateMatches[index].isNotEmpty &&
                !_confirmDuplicates[index])) {
          return false;
        }
      }
    }
    return _selected.any((selected) => selected);
  }

  List<String> _missingFields(int index) {
    final draft = _drafts[index];
    final choice = _caseChoices[index];
    final missing = <String>[];
    if (choice == null) {
      missing.add('case target');
      return missing;
    }
    if (choice == -1) {
      if (draft.caseNumber.trim().isEmpty) missing.add('case number');
      if (draft.courtName.trim().isEmpty) missing.add('court name');
      if (_createClients[index]) {
        if (draft.clientName.trim().isEmpty) missing.add('client name');
      } else if (_clientChoices[index] == null) {
        missing.add('client selection');
      }
      if (draft.cnrNumber.trim().isNotEmpty &&
          !RegExp(r'^[A-Z0-9]{16}$').hasMatch(draft.cnrNumber.toUpperCase())) {
        missing.add('valid CNR number');
      }
      if (draft.caseYearText.trim().isNotEmpty && draft.caseYear == null) {
        missing.add('valid case year');
      }
      if (_duplicateMatches[index].isNotEmpty && !_confirmDuplicates[index]) {
        missing.add('duplicate review confirmation');
      }
    }
    if (draft.taskDeadline != null && draft.taskTitle.trim().isEmpty) {
      missing.add('task title for the deadline');
    }
    return missing;
  }

  String _targetLabel(int index) {
    final choice = _caseChoices[index];
    final draft = _drafts[index];
    if (choice != null && choice > 0) {
      final record = _cases.firstWhere((r) => r.id == choice);
      return 'Existing #$choice • ${record.caseNumber} • ${record.courtName} • ${record.clientName}';
    }
    final clientId = _clientChoices[index];
    final name = clientId == null
        ? draft.clientName
        : _clients.firstWhere((c) => c.id == clientId).name;
    return 'New case • ${draft.caseNumber} • ${draft.courtName} • $name';
  }

  Future<void> _approveAndImport() async {
    if (!_canImport || ModalRoute.of(context)?.isCurrent != true) return;
    final selectedCount = _selected.where((selected) => selected).length;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Approve diary import'),
        content: Text(
          'Import $selectedCount selected ${selectedCount == 1 ? 'entry' : 'entries'} '
          'into your local case records?\n\n'
          '${[for (var i = 0; i < _drafts.length; i++)
            if (_selected[i]) _targetLabel(i)].join("\n")}\n\n'
          'The reviewed fields and notes you selected will be saved. '
          'The diary image and full recognized text will not be retained.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Review again'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Approve and import'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted || !_canImport) return;

    final legacyFingerprint = sha256
        .convert(utf8.encode(_textController.text))
        .toString();
    final textFingerprint = sha256
        .convert(
          utf8.encode(
            DiaryExtractor.normalizeDigits(
              _textController.text
                  .trim()
                  .replaceAll(RegExp(r'[ \t]+'), ' ')
                  .replaceAll('\r\n', '\n'),
            ),
          ),
        )
        .toString();
    final fingerprint = _asset?.fingerprint ?? textFingerprint;
    final entries = <ApprovedDiaryEntry>[];
    for (var index = 0; index < _drafts.length; index++) {
      if (!_selected[index]) continue;
      final selectedCase = _caseChoices[index]!;
      entries.add(
        ApprovedDiaryEntry(
          draft: _drafts[index],
          sourceFingerprint: fingerprint,
          legacyFingerprint: _asset == null ? legacyFingerprint : null,
          reviewedDuplicateIds: _duplicateMatches[index]
              .map((m) => m.record.id)
              .toSet(),
          reviewedCase: selectedCase == -1
              ? null
              : _cases.firstWhere((record) => record.id == selectedCase),
          entryIndex: _sourceIndexes[index],
          existingCaseId: selectedCase == -1 ? null : selectedCase,
          existingClientId: _clientChoices[index],
          createClient: selectedCase == -1 && _createClients[index],
          confirmNewCaseDespiteDuplicate:
              selectedCase == -1 &&
              _duplicateMatches[index].isNotEmpty &&
              _confirmDuplicates[index],
        ),
      );
    }

    setState(() => _isImporting = true);
    try {
      final result = await _importService.importApproved(
        entries,
        approvalConfirmed: true,
      );
      await safeSyncLocalReminders();
      try {
        if (_asset != null) await _evictImages(_asset!);
        await _imageService.cleanup(_asset);
        _asset = null;
      } catch (_) {
        if (mounted) {
          _showMessage(
            'Entries imported, but temporary image cleanup failed. '
            'The file will be retried when this screen closes.',
          );
        }
      }
      if (!mounted) return;
      final imported = result.diaryEntryIds.length;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Diary import complete'),
          content: Text(
            'Imported $imported approved ${imported == 1 ? 'entry' : 'entries'}.\n\n'
            'New clients: ${result.createdClientIds.length}\n'
            'New tasks: ${result.createdTaskIds.length}\n'
            'Reviewed entries recorded: $imported\n\n'
            'Reopen the diary to link another hearing to the same case. '
            'Only reviewed fields were imported. Check any cleanup warnings.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported $imported approved '
            '${imported == 1 ? 'entry' : 'entries'}.',
          ),
        ),
      );
      setState(() => _isImporting = false);
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _isImporting = false);
      final message = error is DiaryDuplicateImportException
          ? error.message
          : 'Import failed; no selected entry was saved. Review and try again.';
      _showMessage(message);
    }
  }

  Future<void> _selectDate(
    int index,
    DiaryField field,
    DateTime? current,
  ) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime(now.year, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (date == null || !mounted) return;
    setState(() {
      _drafts[index].evidence[field] = const FieldEvidence(
        ExtractionCertainty.reviewRequired,
        source: 'Manually selected by the advocate.',
      );
      if (field == DiaryField.hearingDate) {
        _drafts[index].hearingDate = date;
      } else {
        _drafts[index].taskDeadline = date;
      }
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _cleanupOnDispose(DiaryImageAsset asset) async {
    try {
      await _evictImages(asset);
      await _imageService.cleanup(asset);
    } catch (_) {
      debugPrint('Diary migration temporary image cleanup failed.');
    }
  }

  @override
  void dispose() {
    final asset = _asset;
    if (asset != null) unawaited(_cleanupOnDispose(asset));
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isImporting && !_isReprocessing && !_isRecognizing,
      child: AbsorbPointer(
        absorbing:
            _isImporting || _isRecognizing || _isStaging || _isReprocessing,
        child: Scaffold(
          appBar: AppBar(
            title: Text(PracticeLabels.of(context, 'Diary Migration')),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _progress(),
              const SizedBox(height: 8),
              _introCard(),
              const SizedBox(height: 12),
              _sectionCard(
                title: PracticeLabels.of(context, '1. Import a diary image'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _isStaging
                              ? null
                              : () => _pickImage(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: Text(PracticeLabels.of(context, 'Take photo')),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isStaging
                              ? null
                              : () => _pickImage(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: Text(
                            PracticeLabels.of(context, 'Choose from gallery'),
                          ),
                        ),
                      ],
                    ),
                    if (_isStaging) const LinearProgressIndicator(),
                    if (_asset case final asset?) ...[
                      if (_analysis case final analysis?) ...[
                        if (_settings.qualityWarnings) ...[
                          if (analysis.warnings.isNotEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade50,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.amber.shade200,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Image quality check (heuristic, not OCR accuracy)',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  for (final warning in analysis.warnings)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        '- $warning',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Sharpness measure: '
                                    '${analysis.sharpnessScore.toStringAsFixed(1)} '
                                    '(higher is sharper; heuristic only)',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.black54,
                                    ),
                                  ),
                                  if (analysis.retakeRecommended)
                                    const Padding(
                                      padding: EdgeInsets.only(top: 4),
                                      child: Text(
                                        'Retake the photo if possible. Manual transcription remains available.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.deepOrange,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 8),
                        ],
                        Text(
                          analysis.cropApplied
                              ? 'Automatic crop applied to the OCR preview. Check that edge text is included.'
                              : _autoCrop
                              ? 'No crop applied (safe fallback keeps the full page).'
                              : 'Automatic crop is off. Full page is used.',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: InteractiveViewer(
                          minScale: 1,
                          maxScale: 4,
                          child: Image(
                            image: _preview(
                              _showOriginalPreview
                                  ? asset.original
                                  : asset.processed,
                            ),
                            key: ValueKey(
                              'diary-preview-$_previewRevision-'
                              '${_showOriginalPreview ? 'original' : 'processed'}',
                            ),
                            semanticLabel: _showOriginalPreview
                                ? 'Original diary image'
                                : 'Processed diary preview',
                            errorBuilder: (_, error, stack) => const Text(
                              'Preview unavailable. Check the image or type the entry.',
                            ),
                            height: 260,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Pinch to zoom and pan the preview. The original photo is never modified.',
                        style: TextStyle(fontSize: 11, color: Colors.black54),
                      ),
                      if (_analysis?.cropApplied == true)
                        CheckboxListTile(
                          key: const ValueKey('confirm-diary-crop'),
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'I checked the cropped preview and all edge text is visible.',
                          ),
                          subtitle: const Text(
                            'Confirm before OCR, or turn off cropping to read the full page.',
                          ),
                          value: _cropConfirmed,
                          onChanged: _showOriginalPreview
                              ? null
                              : (v) =>
                                    setState(() => _cropConfirmed = v == true),
                        ),
                      if (_isReprocessing) ...[
                        const SizedBox(height: 6),
                        const LinearProgressIndicator(),
                      ],
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _canAdjustImage
                                ? () => _rotateImage(3)
                                : null,
                            icon: const Icon(Icons.rotate_left),
                            label: const Text('Rotate left'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _canAdjustImage
                                ? () => _rotateImage(1)
                                : null,
                            icon: const Icon(Icons.rotate_right),
                            label: const Text('Rotate right'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _canAdjustImage
                                ? _resetImageAdjustments
                                : null,
                            icon: const Icon(Icons.restart_alt),
                            label: const Text('Reset image adjustments'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => setState(
                              () =>
                                  _showOriginalPreview = !_showOriginalPreview,
                            ),
                            icon: Icon(
                              _showOriginalPreview
                                  ? Icons.photo
                                  : Icons.compare,
                            ),
                            label: Text(
                              _showOriginalPreview
                                  ? 'Show processed preview'
                                  : 'Show original photo',
                            ),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _autoCrop,
                        onChanged: _canAdjustImage
                            ? (value) => _setAutoCrop(value)
                            : null,
                        title: const Text('Automatic page crop'),
                        subtitle: const Text(
                          'Conservative suggestion with padding. Falls back to the full page if unsure.',
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _isStaging || _isReprocessing
                              ? null
                              : () => _pickImage(ImageSource.gallery),
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Replace image'),
                        ),
                      ),
                    ],
                    const Text(
                      'JPEG, PNG or WebP • maximum 10 MB and 16 MP • processed locally',
                      style: TextStyle(color: Colors.black54, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _sectionCard(
                title: PracticeLabels.of(
                  context,
                  '2. Recognize and review text',
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey('input-mode-$_inputMode'),
                      initialValue: _inputMode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Input type',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'printed',
                          child: Text('Printed text'),
                        ),
                        DropdownMenuItem(
                          value: 'handwritten',
                          child: Text('Handwriting (manual review workflow)'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _inputMode = value);
                      },
                    ),
                    if (_inputMode == 'handwritten') ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Handwriting recognition is not reliable on this device. '
                          'Use OCR only as a rough draft, then transcribe or correct '
                          'every field manually. Nothing is imported without approval.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<DiaryOcrScript>(
                      isExpanded: true,
                      initialValue: _script,
                      decoration: const InputDecoration(
                        labelText: 'Text script',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: DiaryOcrScript.latin,
                          child: Text('Latin (English)'),
                        ),
                        DropdownMenuItem(
                          value: DiaryOcrScript.devanagari,
                          child: Text('Devanagari (Hindi / Marathi)'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _script = value);
                      },
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed:
                          !_canAdjustImage ||
                              (_analysis?.cropApplied == true &&
                                  !_cropConfirmed)
                          ? null
                          : _recognizeText,
                      style: FilledButton.styleFrom(
                        backgroundColor: _navy,
                        foregroundColor: Colors.white,
                      ),
                      icon: _isRecognizing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.document_scanner_outlined),
                      label: Text(
                        _isRecognizing
                            ? 'Reading on device...'
                            : 'Run offline OCR',
                      ),
                    ),
                    if (_ocrError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _ocrError!,
                        style: const TextStyle(color: Colors.deepOrange),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Use one hearing per entry. Separate entries with --- on its own line. Editing this text clears the field review.',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      PracticeLabels.of(
                        context,
                        'Recognized text (editable; manual transcription supported)',
                      ),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _textController,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (_) {
                        if (_drafts.isNotEmpty) setState(_clearDrafts);
                      },
                      minLines: 5,
                      maxLines: 12,
                      decoration: const InputDecoration(
                        hintText: '---',
                        alignLabelWithHint: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _recordsReady ? _extractEntries : null,
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('Extract fields for review'),
                    ),
                  ],
                ),
              ),
              if (_recordsFailed) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.error_outline, color: Colors.red),
                    title: const Text('Local records could not be loaded'),
                    trailing: TextButton(
                      onPressed: _loadRecords,
                      child: const Text('Retry'),
                    ),
                  ),
                ),
              ],
              if (_drafts.isNotEmpty) ...[
                const SizedBox(height: 12),
                _sectionCard(
                  title: '3. Correct fields and resolve duplicates',
                  child: Column(
                    children: [
                      for (var index = 0; index < _drafts.length; index++)
                        _entryEditor(index),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _addManualEntry,
                          icon: const Icon(Icons.add),
                          label: const Text('Add a manual entry'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _sectionCard(
                  title: '4. Import preview and explicit approval',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var index = 0; index < _drafts.length; index++)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _selected[index],
                          onChanged: _isImporting
                              ? null
                              : (selected) => setState(
                                  () => _selected[index] = selected ?? false,
                                ),
                          title: Text(
                            _drafts[index].caseNumber.isEmpty
                                ? 'Entry ${index + 1} — case number not found'
                                : 'Entry ${index + 1} — ${_drafts[index].caseNumber}',
                          ),
                          subtitle: Text(
                            [
                              if (_caseChoices[index] != null &&
                                  _caseChoices[index]! > 0)
                                'Existing case #${_caseChoices[index]} • ${_cases.firstWhere((c) => c.id == _caseChoices[index]).courtName}'
                              else if (_drafts[index].clientName.isNotEmpty)
                                'Client: ${_drafts[index].clientName}',
                              if (_drafts[index].hearingDate != null)
                                'Hearing: ${_formatDate(_drafts[index].hearingDate!)}',
                              if (_drafts[index].taskDeadline != null)
                                'Deadline: ${_formatDate(_drafts[index].taskDeadline!)}',
                              if (_drafts[index].taskTitle.isNotEmpty)
                                'Task: ${_drafts[index].taskTitle}',
                            ].join(' • '),
                          ),
                        ),
                      const Text(
                        'Only approved records, selected tasks, hearing dates and reviewed notes are stored locally. '
                        'Images and complete OCR text are temporary.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _canImport ? _approveAndImport : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: _navy,
                          foregroundColor: Colors.white,
                        ),
                        icon: _isImporting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.verified_outlined),
                        label: Text(
                          _isImporting
                              ? 'Importing...'
                              : 'Review and approve selected entries',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progress() {
    final stage = _isImporting
        ? 3
        : _drafts.isNotEmpty
        ? 2
        : _asset != null || _textController.text.isNotEmpty
        ? 1
        : 0;
    const labels = [
      'Select a page or type entries',
      'Prepare and check text',
      'Review entries and duplicates',
      'Importing approved entries',
    ];
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${stage + 1} / 4 · ${PracticeLabels.of(context, labels[stage])}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: _isImporting ? null : (stage + 1) / 4,
            minHeight: 5,
            borderRadius: BorderRadius.circular(6),
          ),
          if (stage == 2)
            Text(
              '${_drafts.length} entries · ${_duplicateMatches.where((items) => items.isNotEmpty).length} with possible matches',
            ),
        ],
      ),
    );
  }

  Widget _introCard() => Card(
    color: const Color(0xffefebff),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            PracticeLabels.of(context, 'Private by design'),
            style: const TextStyle(
              color: _gold,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            PracticeLabels.of(
              context,
              'OCR runs on this device. Review every field; nothing is imported until you approve it.',
            ),
            style: const TextStyle(color: Color(0xff20203a)),
          ),
          const SizedBox(height: 4),
          Text(
            PracticeLabels.of(
              context,
              'Printed text is supported. Handwriting recognition is not guaranteed.',
            ),
            style: const TextStyle(color: Color(0xFF575570), fontSize: 12),
          ),
        ],
      ),
    ),
  );

  Widget _sectionCard({required String title, required Widget child}) => Card(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: _navy,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );

  Widget _entryEditor(int index) {
    final draft = _drafts[index];
    final selectedCase = _caseChoices[index];
    final usingNewCase = selectedCase == -1;
    final matches = _duplicateMatches[index];
    final caseFieldEnabled = usingNewCase;
    final key = '$_draftRevision-${_sourceIndexes[index]}';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Diary entry ${index + 1} · '
                    '${_selected[index] ? 'included in review' : 'excluded'}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Reject this entry',
                  onPressed: () => setState(() => _selected[index] = false),
                  icon: const Icon(Icons.do_not_disturb_alt_outlined),
                ),
                IconButton(
                  tooltip: 'Remove entry',
                  onPressed: () => _removeEntry(index),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (_selected[index] && _missingFields(index).isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Missing or unconfirmed: ${_missingFields(index).join(', ')}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.deepOrange,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            _textEditor(
              key: ValueKey('$key-case-number'),
              draft: draft,
              label: 'Case number',
              field: DiaryField.caseNumber,
              initialValue: draft.caseNumber,
              enabled: caseFieldEnabled,
              onChanged: (value) {
                draft.caseNumber = value;
                _refreshMatches(index);
              },
            ),
            const SizedBox(height: 10),
            _textEditor(
              key: ValueKey('$key-case-type'),
              draft: draft,
              label: 'Case type',
              field: DiaryField.caseType,
              initialValue: draft.caseType,
              enabled: caseFieldEnabled,
              onChanged: (value) {
                draft.caseType = value;
                _refreshMatches(index);
              },
            ),
            const SizedBox(height: 10),
            _textEditor(
              key: ValueKey('$key-case-year'),
              draft: draft,
              label: 'Case year',
              field: DiaryField.caseYear,
              initialValue: draft.caseYearText,
              enabled: caseFieldEnabled,
              keyboardType: TextInputType.number,
              onChanged: (value) {
                draft.caseYearText = value;
                draft.caseYear = int.tryParse(
                  DiaryExtractor.normalizeDigits(value).trim(),
                );
                _refreshMatches(index);
              },
            ),
            const SizedBox(height: 10),
            _textEditor(
              key: ValueKey('$key-cnr'),
              draft: draft,
              label: 'CNR number',
              field: DiaryField.cnrNumber,
              initialValue: draft.cnrNumber,
              enabled: caseFieldEnabled,
              onChanged: (value) {
                draft.cnrNumber = DiaryExtractor.normalizeDigits(value)
                    .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
                    .toUpperCase();
              },
            ),
            const SizedBox(height: 10),
            _textEditor(
              key: ValueKey('$key-client'),
              draft: draft,
              label: 'Client name',
              field: DiaryField.clientName,
              initialValue: draft.clientName,
              enabled: caseFieldEnabled,
              onChanged: (value) {
                draft.clientName = value;
                _refreshMatches(index);
              },
            ),
            const SizedBox(height: 10),
            _textEditor(
              key: ValueKey('$key-court'),
              draft: draft,
              label: 'Court name',
              field: DiaryField.courtName,
              initialValue: draft.courtName,
              enabled: caseFieldEnabled,
              onChanged: (value) {
                draft.courtName = value;
                _refreshMatches(index);
              },
            ),
            const SizedBox(height: 8),
            if (draft.hearingDate != null)
              TextButton(
                onPressed: () => setState(() => draft.hearingDate = null),
                child: const Text('Clear hearing date'),
              ),
            _dateEditor(
              label: 'Hearing date',
              value: draft.hearingDate,
              evidence: draft.evidence[DiaryField.hearingDate],
              onTap: () =>
                  _selectDate(index, DiaryField.hearingDate, draft.hearingDate),
            ),
            const SizedBox(height: 10),
            _textEditor(
              key: ValueKey('$key-task-title'),
              draft: draft,
              label: 'Task title',
              field: DiaryField.taskTitle,
              initialValue: draft.taskTitle,
              onChanged: (value) => setState(() => draft.taskTitle = value),
            ),
            const SizedBox(height: 8),
            if (draft.taskDeadline != null)
              TextButton(
                onPressed: () => setState(() => draft.taskDeadline = null),
                child: const Text('Clear deadline'),
              ),
            _dateEditor(
              label: 'Task deadline',
              value: draft.taskDeadline,
              evidence: draft.evidence[DiaryField.taskDeadline],
              onTap: () => _selectDate(
                index,
                DiaryField.taskDeadline,
                draft.taskDeadline,
              ),
            ),
            const SizedBox(height: 10),
            if (draft.taskDeadline != null && draft.taskTitle.trim().isEmpty)
              const Text(
                'Add a task title or clear the deadline before import.',
              ),
            const Text(
              'These details are saved as diary notes only. No fees or payments will be created.',
            ),
            _textEditor(
              key: ValueKey('$key-opponent'),
              draft: draft,
              label: 'Opposing party',
              field: DiaryField.opponent,
              initialValue: draft.opponent,
              onChanged: (v) => draft.opponent = v,
            ),
            _textEditor(
              key: ValueKey('$key-purpose'),
              draft: draft,
              label: 'Hearing purpose',
              field: DiaryField.purpose,
              initialValue: draft.purpose,
              onChanged: (v) => draft.purpose = v,
            ),
            _textEditor(
              key: ValueKey('$key-stage'),
              draft: draft,
              label: 'Case stage',
              field: DiaryField.stage,
              initialValue: draft.stage,
              onChanged: (v) => draft.stage = v,
            ),
            _textEditor(
              key: ValueKey('$key-feeReference'),
              draft: draft,
              label: 'Fee reference',
              field: DiaryField.feeReference,
              initialValue: draft.feeReference,
              onChanged: (v) => draft.feeReference = v,
            ),
            _textEditor(
              key: ValueKey('$key-notes'),
              draft: draft,
              label: 'Diary notes',
              field: DiaryField.notes,
              initialValue: draft.notes,
              maxLines: 3,
              onChanged: (value) => draft.notes = value,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey('$key-case-choice-$selectedCase'),
              initialValue: selectedCase ?? -2,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Case record',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(
                  value: -2,
                  child: Text('Choose how to resolve this entry'),
                ),
                const DropdownMenuItem(
                  value: -1,
                  child: Text('Create a separate new case'),
                ),
                ..._cases.map(
                  (record) => DropdownMenuItem(
                    value: record.id,
                    child: Text(
                      '#${record.id} • ${record.caseNumber} • ${record.courtName} • ${record.clientName}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (value) {
                setState(() {
                  _caseChoices[index] = value == -2 ? null : value;
                  _createClients[index] = false;
                });
              },
            ),
            if (usingNewCase) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                key: ValueKey('$key-client-choice'),
                initialValue: _clientChoices[index] ?? -1,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Link to existing client',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                    value: -1,
                    child: Text('Select an existing client'),
                  ),
                  ..._clients.map(
                    (client) => DropdownMenuItem(
                      value: client.id,
                      child: Text(client.name),
                    ),
                  ),
                ],
                onChanged: (value) {
                  setState(() {
                    _clientChoices[index] = value == -1 ? null : value;
                    draft.selectedClientId = _clientChoices[index];
                  });
                  _refreshMatches(index);
                },
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _createClients[index],
                onChanged: (value) {
                  setState(() {
                    _createClients[index] = value ?? false;
                    if (value == true) {
                      _clientChoices[index] = null;
                      draft.selectedClientId = null;
                    }
                  });
                  if (value == true) _refreshMatches(index);
                },
                title: const Text('Create a new client from the reviewed name'),
                subtitle: const Text(
                  'No contact details are inferred or copied.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
            if (matches.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Possible matches — ordinary case numbers are not globally unique.',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.deepOrange,
                ),
              ),
              for (final match in matches)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    match.kind == DuplicateKind.exact
                        ? Icons.warning_amber
                        : Icons.help_outline,
                    color: Colors.deepOrange,
                  ),
                  title: Text(
                    '${match.record.caseNumber} • ${match.record.courtName}',
                  ),
                  subtitle: Text(
                    '${match.kind.name} match • ${match.record.clientName}',
                  ),
                ),
              if (usingNewCase)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _confirmDuplicates[index],
                  onChanged: (value) => setState(
                    () => _confirmDuplicates[index] = value ?? false,
                  ),
                  title: const Text(
                    'I reviewed these matches and still want a separate case',
                  ),
                ),
            ],
            if (selectedCase != null && selectedCase > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Existing case selected; existing case and client details will not be overwritten.',
                  style: TextStyle(color: Colors.green.shade800, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _textEditor({
    required Key key,
    required DiaryEntryDraft draft,
    required String label,
    required DiaryField field,
    required String initialValue,
    required ValueChanged<String> onChanged,
    bool enabled = true,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    final evidence = draft.evidence[field];
    return TextFormField(
      key: key,
      initialValue: initialValue,
      enabled: enabled,
      maxLines: maxLines,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        helperText: evidence == null ? null : _evidenceLabel(evidence),
        helperStyle: evidence == null
            ? null
            : TextStyle(color: _evidenceColor(evidence)),
      ),
      onChanged: (value) {
        draft.evidence[field] = const FieldEvidence(
          ExtractionCertainty.reviewRequired,
          source: 'Manually corrected by the advocate.',
        );
        onChanged(value);
      },
    );
  }

  Widget _dateEditor({
    required String label,
    required FieldEvidence? evidence,
    required DateTime? value,
    required VoidCallback onTap,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: const Icon(Icons.calendar_month),
      label: Row(
        children: [
          Expanded(
            child: Text(
              value == null
                  ? '$label — not found'
                  : '$label: ${_formatDate(value)}',
            ),
          ),
          if (evidence != null)
            Flexible(
              child: Text(
                value == null &&
                        evidence.certainty == ExtractionCertainty.reviewRequired
                    ? 'Invalid or unclear date'
                    : _evidenceLabel(evidence),
                style: TextStyle(fontSize: 11, color: _evidenceColor(evidence)),
              ),
            ),
        ],
      ),
    );
  }

  String _evidenceLabel(FieldEvidence evidence) {
    switch (evidence.certainty) {
      case ExtractionCertainty.supported:
        return 'Labeled value — review';
      case ExtractionCertainty.reviewRequired:
        return 'Review evidence';
      case ExtractionCertainty.ambiguous:
        return 'Ambiguous';
      case ExtractionCertainty.missing:
        return 'Not found';
    }
  }

  Color _evidenceColor(FieldEvidence evidence) {
    switch (evidence.certainty) {
      case ExtractionCertainty.supported:
        return Colors.green.shade800;
      case ExtractionCertainty.reviewRequired:
        return Colors.orange.shade900;
      case ExtractionCertainty.ambiguous:
        return Colors.red.shade800;
      case ExtractionCertainty.missing:
        return Colors.grey.shade700;
    }
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
