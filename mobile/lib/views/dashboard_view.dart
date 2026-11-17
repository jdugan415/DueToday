import 'dart:async';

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

/// Home screen, laid out like a planner page: the day as a printed header, a
/// two-week strip to jump to any day, course filters, and assignments as
/// course-colored tiles under sticky section headers.
class DashboardView extends StatefulWidget {
  const DashboardView({super.key});

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> with WidgetsBindingObserver {
  /// Selected course code, or null for all courses.
  String? _filter;

  /// Day picked in the week strip, or null for the full overview.
  DateTime? _day;

  /// Rebuilds once a minute so countdowns ("Due in 4h") and the Overdue /
  /// Due Today / This Week sections follow the clock, not just user actions.
  Timer? _tick;

  static const Duration _fade = Duration(milliseconds: 250);
  static const Duration _tickInterval = Duration(minutes: 1);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTicking();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Reopened after hours or overnight: catch up at once, then keep ticking.
      setState(() {});
      _startTicking();
    } else if (state == AppLifecycleState.paused) {
      _tick?.cancel();
      _tick = null;
    }
  }

  void _startTicking() {
    _tick?.cancel();
    _tick = Timer.periodic(_tickInterval, (_) {
      if (mounted) setState(() {});
    });
  }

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
    final day = _day;
    final dayItems = day == null ? const <Assignment>[] : _itemsOn(day, visible);

    // With a day picked, Back returns to the overview instead of leaving the app.
    return PopScope(
      canPop: day == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _day = null);
      },
      child: Scaffold(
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
            key: ValueKey('${filter ?? '*all*'}|$firstRun|$day'),
            slivers: [
              SliverToBoxAdapter(
                child: _TodayHeader(
                  now: now,
                  day: day,
                  dayItems: dayItems,
                  showStatus: !firstRun,
                  overdue: buckets.overdue.length,
                  dueToday: buckets.dueToday.length,
                  thisWeek: buckets.thisWeek.length,
                ),
              ),
              if (!firstRun)
                SliverToBoxAdapter(
                  child: _WeekStrip(
                    now: now,
                    items: visible,
                    selected: day,
                    onSelected: (picked) => setState(() => _day = picked),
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
              else if (visible.isEmpty)
                const SliverFillRemaining(hasScrollBody: false, child: _CaughtUp())
              else if (day != null)
                ..._daySection(context, day, dayItems, now)
              else ...[
                ..._section(context, 'Overdue', buckets.overdue, titleColor: colors.urgentText),
                ..._section(context, 'Due today', buckets.dueToday, showWhenEmpty: true),
                ..._section(context, 'This week', buckets.thisWeek),
                ..._section(context, 'Later', buckets.later),
                ..._section(context, 'No date', buckets.unscheduled),
                if (buckets.completed.isNotEmpty) SliverToBoxAdapter(child: _CompletedGroup(items: buckets.completed)),
                if (store.showSwipeHint) const SliverToBoxAdapter(child: _SwipeHint()),
              ],
              if (!firstRun) const SliverToBoxAdapter(child: SizedBox(height: 120)),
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
      ),
    );
  }

  static List<Assignment> _itemsOn(DateTime day, List<Assignment> visible) =>
      visible.where((a) => a.dueAt != null && DateUtils.isSameDay(a.dueAt, day)).toList()
        ..sort(DashboardBuckets.compareByUrgency);

  /// A sliver group whose header stays pinned while its tiles scroll under it.
  List<Widget> _section(
    BuildContext context,
    String title,
    List<Assignment> items, {
    Color? titleColor,
    bool showWhenEmpty = false,
  }) {
    if (items.isEmpty && !showWhenEmpty) return const [];
    return [
      SliverMainAxisGroup(
        slivers: [
          PinnedHeaderSliver(child: _SectionHeader(title: title, count: items.length, color: titleColor)),
          if (items.isEmpty)
            const SliverToBoxAdapter(child: _EmptyLine(text: 'Nothing due today.'))
          else
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (context, i) => AssignmentCard(key: ValueKey(items[i].id), assignment: items[i]),
            ),
        ],
      ),
    ];
  }

  /// Everything due on the day picked in the week strip, done or not.
  List<Widget> _daySection(BuildContext context, DateTime day, List<Assignment> items, DateTime now) {
    final isToday = DateUtils.isSameDay(day, now);
    // The header above already names the day, so this one says what's listed.
    final title = isToday ? 'Due today' : 'Due ${DateFormat('EEEE').format(day)}';
    return [
      SliverToBoxAdapter(
        child: _SectionHeader(
          title: title,
          count: items.length,
          trailing: TextButton(onPressed: () => setState(() => _day = null), child: const Text('Show all')),
        ),
      ),
      if (items.isEmpty)
        SliverToBoxAdapter(
          child: _EmptyLine(text: isToday ? 'Nothing due today.' : 'Nothing due ${DateFormat('EEEE').format(day)}.'),
        )
      else
        SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, i) => AssignmentCard(key: ValueKey(items[i].id), assignment: items[i]),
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
      messenger.showSnackBar(const SnackBar(content: Text('No upcoming deadlines to add.')));
      return;
    }

    final count = items.length == 1 ? '1 deadline' : '${items.length} deadlines';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Add $count to your calendar?'),
        content: Text(
          'Upcoming assignments from ${course?.displayName ?? 'all courses'} go into one calendar file. '
          'Pick your calendar app and confirm the import there. If you already saved an event, importing it again may duplicate it.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    HapticFeedback.lightImpact();
    try {
      final result = await IcsService.share(
        items,
        calendarName: course == null ? 'DueToday' : 'DueToday · ${course.code}',
      );
      if (context.mounted && result.status == ShareResultStatus.success) {
        messenger.showSnackBar(const SnackBar(content: Text('Shared calendar file. Confirm the import in your calendar app.')));
      }
    } on Exception catch (error) {
      if (context.mounted) messenger.showSnackBar(SnackBar(content: Text("Couldn't open the calendar file: $error")));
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

/// The day as a printed planner header, with one plain sentence under it.
/// Shows today, or the day picked in the week strip.
class _TodayHeader extends StatelessWidget {
  const _TodayHeader({
    required this.now,
    required this.day,
    required this.dayItems,
    required this.showStatus,
    required this.overdue,
    required this.dueToday,
    required this.thisWeek,
  });

  final DateTime now;

  /// Day picked in the week strip, or null for today's overview.
  final DateTime? day;

  /// Everything due on [day].
  final List<Assignment> dayItems;

  /// False before any syllabus is added, when a count would mean nothing.
  final bool showStatus;
  final int overdue;
  final int dueToday;
  final int thisWeek;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = context.colors;
    final picked = day;
    if (picked != null && !DateUtils.isSameDay(picked, now)) return _pickedDay(context, picked);
    final status = [
      if (dueToday > 0) '$dueToday due today' else if (overdue > 0) 'nothing due today' else 'Nothing due today',
      if (thisWeek > 0) '$thisWeek more this week',
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(DateFormat('MMMM d').format(now), style: text.titleMedium?.copyWith(color: colors.textSecondary)),
          // The day is the page's one loud element.
          Text(DateFormat('EEEE').format(now).toUpperCase(), style: text.displayLarge),
          if (showStatus) ...[
            const SizedBox(height: 10),
            Text.rich(
              TextSpan(children: [
                if (overdue > 0)
                  TextSpan(
                    text: '$overdue overdue, ',
                    style: TextStyle(color: colors.urgentText, fontWeight: FontWeight.w600),
                  ),
                TextSpan(text: '$status.'),
              ]),
              style: text.bodyLarge,
            ),
          ],
        ],
      ),
    );
  }

  Widget _pickedDay(BuildContext context, DateTime picked) {
    final text = Theme.of(context).textTheme;
    final colors = context.colors;
    final away = DateUtils.dateOnly(picked).difference(DateUtils.dateOnly(now)).inDays;
    final relative = switch (away) {
      1 => 'tomorrow',
      -1 => 'yesterday',
      > 1 => 'in $away days',
      _ => '${-away} days ago',
    };
    final open = dayItems.where((a) => !a.completed).length;
    final done = dayItems.length - open;
    final status = [
      if (open > 0) '$open due' else if (done == 0) 'Nothing due' else 'Nothing left',
      if (done > 0) '$done done',
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${DateFormat('MMMM d').format(picked)}, $relative',
            style: text.titleMedium?.copyWith(color: colors.textSecondary),
          ),
          Text(DateFormat('EEEE').format(picked).toUpperCase(), style: text.displayLarge),
          if (showStatus) ...[
            const SizedBox(height: 10),
            Text('$status.', style: text.bodyLarge),
          ],
        ],
      ),
    );
  }
}

/// Two weeks of day chips starting today. Dots show what's due that day in
/// course colors; tapping a day narrows the list to it, tapping again clears.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.now, required this.items, required this.selected, required this.onSelected});

  static const int days = 14;

  final DateTime now;
  final List<Assignment> items;
  final DateTime? selected;
  final ValueChanged<DateTime?> onSelected;

  @override
  Widget build(BuildContext context) {
    final store = context.read<AssignmentStore>();
    final start = DateUtils.dateOnly(now);
    final dots = <DateTime, List<int>>{};
    for (final a in items) {
      final due = a.dueAt;
      if (due == null || a.completed) continue;
      final colorIndex = store.courseFor(a.courseCode)?.colorIndex ?? courseColorIndexFor(a.courseCode);
      final slots = dots.putIfAbsent(DateUtils.dateOnly(due), () => []);
      if (!slots.contains(colorIndex)) slots.add(colorIndex);
    }

    return SizedBox(
      height: 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: days,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final date = DateTime(start.year, start.month, start.day + i);
          final isSelected = selected != null && DateUtils.isSameDay(selected, date);
          return _DayChip(
            date: date,
            isToday: i == 0,
            selected: isSelected,
            dots: dots[date] ?? const [],
            onTap: () => onSelected(isSelected ? null : date),
          );
        },
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.date,
    required this.isToday,
    required this.selected,
    required this.dots,
    required this.onTap,
  });

  final DateTime date;
  final bool isToday;
  final bool selected;
  final List<int> dots;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final brightness = Theme.of(context).brightness;
    final fg = selected ? colors.onInk : colors.textPrimary;
    final count = dots.length;

    return Semantics(
      button: true,
      selected: selected,
      label: '${DateFormat('EEEE, MMMM d').format(date)}${isToday ? ', today' : ''}, '
          '${count == 0 ? 'nothing due' : '$count ${count == 1 ? 'course has' : 'courses have'} work due'}',
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.ink : colors.fieldFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: isToday && !selected ? BorderSide(color: colors.ink, width: 1.5) : BorderSide.none,
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          onTap: onTap,
          child: SizedBox(
            width: 50,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(DateFormat('EEE').format(date), style: text.labelMedium?.copyWith(color: fg)),
                Text('${date.day}', style: text.headlineSmall?.copyWith(color: fg, height: 1.05)),
                const SizedBox(height: 4),
                SizedBox(
                  height: 6,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final slot in dots.take(3))
                        Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.symmetric(horizontal: 1.5),
                          decoration: BoxDecoration(
                            // On the black chip the pastel reads; on paper the deep hue does.
                            color: selected ? courseColor(slot) : courseTile(slot, brightness).dot,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.count, this.color, this.trailing});

  final String title;
  final int count;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    return Container(
      color: colors.background,
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
      child: Row(
        children: [
          // The title gives way first, so the trailing action never leaves the screen.
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.headlineSmall?.copyWith(color: color),
                  ),
                ),
                const SizedBox(width: 8),
                if (count > 0) Text('$count', style: text.titleMedium?.copyWith(color: colors.textSecondary)),
              ],
            ),
          ),
          if (trailing != null) trailing!,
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
    final brightness = Theme.of(context).brightness;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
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
                avatar: CircleAvatar(backgroundColor: courseTile(course.colorIndex, brightness).dot, radius: 5),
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

/// Shown before any syllabus has been added: three sample tiles show what
/// the page will look like, then one button to start.
class _FirstRun extends StatelessWidget {
  const _FirstRun({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final brightness = theme.brightness;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Column(
              children: [
                for (final (slot, label, angle) in [(0, 'Lab 1', -0.02), (2, 'Quiz 2', 0.015), (3, 'Midterm', -0.01)])
                  Transform.rotate(
                    angle: angle,
                    child: Container(
                      height: 44,
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: courseTile(slot, brightness).fill,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        label,
                        style: theme.textTheme.titleMedium?.copyWith(color: courseTile(slot, brightness).ink),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Text('Add your first syllabus', style: theme.textTheme.displaySmall),
          const SizedBox(height: 8),
          Text(
            'Paste the course schedule or upload the PDF. DueToday finds every due date '
            'and lays them out by day, one color per course.',
            style: theme.textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('All caught up', style: theme.textTheme.displaySmall),
          const SizedBox(height: 6),
          Text(
            'Nothing left in this course.',
            style: theme.textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// A quiet line under a section that has nothing in it.
class _EmptyLine extends StatelessWidget {
  const _EmptyLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.border), bottom: BorderSide(color: colors.border))),
      child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.textSecondary)),
    );
  }
}

class _CompletedGroup extends StatelessWidget {
  const _CompletedGroup({required this.items});

  final List<Assignment> items;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 20),
        childrenPadding: EdgeInsets.zero,
        title: Text('Completed (${items.length})', style: Theme.of(context).textTheme.headlineSmall),
        children: [for (final a in items) AssignmentCard(key: ValueKey(a.id), assignment: a)],
      ),
    );
  }
}

/// Shown until the user swipes a tile for the first time.
class _SwipeHint extends StatelessWidget {
  const _SwipeHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Text(
        'Tip: swipe a tile right to complete it or left to delete it.',
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}
