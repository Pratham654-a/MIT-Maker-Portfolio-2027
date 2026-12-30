import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'notes_service.dart';
import 'settings_service.dart';
import 'voice/note_speech_service.dart';
import 'voice/speech_recognition_service.dart';

class VoiceNotesScreen extends StatefulWidget {
  const VoiceNotesScreen({
    super.key,
    this.noteService,
    this.settingsService,
    this.speechService,
    this.existingCases,
  });

  final NoteService? noteService;
  final SettingsService? settingsService;
  final NoteSpeechService? speechService;
  final List<Map<String, Object?>>? existingCases;

  @override
  State<VoiceNotesScreen> createState() => _VoiceNotesScreenState();
}

class _VoiceNotesScreenState extends State<VoiceNotesScreen> {
  static const _navy = Color(0xFF10243D);

  late final NoteService _noteService;
  late final SettingsService _settingsService;
  late final NoteSpeechService _speech;
  late final bool _ownsSpeech;
  final _searchController = TextEditingController();
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();

  AppSettings _settings = const AppSettings();
  List<VoiceNote> _notes = [];
  List<Map<String, Object?>> _cases = [];
  bool _loading = true;
  bool _loadFailed = false;
  bool _editorOpen = false;
  bool _saving = false;
  bool _deleting = false;
  int? _editingId;
  int? _editingCaseId;
  String _editorLanguage = 'en-IN';
  String? _speechMessage;
  int _listRevision = 0;
  int _dictationRevision = 0;
  bool _checking = false;

  void _cancelDictation() {
    _dictationRevision++;
    _checking = false;
    _speech.cancel();
    _speech.clearTranscript();
  }

  @override
  void initState() {
    super.initState();
    _noteService = widget.noteService ?? NoteService.instance;
    _settingsService = widget.settingsService ?? SettingsService.instance;
    _ownsSpeech = widget.speechService == null;
    _speech = widget.speechService ?? AndroidNoteSpeechService();
    _speech.addListener(_onSpeechChanged);
    if (widget.existingCases != null) {
      _cases = widget.existingCases!;
    }
    unawaited(_initialLoad());
  }

  Future<void> _initialLoad() async {
    try {
      final settings = await _settingsService.load();
      if (!mounted) return;
      _settings = settings;
      _editorLanguage = settings.preferredVoiceLanguage;
    } catch (_) {
      // Defaults remain usable if settings are not available.
    }
    if (!mounted) return;
    if (widget.existingCases == null) {
      try {
        final rows = await DatabaseHelper.instance.getCases();
        if (mounted) _cases = rows;
      } catch (_) {
        // Notes remain usable without case association.
      }
    }
    await _loadNotes();
  }

  Future<void> _loadNotes() async {
    if (!mounted) return;
    final revision = ++_listRevision;
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      final notes = await _noteService.list(query: _searchController.text);
      if (!mounted || revision != _listRevision) return;
      setState(() {
        _notes = notes;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || revision != _listRevision) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  void _onSpeechChanged() {
    if (mounted) setState(() {});
  }

  static String _languageName(String tag) => switch (tag) {
    'hi-IN' => 'Hindi',
    'mr-IN' => 'Marathi',
    _ => 'English (India)',
  };

  String _caseLabel(int? caseId) {
    if (caseId == null) return 'No case linked';
    for (final row in _cases) {
      if (row['id'] == caseId) {
        return '${row['caseNumber'] ?? 'Case'} · ${row['clientName'] ?? ''}';
      }
    }
    return 'Linked case #$caseId';
  }

  String _shortDate(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    final local = parsed.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  void _resetEditor() {
    _titleController.clear();
    _contentController.clear();
    _editingId = null;
    _editingCaseId = null;
    _speechMessage = null;
  }

  void _startNew() {
    _cancelDictation();
    setState(() {
      _resetEditor();
      _editorLanguage = _settings.preferredVoiceLanguage;
      _editorOpen = true;
    });
  }

  void _startEdit(VoiceNote note) {
    _cancelDictation();
    setState(() {
      _resetEditor();
      _editingId = note.id;
      _titleController.text = note.title;
      _contentController.text = note.content;
      _editorLanguage = NoteService.languages.contains(note.language)
          ? note.language
          : 'en-IN';
      _editingCaseId = note.caseId;
      _editorOpen = true;
    });
  }

  Future<void> _saveNote() async {
    if (_saving || _deleting || _checking || _speech.transcriptText != null) {
      return;
    }
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _speechMessage = 'Enter a note title before saving.');
      return;
    }
    setState(() {
      _saving = true;
      _speechMessage = null;
    });
    try {
      final content = _contentController.text;
      if (_editingId == null) {
        await _noteService.create(
          title: title,
          content: content,
          language: _editorLanguage,
          caseId: _editingCaseId,
        );
      } else {
        final changed = await _noteService.update(
          _editingId!,
          title: title,
          content: content,
          language: _editorLanguage,
          caseId: _editingCaseId,
        );
        if (changed != 1) throw StateError('Note no longer available');
      }
      if (!mounted) return;
      _cancelDictation();
      setState(() {
        _resetEditor();
        _saving = false;
        _editorOpen = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Note saved locally.')));
      await _loadNotes();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _speechMessage =
            'The note could not be saved. Check the title and try again.';
      });
    }
  }

  Future<void> _confirmDelete(VoiceNote note) async {
    if (_deleting || _saving) return;
    _cancelDictation();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text(
          'Delete "${note.title}" from this device? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await _noteService.delete(note.id);
      if (!mounted) return;
      if (_editingId == note.id) {
        _cancelDictation();
        setState(() {
          _resetEditor();
          _editorOpen = false;
        });
      }
      setState(() => _deleting = false);
      await _loadNotes();
    } catch (_) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Note could not be deleted.')),
      );
    }
  }

  Future<void> _toggleDictation() async {
    if (_speech.status == SpeechStatus.listening) {
      await _speech.stop();
      return;
    }
    if (_speech.status == SpeechStatus.starting) {
      _speech.cancel();
      return;
    }
    if (_checking || _saving || _deleting || !_editorOpen) return;
    final revision = ++_dictationRevision;
    bool valid() =>
        mounted &&
        _editorOpen &&
        revision == _dictationRevision &&
        ModalRoute.of(context)?.isCurrent == true;
    setState(() => _checking = true);
    try {
      final language = SpeechLanguage.values.firstWhere(
        (value) => value.tag == _editorLanguage,
        orElse: () => SpeechLanguage.english,
      );
      setState(() => _speechMessage = null);
      var permission = await _speech.permission();
      if (!valid()) return;
      if (permission == MicrophonePermission.denied) {
        permission = await _speech.permission(request: true);
        if (!valid()) return;
        if (permission == MicrophonePermission.granted) {
          setState(
            () => _speechMessage =
                'Microphone allowed. Tap Dictate note to begin.',
          );
          return;
        }
      }
      if (permission != MicrophonePermission.granted) {
        setState(() {
          _speechMessage = permission == MicrophonePermission.blocked
              ? 'Microphone permission is blocked. Allow it in Android settings or type the note instead.'
              : 'Microphone permission was not granted. You can type the note instead.';
        });
        return;
      }
      final availability = await _speech.availability(language);
      if (!valid()) return;
      if (availability != SpeechStatus.available) {
        setState(() {
          _speechMessage = switch (availability) {
            SpeechStatus.modelMissing =>
              '${_languageName(language.tag)} offline speech is not installed. '
                  'Type the note or choose another language.',
            SpeechStatus.permissionDenied =>
              'Microphone permission denied. You can type the note instead.',
            _ =>
              'On-device speech recognition is unavailable for '
                  '${_languageName(language.tag)}. You can type the note instead.',
          };
        });
        return;
      }
      await _speech.start(language);
    } catch (_) {
      if (valid()) {
        setState(
          () => _speechMessage =
              'Dictation unavailable. Type the note or try again.',
        );
      }
    } finally {
      if (mounted && revision == _dictationRevision) {
        setState(() => _checking = false);
      }
    }
  }

  void _useTranscript() {
    final text = _speech.transcriptText;
    if (text == null || text.trim().isEmpty) return;
    final existing = _contentController.text;
    final joined = existing.trim().isEmpty
        ? text.trim()
        : '${existing.trimRight()}\n${text.trim()}';
    _contentController.text = joined;
    _contentController.selection = TextSelection.collapsed(
      offset: joined.length,
    );
    final language = _speech.transcriptLanguage;
    setState(() {
      if (language != null) _editorLanguage = language.tag;
      _speechMessage = null;
    });
    _speech.clearTranscript();
  }

  @override
  void dispose() {
    _speech.removeListener(_onSpeechChanged);
    _cancelDictation();
    if (_ownsSpeech) _speech.dispose();
    _searchController.dispose();
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice Notes'),
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        actions: [
          if (_editorOpen)
            IconButton(
              tooltip: 'Close editor',
              onPressed: _saving
                  ? null
                  : () {
                      _cancelDictation();
                      setState(() => _editorOpen = false);
                    },
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      floatingActionButton: _editorOpen
          ? null
          : FloatingActionButton.extended(
              // Wait for language and case metadata.
              key: const ValueKey('new-note'),
              onPressed: _loading || _deleting ? null : _startNew,
              icon: const Icon(Icons.note_add_outlined),
              label: const Text('New note'),
            ),
      body: _editorOpen ? _buildEditor() : _buildList(),
    );
  }

  Widget _buildList() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            key: const ValueKey('notes-search'),
            controller: _searchController,
            onChanged: (_) => unawaited(_loadNotes()),
            decoration: const InputDecoration(
              labelText: 'Search notes',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Text notes are stored locally on this device. Audio recordings '
            'are never kept, and dictation is separate from voice commands.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _loadFailed
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Notes could not be loaded.'),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _loadNotes,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : _notes.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No notes yet. Create a typed or dictated note.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                  itemCount: _notes.length,
                  itemBuilder: (context, index) {
                    final note = _notes[index];
                    return Card(
                      key: ValueKey('note-${note.id}'),
                      child: ListTile(
                        onTap: () => _startEdit(note),
                        title: Text(
                          note.title,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (note.content.trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  note.content,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            const SizedBox(height: 4),
                            Text(
                              '${_languageName(note.language)} · '
                              '${_caseLabel(note.caseId)} · '
                              'Created ${_shortDate(note.createdAt)} · Updated ${_shortDate(note.updatedAt)}',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                        trailing: IconButton(
                          key: ValueKey('delete-note-${note.id}'),
                          tooltip: 'Delete note',
                          onPressed: _deleting
                              ? null
                              : () => _confirmDelete(note),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEditor() {
    final status = _speech.status;
    final listening = status == SpeechStatus.listening;
    final starting =
        _checking ||
        status == SpeechStatus.starting ||
        status == SpeechStatus.checking;
    final capturing = starting || listening || status == SpeechStatus.stopping;
    final awaiting =
        status == SpeechStatus.awaitingReview && _speech.transcriptText != null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: const Color(0xFFEAF1F8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _editingId == null ? 'New voice note' : 'Edit note',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('note-title'),
          controller: _titleController,
          maxLength: 200,
          decoration: const InputDecoration(
            labelText: 'Note title',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('note-language-$_editorLanguage'),
          initialValue: _editorLanguage,
          decoration: const InputDecoration(
            labelText: 'Note language',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final tag in NoteService.languages)
              DropdownMenuItem(value: tag, child: Text(_languageName(tag))),
          ],
          onChanged: (value) {
            if (value == null) return;
            _cancelDictation();
            setState(() => _editorLanguage = value);
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          key: ValueKey('note-case-$_editingCaseId'),
          initialValue: _editingCaseId ?? -1,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Link to an existing case (optional)',
            border: OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem(value: -1, child: Text('No case linked')),
            if (_editingCaseId != null &&
                !_cases.any((c) => c['id'] == _editingCaseId))
              DropdownMenuItem(
                value: _editingCaseId,
                child: Text(_caseLabel(_editingCaseId)),
              ),
            for (final row in _cases)
              DropdownMenuItem(
                value: row['id']! as int,
                child: Text(
                  '${row['caseNumber']} · ${row['clientName'] ?? ''}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) => setState(
            () => _editingCaseId = value == null || value == -1 ? null : value,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('note-content'),
          controller: _contentController,
          minLines: 5,
          maxLines: 14,
          decoration: const InputDecoration(
            labelText: 'Note content (type or dictate, then review)',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const ValueKey('dictate-note'),
              onPressed:
                  _saving ||
                      starting ||
                      awaiting ||
                      status == SpeechStatus.stopping
                  ? null
                  : _toggleDictation,
              icon: Icon(listening ? Icons.stop : Icons.mic_none),
              label: Text(
                listening
                    ? 'Stop dictation'
                    : starting
                    ? 'Starting...'
                    : 'Dictate note',
              ),
            ),
            if (capturing)
              OutlinedButton(
                onPressed: _cancelDictation,
                child: const Text('Cancel dictation'),
              ),
          ],
        ),
        if (_speechMessage == null &&
            const {
              SpeechStatus.error,
              SpeechStatus.timeout,
              SpeechStatus.noMatch,
              SpeechStatus.interrupted,
              SpeechStatus.busy,
              SpeechStatus.unavailable,
              SpeechStatus.modelMissing,
              SpeechStatus.permissionDenied,
            }.contains(status))
          const Text(
            'Dictation interrupted or unavailable. Retry or type the note.',
          ),
        if (_speechMessage != null) ...[
          const SizedBox(height: 8),
          Text(
            _speechMessage!,
            style: const TextStyle(color: Colors.deepOrange),
          ),
        ],
        if (status == SpeechStatus.listening && _speech.partial.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Listening (preview only, not saved): ${_speech.partial}',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
        if (awaiting) ...[
          const SizedBox(height: 10),
          Card(
            color: const Color(0xFFFFF3D6),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Review transcription before using',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(_speech.transcriptText!),
                  const SizedBox(height: 4),
                  Text(
                    'Language: '
                    '${_languageName(_speech.transcriptLanguage?.tag ?? _editorLanguage)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton(
                        key: const ValueKey('use-transcription'),
                        onPressed: _useTranscript,
                        child: const Text('Use transcription'),
                      ),
                      OutlinedButton(
                        key: const ValueKey('discard-transcription'),
                        onPressed: _speech.clearTranscript,
                        child: const Text('Discard'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('save-note'),
                onPressed: _saving || _deleting || capturing || awaiting
                    ? null
                    : _saveNote,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Saving...' : 'Save note'),
              ),
            ),
            if (_editingId != null) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const ValueKey('delete-editing-note'),
                onPressed: _deleting
                    ? null
                    : () {
                        final note = _notes.where(
                          (item) => item.id == _editingId,
                        );
                        if (note.isNotEmpty) _confirmDelete(note.first);
                      },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Saving stores only the text, title, language, optional case link '
          'and timestamps. Raw microphone audio is not retained.',
          style: TextStyle(fontSize: 11, color: Colors.black54),
        ),
      ],
    );
  }
}
