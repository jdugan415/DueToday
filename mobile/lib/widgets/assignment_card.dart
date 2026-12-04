import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/assignment.dart';
import '../models/due_label.dart';
import '../services/calendar_service.dart';
import '../state/assignment_store.dart';
import '../theme/app_theme.dart';
import '../views/edit_assignment_view.dart';

String formatDue(Assignment assignment) {
  final due = assignment.dueAt;
  if (due == null) return 'No due date';
  final day = DateFormat('EEE, MMM d').format(due);
  return assignment.timeSpecified ? '$day · ${DateFormat('h:mm a').format(due)}' : day;
}

/// Dashboard tile: a solid block of the course's color, no border or shadow.
/// Swipe right to complete (or un-complete), swipe left to delete; both offer
/// Undo. Tap opens [EditAssignmentView] with a container transform. Finished
/// work loses its color so open work stands out.
class AssignmentCard extends StatelessWidget {
  const AssignmentCard({super.key, required this.assignment});

  final Assignment assignment;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = context.read<AssignmentStore>();
    final colorIndex = context.select<AssignmentStore, int>(
      (s) => s.courseFor(assignment.courseCode)?.colorIndex ?? courseColorIndexFor(assignment.courseCode),
    );
    final course = courseTile(colorIndex, Theme.of(context).brightness);
    final fill = assignment.completed ? colors.fieldFill : course.fill;
    final ink = assignment.completed ? colors.textSecondary : course.ink;
    const shape = RoundedRectangleBorder(borderRadius: AppRadius.cardAll);

    return Dismissible(
      key: ValueKey('dismiss-${assignment.id}'),
      background: _SwipeBackground(
        alignment: Alignment.centerLeft,
        color: colors.success.withValues(alpha: 0.16),
        foreground: colors.successText,
        icon: assignment.completed ? Icons.undo_rounded : Icons.check_circle_rounded,
        label: assignment.completed ? 'Mark not done' : 'Complete',
      ),
      secondaryBackground: _SwipeBackground(
        alignment: Alignment.centerRight,
        color: colors.urgent.withValues(alpha: 0.14),
        foreground: colors.urgentText,
        icon: Icons.delete_outline_rounded,
        label: 'Delete',
      ),
      // Completing never dismisses the tile: in the picked-day view a finished
      // item stays in the same list, and a dismissed Dismissible must leave the
      // tree. Toggle on confirm and let the tile slide back (or move to its new
      // section). Delete really removes the item, so it dismisses as usual.
      confirmDismiss: (direction) async {
        if (direction != DismissDirection.startToEnd) return true;
        store.markSwipeHintSeen();
        _toggleWithUndo(context, store);
        return false;
      },
      onDismissed: (_) {
        store.markSwipeHintSeen();
        _deleteWithUndo(context, store);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: OpenContainer(
          closedColor: fill,
          openColor: colors.background,
          middleColor: fill,
          closedElevation: 0,
          openElevation: 0,
          closedShape: shape,
          transitionDuration: const Duration(milliseconds: 350),
          openBuilder: (context, _) => EditAssignmentView(assignment: assignment),
          // During the transform the closed card is drawn in an overlay with no
          // Material ancestor, which Checkbox/InkWell require.
          closedBuilder: (context, _) => Material(
            type: MaterialType.transparency,
            child: _TileBody(assignment: assignment, store: store, ink: ink),
          ),
        ),
      ),
    );
  }

  void _toggleWithUndo(BuildContext context, AssignmentStore store) {
    final messenger = ScaffoldMessenger.of(context);
    final wasCompleted = assignment.completed;
    if (!wasCompleted) HapticFeedback.mediumImpact();
    store.toggleCompleted(assignment.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(wasCompleted ? 'Marked "${assignment.title}" not done' : 'Completed "${assignment.title}"'),
        action: SnackBarAction(label: 'Undo', onPressed: () => store.toggleCompleted(assignment.id)),
      ));
  }

  void _deleteWithUndo(BuildContext context, AssignmentStore store) {
    final messenger = ScaffoldMessenger.of(context);
    final removed = assignment;
    store.remove(removed.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted "${removed.title}"'),
        action: SnackBarAction(label: 'Undo', onPressed: () => store.restore(removed)),
      ));
  }
}

class _TileBody extends StatelessWidget {
  const _TileBody({required this.assignment, required this.store, required this.ink});

  final Assignment assignment;
  final AssignmentStore store;

  /// Text and control color for this tile (black on pastel, white on the
  /// dark-mode tint).
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = DueLabel.of(assignment, store.now());
    final titleStyle = theme.textTheme.titleMedium!.copyWith(color: ink, fontSize: 18);
    final quiet = ink.withValues(alpha: 0.72);

    final meta = [
      formatDue(assignment),
      if (assignment.weightPercent != null) '${_trim(assignment.weightPercent!)}% of grade',
      if (assignment.points != null) '${assignment.points} pts',
    ].join('  ·  ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Leading checkbox: where people look for "done" on a to-do row.
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Transform.scale(
              scale: 1.2,
              child: Checkbox(
                value: assignment.completed,
                side: BorderSide(color: ink, width: 1.8),
                semanticLabel: assignment.completed ? 'Mark ${assignment.title} not done' : 'Mark ${assignment.title} complete',
                onChanged: (_) {
                  if (!assignment.completed) {
                    HapticFeedback.mediumImpact();
                  } else {
                    HapticFeedback.selectionClick();
                  }
                  store.toggleCompleted(assignment.id);
                },
              ),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                assignment.courseCode,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(color: ink, fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (assignment.priority == Priority.high && !assignment.completed) ...[
                              const SizedBox(width: 6),
                              const Icon(Icons.flag_rounded,
                                  size: 16, color: onTileUrgent, semanticLabel: 'High priority'),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _UrgencyTag(label: label, ink: ink),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 250),
                  style:
                      assignment.completed ? titleStyle.copyWith(decoration: TextDecoration.lineThrough) : titleStyle,
                  child: Text(assignment.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        meta,
                        style: theme.textTheme.bodySmall?.copyWith(color: quiet),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    _CalendarButton(
                      enabled: assignment.dueAt != null,
                      ink: ink,
                      onTap: () => _addToCalendar(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addToCalendar(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final due = assignment.dueAt;
    if (due == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Set a due date first.')));
      return;
    }
    HapticFeedback.lightImpact();
    bool launched;
    try {
      launched = await CalendarService.addAssignmentToDeviceCalendar(
        courseCode: assignment.courseCode,
        title: assignment.title,
        dueDate: due,
        notes: assignment.notes,
      );
    } on PlatformException {
      launched = false;
    }
    if (!context.mounted) return;
    messenger.showSnackBar(SnackBar(
      content: Text(launched
          ? 'Opened in calendar. Save the event there.'
          : 'No calendar app found on this device.'),
    ));
  }

  static String _trim(double value) => value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();
}

/// Countdown on a tile. Overdue is a red tag and anything due within 24 hours
/// a solid ink tag, so the two states that need action read from a distance;
/// everything else is plain text.
class _UrgencyTag extends StatelessWidget {
  const _UrgencyTag({required this.label, required this.ink});

  final DueLabel label;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = Theme.of(context).textTheme.labelMedium;
    final (Color? background, Color foreground) = switch (label.urgency) {
      // Tiles are pastel in both themes, so these tags are fixed colors.
      Urgency.overdue => (onTileUrgent, Colors.white),
      Urgency.imminent => (Colors.black, Colors.white),
      Urgency.soon || Urgency.calm => (null, label.text == 'Done' ? colors.successText : ink),
    };
    final text = Text(
      label.text,
      style: style?.copyWith(color: foreground, fontWeight: background == null ? FontWeight.w600 : FontWeight.w700),
    );
    if (background == null) return text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
      child: text,
    );
  }
}

/// Small calendar icon at the end of a tile's date line. Opens the deadline
/// in the calendar app; there is no "added" state because the app can't tell
/// whether the user saved the event there.
class _CalendarButton extends StatelessWidget {
  const _CalendarButton({required this.enabled, required this.ink, required this.onTap});

  final bool enabled;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Add to calendar',
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
      icon: Icon(
        Icons.calendar_today_outlined,
        size: 20,
        color: enabled ? ink : ink.withValues(alpha: 0.4),
      ),
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.alignment,
    required this.color,
    required this.foreground,
    required this.icon,
    required this.label,
  });

  final Alignment alignment;
  final Color color;
  final Color foreground;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final leading = alignment == Alignment.centerLeft;
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(color: foreground);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      alignment: alignment,
      decoration: BoxDecoration(color: color, borderRadius: AppRadius.cardAll),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!leading) Text(label, style: style),
          if (!leading) const SizedBox(width: 8),
          Icon(icon, color: foreground),
          if (leading) const SizedBox(width: 8),
          if (leading) Text(label, style: style),
        ],
      ),
    );
  }
}

/// Course tag outside a tile (editor, pickers): a small pastel block in the
/// course's color with the code in ink.
class CoursePill extends StatelessWidget {
  const CoursePill({super.key, required this.code, required this.colorIndex});

  final String code;
  final int colorIndex;

  @override
  Widget build(BuildContext context) {
    final tile = courseTile(colorIndex, Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: tile.fill, borderRadius: BorderRadius.circular(999)),
      child: Text(
        code,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: tile.ink, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class PriorityBadge extends StatelessWidget {
  const PriorityBadge({super.key, required this.priority});

  final Priority priority;

  @override
  Widget build(BuildContext context) {
    final style = priorityStyle(priority, context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: style.background, borderRadius: BorderRadius.circular(999)),
      child: Text(
        '${style.label} priority',
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: style.foreground),
      ),
    );
  }
}
