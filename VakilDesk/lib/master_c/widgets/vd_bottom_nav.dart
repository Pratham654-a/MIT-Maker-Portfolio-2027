import '../labels.dart';

import 'package:material_ui/material_ui.dart';

import '../theme/vd_theme.dart';

/// Primary application navigation used by the workspace shell and previews.
///
/// [Today] | [Cases] | [Assistant] | [Calendar] | [More]
class VdBottomNav extends StatelessWidget {
  const VdBottomNav({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.onAssistantLongPress,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback? onAssistantLongPress;

  static const items = [
    (label: 'Today', icon: Icons.home_rounded, outline: Icons.home_outlined),
    (
      label: 'Cases',
      icon: Icons.folder_copy_rounded,
      outline: Icons.folder_copy_outlined,
    ),
    (
      label: 'Assistant',
      icon: Icons.auto_awesome_rounded,
      outline: Icons.auto_awesome_outlined,
    ),
    (
      label: 'Calendar',
      icon: Icons.calendar_month_rounded,
      outline: Icons.calendar_month_outlined,
    ),
    (label: 'More', icon: Icons.menu_rounded, outline: Icons.menu_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Material(
      color: VdColors.surface,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: VdColors.border)),
            boxShadow: [
              BoxShadow(
                color: Color(0x0A20203A),
                blurRadius: 14,
                offset: Offset(0, -4),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: i == 2
                      ? _CenterAssistantItem(
                          key: const ValueKey('nav_Assistant'),
                          item: items[i],
                          selected: selectedIndex == i,
                          onTap: () => onSelected(i),
                          onLongPress: onAssistantLongPress,
                        )
                      : _NavItem(
                          key: ValueKey('nav_${items[i].label}'),
                          item: items[i],
                          selected: selectedIndex == i,
                          onTap: () => onSelected(i),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final ({String label, IconData icon, IconData outline}) item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? VdColors.primary : VdColors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: PracticeLabels.of(context, item.label),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: VdMotion.of(context, 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? VdColors.lavender : Colors.transparent,
                    borderRadius: BorderRadius.circular(VdRadii.pill),
                  ),
                  child: Icon(
                    selected ? item.icon : item.outline,
                    size: 22,
                    color: color,
                  ),
                ),
                const SizedBox(height: 3),
                SizedBox(
                  height: 18,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      PracticeLabels.of(context, item.label),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CenterAssistantItem extends StatelessWidget {
  const _CenterAssistantItem({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final ({String label, IconData icon, IconData outline}) item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: PracticeLabels.of(context, item.label),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                AnimatedContainer(
                  duration: VdMotion.of(context, 200),
                  curve: Curves.easeOutCubic,
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF7B5AE6), VdColors.deep],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: VdColors.primary.withValues(
                          alpha: selected ? 0.42 : 0.26,
                        ),
                        blurRadius: selected ? 16 : 10,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Icon(item.icon, size: 23, color: VdColors.onPrimary),
                ),
                const SizedBox(height: 3),
                SizedBox(
                  height: 18,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      PracticeLabels.of(context, item.label),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: selected
                            ? VdColors.primary
                            : VdColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
