import 'master_c/labels.dart';

import 'dart:io';

import 'document_access.dart';
import 'master_c/theme/vd_theme.dart';
import 'master_c/widgets/vd_widgets.dart';
import 'master_c/data/workspace_snapshot.dart';

import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

import 'app_config.dart';

import 'database_helper.dart';

class DocumentsScreen extends StatefulWidget {
  final int? caseId, clientId;
  final String? caseNumber;

  const DocumentsScreen({
    super.key,
    this.caseId,
    this.clientId,
    this.caseNumber,
  });

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  List<Map<String, dynamic>> _documents = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String _selectedCategory = 'All Categories';
  bool _hasError = false;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _loadDocuments();
  }

  Future<void> _loadDocuments() async {
    try {
      final documents = await DatabaseHelper.instance.getDocuments();

      if (!mounted) return;

      setState(() {
        _documents = documents
            .where(
              (d) =>
                  (widget.caseId == null || d['caseId'] == widget.caseId) &&
                  (widget.clientId == null || d['clientId'] == widget.clientId),
            )
            .toList();
        _isLoading = false;
        _hasError = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  Future<String?> _selectCategory() async {
    final categories = [
      'General',
      'Petition',
      'Legal Notice',
      'Evidence',
      'Court Order',
      'Judgment',
      'Affidavit',
      'Agreement',
      'Vakalatnama',
      'Other',
    ];

    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text('Select Document Category'),
          children: categories.map((category) {
            return SimpleDialogOption(
              onPressed: () {
                Navigator.pop(dialogContext, category);
              },
              child: Text(category),
            );
          }).toList(),
        );
      },
    );
  }

  Future<int?> _selectCase() async {
    final cases = (await DatabaseHelper.instance.getCases()).where(
      (row) => widget.clientId == null || row['clientId'] == widget.clientId,
    );

    if (!mounted) return null;

    return showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text('Link to Court Case'),
          children: [
            if (widget.clientId == null)
              SimpleDialogOption(
                onPressed: () {
                  Navigator.pop(dialogContext, -1);
                },
                child: const Text('No Case (General Document)'),
              ),
            ...cases.map((courtCase) {
              return SimpleDialogOption(
                onPressed: () {
                  Navigator.pop(dialogContext, courtCase['id'] as int);
                },
                child: ListTile(
                  leading: const Icon(Icons.folder_open),
                  title: Text(courtCase['caseNumber'].toString()),
                  subtitle: Text(courtCase['clientName'].toString()),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  Future<void> _deleteDocument(Map<String, dynamic> document) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete Document'),
          content: Text(
            'Are you sure you want to delete "${document['name']}" from VakilDesk?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(PracticeLabels.of(context, 'Cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete', style: TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    bool recordDeleted = false;

    try {
      final appDirectory = await getApplicationDocumentsDirectory();
      final vaultPath = p.normalize(
        p.join(appDirectory.path, AppConfig.current.documentVaultDirectoryName),
      );

      final file = File(document['filePath'].toString());

      if (!p.isWithin(vaultPath, p.normalize(file.absolute.path)) ||
          (await file.exists() && !await isVaultFile(appDirectory, file))) {
        throw StateError('Invalid document path');
      }

      final deleted = await DatabaseHelper.instance.deleteDocument(
        document['id'] as int,
      );

      if (deleted == 0) {
        throw StateError('Document not found');
      }

      recordDeleted = true;

      if (await file.exists()) {
        await file.delete();
      }

      if (!mounted) return;

      await _loadDocuments();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Document deleted successfully')),
      );
    } catch (e) {
      if (!mounted) return;

      await _loadDocuments();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            recordDeleted
                ? 'Record removed, but file cleanup failed'
                : 'Unable to delete document',
          ),
        ),
      );
    }
  }

  Future<void> _renameDocument(Map<String, dynamic> document) async {
    String newName = document['name'].toString();

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Rename Document'),
          content: TextFormField(
            initialValue: newName,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Document Name',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) {
              newName = value;
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(PracticeLabels.of(context, 'Cancel')),
            ),
            TextButton(
              onPressed: () {
                if (newName.trim().isEmpty) return;
                Navigator.pop(dialogContext, newName.trim());
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    if (result == null || !mounted) return;

    try {
      final updated = await DatabaseHelper.instance.renameDocument(
        document['id'] as int,
        result,
      );

      if (updated == 0) {
        throw StateError('Document not found');
      }

      if (!mounted) return;

      await _loadDocuments();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Document renamed successfully')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to rename document')),
      );
    }
  }

  Future<void> _importDocument() async {
    if (_isImporting) return;

    setState(() => _isImporting = true);

    Directory? storageFolder;
    bool saved = false;

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
      );

      if (result.isEmpty || !mounted) return;
      final category = await _selectCategory();
      if (category == null || !mounted) return;
      final selectedCaseId = widget.caseId ?? await _selectCase();
      if (selectedCaseId == null || !mounted) return;
      final selectedFile = result.first;
      final sourcePath = selectedFile.path;

      if (sourcePath == null) {
        throw Exception('File unavailable');
      }

      final appDirectory = await getApplicationDocumentsDirectory();

      final vaultDirectory = Directory(
        p.join(appDirectory.path, AppConfig.current.documentVaultDirectoryName),
      );

      await vaultDirectory.create(recursive: true);
      if (!p.equals(
        await vaultDirectory.resolveSymbolicLinks(),
        p.join(
          await appDirectory.resolveSymbolicLinks(),
          AppConfig.current.documentVaultDirectoryName,
        ),
      )) {
        throw StateError('Invalid vault');
      }

      storageFolder = await vaultDirectory.createTemp('doc_');

      final fileName = p.basename(selectedFile.name);
      if (fileName != selectedFile.name ||
          fileName.contains('\\') ||
          !const {
            '.pdf',
            '.jpg',
            '.jpeg',
            '.png',
          }.contains(p.extension(fileName).toLowerCase())) {
        throw const FormatException('Unsupported document');
      }

      final savedFile = await File(sourcePath)
          .copy(p.join(storageFolder.path, fileName));

      await DatabaseHelper.instance.insertDocument({
        'caseId': selectedCaseId == -1 ? null : selectedCaseId,
        'name': fileName,
        'filePath': savedFile.path,
        'category': category,
        'addedAt': DateTime.now().toIso8601String(),
      });

      saved = true;

      await _loadDocuments();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Document imported successfully')),
      );
    } catch (e) {
      if (!saved && storageFolder != null) {
        try {
          await storageFolder.delete(recursive: true);
        } catch (_) {}
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to import document')),
      );
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  Future<void> _preview(Map<String, dynamic> doc) async {
    final file = File(doc['filePath'].toString());
    bool valid = false;
    try {
      valid =
          p.isAbsolute(file.path) &&
          await isVaultFile(await getApplicationDocumentsDirectory(), file);
    } catch (_) {
      valid = false;
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final photo = const {
      '.png',
      '.jpg',
      '.jpeg',
    }.contains(p.extension(file.path).toLowerCase());
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(doc['name'].toString()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!valid)
              VdInfoBanner(
                tone: VdTone.warning,
                icon: Icons.broken_image_outlined,
                message: PracticeLabels.of(
                  context,
                  'File unavailable. Check the original and import another copy if needed.',
                ),
              )
            else if (photo)
              Image.file(
                file,
                cacheWidth: 1024,
                errorBuilder: (_, _, _) =>
                    const Text('Image preview unavailable.'),
              )
            else
              Text(
                AppConfig.current.isEvaluation
                    ? 'External viewers are disabled for evaluation documents.'
                    : 'Use a trusted viewer to read this file.',
              ),
            if (parseWorkspaceDate(doc['addedAt']) case final date?)
              VdValueRow(
                label: PracticeLabels.of(context, 'Attached'),
                value: PracticeLabels.date(context, date),
              ),
            VdValueRow(
              label: PracticeLabels.of(context, 'Category'),
              value: doc['category'].toString(),
            ),
            VdValueRow(
              label: 'Case',
              value: doc['caseNumber']?.toString() ?? 'Unlinked',
            ),
            if (doc['clientName'] != null)
              VdValueRow(label: 'Client', value: doc['clientName'].toString()),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(PracticeLabels.of(context, 'Close')),
          ),
          if (valid && !AppConfig.current.isEvaluation)
            FilledButton(
              onPressed: () {
                Navigator.pop(dialog);
                openVaultDocument(context, file.path);
              },
              child: const Text('Open in viewer'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchQuery.trim().toLowerCase();

    final filteredDocuments = _documents.where((document) {
      final name = document['name'].toString().toLowerCase();
      final category = document['category'].toString().toLowerCase();
      final caseNumber = (document['caseNumber'] ?? '')
          .toString()
          .toLowerCase();

      final matchesSearch =
          (document['clientName'] ?? '').toString().toLowerCase().contains(
            query,
          ) ||
          name.contains(query) ||
          category.contains(query) ||
          caseNumber.contains(query);

      final matchesCategory =
          _selectedCategory == 'All Categories' ||
          category == _selectedCategory.toLowerCase();

      return matchesSearch && matchesCategory;
    }).toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isImporting ? null : _importDocument,
        backgroundColor: VdColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.upload_file),
        label: Text(
          _isImporting
              ? 'Importing...'
              : PracticeLabels.of(context, 'Import Document'),
        ),
      ),
      appBar: AppBar(
        title: Text(
          widget.caseNumber == null
              ? PracticeLabels.of(context, 'Document Vault')
              : 'Case: ${widget.caseNumber}',
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 104),
        itemCount:
            1 +
            (_hasError || _isLoading || filteredDocuments.isEmpty
                ? 1
                : filteredDocuments.length),
        itemBuilder: (context, i) {
          if (i == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (value) {
                    setState(() {
                      _searchQuery = value;
                    });
                  },
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: PracticeLabels.of(
                      context,
                      'Search file, client or case',
                    ),
                    hintMaxLines: 2,
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _selectedCategory,
                  isExpanded: true,
                  dropdownColor: Colors.white,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.filter_list),
                    filled: true,
                    fillColor: Colors.white,
                  ),
                  items:
                      [
                        'All Categories',
                        ..._documents
                            .map((doc) => doc['category'].toString())
                            .where((category) => category != 'All Categories')
                            .toSet(),
                        if (_selectedCategory != 'All Categories' &&
                            !_documents.any(
                              (doc) =>
                                  doc['category'].toString() ==
                                  _selectedCategory,
                            ))
                          _selectedCategory,
                      ].map((category) {
                        return DropdownMenuItem<String>(
                          value: category,
                          child: Text(
                            category == 'All Categories'
                                ? PracticeLabels.of(context, category)
                                : category,
                          ),
                        );
                      }).toList(),
                  onChanged: (value) {
                    setState(() {
                      _selectedCategory = value ?? 'All Categories';
                    });
                  },
                ),
                const SizedBox(height: 16),
                VdSectionHeader(
                  title: query.isEmpty
                      ? PracticeLabels.of(context, 'Recent documents')
                      : PracticeLabels.of(context, 'Search results'),
                  subtitle:
                      '${filteredDocuments.length} ${filteredDocuments.length == 1 ? PracticeLabels.of(context, 'file') : PracticeLabels.of(context, 'files')} · ${PracticeLabels.of(context, 'newest first')}',
                ),
              ],
            );
          }
          if (_isLoading) return const LinearProgressIndicator();
          if (_hasError) {
            return VdErrorState(
              message: PracticeLabels.of(context, 'Unable to load documents.'),
              onRetry: _loadDocuments,
            );
          }
          if (filteredDocuments.isEmpty) {
            return VdEmptyState(
              icon: Icons.folder_open,
              title: _documents.isEmpty
                  ? PracticeLabels.of(context, 'No documents yet')
                  : PracticeLabels.of(context, 'No matching documents found'),
              message: _documents.isEmpty
                  ? PracticeLabels.of(
                      context,
                      'Import a PDF or photo to start your vault.',
                    )
                  : PracticeLabels.of(
                      context,
                      'Try another category or search term.',
                    ),
            );
          }
          final document = filteredDocuments[i - 1];
          final date = parseWorkspaceDate(document['addedAt']);
          final ext = p
              .extension(document['filePath'].toString())
              .toLowerCase();
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              onTap: () => _preview(document),
              onLongPress: () => _renameDocument(document),
              leading: CircleAvatar(
                backgroundColor: VdColors.lavender,
                child: Icon(
                  ext == '.pdf'
                      ? Icons.picture_as_pdf_outlined
                      : const {'.jpg', '.jpeg', '.png'}.contains(ext)
                      ? Icons.image_outlined
                      : Icons.description_outlined,
                  color: VdColors.deep,
                ),
              ),
              contentPadding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
              title: Text(
                document['name'].toString(),

                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (ext.length > 1) ext.substring(1).toUpperCase(),
                      document['category'],
                      if (date != null) PracticeLabels.date(context, date),
                    ].join(' · '),
                  ),
                  if (document['clientName'] != null)
                    Text(document['clientName'].toString()),
                  Text(
                    document['caseNumber'] == null
                        ? 'No linked case'
                        : "Case: ${document['caseNumber']}",
                  ),
                ],
              ),
              isThreeLine: true,
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                tooltip: 'Delete Document',
                onPressed: () => _deleteDocument(document),
              ),
            ),
          );
        },
      ),
    );
  }
}
