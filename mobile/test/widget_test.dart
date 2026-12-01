import 'package:due_today/main.dart';
import 'package:due_today/models/assignment.dart';
import 'package:due_today/models/course.dart';
import 'package:due_today/services/api_service.dart';
import 'package:due_today/services/storage_service.dart';
import 'package:due_today/state/assignment_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AssignmentStore> _store(DateTime now) async {
  SharedPreferences.setMockInitialValues({});
  final store = AssignmentStore(await StorageService.create(), clock: () => now);
  await store.load();
  return store;
}

ApiService _offlineApi() =>
    ApiService(baseUrl: 'http://test', client: MockClient((_) async => http.Response('', 503)));

/// A tall phone-sized screen, so the lazily built dashboard shows every card.
void _usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.4;
  addTearDown(tester.view.reset);
}

void main() {
  final now = DateTime(2026, 9, 1, 9); // Tuesday 9 AM

  testWidgets('first launch shows the day and asks for a syllabus', (tester) async {
    _usePhoneScreen(tester);
    await tester.pumpWidget(DueTodayApp(store: await _store(now), api: _offlineApi()));

    expect(find.text('TUESDAY'), findsOneWidget);
    expect(find.text('September 1'), findsOneWidget);
    expect(find.text('Nothing due today.'), findsNothing); // no counts before a syllabus
    expect(find.text('Add your first syllabus'), findsOneWidget);
    // One call to action: the first-run button, with no FAB beside it.
    expect(find.text('Add syllabus'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('lists saved assignments under Due Today and completes them', (tester) async {
    _usePhoneScreen(tester);
    final store = await _store(now);
    await store.addAll(const Course(code: 'CSC 4330'), [
      Assignment(
        id: 'a1',
        courseCode: 'CSC 4330',
        title: 'Lab 1',
        dueAt: DateTime(2026, 9, 1, 23, 59),
        timeSpecified: true,
        weightPercent: 15,
        priority: Priority.high,
      ),
    ]);

    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));

    expect(find.text('1 due today.'), findsOneWidget); // header status line
    expect(find.text('Due today'), findsOneWidget); // sticky section header
    expect(find.text('Lab 1'), findsOneWidget);
    expect(find.text('Due in 14h'), findsOneWidget);
    expect(find.text('Tue, Sep 1 · 11:59 PM  ·  15% of grade'), findsOneWidget);
    expect(find.byIcon(Icons.flag_rounded), findsOneWidget); // high priority
    expect(find.byTooltip('Add to calendar'), findsOneWidget);

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();

    expect(store.assignments.single.completed, isTrue);
    expect(find.text('Completed (1)'), findsOneWidget);
  });

  Future<AssignmentStore> seeded() async {
    final store = await _store(now);
    await store.addAll(const Course(code: 'CSC 4330'), [
      Assignment(id: 'a1', courseCode: 'CSC 4330', title: 'Lab 1', dueAt: DateTime(2026, 9, 1, 23, 59)),
      Assignment(id: 'a2', courseCode: 'CSC 4330', title: 'Quiz 2', dueAt: DateTime(2026, 9, 3, 23, 59)),
    ]);
    await store.addAll(const Course(code: 'MATH 2057'), [
      Assignment(id: 'm1', courseCode: 'MATH 2057', title: 'Problem Set 1', dueAt: DateTime(2026, 9, 4)),
    ]);
    return store;
  }

  testWidgets('status line and countdown badges reflect urgency', (tester) async {
    _usePhoneScreen(tester);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    expect(find.text('1 due today, 2 more this week.'), findsOneWidget);
    expect(find.text('Due in 14h'), findsOneWidget); // Lab 1, tonight
    expect(find.text('Thursday'), findsOneWidget); // Quiz 2
    expect(find.text('Friday'), findsOneWidget); // Problem Set 1
  });

  testWidgets('swipe right completes, Undo restores', (tester) async {
    _usePhoneScreen(tester);
    final store = await seeded();
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));

    await tester.drag(find.text('Lab 1'), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(store.assignments.firstWhere((a) => a.id == 'a1').completed, isTrue);
    expect(find.text('Completed "Lab 1"'), findsOneWidget);
    expect(store.showSwipeHint, isFalse); // the tip goes away after the first swipe

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(store.assignments.firstWhere((a) => a.id == 'a1').completed, isFalse);
  });

  testWidgets('swipe left deletes, Undo restores', (tester) async {
    _usePhoneScreen(tester);
    final store = await seeded();
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));

    await tester.drag(find.text('Quiz 2'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(store.assignments.any((a) => a.id == 'a2'), isFalse);
    expect(find.text('Quiz 2'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Quiz 2'), findsOneWidget);
  });

  testWidgets('tapping a card opens the editor and saves changes', (tester) async {
    _usePhoneScreen(tester);
    final store = await seeded();
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));

    await tester.tap(find.text('Lab 1'));
    await tester.pumpAndSettle();
    expect(find.text('Edit assignment'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Lab 1: Git basics');
    await tester.tap(find.text('High'));
    await tester.enterText(find.widgetWithText(TextField, 'Notes'), 'Bring laptop');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final saved = store.assignments.firstWhere((a) => a.id == 'a1');
    expect(saved.title, 'Lab 1: Git basics');
    expect(saved.priority, Priority.high);
    expect(saved.notes, 'Bring laptop');
    expect(find.text('Lab 1: Git basics'), findsOneWidget);
  });

  testWidgets('course chips filter the dashboard', (tester) async {
    _usePhoneScreen(tester);
    final store = await seeded();
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));
    expect(find.text('Problem Set 1'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'CSC 4330'));
    await tester.pumpAndSettle();
    expect(find.text('Problem Set 1'), findsNothing);
    expect(find.text('Lab 1'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.text('Problem Set 1'), findsOneWidget);
  });

  testWidgets('course sheet renames and deletes a course', (tester) async {
    _usePhoneScreen(tester);
    final store = await seeded();
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));

    await tester.longPress(find.widgetWithText(ChoiceChip, 'MATH 2057'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Course name'), 'Calculus III');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.courseFor('MATH 2057')!.name, 'Calculus III');

    await tester.longPress(find.widgetWithText(ChoiceChip, 'MATH 2057'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete course'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(store.courseFor('MATH 2057'), isNull);
    expect(store.assignments.any((a) => a.courseCode == 'MATH 2057'), isFalse);
  });

  testWidgets('Add syllabus opens the paste screen', (tester) async {
    _usePhoneScreen(tester);
    await tester.pumpWidget(DueTodayApp(store: await _store(now), api: _offlineApi()));
    await tester.tap(find.text('Add syllabus'));
    await tester.pumpAndSettle();

    expect(find.text('Find assignments'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  testWidgets('renders in dark mode', (tester) async {
    _usePhoneScreen(tester);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(Theme.of(tester.element(find.byWidget(scaffold))).brightness, Brightness.dark);
    expect(find.text('TUESDAY'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('add all to calendar offers only upcoming open deadlines', (tester) async {
    _usePhoneScreen(tester);
    final store = await _store(now);
    await store.addAll(const Course(code: 'CSC 4330'), [
      Assignment(id: 'up1', courseCode: 'CSC 4330', title: 'Lab 2', dueAt: DateTime(2026, 9, 3, 17), timeSpecified: true),
      Assignment(id: 'up2', courseCode: 'CSC 4330', title: 'Quiz 1', dueAt: DateTime(2026, 9, 10, 9), timeSpecified: true),
      Assignment(id: 'past', courseCode: 'CSC 4330', title: 'HW 0', dueAt: DateTime(2026, 8, 28, 23, 59)),
      const Assignment(id: 'undated', courseCode: 'CSC 4330', title: 'Final Project'),
    ]);
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));

    await tester.tap(find.byTooltip('Add all to calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Add 2 deadlines to your calendar?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Add 2 deadlines to your calendar?'), findsNothing);
    expect(store.assignments.where((a) => a.addedToCalendar), isEmpty);
  });

  testWidgets('calendar handoff and legacy flags do not block bulk export', (tester) async {
    _usePhoneScreen(tester);
    final store = await _store(now);
    await store.addAll(const Course(code: 'CSC 4330'), [
      Assignment(id: 'up1', courseCode: 'CSC 4330', title: 'Lab 2', dueAt: DateTime(2026, 9, 3, 17)),
      Assignment(id: 'legacy', courseCode: 'CSC 4330', title: 'Quiz 1',
          dueAt: DateTime(2026, 9, 10, 9), addedToCalendar: true),
    ]);
    const channel = MethodChannel('add_2_calendar');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'add2Cal');
      return true; // The calendar opened, but the student didn't save.
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));

    await tester.tap(find.byTooltip('Add to calendar').first);
    await tester.pumpAndSettle();
    expect(find.text('Opened in calendar. Save the event there.'), findsOneWidget);
    expect(store.assignments.first.addedToCalendar, isFalse);

    await tester.tap(find.byTooltip('Add all to calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Add 2 deadlines to your calendar?'), findsOneWidget);
  });

  testWidgets('dashboard follows the clock each minute and on resume', (tester) async {
    _usePhoneScreen(tester);
    var clock = DateTime(2026, 9, 1, 9); // Tuesday 9 AM
    SharedPreferences.setMockInitialValues({});
    final store = AssignmentStore(await StorageService.create(), clock: () => clock);
    await store.load();
    await store.addAll(const Course(code: 'CSC 4330'), [
      Assignment(id: 'a1', courseCode: 'CSC 4330', title: 'Lab 1', dueAt: DateTime(2026, 9, 1, 9, 30), timeSpecified: true),
    ]);
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));
    expect(find.text('Due in 30m'), findsOneWidget);

    // A minute tick re-reads the clock without any user action.
    clock = DateTime(2026, 9, 1, 10);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('Due in 30m'), findsNothing);
    expect(find.text('Overdue'), findsWidgets);

    // Reopened the next morning: the header date catches up immediately.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = DateTime(2026, 9, 2, 8);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('WEDNESDAY'), findsOneWidget);
    expect(find.text('September 2'), findsOneWidget);
  });

  testWidgets('import, share, and export live in the overflow menu', (tester) async {
    _usePhoneScreen(tester);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    expect(find.byTooltip('Import class code'), findsNothing);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Import class code'), findsOneWidget);
    expect(find.text('Share a course'), findsOneWidget);
    expect(find.text('Export as Markdown'), findsOneWidget);
    expect(find.text('Export as Notion CSV'), findsOneWidget);
  });

  testWidgets('editing with All selected asks which course', (tester) async {
    _usePhoneScreen(tester);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    // The button sits at the end of the horizontally scrolling chip row.
    await tester.ensureVisible(find.byTooltip('Edit a course'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit a course'));
    await tester.pumpAndSettle();
    expect(find.text('Edit which course?'), findsOneWidget);

    await tester.tap(find.text('MATH 2057').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Course name'), findsOneWidget);
  });

  testWidgets('content stays a readable width on a tablet', (tester) async {
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    expect(tester.getSize(find.byType(CustomScrollView)).width, lessThanOrEqualTo(640));
  });

  testWidgets('week strip narrows the list to one day and back', (tester) async {
    _usePhoneScreen(tester);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    expect(find.text('TUESDAY'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(RegExp('^Thursday, September 3')));
    await tester.pumpAndSettle();
    // The big header follows the picked day, not today.
    expect(find.text('THURSDAY'), findsOneWidget);
    expect(find.text('TUESDAY'), findsNothing);
    expect(find.text('September 3, in 2 days'), findsOneWidget);
    expect(find.text('1 due.'), findsOneWidget);
    expect(find.text('Due Thursday'), findsOneWidget);
    expect(find.text('Quiz 2'), findsOneWidget);
    expect(find.text('Lab 1'), findsNothing);

    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(find.text('TUESDAY'), findsOneWidget);
    expect(find.text('Lab 1'), findsOneWidget);
  });

  testWidgets('Back clears a picked day instead of leaving the app', (tester) async {
    _usePhoneScreen(tester);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    await tester.tap(find.bySemanticsLabel(RegExp('^Friday, September 4')));
    await tester.pumpAndSettle();
    expect(find.text('FRIDAY'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('TUESDAY'), findsOneWidget);
    expect(find.text('Lab 1'), findsOneWidget);
  });

  testWidgets('swiping a tile in the picked-day view completes it and back', (tester) async {
    _usePhoneScreen(tester);
    final store = await seeded();
    await tester.pumpWidget(DueTodayApp(store: store, api: _offlineApi()));

    await tester.tap(find.bySemanticsLabel(RegExp('^Thursday, September 3')));
    await tester.pumpAndSettle();

    // A finished item stays in the day list, so the swipe must not leave a
    // dismissed tile in the tree.
    await tester.fling(find.text('Quiz 2'), const Offset(600, 0), 2000);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(store.assignments.firstWhere((a) => a.id == 'a2').completed, isTrue);
    expect(find.text('Quiz 2'), findsOneWidget);
    expect(find.text('Nothing left, 1 done.'), findsOneWidget);

    await tester.fling(find.text('Quiz 2'), const Offset(600, 0), 2000);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(store.assignments.firstWhere((a) => a.id == 'a2').completed, isFalse);
  });

  testWidgets('add syllabus screen scrolls instead of overflowing on a small phone', (tester) async {
    // iPhone SE-sized screen with large system text.
    tester.view.physicalSize = const Size(360 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    await tester.tap(find.text('Add syllabus'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The button sits below the fold; the page scrolls to reach it.
    await tester.ensureVisible(find.text('Find assignments'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Find assignments')).bottom, lessThanOrEqualTo(640));
    expect(tester.getSize(find.widgetWithText(TextField, 'Syllabus schedule')).height, greaterThanOrEqualTo(160));
  });

  testWidgets('syllabus box still fills a normal phone screen', (tester) async {
    _usePhoneScreen(tester);
    await tester.pumpWidget(DueTodayApp(store: await seeded(), api: _offlineApi()));

    await tester.tap(find.text('Add syllabus'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.widgetWithText(TextField, 'Syllabus schedule')).height, greaterThan(400));
    expect(find.text('Find assignments'), findsOneWidget);
  });
}
