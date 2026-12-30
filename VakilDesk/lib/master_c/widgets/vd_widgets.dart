import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../labels.dart';
import '../theme/vd_theme.dart';

enum VdTone { primary, success, warning, error, neutral }

class _ToneColors {
  const _ToneColors(this.fg, this.bg);
  final Color fg;
  final Color bg;

  static _ToneColors of(VdTone tone) => switch (tone) {
    VdTone.primary => const _ToneColors(VdColors.deep, VdColors.lavender),
    VdTone.success => const _ToneColors(
      Color(0xff146447),
      VdColors.successSoft,
    ),
    VdTone.warning => const _ToneColors(
      Color(0xff8e4900),
      VdColors.warningSoft,
    ),
    VdTone.error => const _ToneColors(Color(0xffaa2b44), VdColors.errorSoft),
    VdTone.neutral => const _ToneColors(VdColors.inkMuted, Color(0xFFF1F0F7)),
  };
}

/// Rounded white surface with a soft lavender border.
class VdCard extends StatelessWidget {
  const VdCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(VdSpace.md),
    this.margin = EdgeInsets.zero,
    this.onTap,
    this.color = VdColors.surface,
    this.borderColor = VdColors.border,
    this.radius = VdRadii.card,
    this.semanticLabel,
    this.showShadow = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final Color color;
  final Color borderColor;
  final double radius;
  final String? semanticLabel;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: borderColor),
    );
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: content,
      );
    }
    final decorated = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor),
        boxShadow: showShadow ? VdShadows.card : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(color: Colors.transparent, shape: shape, child: content),
    );
    if (semanticLabel == null) return decorated;
    return Semantics(
      label: semanticLabel,
      button: onTap != null,
      container: true,
      child: decorated,
    );
  }
}

class VdSectionHeader extends StatelessWidget {
  const VdSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.only(bottom: VdSpace.sm),
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(subtitle!, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ],
    );
    final action = actionLabel != null && onAction != null
        ? TextButton(onPressed: onAction, child: Text(actionLabel!))
        : null;
    if (action == null) {
      return Padding(padding: padding, child: heading);
    }
    return Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // At large accessibility sizes a trailing button can claim more than
          // the full row width, squeezing the heading to a single character per
          // line. Stack the action below the heading instead.
          final scaled = MediaQuery.textScalerOf(context).scale(14);
          final stackAction = constraints.maxWidth < 340 || scaled > 18;
          if (stackAction) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, const SizedBox(height: 4), action],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: heading),
              const SizedBox(width: 8),
              action,
            ],
          );
        },
      ),
    );
  }
}

class VdStatusBadge extends StatelessWidget {
  const VdStatusBadge({
    super.key,
    required this.label,
    this.tone = VdTone.neutral,
    this.icon,
  });

  final String label;
  final VdTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = _ToneColors.of(tone);
    return Semantics(
      label: '$label status',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: BorderRadius.circular(VdRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: colors.fg),
              const SizedBox(width: 4),
            ] else ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.fg,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,

                style: TextStyle(
                  color: colors.fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VdInfoBanner extends StatelessWidget {
  const VdInfoBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = VdTone.primary,
    this.icon = Icons.info_outline_rounded,
  });

  final String message;
  final String? title;
  final VdTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = _ToneColors.of(tone);
    return Semantics(
      container: true,
      label: [title, message].whereType<String>().join('. '),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: colors.fg, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) ...[
                    Text(
                      title!,
                      style: TextStyle(
                        color: colors.fg,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                  ],
                  Text(
                    message,
                    style: TextStyle(
                      color: colors.fg,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VdSearchField extends StatelessWidget {
  const VdSearchField({
    super.key,
    required this.hintText,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction = TextInputAction.search,
    this.semanticLabel,
    this.suffix,
  });

  final String hintText;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction textInputAction;
  final String? semanticLabel;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel ?? hintText,
      textField: true,
      child: TextField(
        autocorrect: false,
        enableSuggestions: false,
        controller: controller,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: textInputAction,
        decoration: InputDecoration(
          hintText: hintText,
          hintMaxLines: 2,
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: suffix,
        ),
      ),
    );
  }
}

class VdFilterChips extends StatelessWidget {
  const VdFilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.scrollable = true,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final option in options)
        Padding(
          padding: const EdgeInsets.only(right: 5),
          child: ChoiceChip(
            label: Text(PracticeLabels.of(context, option)),
            showCheckmark: true,
            checkmarkColor: Colors.white,
            selected: selected == option,
            onSelected: (_) => onSelected(option),
            labelStyle: TextStyle(
              fontFamily: 'Roboto',
              color: selected == option
                  ? VdColors.onPrimary
                  : VdColors.inkMuted,
              fontWeight: selected == option
                  ? FontWeight.w700
                  : FontWeight.w600,
              fontSize: 13,
            ),
            visualDensity: VisualDensity.standard,
            materialTapTargetSize: MaterialTapTargetSize.padded,
          ),
        ),
    ];
    if (!scrollable) {
      return Wrap(spacing: 0, runSpacing: 6, children: chips);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(children: chips),
    );
  }
}

class VdEmptyState extends StatelessWidget {
  const VdEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$title. $message',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: VdColors.lavender,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: VdColors.primary, size: 30),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

class VdErrorState extends StatelessWidget {
  const VdErrorState({
    super.key,
    required this.message,
    this.title = 'Something went wrong',
    this.onRetry,
    this.retryLabel = 'Retry',
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      label: '$title. $message',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: VdColors.errorSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                color: VdColors.error,
                size: 30,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(retryLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class VdLoadingState extends StatelessWidget {
  const VdLoadingState({super.key, this.message = 'Loading your workspace…'});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: message,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.6),
            ),
            const SizedBox(height: 14),
            Text(message, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class VdStatCard extends StatelessWidget {
  const VdStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.caption,
    this.compact = false,
    this.tone = VdTone.primary,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? caption;
  final bool compact;
  final VdTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = _ToneColors.of(tone);
    return VdCard(
      onTap: onTap,
      semanticLabel:
          '$label: $value${caption == null ? '' : '. $caption'}${onTap == null ? '' : '. Open'}',
      padding: const EdgeInsets.fromLTRB(8, 8, 5, 8),
      child: Row(
        children: [
          Container(
            width: compact ? 28 : 32,
            height: 34,
            decoration: BoxDecoration(
              color: colors.bg,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: colors.fg, size: 18),
          ),
          SizedBox(width: compact ? 5 : 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(21),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: VdColors.textPrimary,
                        letterSpacing: -0.3,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,

                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: VdColors.inkMuted,
                    height: 1.2,
                  ),
                ),
                if (caption != null && caption!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    caption!,

                    style: TextStyle(
                      fontSize: 10.5,
                      color: colors.fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null && !compact) ...[
            const SizedBox(width: 2),
            const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: VdColors.inkMuted,
            ),
          ],
        ],
      ),
    );
  }
}

class VdActionTile extends StatelessWidget {
  const VdActionTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.tone = VdTone.primary,
    this.showChevron = true,
    this.emphasizeSubtitle = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final VdTone tone;
  final bool showChevron, emphasizeSubtitle;

  @override
  Widget build(BuildContext context) {
    final colors = _ToneColors.of(tone);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.bg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: colors.fg, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: onTap == null
                            ? VdColors.disabled
                            : VdColors.textPrimary,
                      ),
                    ),
                    if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: emphasizeSubtitle
                            ? Theme.of(context).textTheme.titleLarge
                            : const TextStyle(
                                fontSize: 12.5,
                                color: VdColors.inkMuted,
                                height: 1.3,
                              ),
                      ),
                    ],
                  ],
                ),
              ),
              ?trailing,
              if (trailing == null && showChevron)
                Icon(
                  Icons.chevron_right_rounded,
                  color: onTap == null ? VdColors.border : VdColors.inkMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class VdValueRow extends StatelessWidget {
  const VdValueRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.icon,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: VdColors.inkMuted),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13.5, color: VdColors.inkMuted),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: valueColor ?? VdColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class VdTimelineItemData {
  const VdTimelineItemData({
    required this.title,
    this.subtitle,
    this.trailing,
    this.tone = VdTone.primary,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final String? trailing;
  final VdTone tone;
  final IconData? icon;
}

class VdTimeline extends StatelessWidget {
  const VdTimeline({super.key, required this.items, this.compact = false});

  final List<VdTimelineItemData> items;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (var i = 0; i < items.length; i++)
          _VdTimelineRow(
            item: items[i],
            last: i == items.length - 1,
            compact: compact,
          ),
      ],
    );
  }
}

class _VdTimelineRow extends StatelessWidget {
  const _VdTimelineRow({
    required this.item,
    required this.last,
    required this.compact,
  });

  final VdTimelineItemData item;
  final bool last;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = _ToneColors.of(item.tone);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: colors.bg,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colors.fg.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Icon(
                    item.icon ?? Icons.circle,
                    size: item.icon == null ? 7 : 12,
                    color: colors.fg,
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: VdColors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : (compact ? 12 : 16)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: VdColors.textPrimary,
                    ),
                  ),
                  if (item.subtitle != null &&
                      item.subtitle!.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: VdColors.inkMuted,
                      ),
                    ),
                  ],
                  if (item.trailing != null &&
                      item.trailing!.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.trailing!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: VdColors.inkMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class VdChartEntry {
  const VdChartEntry(this.label, this.value, {this.semanticLabel});
  final String label;
  final num value;
  final String? semanticLabel;
}

/// Simple accessible column chart. Values are drawn linearly from zero so the
/// scale cannot mislead; the exact numbers are always written out.
class VdBarChart extends StatelessWidget {
  const VdBarChart({
    super.key,
    required this.entries,
    this.height = 150,
    this.color = VdColors.primary,
    this.valueFormatter,
    this.semanticsLabel,
  });

  final List<VdChartEntry> entries;
  final double height;
  final Color color;
  final String Function(num)? valueFormatter;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Text(
          'No chart data recorded yet.',
          style: TextStyle(color: VdColors.inkMuted, fontSize: 13),
        ),
      );
    }
    final maxValue = entries
        .map((e) => e.value.toDouble())
        .fold<double>(0, math.max);
    final description =
        semanticsLabel ??
        entries
            .map(
              (e) => '${e.label}: ${valueFormatter?.call(e.value) ?? e.value}',
            )
            .join(', ');
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final barAreaHeight = height;
    final labelHeight = 28 * textScale + 10;
    final chartHeight = barAreaHeight + labelHeight + 26;
    return Semantics(
      label: 'Bar chart. $description',
      container: true,
      child: ExcludeSemantics(
        child: Column(
          children: [
            SizedBox(
              height: chartHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final entry in entries)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                valueFormatter?.call(entry.value) ??
                                    '${entry.value}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: VdColors.inkMuted,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              height: maxValue <= 0
                                  ? 4
                                  : math.max(
                                      4,
                                      (entry.value.toDouble() / maxValue) *
                                          barAreaHeight,
                                    ),
                              decoration: BoxDecoration(
                                color: entry.value <= 0
                                    ? VdColors.border
                                    : color,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(8),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final entry in entries)
                  Expanded(
                    child: Text(
                      entry.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        height: 1.2,
                        color: VdColors.inkMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class VdDonutChart extends StatelessWidget {
  const VdDonutChart({
    super.key,
    required this.entries,
    this.size = 128,
    this.centerLabel,
    this.centerValue,
  });

  final List<VdChartEntry> entries;
  final double size;
  final String? centerLabel;
  final String? centerValue;

  static const palette = [
    VdColors.primary,
    VdColors.secondary,
    VdColors.success,
    VdColors.warning,
    VdColors.error,
    Color(0xFF5B6BB5),
    Color(0xFF9B8BD6),
  ];

  @override
  Widget build(BuildContext context) {
    final total = entries.fold<num>(0, (sum, e) => sum + e.value);
    if (entries.isEmpty || total <= 0) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Text(
          'No chart data recorded yet.',
          style: TextStyle(color: VdColors.inkMuted, fontSize: 13),
        ),
      );
    }
    final summary = entries
        .map(
          (e) =>
              '${e.label}: ${e.value} (${((e.value / total) * 100).round()}%)',
        )
        .join(', ');
    return Semantics(
      label: 'Donut chart. $summary',
      container: true,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow =
                constraints.maxWidth < 290 ||
                MediaQuery.textScalerOf(context).scale(12.5) > 19;
            final ring = SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: Size.square(size),
                    painter: _DonutPainter(entries: entries, total: total),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (centerValue != null)
                        Text(
                          centerValue!,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: VdColors.textPrimary,
                          ),
                        ),
                      if (centerLabel != null)
                        Text(
                          centerLabel!,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: VdColors.inkMuted,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
            final legend = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < entries.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: palette[i % palette.length],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            entries[i].label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: VdColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          flex: 1,
                          child: Text(
                            '${entries[i].value} · ${((entries[i].value / total) * 100).round()}%',
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: VdColors.inkMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
            if (narrow) {
              return Column(
                children: [ring, const SizedBox(height: 12), legend],
              );
            }
            return Row(
              children: [
                ring,
                const SizedBox(width: 18),
                Expanded(child: legend),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.entries, required this.total});

  final List<VdChartEntry> entries;
  final num total;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.16;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2 + 1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    var start = -math.pi / 2;
    for (var i = 0; i < entries.length; i++) {
      final sweep = (entries[i].value / total) * math.pi * 2;
      paint.color = VdDonutChart.palette[i % VdDonutChart.palette.length];
      if (sweep > 0) {
        canvas.drawArc(arcRect, start, math.max(sweep, 0.02), false, paint);
      }
      start += sweep;
    }
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = VdColors.border;
    canvas.drawOval(arcRect.deflate(stroke / 2 + 2), track);
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.entries != entries || oldDelegate.total != total;
}

/// Decorative lavender architectural illustration inspired by a courthouse
/// facade with a central dome and colonnade. It contains no official insignia.
class VdCourtIllustration extends StatelessWidget {
  const VdCourtIllustration({super.key, this.width = 148, this.height = 122});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(width, height),
          painter: const _CourtPainter(),
        ),
      ),
    );
  }
}

class _CourtPainter extends CustomPainter {
  const _CourtPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // A shallow projection with a curved drum and stepped sandstone wings.
    canvas.save();
    canvas.scale(size.width / 200, size.height / 146);
    const ink = Color(0xff503078),
        violet = Color(0xff8559b8),
        shade = Color(0xffac8dda),
        stone = Color(0xffd9c3f7),
        light = Color(0xfff7efff);
    final paint = Paint();
    void rect(double x, double y, double w, double h, Color c) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), paint..color = c);
    void shape(Path path, Color c, {double line = 0}) {
      canvas.drawPath(
        path,
        Paint()
          ..color = c
          ..style = line > 0 ? PaintingStyle.stroke : PaintingStyle.fill
          ..strokeWidth = line,
      );
    }

    void oval(double x, double y, double w, double h, Color c) =>
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: w, height: h),
          paint..color = c,
        );
    void arch(double x, double y, double w, double h) {
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, y, w, h),
          topLeft: Radius.circular(w / 2),
          topRight: Radius.circular(w / 2),
        ),
        paint..color = ink,
      );
      rect(x + 1, y + w / 2, w * .55, h - w / 2, violet);
    }

    oval(121, 144, 234, 21, const Color(0x307143ad));
    for (final side in [0.0, 1.0]) {
      canvas.save();
      if (side == 1) {
        canvas.translate(226, 0);
        canvas.scale(-1, 1);
      }
      shape(
        Path()
          ..moveTo(8, 103)
          ..lineTo(80, 96)
          ..lineTo(80, 137)
          ..lineTo(8, 140)
          ..close(),
        shade,
      );
      for (var i = 0; i < 6; i++) {
        final x = 15.0 + i * 10;
        arch(x, 113 - i * .75, 5, 20 + i * .75);
        rect(x - 3, 110 - i * .75, 2, 24, stone);
      }
      for (final y in [103.0, 107.0]) {
        shape(
          Path()
            ..moveTo(4, y)
            ..lineTo(80, y - 7),
          ink,
          line: 2,
        );
        shape(
          Path()
            ..moveTo(4, y - 1.7)
            ..lineTo(80, y - 8.7),
          light,
          line: 1.6,
        );
      }
      // Flanking chhatris.
      rect(53, 82, 18, 18, ink);
      for (final x in [54.0, 60.0, 67.0]) {
        rect(x, 82, 3, 17, stone);
      }
      rect(51, 98, 22, 3, violet);
      rect(61, 65, 2, 9, ink);
      oval(62, 72, 5, 4, ink);
      final canopy = Path()
        ..moveTo(51, 81)
        ..quadraticBezierTo(62, 62, 73, 81)
        ..close();
      shape(canopy, stone);
      shape(canopy, ink, line: 1);
      oval(62, 81, 28, 4, ink);
      canvas.restore();
    }
    rect(109, 6, 8, 9, ink);
    oval(113, 7, 8, 4, violet);
    rect(112.3, 1, 1.4, 6, ink);
    oval(113, 14, 20, 6, ink);
    final dome = Path()
      ..moveTo(75, 54)
      ..cubicTo(77, 0, 149, 0, 151, 54)
      ..close();
    canvas.drawPath(
      dome,
      Paint()
        ..shader = const LinearGradient(
          colors: [shade, stone, light, stone, shade],
          stops: [0, .14, .42, .76, 1],
        ).createShader(const Rect.fromLTWH(75, 12, 76, 42)),
    );
    shape(dome, ink, line: 1.3);
    for (var i = -3; i <= 3; i++) {
      shape(
        Path()
          ..moveTo(113, 14)
          ..quadraticBezierTo(113 + i * 10, 22, 113 + i * 11, 54),
        const Color(0x558358ab),
        line: .8,
      );
    }
    rect(77, 54, 72, 47, stone);
    rect(77, 54, 72, 18, ink);
    for (var i = -4; i <= 4; i++) {
      final x = 111.0 + i * 8;
      rect(x, 54, 4, 18, shade);
      rect(x, 54, 1.4, 18, light);
    }
    for (final y in [49.0, 53.0, 72.0, 76.0]) {
      oval(113, y, y == 53 ? 94 : 81, 8, ink);
      oval(113, y - 1, y == 53 ? 90 : 80, 6, y == 49 ? stone : violet);
    }
    rect(78, 79, 70, 20, stone);
    for (final x in [84.0, 110.0, 136.0]) {
      arch(x, 85, 6, 13);
    }
    rect(67, 98, 92, 37, ink);
    for (final y in [95.0, 100.0, 133.0]) {
      rect(62, y, 102, 5, violet);
      rect(62, y, 102, 1, ink);
      rect(64, y + 1, 98, 2, light);
    }
    for (var i = 0; i < 8; i++) {
      final x = 69.0 + i * 11.7;
      rect(x, 105, 7, 28, shade);
      rect(x, 105, 4, 28, light);
      rect(x - 1, 105, 9, 2, stone);
      rect(x - 1, 131, 9, 2, stone);
    }
    rect(3, 135, 197, 5, violet);
    rect(4, 135, 196, 2, stone);
    for (var i = 0; i < 4; i++) {
      rect(60.0 - i * 4, 136 + i * 2.5, 106.0 + i * 8, 2.5, violet);
      rect(60.0 - i * 4, 136 + i * 2.5, 106.0 + i * 8, 1, light);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CourtPainter oldDelegate) => false;
}

/// Brand mark: an original scales-of-justice glyph drawn in a rounded purple
/// tile. Decorative only; it is not an official emblem.
class VdBrandMark extends StatelessWidget {
  const VdBrandMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF7C5CE6), VdColors.deep],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(size * 0.3),
          boxShadow: [
            BoxShadow(
              color: VdColors.primary.withValues(alpha: 0.22),
              blurRadius: size * 0.24,
              offset: Offset(0, size * 0.08),
            ),
          ],
        ),
        child: CustomPaint(painter: _ScalesPainter()),
      ),
    );
  }
}

class _ScalesPainter extends CustomPainter {
  const _ScalesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final paint = Paint()
      ..color = VdColors.onPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.065
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Central pillar and base.
    canvas.drawLine(Offset(cx, h * 0.22), Offset(cx, h * 0.78), paint);
    canvas.drawLine(
      Offset(w * 0.32, h * 0.79),
      Offset(w * 0.68, h * 0.79),
      paint,
    );
    canvas.drawLine(
      Offset(w * 0.4, h * 0.68),
      Offset(w * 0.6, h * 0.68),
      paint,
    );
    // Beam.
    canvas.drawLine(Offset(w * 0.2, h * 0.3), Offset(w * 0.8, h * 0.3), paint);
    canvas.drawCircle(
      Offset(cx, h * 0.2),
      w * 0.055,
      Paint()..color = VdColors.onPrimary,
    );
    // Pans and strings.
    for (final centerX in [w * 0.26, w * 0.74]) {
      final stringPaint = Paint()
        ..color = VdColors.onPrimary
        ..strokeWidth = w * 0.04
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(centerX, h * 0.3),
        Offset(centerX - w * 0.1, h * 0.5),
        stringPaint,
      );
      canvas.drawLine(
        Offset(centerX, h * 0.3),
        Offset(centerX + w * 0.1, h * 0.5),
        stringPaint,
      );
      final pan = Path()
        ..moveTo(centerX - w * 0.12, h * 0.5)
        ..lineTo(centerX + w * 0.12, h * 0.5)
        ..quadraticBezierTo(centerX + w * 0.09, h * 0.63, centerX, h * 0.63)
        ..quadraticBezierTo(
          centerX - w * 0.09,
          h * 0.63,
          centerX - w * 0.12,
          h * 0.5,
        )
        ..close();
      canvas.drawPath(pan, Paint()..color = VdColors.onPrimary);
    }
  }

  @override
  bool shouldRepaint(covariant _ScalesPainter oldDelegate) => false;
}

Future<bool> showVdConfirmation(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: Text(message)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: VdColors.error)
              : null,
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

Future<T?> showVdSheet<T>(
  BuildContext context, {
  required Widget child,
  String? title,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: VdColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.86,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                  child: Text(
                    title,
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
