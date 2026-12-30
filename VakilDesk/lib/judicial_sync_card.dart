import 'package:material_ui/material_ui.dart';

import 'judicial_sync_service.dart';
import 'ecourts/services/case_directory.dart';

class JudicialSyncCard extends StatefulWidget {
  final int caseId;
  final JudicialSyncService? service;
  const JudicialSyncCard({super.key, required this.caseId, this.service});
  @override
  State<JudicialSyncCard> createState() => _JudicialSyncCardState();
}

class _JudicialSyncCardState extends State<JudicialSyncCard> {
  static const labels = {
    'caseNumber': 'Case number',
    'status': 'Case status',
    'courtName': 'Court',
    'nextHearingDate': 'Next hearing',
    'cnrNumber': 'CNR',
  };
  JudicialSyncService get service =>
      widget.service ?? JudicialSyncService.instance;
  JudicialSyncState? state;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _run(() => service.load(widget.caseId));
  }

  Future<void> _run(Future<JudicialSyncState> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      state = await action();
    } catch (_) {
      error = 'Unable to synchronize. Reload and check the association.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> _link() async {
    final form = GlobalKey<FormState>();
    var input = '';
    final id = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Link simulated data'),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            maxLength: 128,
            decoration: const InputDecoration(
              labelText: 'External case ID',
              helperText: 'Example TEST-CASE-104-2026',
            ),
            validator: (v) => JudicialSyncService.validId(v!.trim())
                ? null
                : 'Enter a valid external ID',
            onChanged: (v) => input = v,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, input);
            },
            child: const Text('Link'),
          ),
        ],
      ),
    );
    if (mounted && id != null) {
      await _run(() => service.associate(widget.caseId, id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    const navy = Color(0xff102846);
    final retrieved = DateTime.tryParse(s?.lastRetrieved ?? '')?.toLocal();
    return Card(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xffc2a15b)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Judicial information • Simulated',
              style: TextStyle(
                color: navy,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 8),
            Text(s?.provider ?? service.provider),
            if (s != null) ...[
              Text(s.externalId ?? 'No external ID linked'),
              Text('Status: ${s.status}'),
              Text(
                'Last retrieval: ${retrieved?.toString().split('.').first ?? 'Never'}',
              ),
              Text(
                'Cache at last check: ${s.metadata['freshness'] ?? 'Unavailable'}',
              ),
              if (s.message.isNotEmpty) Text(s.message),
              if (s.conflicts.isNotEmpty)
                Text(
                  'Review differences: ${s.conflicts.map((key) => labels[key] ?? key).join(', ')}',
                  style: const TextStyle(color: Colors.deepOrange),
                ),
              for (final field in s.values.entries)
                Text('${labels[field.key] ?? field.key}: ${field.value}'),
            ],
            const SizedBox(height: 8),
            const Text(
              'Human verification required. Simulated data is not official evidence.',
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null) ...[
              Text(error!),
              TextButton(
                onPressed: busy
                    ? null
                    : () => _run(() => service.load(widget.caseId)),
                child: const Text('Reload'),
              ),
            ],
            if (s?.provider == SyntheticDirectory.name)
              const Text(
                'Use Judicial search from the workspace to refresh or review this synthetic link.',
              )
            else if (s != null && s.active)
              Wrap(
                children: [
                  TextButton(
                    onPressed: busy ? null : _link,
                    child: Text(
                      s.externalId == null
                          ? 'Link external ID'
                          : 'Change association',
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: navy),
                    onPressed: busy || s.provider != service.provider
                        ? null
                        : () => _run(() => service.refresh(widget.caseId)),
                    child: const Text('Refresh judicial information'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
