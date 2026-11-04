import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/assignment.dart';
import '../models/course.dart';
import '../models/dashboard_buckets.dart';
import '../services/export_service.dart';
import '../services/ics_service.dart';
import '../state/assignment_store.dart';
import '../theme/app_theme.dart';
import '../widgets/assignment_card.dart';
import '../widgets/course_sheet.dart';
import '../widgets/share_dialog.dart';
import 'paste_view.dart';

/// Overflow-menu entries in the dashboard app bar.
enum _MenuAction { importCode, share, exportMarkdown, exportCsv }

/// Home screen: today's day and a one-line status, course filters, and
/// assignments grouped by urgency under sticky section headers.
class DashboardView extends StatefulWidget {
  const DashboardView({super.key});

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  /// Selected course code, or null for all courses.
  String? _filter;

  static const Duration _fade = Duration(milliseconds: 250);

  void _openPaste() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PasteView()));

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AssignmentStore>();
    final colors = context.colors;
    final courses = [...store.courses]..sort((a, b) => a.code.compareTo(b.code));
    final filter = courses.any((c) => c.code == _filter) ? _filter : null;
    final visible = filter == null ? store.assignments : store.assignmentsFor(filter);
    final now = store.now();
    final buckets = DashboardBuckets.from(visible, now);
    final firstRun = store.assignments.isEmpty;
    final nothingHere = visible.isEmpty;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 52,
        actions: [
          IconButton(
            tooltip: 'Add all to calendar',
            icon: const Icon(Icons.edit_calendar_outlined),
            onPressed: visible.any((a) => a.dueAt != null && !a.completed)
                ? () => _addAllToCalendar(context, store, visible, filter == null ? null : store.courseFor(filter))
                : null,
          ),
          PopupMenuButton<_MenuAction>(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) => switch (action) {
              _MenuAction.importCode => ShareDialog.showImport(context),
              _MenuAction.share => _share(context, courses, filter),
              _MenuAction.exportMarkdown => _export(context, ExportFormat.markdown, courses, visible),
              _MenuAction.exportCsv => _export(context, ExportFormat.notionCsv, courses, visible),
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: _MenuAction.importCode,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.group_add_outlined),
                  title: Text('Import class code'),
                ),
              ),
              PopupMenuItem(
                value: _MenuAction.share,
                enabled: courses.isNotEmpty,
                child: const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.share_outlined),
                  title: Text('Share a course'),
                ),
              ),
              const PopupMenuDivider(),
              for (final (action, format, icon) in [
                (_MenuAction.exportMarkdown, ExportFormat.markdown, Icons.notes_rounded),
                (_MenuAction.exportCsv, ExportFormat.notionCsv, Icons.table_chart_outlined),
              ])
                PopupMenuItem(
                  value: action,
                  enabled: visible.isNotEmpty,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(icon),
                    title: Text('Export as ${format.label}'),
                    subtitle: Text(filter ?? 'All courses'),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ContentWidth(
        child: AnimatedSwitcher(
          duration: _fade,
          child: CustomScrollView(
            key: ValueKey('${filter ?? '*all*'}|$firstRun'),
            slivers: [
              SliverToBoxAdapter(
                child: _TodayHeader(
                  now: now,
                  overdue: buckets.overdue.length,
                  dueToday: buckets.dueToday.length,
                  thisWeek: buckets.thisWeek.length,
                ),
              ),
              if (courses.isNotEmpty)
                SliverToBoxAdapter(
                  child: _CourseFilterBar(
                    courses: courses,
                    selected: filter,
                    onSelected: (code) => setState(() => _filter = code),
                  ),
                ),
              if (firstRun)
                SliverFillRemaining(hasScrollBody: false, child: _FirstRun(onAdd: _openPaste))
              else if (nothingHere)
                const SliverFillRemaining(hasScrollBody: false, child: _CaughtUp())
              else ...[
                ..._section(context, 'Overdue', colors.urgent, buckets.overdue),
                ..._section(context, 'Due today', colors.today, buckets.dueToday, showWhenEmpty: true),
                ..._section(context, 'This week', colors.warning, buckets.thisWeek),
                ..._section(context, 'Later', colors.textSecondary.withValues(alpha: 0.45), buckets.later),
                ..._section(context, 'No date', colors.border, buckets.unscheduled),
                if (buckets.completed.isNotEmpty) SliverToBoxAdapter(child: _CompletedGroup(items: buckets.completed)),
                if (store.showSwipeHint) const SliverToBoxAdapter(child: _SwipeHint()),
                const SliverToBoxAdapter(child: SizedBox(height: 120)),
              ],
            ],
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      // The first-run screen has its own Add syllabus button.
      floatingActionButton: firstRun
          ? null
          : FloatingActionButton.extended(
              onPressed: _openPaste,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add syllabus'),
            ),
    );
  }

  /// A sliver group whose header stays pinned while its cards scroll under it.
  List<Widget> _section(
    BuildContext context,
    String title,
    Color dot,
    List<Assignment> items, {
    bool showWhenEmpty = false,
  }) {
    if (items.isEmpty && !showWhenEmpty) return const [];
    return [
      SliverMainAxisGroup(
        slivers: [
          PinnedHeaderSliver(child: _SectionHeader(title: title, dot: dot, count: items.length)),
          if (items.isEmpty)
            const SliverToBoxAdapter(child: _SectionCaughtUp())
          else
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (context, i) => AssignmentCard(key: ValueKey(items[i].id), assignment: items[i]),
            ),
        ],
      ),
    ];
  }

  Future<void> _export(
    BuildContext context,
    ExportFormat format,
    List<Course> courses,
    List<Assignment> assignments,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ExportService.share(format, courses, assignments);
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Export failed: $error')));
    }
  }

  /// Puts every upcoming open deadline in view into one `.ics` file and hands
  /// it to the user's calendar app through the share sheet (no permissions).
  Future<void> _addAllToCalendar(
    BuildContext context,
    AssignmentStore store,
    List<Assignment> visible,
    Course? course,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final now = store.now();
    final items = IcsService.eligible(visible, now);
    if (items.isEmpty) {
      final allAdded = visible.any((a) => a.addedToCalendar && !a.completed && (a.dueAt?.isAfter(now) ?? false));
      messenger.showSnackBar(SnackBar(
        content: Text(allAdded ? 'Everything upcoming is already in your calendar.' : 'No upcoming deadlines to add.'),
      ));
      return;
    }

    final count = items.length == 1 ? '1 deadline' : '${items.length} deadlines';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Add $count to your calendar?'),
        content: Text(
          'Upcoming assignments from ${course?.displayName ?? 'all courses'} go into one calendar file. '
          'Pick your calendar app on the next screen, then confirm the import there.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue')),
        ],
      ),
    );
    if (confirmed != true) return;

    HapticFeedback.lightImpact();
    try {
      final result = await IcsService.share(
        items,
        calendarName: course == null ? 'DueToday' : 'DueToday · ${course.code}',
      );
      if (result.status == ShareResultStatus.success) {
        await store.markAllAddedToCalendar(items.map((a) => a.id));
        messenger.showSnackBar(SnackBar(content: Text('Sent $count to your calendar app.')));
      }
    } on Exception catch (error) {
      messenger.showSnackBar(SnackBar(content: Text("Couldn't open the calendar file: $error")));
    }
  }

  Future<void> _share(BuildContext context, List<Course> courses, String? filter) async {
    final course = filter != null
        ? courses.firstWhere((c) => c.code == filter)
        : await pickCourse(context, courses, title: 'Share which course?');
    if (course == null || !context.mounted) return;
    await ShareDialog.showExport(context, course);
  }
}

/// The day, large, with one plain sentence of what's due under it.
class _TodayHeader extends StatelessWidget {
  const _TodayHeader({required this.now, required this.overdue, required this.dueToday, required this.thisWeek});

  final DateTime now;
  final int overdue;
  final int dueToday;
  final int thisWeek;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = context.colors;
    final status = [
      if (dueToday > 0) '$dueToday due today' else if (overdue > 0) 'nothing due today' else 'Nothing due today',
      if (thisWeek > 0) '$thisWeek more this week',
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            DateFormat('EEEE').format(now),
            style: text.displaySmall?.copyWith(fontSize: 44, letterSpacing: -1.6, height: 1.05),
          ),
          const SizedBox(height: 2),
          Text(DateFormat('MMMM d').format(now), style: text.titleMedium?.copyWith(color: colors.textSecondary)),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(children: [
              if (overdue > 0)
                TextSpan(
                  text: '$overdue overdue, ',
                  style: TextStyle(color: colors.urgentText, fontWeight: FontWeight.w700),
                ),
              TextSpan(text: '$status.'),
            ]),
            style: text.bodyLarge,
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.dot, required this.count});

  final String title;
  final Color dot;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    return Container(
      color: colors.background,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 10),
          Text(title, style: text.titleSmall),
          const SizedBox(width: 8),
          if (count > 0)
            Text('$count', style: text.labelMedium?.copyWith(color: colors.textSecondary)),
        ],
      ),
    );
  }
}

class _CourseFilterBar extends StatelessWidget {
  const _CourseFilterBar({required this.courses, required this.selected, required this.onSelected});

  final List<Course> courses;
  final String? selected;
  final ValueChanged<String?> onSelected;

  Future<void> _edit(BuildContext context) async {
    final course = selected != null
        ? courses.firstWhere((c) => c.code == selected)
        : await pickCourse(context, courses, title: 'Edit which course?');
    if (course == null || !context.mounted) return;
    await showCourseSheet(context, course);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          ChoiceChip(
            label: const Text('All'),
            selected: selected == null,
            onSelected: (_) => onSelected(null),
          ),
          for (final course in courses) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onLongPress: () => showCourseSheet(context, course),
              child: ChoiceChip(
                avatar: CircleAvatar(backgroundColor: courseColor(course.colorIndex), radius: 5),
                label: Text(course.code),
                // No tooltip: Tooltip claims long-press, which opens the course sheet.
                selected: selected == course.code,
                onSelected: (isSelected) => onSelected(isSelected ? course.code : null),
              ),
            ),
          ],
          const SizedBox(width: 4),
          IconButton(
            tooltip: selected == null ? 'Edit a course' : 'Edit $selected',
            icon: const Icon(Icons.tune_rounded, size: 20),
            onPressed: () => _edit(context),
          ),
        ],
      ),
    );
  }
}

/// Shown before any syllabus has been added.
class _FirstRun extends StatelessWidget {
  const _FirstRun({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 96),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, shape: BoxShape.circle),
            child: Icon(Icons.event_note_rounded, size: 38, color: colors.accent),
          ),
          const SizedBox(height: 20),
          Text('Add your first syllabus', style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              'Paste the course schedule or upload the PDF. DueToday finds every due date '
              'and sorts them by what\'s due first.',
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.textSecondary, height: 1.45),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add syllabus'),
          ),
        ],
      ),
    );
  }
}

/// The selected course has nothing in it.
class _CaughtUp extends StatelessWidget {
  const _CaughtUp();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 120),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.task_alt_rounded, size: 40, color: colors.success),
          const SizedBox(height: 16),
          Text('All caught up', style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(
            'Nothing left in this course.',
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Inline empty state for a single pinned section.
class _SectionCaughtUp extends StatelessWidget {
  const _SectionCaughtUp();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: AppRadius.cardAll,
          border: Border.all(color: colors.border.withValues(alpha: 0.8)),
        ),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline_rounded, size: 18, color: colors.success),
            const SizedBox(width: 10),
            Text('Nothing due today', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _CompletedGroup extends StatelessWidget {
  const _CompletedGroup({required this.items});

  final List<Assignment> items;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 20),
        childrenPadding: EdgeInsets.zero,
        leading: Icon(Icons.task_alt_rounded, size: 18, color: colors.success),
        title: Text('Completed (${items.length})', style: Theme.of(context).textTheme.titleSmall),
        children: [for (final a in items) AssignmentCard(key: ValueKey(a.id), assignment: a)],
      ),
    );
  }
}

/// Shown until the user swipes a card for the first time.
class _SwipeHint extends StatelessWidget {
  const _SwipeHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Text(
        'Tip: swipe a card right to complete it or left to delete it.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}
