import 'package:material_ui/material_ui.dart';

import '../data/workspace_snapshot.dart';
import '../labels.dart';
import '../theme/vd_theme.dart';

/// Read-only rendering. Only the review service can apply evidence.
class HearingComparison extends StatelessWidget {
  const HearingComparison({
    super.key,
    required this.local,
    required this.proposed,
    required this.source,
  });
  final String? local, proposed, source;
  @override
  Widget build(BuildContext context) {
    Widget cell(String label, String? raw, Color color) {
      final date = parseWorkspaceDate(raw);
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              PracticeLabels.of(context, label),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              date == null
                  ? (raw?.isNotEmpty == true
                        ? raw!
                        : PracticeLabels.of(context, 'Unavailable'))
                  : PracticeLabels.date(context, date),
              style: const TextStyle(
                fontSize: 15,
                color: VdColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
    }

    final left = cell('Local record', local, VdColors.lavenderSoft);
    final right = cell(
      'Simulated judicial source',
      proposed,
      const Color(0xffe9edff),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (source != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              source!,
              style: const TextStyle(
                color: VdColors.deep,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        LayoutBuilder(
          builder: (context, b) =>
              b.maxWidth < MediaQuery.textScalerOf(context).scale(285)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [left, const SizedBox(height: 6), right],
                )
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: left),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 18,
                          color: VdColors.deep,
                        ),
                      ),
                      Expanded(child: right),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
