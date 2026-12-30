import 'package:material_ui/material_ui.dart';

import '../../app_config.dart';
import '../theme/vd_theme.dart';
import '../widgets/vd_widgets.dart';

class EvaluationInfoScreen extends StatelessWidget {
  const EvaluationInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final initialized = AppConfig.initialized;
    String modeLabel = 'Not initialized in this context';
    String databaseName = '—';
    String vaultName = '—';
    var evaluation = false;
    if (initialized) {
      try {
        final config = AppConfig.current;
        evaluation = config.isEvaluation;
        modeLabel = evaluation ? 'Evaluation build' : 'Production build';
        databaseName = config.databaseName;
        vaultName = config.documentVaultDirectoryName;
      } catch (_) {
        modeLabel = 'Build identity could not be verified';
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Evaluation & build info')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          VdCard(
            color: evaluation ? VdColors.lavenderSoft : VdColors.surface,
            borderColor: evaluation ? const Color(0xFFDCD3FF) : VdColors.border,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VdStatusBadge(
                  label: evaluation ? 'Evaluation mode' : modeLabel,
                  tone: evaluation ? VdTone.primary : VdTone.neutral,
                  icon: evaluation
                      ? Icons.science_outlined
                      : Icons.verified_outlined,
                ),
                const SizedBox(height: 10),
                Text(
                  evaluation
                      ? 'Synthetic evaluation workspace'
                      : 'VakilDesk workspace',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  evaluation
                      ? 'The persistent banner reads “EVALUATION BUILD - synthetic data only”. Evaluation records are fictional and must not contain real client information.'
                      : 'Build identity is read from the immutable build configuration. Production data must never be copied into, or mixed with, an evaluation database.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          VdSectionHeader(
            title: 'Verified configuration',
            subtitle: 'Read from the running AppConfig on this host',
          ),
          VdCard(
            child: Column(
              children: [
                VdValueRow(
                  label: 'Build mode',
                  value: modeLabel,
                  icon: Icons.build_circle_outlined,
                ),
                VdValueRow(
                  label: 'Database file',
                  value: databaseName,
                  icon: Icons.storage_rounded,
                ),
                VdValueRow(
                  label: 'Document vault',
                  value: vaultName,
                  icon: Icons.folder_outlined,
                ),
                const VdValueRow(
                  label: 'Workspace schema',
                  value: 'SQLite V14',
                  icon: Icons.table_chart_outlined,
                ),
                const VdValueRow(
                  label: 'Evaluation banner',
                  value: 'EVALUATION BUILD - synthetic data only',
                  icon: Icons.flag_outlined,
                ),
                const VdValueRow(
                  label: 'Evaluation Android ID',
                  value: 'com.vakildesk.vakildesk.evaluation',
                  icon: Icons.android_rounded,
                ),
                const VdValueRow(
                  label: 'Production Android ID',
                  value: 'com.vakildesk.vakildesk',
                  icon: Icons.android_rounded,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          VdSectionHeader(
            title: 'Isolation guarantees',
            subtitle: 'How the evaluation build is kept separate',
          ),
          const VdCard(
            child: Column(
              children: [
                _Bullet(
                  icon: Icons.block_rounded,
                  text: 'Evaluation configuration uses vakildesk_synthetic_test.db, while production uses vakildesk.db. Database validation refuses a mismatch before opening or migrating a file.',
                ),
                _Bullet(
                  icon: Icons.cloud_off_rounded,
                  text: 'No live court API, network credit purchase or production service is used by the guided demo. The Judicial Digital Twin reads only the bundled synthetic register.',
                ),
                _Bullet(
                  icon: Icons.lock_outline_rounded,
                  text: 'Demo creation runs only in the evaluation configuration with the synthetic database and fails closed if demo names already exist.',
                ),
                _Bullet(
                  icon: Icons.warning_amber_rounded,
                  text: 'The evaluation APK is not a production legal record system. It is a review build with synthetic content and known security limits documented under Privacy & security.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const VdInfoBanner(
            title: 'Reference design caveat',
            message: 'Master C.1 follows the reviewed three-screen reference. Device layouts can vary and exact pixel fidelity has not been verified.',
            tone: VdTone.warning,
            icon: Icons.image_not_supported_outlined,
          ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: VdColors.lavender,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: VdColors.deep),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: VdColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
