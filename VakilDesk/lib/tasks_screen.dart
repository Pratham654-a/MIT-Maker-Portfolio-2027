import 'package:material_ui/material_ui.dart';

import 'database_helper.dart';
import 'reminder_scheduling.dart';
import 'add_task_screen.dart';

class TasksScreen extends StatefulWidget {
  final int? caseId;
  final String? caseNumber;

  const TasksScreen({super.key, this.caseId, this.caseNumber});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  List<Map<String, dynamic>> _tasks = [];
  bool _isLoading = true;
  bool _hasError = false;
  String _selectedFilter = 'All Tasks';

  @override
  void initState() {
    super.initState();
    _loadTasks();
  }

  Future<void> _loadTasks() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final tasks = widget.caseId == null
          ? await DatabaseHelper.instance.getTasks()
          : await DatabaseHelper.instance.getTasksByCase(widget.caseId!);

      if (!mounted) return;

      setState(() {
        _tasks = tasks;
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

  List<Map<String, dynamic>> get _filteredTasks {
    final tasks = _tasks.where((task) {
      switch (_selectedFilter) {
        case 'Pending':
          return task['status'] == 'Pending';

        case 'Completed':
          return task['status'] == 'Completed';

        case 'Overdue':
          return _isOverdue(task);

        default:
          return true;
      }
    }).toList();

    tasks.sort((a, b) {
      final aCompleted = a['status'] == 'Completed';
      final bCompleted = b['status'] == 'Completed';

      if (aCompleted != bCompleted) {
        return aCompleted ? 1 : -1;
      }

      final aDate =
          DateTime.tryParse(a['dueDate']?.toString() ?? '') ?? DateTime(9999);

      final bDate =
          DateTime.tryParse(b['dueDate']?.toString() ?? '') ?? DateTime(9999);

      final dateComparison = aDate.compareTo(bDate);

      if (dateComparison != 0) {
        return dateComparison;
      }

      const priorityOrder = {'High': 0, 'Medium': 1, 'Low': 2};

      final aPriority = priorityOrder[a['priority']] ?? 3;
      final bPriority = priorityOrder[b['priority']] ?? 3;

      final priorityComparison = aPriority.compareTo(bPriority);

      if (priorityComparison != 0) {
        return priorityComparison;
      }

      return (b['id'] as int).compareTo(a['id'] as int);
    });

    return tasks;
  }

  String _formatDueDate(String? value) {
    if (value == null || value.isEmpty) {
      return 'No deadline';
    }

    final date = DateTime.tryParse(value);

    if (date == null) return 'Invalid date';

    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');

    return '$day/$month/${date.year}';
  }

  bool _isOverdue(Map<String, dynamic> task) {
    if (task['status'] == 'Completed') return false;

    final date = DateTime.tryParse(task['dueDate']?.toString() ?? '');

    if (date == null) return false;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return date.isBefore(today);
  }

  Color _priorityColor(String priority) {
    switch (priority) {
      case 'High':
        return Colors.red;
      case 'Medium':
        return Colors.orange;
      case 'Low':
        return Colors.green;
      default:
        return Colors.grey;
    }
  }

  Future<void> _deleteTask(Map<String, dynamic> task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete Task'),
          content: Text(
            'Are you sure you want to delete '
            '"${task['title']}"? '
            'This action cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    try {
      await DatabaseHelper.instance.deleteTask(task['id'] as int);
      await safeSyncLocalReminders();

      if (!mounted) return;

      await _loadTasks();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Task deleted successfully')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Unable to delete task')));
    }
  }

  Future<void> _toggleTaskStatus(Map<String, dynamic> task) async {
    final isCompleted = task['status'] == 'Completed';

    try {
      await DatabaseHelper.instance.updateTask(task['id'] as int, {
        'status': isCompleted ? 'Pending' : 'Completed',
        'completedAt': isCompleted ? null : DateTime.now().toIso8601String(),
      });
      await safeSyncLocalReminders();

      if (!mounted) return;

      await _loadTasks();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isCompleted
                ? 'Task reopened successfully'
                : 'Task completed successfully',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to update task status')),
      );
    }
  }

  Future<void> _editTask(Map<String, dynamic> task) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            AddTaskScreen(caseId: task['caseId'] as int, taskData: task),
      ),
    );

    if (result == true && mounted) {
      await _loadTasks();
    }
  }

  Future<void> _addTask() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AddTaskScreen(caseId: widget.caseId),
      ),
    );

    if (result == true && mounted) {
      await _loadTasks();
    }
  }

  Widget _summaryCard(String title, int count, IconData icon, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 6),
            Text(
              count.toString(),
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _taskSummary() {
    final total = _tasks.length;

    final pending = _tasks.where((task) => task['status'] == 'Pending').length;

    final completed = _tasks
        .where((task) => task['status'] == 'Completed')
        .length;

    final overdue = _tasks.where((task) => _isOverdue(task)).length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _summaryCard(
                  'Total Tasks',
                  total,
                  Icons.assignment,
                  Colors.blue,
                ),
              ),
              Expanded(
                child: _summaryCard(
                  'Pending',
                  pending,
                  Icons.schedule,
                  Colors.orange,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: _summaryCard(
                  'Completed',
                  completed,
                  Icons.check_circle,
                  Colors.green,
                ),
              ),
              Expanded(
                child: _summaryCard(
                  'Overdue',
                  overdue,
                  Icons.warning_amber,
                  Colors.red,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: DropdownButtonFormField<String>(
        initialValue: _selectedFilter,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Filter Tasks',
          prefixIcon: Icon(Icons.filter_list),
          border: OutlineInputBorder(),
        ),
        items: ['All Tasks', 'Pending', 'Completed', 'Overdue'].map((filter) {
          return DropdownMenuItem<String>(value: filter, child: Text(filter));
        }).toList(),
        onChanged: (value) {
          if (value != null) {
            setState(() {
              _selectedFilter = value;
            });
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.caseNumber == null
              ? 'Task Manager'
              : 'Tasks: ${widget.caseNumber}',
        ),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: _loadTasks,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addTask,
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Add Task'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? Center(
              child: TextButton(
                onPressed: _loadTasks,
                child: const Text('Unable to load tasks. Retry'),
              ),
            )
          : Column(
              children: [
                _taskSummary(),
                _filterBar(),
                Expanded(
                  child: _filteredTasks.isEmpty
                      ? const Center(child: Text('No matching tasks'))
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 100),
                          itemCount: _filteredTasks.length,
                          itemBuilder: (context, index) {
                            final task = _filteredTasks[index];

                            final priority = task['priority'].toString();
                            final status = task['status'].toString();
                            final overdue = _isOverdue(task);
                            final completed = status == 'Completed';

                            return Card(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            task['title'].toString(),
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.bold,
                                              decoration: completed
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Chip(
                                          label: Text(priority),
                                          labelStyle: TextStyle(
                                            color: _priorityColor(priority),
                                            fontWeight: FontWeight.bold,
                                          ),
                                          backgroundColor: _priorityColor(
                                            priority,
                                          ).withValues(alpha: 0.1),
                                        ),
                                      ],
                                    ),
                                    if (task['caseNumber'] != null)
                                      Text(
                                        'Case: ${task['caseNumber']}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    if (task['clientName'] != null)
                                      Text('Client: ${task['clientName']}'),
                                    if ((task['description'] ?? '')
                                        .toString()
                                        .trim()
                                        .isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      Text(task['description'].toString()),
                                    ],
                                    const Divider(height: 24),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.calendar_today,
                                          size: 18,
                                          color: overdue
                                              ? Colors.red
                                              : Colors.grey,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _formatDueDate(
                                              task['dueDate']?.toString(),
                                            ),
                                            style: TextStyle(
                                              color: overdue
                                                  ? Colors.red
                                                  : null,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          overdue ? 'Overdue' : status,
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: completed
                                                ? Colors.green
                                                : overdue
                                                ? Colors.red
                                                : Colors.orange,
                                          ),
                                        ),
                                      ],
                                    ),

                                    const SizedBox(height: 12),
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        onPressed: () =>
                                            _toggleTaskStatus(task),
                                        icon: Icon(
                                          completed
                                              ? Icons.refresh
                                              : Icons.check_circle_outline,
                                        ),
                                        label: Text(
                                          completed
                                              ? 'Reopen Task'
                                              : 'Mark as Completed',
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: completed
                                              ? const Color(0xFF173B63)
                                              : Colors.green,
                                        ),
                                      ),
                                    ),

                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        onPressed: () => _editTask(task),
                                        icon: const Icon(Icons.edit_outlined),
                                        label: const Text('Edit Task'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: const Color(
                                            0xFF173B63,
                                          ),
                                        ),
                                      ),
                                    ),

                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton.icon(
                                        onPressed: () => _deleteTask(task),
                                        icon: const Icon(Icons.delete_outline),
                                        label: const Text('Delete Task'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.red,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
