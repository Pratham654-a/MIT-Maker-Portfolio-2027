import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'reminder_scheduling.dart';

class AddTaskScreen extends StatefulWidget {
  final int? caseId;
  final Map<String, dynamic>? taskData;

  const AddTaskScreen({super.key, this.caseId, this.taskData});

  @override
  State<AddTaskScreen> createState() => _AddTaskScreenState();
}

class _AddTaskScreenState extends State<AddTaskScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();

  List<Map<String, dynamic>> _cases = [];

  int? _selectedCaseId;
  DateTime? _dueDate;
  String _priority = 'Medium';

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();

    _selectedCaseId = widget.caseId;

    final task = widget.taskData;

    if (task != null) {
      _selectedCaseId = task['caseId'] as int;
      _titleController.text = task['title']?.toString() ?? '';
      _descriptionController.text = task['description']?.toString() ?? '';
      _priority = task['priority']?.toString() ?? 'Medium';
      _dueDate = DateTime.tryParse(task['dueDate']?.toString() ?? '');
    }

    _loadCases();
  }

  Future<void> _loadCases() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final cases = await DatabaseHelper.instance.getCases();

      if (!mounted) return;

      setState(() {
        _cases = cases;

        if (!_cases.any((item) => item['id'] == _selectedCaseId)) {
          _selectedCaseId = null;
        }

        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  Future<void> _selectDueDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (selected != null && mounted) {
      setState(() {
        _dueDate = selected;
      });
    }
  }

  String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');

    return '$day/$month/${date.year}';
  }

  Future<void> _saveTask() async {
    if (_isSaving) return;

    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSaving = true;
    });

    try {
      final taskValues = <String, dynamic>{
        'caseId': _selectedCaseId,
        'title': _titleController.text.trim(),
        'description': _descriptionController.text.trim(),
        'dueDate': _dueDate?.toIso8601String().split('T').first,
        'priority': _priority,
      };

      if (widget.taskData == null) {
        await DatabaseHelper.instance.insertTask({
          ...taskValues,
          'status': 'Pending',
          'createdAt': DateTime.now().toIso8601String(),
          'completedAt': null,
        });
      } else {
        await DatabaseHelper.instance.updateTask(
          widget.taskData!['id'] as int,
          taskValues,
        );
      }

      await safeSyncLocalReminders();

      if (!mounted) return;

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isSaving = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to save task. Please try again.')),
      );
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.taskData == null ? 'Add Task' : 'Edit Task'),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? Center(
              child: TextButton(
                onPressed: _loadCases,
                child: const Text('Unable to load cases. Retry'),
              ),
            )
          : _cases.isEmpty
          ? const Center(child: Text('Add a court case before creating tasks.'))
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: _selectedCaseId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Select Case *',
                      border: OutlineInputBorder(),
                    ),
                    items: _cases.map((caseData) {
                      return DropdownMenuItem<int>(
                        value: caseData['id'] as int,
                        child: Text(
                          '${caseData['caseNumber']} - ${caseData['clientName']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),

                    onChanged: widget.caseId != null
                        ? null
                        : (value) {
                            setState(() {
                              _selectedCaseId = value;
                            });
                          },

                    validator: (value) {
                      if (value == null) {
                        return 'Please select a case';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _titleController,
                    decoration: const InputDecoration(
                      labelText: 'Task Title *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter a task title';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _descriptionController,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _isSaving ? null : _selectDueDate,
                    icon: const Icon(Icons.calendar_month),
                    label: Text(
                      _dueDate == null
                          ? 'Select Due Date'
                          : _formatDate(_dueDate!),
                    ),
                  ),
                  if (_dueDate != null)
                    TextButton(
                      onPressed: _isSaving
                          ? null
                          : () {
                              setState(() {
                                _dueDate = null;
                              });
                            },
                      child: const Text('Remove Due Date'),
                    ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _priority,
                    decoration: const InputDecoration(
                      labelText: 'Priority',
                      border: OutlineInputBorder(),
                    ),
                    items: ['High', 'Medium', 'Low'].map((priority) {
                      return DropdownMenuItem<String>(
                        value: priority,
                        child: Text(priority),
                      );
                    }).toList(),
                    onChanged: _isSaving
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() {
                                _priority = value;
                              });
                            }
                          },
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _isSaving ? null : _saveTask,
                      icon: const Icon(Icons.save),

                      label: Text(
                        _isSaving
                            ? 'Saving...'
                            : widget.taskData == null
                            ? 'Save Task'
                            : 'Update Task',
                      ),

                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF173B63),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
