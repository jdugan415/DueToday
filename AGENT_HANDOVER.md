# AGENT_HANDOVER.md: DueToday

> **For AI coding agents and teammates.** Read this whole file before changing code. It is the source of truth for architecture, the API contract, and who owns what. If your PR changes anything described here, update this file in the same PR.

- **Project:** DueToday, a mobile syllabus parser, priority assignment tracker, and zero-permission calendar sync for college students.
- **Timeline:** 4-week senior capstone, 4 people (bootstrap landed 2026-10-27).
- **Repo layout:** `backend/` (FastAPI), `mobile/` (Flutter, Android), `.github/workflows/build.yml` (CI).
- **Current priority:** getting onto Google Play. The critical path, owners, and every remaining launch task are in **§7 Google Play launch checklist**. Start there.

---

## 0. Non-negotiable rules (read first)

1. **Zero-permission rule.** The merged Android manifest may hold only `android.permission.INTERNET`. Never add `READ_CALENDAR`, `WRITE_CALENDAR`, storage, notification, contacts, or any other dangerous permission. CI fails the build if one appears (step "Verify zero-permission manifest").
2. **Calendar writes go through Intents only.** `CalendarService` uses `add_2_calendar`, which fires `Intent.ACTION_INSERT` on `CalendarContract.Events`. Never insert into the Calendar ContentProvider directly, and never add `device_calendar` or a similar plugin.
3. **The device is the source of truth.** Assignments live in SharedPreferences on the phone. The backend is stateless except for opt-in class-code sharing.
4. **The API contract (§3) is shared.** Changing a field name or type means updating `backend/app/models.py`, `mobile/lib/services/api_service.dart`, the model `fromJson`/`toJson` code, tests on both sides, and §3, all in one PR.
5. **Datetimes are naive local wall-clock time** (`2026-09-28T23:59:00`, no `Z`, no offset), both in the API and in storage. Don't convert to UTC.
6. **Keep `main` green.** Every PR must pass both CI jobs (backend pytest; Flutter analyze + test + AAB build + permission check).

---

## 1. Architecture & philosophy

```
┌────────────────────── Android device ──────────────────────┐
│  PasteView ──► StagingView ──► AssignmentStore ◄── Dashboard│
│      │  (edit/delete)            │  (ChangeNotifier)   │      │
│      │                           ▼                     │      │
│      │                    StorageService          AssignmentCard
│      │                  (SharedPreferences)            │      │
│      │                                                 ▼      │
│      │                                   CalendarService      │
│      │                         Intent.ACTION_INSERT ──► Google/Samsung
│      ▼                                                 Calendar app
│  ApiService ─── HTTPS ───────────────────────────┐            │
└──────────────────────────────────────────────────┼────────────┘
                                                   ▼
                       FastAPI (Render / Fly.io free tier)
                       ├─ POST /api/parse       → parser.py (stateless, deterministic regex)
                       ├─ POST /api/courses     → database.py → Supabase Postgres
                       └─ GET  /api/courses/{c} → database.py
```

### Zero-permission intent pattern
The app never reads or writes the calendar itself. Tapping the calendar icon on an `AssignmentCard` calls `CalendarService.addAssignmentToDeviceCalendar`, which builds an `Event` titled `[COURSE] Title` (start = due time, end = +1 h) and hands it to the system's calendar app in a pre-filled "new event" screen. The user taps Save there. Because the OS-provided app does the writing, DueToday needs no runtime permission prompt and passes Play review with no sensitive-permission declaration.

- `Add2Calendar.addEvent2Cal` returns `true` when the calendar app opened, not when the user saved. The app reports that the calendar opened and leaves the assignment eligible for export.
- The manifest `<queries>` block for `android.intent.action.INSERT` + `vnd.android.cursor.item/event` is required on Android 11+ for package visibility. It is not a permission.
- `tools:node="remove"` entries for the calendar permissions are a safety net in case a dependency ever merges them in.

### Offline-first state strategy
- `AssignmentStore` (`lib/state/assignment_store.dart`, a `ChangeNotifier` exposed with `provider`) holds every `Assignment` and `Course`. Every mutation calls `_persist()`, which notifies listeners and writes JSON to SharedPreferences (`assignments_v1`, `courses_v1`).
- The network is needed only to **parse** new text and to **share/import** class codes. Everything else (dashboard, completing, deleting, calendar export) works in airplane mode.
- `addAll` keeps saved assignments on ID matches and adds unseen IDs. Parser IDs are a stable hash of `course|title|date`, so re-parsing the same syllabus preserves local edits without duplicating matching items.
- Class-code imports go through `importShared`, not `addAll`. It never overwrites a local item: an incoming task is skipped when its id is already on the phone (same code imported again) or when the same course already has an item with the same title (case- and whitespace-insensitive) on the same due day (the student parsed the syllabus too, or the sharer pressed "New code"). Skipped items keep their completed and calendar state. It returns how many were added, and the import snackbar reports both counts.
- Storage keys are versioned (`_v1`). If you change the persisted shape incompatibly, bump to `_v2` and write a migration in `StorageService`. Don't silently break existing installs.

### Parser strategy (backend/app/parser.py)
Deterministic regex plus heuristics, with no ML and no external calls, so it's free to host and fully unit-testable. Per line it:
1. Strips bullets and skips holiday / "no class" / office-hours lines.
2. Finds explicit dates: `MM/DD`, `MM/DD/YY(YY)`, ISO `YYYY-MM-DD`, `Sept 28`, `Sep. 28`, `October 4th`, `Nov 1st, 2026`. Ranges like `Oct 12 – Oct 16` use the end date.
3. Finds relative dates: `Tuesday`, `next Fri`, `today`, `tomorrow`. Weekdays resolve to the first matching day on or after an anchor: the line's own date, else the last header row (e.g. `Week 5 (Sept 21)`), else `reference_date`. `next` adds 7 days.
4. Resolves year-less dates to the occurrence **nearest** `reference_date`, so a December paste of `1/15 Exam` lands in January of the next year.
5. Finds times (`11:59 PM`, `5pm`, `5 p.m.`, `14:30`, `noon`, `midnight`), percentages (`20%`) and points (`50 pts`). When no time is given, it falls back to `default_due_time` (23:59) with `time_specified: false`.
6. Finds task keywords: Final Exam, Midterm, Exam, Homework/HW, Quiz, Project, Lab, Discussion, Essay, Assignment, Presentation. It skips announcements ("Exam 1 review", "HW 3 assigned", "grades posted", "study for the midterm") and merges compound titles ("Final Project presentation").
7. Assigns each task its own date, time, and weight when several share a line, using two styles: *leading* (`9/12 Quiz 1, 9/14 HW 2`) and *trailing* (`Quiz 2 due 9/12; HW 3 due 9/14`). An explicit `due <date>` in a task's segment always wins.
8. Scores `priority` (importance: exams/midterms, ≥15 %, or ≥100 pts → high; projects/essays/presentations, ≥5 %, or ≥50 pts → medium; else low) and `confidence` (lower for relative dates, inherited context dates, and default times). The app flags items with confidence < 0.8 or no date in StagingView.

Add a pytest case to `backend/test_parser.py` for every parser change or bug report. That file is the parser's spec.

---

## 2. Current system state

> Last verified 2026-10-27 with Flutter 3.47.2 / Dart 3.13.2: `flutter analyze` reports no issues, all 43 Flutter tests pass, `flutter build appbundle --release` succeeds, and the merged release manifest holds only `INTERNET` (plus AndroidX's app-private `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`). Backend: 110 pytest cases pass. On a Pixel 9 Pro emulator against a local backend, the full PDF flow worked with a real syllabus: system picker (no permission prompt) → upload → review (on Oct 27: 14 upcoming items shown, 12 past items left out behind a switch) → save → dashboard with no Overdue flood. It has not been tested on a physical phone.
>
> **2026-10-27 updates:**
> - The Agent 2 (backend), Agent 3 (UX), and Agent 4 (export) items from §5 have been implemented. §5 now lists what is left for each.
> - **PDF syllabus upload** is complete: `POST /api/parse-pdf` and the "Or upload syllabus PDF" card on the paste screen. The real Dart client was verified against the real server with generated PDFs.

### ✅ Implemented

- **2026-11-19 duplicate parser details:** matching normalized titles on the same date merge before response construction. Explicit times replace missing times; available weights and points are preserved, including grading-table metadata attached to an exact date that replaces an overview window. Conflicting explicit times keep the first time as a review candidate, lower confidence to 0.6, and emit a warning with combined source lines. Different dates remain separate; conflicting grading values retain the first non-null value. No API fields changed.

- **2026-11-12 code-review fixes (ECC Flutter/Dart review):**
  1. *Shared courses keep date-only deadlines date-only.* `time_specified` is now sent in `POST /api/courses`, stored in a new `tasks.time_specified` column (Alembic `0002`, server default `true`), and returned by `GET /api/courses/{code}`. Before, every imported dated item showed the parser's fallback 11:59 PM as if the syllabus said so. Rows shared earlier, and older app versions that don't send the flag, default to `true`, which is the old behavior.
  2. *Importing a class code no longer duplicates the student's own items.* See `importShared` in §1.
  3. *Malformed server responses show an error instead of hanging.* `ApiService._decode` turns `TypeError`/`FormatException` from response parsing into `ApiException` (parse, PDF parse, share, import). Parse `warnings` are copied into a real list so a bad value fails up front, not during a later build. The import dialog clears its spinner in `finally`.
  4. *The dashboard follows the clock.* `DashboardView` rebuilds once a minute and on app resume (`WidgetsBindingObserver`; the timer stops while paused), so countdowns, the Overdue/Due Today/This Week sections and the header date stay current.
  **CI follow-up (same day):** CI's `channel: stable` picked up Flutter 3.50.0, which rejects AGP 9.1.0, so the release build failed. AGP is now 9.1.1 and the Gradle wrapper 9.5.0. CI still floats on `stable`, so a future Flutter release can break the build the same way; pin `flutter-version` in `build.yml` if that becomes a problem.
  Validation: `flutter analyze` reports no issues and all 70 Flutter tests pass (12 new: `test/share_import_test.dart` and a clock/resume dashboard test in `widget_test.dart`). **Backend tests were not run locally** (pip is broken on the dev Mac's Homebrew Python and Docker was down). The new `test_share_round_trips_time_specified` and `test_migrations.py` check `0002`, so CI is the first run. No device test performed. Deploying `main` applies `0002` to Supabase automatically (`alembic upgrade head` on start). A local SQLite `backend/duetoday.db` made by `create_all` before this change lacks the column: delete it and it will be recreated.

- **2026-11-10 parser accuracy pass:** audited schedule sections from five public university syllabi; source links, scope, and unresolved findings are in `backend/PARSER_ACCURACY.md`. Fixed tab-encoded PDF word spaces, day-first month dates, exam rows marked “no class,” numbered plural task groups, and exact exam dates superseding weekly windows. Window-derived dates now request review (confidence < 0.8). Added synthetic parser and generated-PDF regressions; no real source syllabi added. Wrapped cells, broader task vocabulary, policy false positives, and conflicting source dates still need work, so the original whole-document accuracy task remains open.
  Validation: 124 backend tests and 58 Flutter tests pass; Flutter analysis reports no issues. No live deployment or physical-device test performed.

- **2026-11-05 parsing retry:** PasteView keeps syllabus text and course code after API errors and displays a persistent error with Retry. Text retries use the current fields; PDF retries reuse selected bytes without reopening the picker. Input survives while the screen stays open, not app restarts. Request guards cover file picking, parsing, and navigation to Review to prevent duplicate requests/routes.
  Validation: all 58 Flutter tests and 110 backend tests pass; Flutter analysis reports no issues. Regression tests cover failed text/PDF requests, preserved input, repeated retry taps, and a single Review route. No device test performed.

- **2026-11-03 deadline review prompts:** StagingView explains missing dates, low-confidence deadlines, and assumed times with the original syllabus line. Students can confirm a deadline or explicitly leave it unset before saving. Review acknowledgments last for the import session and reset when date/time changes; confirmations do not rewrite parser confidence or time provenance. This uses existing parser metadata; class-weekday clarification and detecting every inferred year remain future work.
  Validation: 56 Flutter tests and 110 backend tests pass; Flutter analysis reports no issues. No physical-device check performed for these prompts.
- **2026-11-02 privacy policy page (§7 B4):** `docs/privacy.md`, with `docs/index.md` and `docs/_config.yml`, is the Play-required privacy policy, published with GitHub Pages from `/docs` on `main`. Docs only: no code or dependency changes. **2026-11-03:** Pages is enabled (Settings → Pages → `main` `/docs`) and the policy is live at **https://jdugan415.github.io/DueToday/privacy**, with developer **DueToday Team** and contact **duetoday.app@gmail.com**. Remaining 🧑 step: paste that URL into Play Console → App content → Privacy policy once the app exists there (§7 C1).

- **2026-11-01 add all to calendar:** one-tap `.ics` export of upcoming deadlines from the dashboard (row below). Written without a local Flutter toolchain: run `flutter analyze && flutter test` before merging.

- **2026-10-30 deployment preparation:** root `render.yaml` configures the Docker web service, backend build context, `/health` check, and a prompted `DATABASE_URL`. `backend/DEPLOYMENT.md` covers Supabase, Render, the existing CI `API_BASE_URL` wiring, and live acceptance checks. Deployment, the live URL variable, and real-phone verification are still pending; B1–B2 remain incomplete.
  Validation: Render's official JSON schema accepts the Blueprint; 110 backend tests and 43 Flutter tests pass, and Flutter analysis reports no issues. Docker build and live Supabase/Render checks have not been run.

| Area | File(s) | Notes |
| --- | --- | --- |
| Parse API | `backend/app/main.py`, `parser.py`, `models.py` | Full algorithm in §1. 87 parser edge-case tests. Tabs and runs of 3+ spaces are treated as table-cell boundaries, so a "Topic" column never leaks into a title. **Prose filtering** (tuned on a real 2026 LSU syllabus): plural keywords ("Quizzes", "Labs") are categories, not items; a keyword followed within two words by a policy word ("accounts for", "should", "contributes", "policy", "weight", "schedule"...) or starting a lowercase list is a sentence; a bare "Final" must stand alone ("Final date to drop" is skipped); context dates flow only into short schedule lines (≤ 8 words, no weight, not a bare heading); undated grading-table rows merge their weight into the dated item with the same title; sentence-style duplicates of a dated item are dropped. |
| PDF parse API | `backend/app/pdf_text.py`, `main.py` | `POST /api/parse-pdf` (multipart): pypdf **layout-mode** extraction (keeps table rows on one line, column gaps intact), first 60 pages, 10 MB cap. Clear errors for scanned/no-text (422), password-protected (422), corrupt (422), non-PDF (415), and too-large (413) files. Same rate limit as `/api/parse`. Words hyphenated across a wrapped table cell ("Examina-" / "tion") are rejoined. Tested in `test_pdf.py` (14 tests) with real PDFs built by `pdf_fixtures.py` (no extra deps). **Real-world check:** a 4-page assessment-schedule PDF yields 26 items, all genuine (6 labs, 5 quizzes, 5 HWs with 2% each, project milestones, midterm with time, final with 35%). A policy-heavy full syllabus yields 1 item instead of 66. |
| Share / import API | `main.py`, `database.py` | 5-char codes from a 31-char unambiguous alphabet (no 0/O/1/I/L). Collision retry. |
| `.ics` calendar feed | `backend/app/ics.py`, `main.py` | `GET /api/courses/{code}/calendar.ics`: RFC 5545, floating local times, escaped text, 75-octet line folding, stable UIDs, 6 h refresh hint. Undated tasks are skipped. |
| Rate limiting | `backend/app/ratelimit.py` | In-memory sliding window per client IP → `429` + `Retry-After`. Defaults: parse 30/min, share 20/h, lookups (JSON + .ics) 60/min. Env-tunable. |
| DB connector | `database.py` | `DATABASE_URL` → Postgres via psycopg 3 (Supabase-pooler-safe: `prepare_threshold=None`); fallback `sqlite:///./duetoday.db`. |
| Migrations | `backend/alembic.ini`, `backend/migrations/` | Alembic baseline `0001`; `0002` adds `tasks.time_specified` (boolean, not null, server default true). The Docker image runs `alembic upgrade head` before starting. `create_all` runs only for SQLite. `test_migrations.py` fails if models and migrations drift. |
| API tests | `backend/test_api.py`, `conftest.py` | In-memory SQLite via dependency override; rate limiters reset between tests. |
| Docker | `backend/Dockerfile` | Python 3.12-slim, non-root, honours `$PORT`, trusts proxy headers so rate limits see real client IPs. |
| Models | `mobile/lib/models/*.dart` | `Assignment`, `Course`, `ShareCode`, `DashboardBuckets` (Overdue / Due Today / This Week / Later / No Date / Completed). |
| API client | `lib/services/api_service.dart` | 60 s timeout for free-tier cold starts; FastAPI `detail` surfaced as `ApiException.message`. Sends the device's date as `reference_date`. Response bodies that break the contract (missing field, wrong type, bad date) become an `ApiException` via `_decode`, so screens show their normal error and Retry. |
| Calendar | `lib/services/calendar_service.dart` | Intent delegation as specified; `buildEvent` is unit-tested. |
| Storage | `lib/services/storage_service.dart` | SharedPreferences JSON; corrupt cache → empty list + `debugPrint`. |
| State | `lib/state/assignment_store.dart` | Upsert, update, remove, toggle complete, calendar flag, share code, `importShared` (de-duplicating class-code import, see §1). Injectable clock for tests. |
| PDF upload | `lib/views/paste_view.dart`, `lib/services/api_service.dart` | "Or upload syllabus PDF" card → system document picker (`file_picker` 13 / `android_file_picker` 2.1, Storage Access Framework, **no storage permission**) → `ApiService.parseSyllabusPdf` (multipart, 120 s timeout, 10 MB client-side check) → same review screen as pasted text. A `LinearProgressIndicator` plus a "Reading <file>…" status show during upload. `PasteView(pickPdf: …)` is injectable for tests. |
| Past items on import | `lib/views/staging_view.dart` | Items already due when the review screen opens are **left out by default**, so a mid-semester import doesn't flood Overdue. A banner ("12 items are already past due") has a switch to include them; included ones are marked "Past due". The past set is fixed when the screen opens, so editing a date never makes an item vanish. Undated items always stay. If *everything* is past (an old syllabus), they're included by default. Tested in `test/staging_view_test.dart`. |
| Screens | `lib/views/paste_view.dart`, `staging_view.dart`, `dashboard_view.dart`, `edit_assignment_view.dart` | Paste (clipboard button, sample schedule, PDF upload) → staging (edit title, date/time pickers, swipe to delete, review warnings, course code/name) → dashboard → edit screen (title, date/time/clear, priority, notes, delete with Undo, original syllabus line). |
| Dashboard | `lib/views/dashboard_view.dart` | Course filter chips (shown with ≥ 2 courses; long-press or ⚙ opens course settings), export menu, share, import. Animated cross-fade on filter change. Rebuilds every minute and on app resume so time-based labels and sections stay current. |
| Widgets | `lib/widgets/assignment_card.dart`, `share_dialog.dart`, `course_sheet.dart` | Card: swipe right = complete/un-complete, swipe left = delete, both with Undo; tap = container-transform into the editor; checkbox; animated strike-through; calendar icon opens a pre-filled event in the calendar app (no "added" state, since the app can't see whether it was saved). Share dialog: generate/copy code **and** copy the `.ics` feed link. Course sheet: rename, pick badge color, delete course + its assignments. |
| Export | `lib/services/export_service.dart` | Markdown checklist and Notion-ready CSV (RFC 4180) for all courses or the filtered one, sent through the Android share sheet via `share_plus` (private FileProvider in the cache dir, no storage permission). |
| **Add all to calendar** | `lib/services/ics_service.dart`, `lib/views/dashboard_view.dart`, `lib/state/assignment_store.dart` | Dashboard app-bar button (`edit_calendar` icon, respects the course filter). Builds one RFC 5545 `.ics` with every **dated, open, upcoming** assignment, even after an earlier calendar handoff, confirms the count in a dialog, then hands the file to the share sheet (`text/calendar`) so the user picks their calendar app; no new plugin, no permission. Same format as `backend/app/ics.py` (floating times, escaping, 75-octet folding, CRLF) with stable `UID:assignment-<id>@duetoday`. The app reports a successful file handoff without assuming the calendar imported it. Legacy `addedToCalendar` values do not affect eligibility; users are warned that importing events they already saved may duplicate them. Tested in `test/ics_service_test.dart` and two dashboard widget tests. **Not yet verified on a device:** Samsung Calendar opens `.ics` files; the Google Calendar Android app may not import them from the share sheet (fallback: save to Drive/email and import at calendar.google.com). |
| **Design system** | `lib/theme/app_theme.dart` | **Paper planner** (redesigned 2026-11-03 on `ui/planner-redesign`): black ink on near-white paper (light bg `#FBFBF9`, ink `#000`, secondary text `#5C5C57`; dark bg `#000`, ink `#FFF`). No indigo and no shadows anywhere: primary buttons, selected chips, and the FAB are solid `ink` pills. **Each course is a solid pastel tile** (`courseColors`: blue, mint, pink, butter, sky, lime, peach, sand) with black text in both themes (dimmed 16% in dark mode); `courseTile(index, brightness)` returns fill/ink/dot. Tiles have no border or shadow. Tags on tiles use the fixed `onTileUrgent` red (overdue) or black (due within 24 h). Semantic colors live in the `AppColors` ThemeExtension; read them with `context.colors`, never hard-code hex in widgets. Status fills (`urgent`/`warning`/`success`/`today`) are for dots and tints; **text uses the `*Text` variants**, all 4.5:1 or better on the page and every tile. Destructive FilledButtons use `destructiveButtonStyle(context)`. Screens wrap content in `ContentWidth` (max 640 px). The Review screen is a flat checklist split by rules, not cards. **Fonts** (both bundled in `assets/fonts`, OFL licenses registered in `main.dart`): Big Shoulders Display 700–900 for display/headline styles (the day name, section titles, screen headings) and Instrument Sans 400–700 for everything else. `google_fonts` was evaluated and dropped: runtime fetching breaks offline-first. The dashboard's **week strip** shows 14 days with course-colored dots; tapping a day filters the list to it. UI copy is sentence case and the add flow is called "Add syllabus" everywhere. Course colors come from a stable FNV hash of the course code (`courseColorIndexFor`); users can recolor them. |
| Countdown labels | `lib/models/due_label.dart` | "Due in 4h" / "Due in 20m" (< 24 h, rose), "Tomorrow", weekday, "Nov 12", "Overdue 2d", with urgency levels that drive the card's left accent strip and badge color. Unit-tested in `test/due_label_test.dart`. |
| Haptics | card, share sheet, import | `HapticFeedback.lightImpact` (calendar, copy), `mediumImpact` (complete). These use the view's haptic feedback, so **no VIBRATE permission** is needed; verified in the merged manifest. |
| Android | `mobile/android/**` | Kotlin DSL Gradle (AGP 9.1.1, Kotlin 2.4.0, Gradle 9.5.0, Java 17 bytecode; Flutter 3.50 requires AGP ≥ 9.1.1 and warns below Gradle 9.5), `minSdk 26`, `targetSdk ≥ 34`, cleartext HTTP only to `10.0.2.2`/`localhost`, adaptive vector launcher icon, key.properties-based release signing with debug fallback. |
| CI | `.github/workflows/build.yml` | Backend pytest; Flutter pub get → analyze → test → `appbundle` → merged-manifest permission audit → upload `.aab` artifact. |
| Flutter tests | `mobile/test/*.dart` | Model JSON, buckets, share codes, calendar event, API client (MockClient), export golden strings, PDF upload (`pdf_upload_test.dart`: multipart body, errors, size limit, upload → review, cancel, scanned message), and 8 dashboard widget tests (empty state, completing, swipe complete/delete + Undo, editor save, course filter, course sheet rename/delete, navigation). |


### ⚠️ Not yet done / known limitations

| Item | Owner | Detail |
| --- | --- | --- |
| End-to-end run on a device | anyone | Boot the backend, `flutter run` on an emulator, and walk paste → staging → dashboard → calendar → share/import. File bugs for anything broken. |
| Play signing & upload | Agent 1 + Jack | CI signs with the debug key until secrets exist. See §7 B3, C1. |
| Backend deployment | Agent 1 + Jack | ✅ Live at `https://duetoday-api.onrender.com` (§7 B1–B2). Remaining: consider Render's paid plan before public launch to avoid cold starts. |
| Play Console account, testers, store listing | Jack + team | Not started. See §7 Phases A–D for the full launch checklist. |
| Rate limits across instances | Agent 2 | Limits are in-memory per process: fine on one free instance, but not shared if the API scales out. |
| Store listing assets | Agent 3 | Screenshots, feature graphic (1024×500), 512×512 icon PNG for the Play listing. The UI redesign (2026-10-27) is done, so screenshots can be taken now in light and dark mode. |
| Scanned-PDF OCR | stretch | Image-only PDFs return the "copy and paste" message. OCR (e.g. Tesseract on the server, or on-device ML Kit text recognition) would need either a bigger server image or a new plugin; check its manifest against the zero-permission rule first. |
| Offline parsing | stretch | Parsing requires the backend. A Dart port of the parser would make paste work offline. |
| Shared-course sync | stretch | Importing a code copies a snapshot; later changes by the sharer don't propagate. |
| Auth / rate limiting | stretch | Share codes are public and unauthenticated; anyone with a code can read that course. Don't store personal data in `notes`. |
| iOS | out of scope | No `ios/` folder. `add_2_calendar` would need `NSCalendarsUsageDescription` there. |
| Placeholder branding | Agent 3 | Launcher icon is a simple vector; package id is `com.duetoday.app`. |

---

## 3. API contract reference

Base URL: `http://localhost:8000` locally (`http://10.0.2.2:8000` from the Android emulator). Interactive docs: `/docs`. Errors use FastAPI's shape: `{"detail": "message"}` (or a list of validation errors for 422).

### `GET /health`
`200 {"status": "ok", "version": "0.1.0"}`

### `POST /api/parse`
Request:
```json
{
  "raw_text": "CSC 4330\n9/28 Midterm Exam (20%)\nLab 4 due Tuesday by 5pm",
  "course_code": null,
  "reference_date": "2026-08-24",
  "default_due_time": "23:59"
}
```
| Field | Type | Required | Notes |
| --- | --- | --- | --- |
| `raw_text` | string, 1–100 000 chars | yes | |
| `course_code` | string ≤ 20 \| null | no | Overrides auto-detection (`CSC 4330`-style codes). Normalized to upper case. |
| `reference_date` | `YYYY-MM-DD` \| null | no | Client's local today. Defaults to server date. **The app always sends it.** |
| `default_due_time` | `HH:MM` 24 h | no | Default `23:59`. |

Response `200`:
```json
{
  "course_code": "CSC 4330",
  "reference_date": "2026-08-24",
  "tasks": [
    {
      "id": "23edf8506d5c",
      "title": "Lab 4",
      "task_type": "lab",
      "due_date": "2026-08-25",
      "due_time": "17:00",
      "due_datetime": "2026-08-25T17:00:00",
      "time_specified": true,
      "weight_percent": null,
      "points": null,
      "priority": "low",
      "confidence": 0.8,
      "source_line": "Lab 4 due Tuesday by 5pm"
    },
    {
      "id": "f305cf8b3c03",
      "title": "Midterm Exam",
      "task_type": "midterm",
      "due_date": "2026-09-28",
      "due_time": "23:59",
      "due_datetime": "2026-09-28T23:59:00",
      "time_specified": false,
      "weight_percent": 20.0,
      "points": null,
      "priority": "high",
      "confidence": 0.95,
      "source_line": "9/28 Midterm Exam (20%)"
    }
  ],
  "warnings": []
}
```
- `task_type` ∈ `exam | midterm | homework | quiz | project | lab | discussion | essay | assignment | presentation | other`
- `priority` ∈ `high | medium | low`
- `due_date` / `due_datetime` are `null` when no date was found; a matching entry is added to `warnings`.
- `tasks` are sorted by `due_datetime` (undated last), deduplicated by `(title, due_date)`.
- `id` is a 12-hex-char stable hash of `course_code|title|due_date`.

### `POST /api/parse-pdf`: parse an uploaded syllabus PDF
`multipart/form-data`:
| Field | Type | Required | Notes |
| --- | --- | --- | --- |
| `file` | PDF file ≤ 10 MB | yes | Accepted if the name ends in `.pdf` **or** the part's content type is `application/pdf`, and the bytes start with `%PDF-`. |
| `course_code` | text ≤ 20 | no | Same as `/api/parse`. |
| `reference_date` | `YYYY-MM-DD` | no | Same as `/api/parse`. The app always sends it. |
| `default_due_time` | `HH:MM` | no | Default `23:59`. |

Response `200`: **identical shape to `POST /api/parse`** (`course_code`, `reference_date`, `tasks[]`, `warnings[]`). `source_line` holds the extracted PDF line, which may contain column padding.

Errors carry both `detail` (like every other endpoint) and `error` (same text):
| Status | When | Message |
| --- | --- | --- |
| `413` | > 10 MB | "That PDF is larger than 10 MB. Try exporting just the schedule pages." |
| `415` | not a PDF | "Please choose a .pdf file." / "That file isn't a PDF." |
| `422` | no text layer (scanned) | "Could not extract text. If this is a scanned document, please copy and paste the text directly." |
| `422` | password-protected | "This PDF is password-protected. Open it, copy the schedule text, and paste it instead." |
| `422` | corrupt | "That file isn't a readable PDF. Try exporting the syllabus to PDF again." |
| `422` | missing `file` / bad form field | FastAPI validation error list in `detail` (no `error` key). |

Try it: `curl -F file=@syllabus.pdf -F reference_date=2026-08-24 http://localhost:8000/api/parse-pdf`

### `POST /api/courses`: publish a course, get a class code
Request:
```json
{
  "course_code": "CSC 4330",
  "course_name": "Software Systems",
  "tasks": [
    {
      "title": "Midterm Exam",
      "task_type": "midterm",
      "due_datetime": "2026-09-28T23:59:00",
      "time_specified": true,
      "weight_percent": 20,
      "points": null,
      "priority": "high",
      "notes": null
    }
  ]
}
```
| Field | Type | Required | Notes |
| --- | --- | --- | --- |
| `course_code` | string 1–20 | yes | Normalized to upper case, single spaces. |
| `course_name` | string ≤ 120 \| null | no | |
| `tasks[]` | ≤ 500 items | no | `title` (1–200) required; `task_type` default `other`; `due_datetime` naive ISO or null; `time_specified` bool, default `true` (send `false` when the time is the parser's fallback); `weight_percent` 0–100; `points` ≥ 0; `priority` default `medium`; `notes` ≤ 2000. |

Response `201`:
```json
{
  "share_code": "H4PSD",
  "course_code": "CSC 4330",
  "course_name": "Software Systems",
  "created_at": "2026-10-27T21:05:15.522574",
  "tasks": [
    {
      "id": 1,
      "title": "Midterm Exam",
      "task_type": "midterm",
      "due_datetime": "2026-09-28T23:59:00",
      "time_specified": true,
      "weight_percent": 20.0,
      "points": null,
      "priority": "high",
      "notes": null
    }
  ]
}
```
`share_code` matches `^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{5}$`. `created_at` is UTC (timezone-aware on Postgres; SQLite drops the offset).

### `GET /api/courses/{code}`: import a class code
- Case-insensitive (`h4psd` works).
- `200`: same body as the `POST /api/courses` response.
- `404 {"detail": "No course found for code H4PSD"}`
- `422 {"detail": "Share codes are 5 letters/digits"}` for malformed codes.

The app turns imported tasks into local assignments with id `shared-<CODE>-<task id>` and adds them with `AssignmentStore.importShared`. Re-importing a code, importing a re-shared code, or importing a course the student already parsed skips the items already on the phone instead of duplicating or overwriting them. A missing `time_specified` (courses shared before 2026-11-12) is read as `true`.

### `GET /api/courses/{code}/calendar.ics`: subscribable calendar feed
- `200`, `Content-Type: text/calendar; charset=utf-8`, CRLF line endings. Same 404/422 rules as above.
- One `VEVENT` per **dated** task: `UID:task-<id>-<CODE>@duetoday`, floating `DTSTART` = due, `DTEND` = due + 1 h, `SUMMARY:[COURSE] Title`, `DESCRIPTION` with type/priority/weight/points/notes, `CATEGORIES` = task type.
- The app's share dialog copies this URL. Google Calendar: **Other calendars → + → From URL** (the API must be reachable over public HTTPS).

### Rate limits (all endpoints above)
`429 {"detail": "Too many requests. Please wait a moment and try again."}` with a `Retry-After: <seconds>` header. The app shows `detail` in a snackbar.

---

## 4. Local development

### Backend (Python 3.12 recommended; 3.14 also works)
```bash
cd backend
python3 -m venv .venv              # Windows: py -3 -m venv .venv; or name a version (python3.12 / py -3.12)
source .venv/bin/activate          # Windows PowerShell: .venv\Scripts\Activate.ps1 (cmd: .venv\Scripts\activate.bat)
python -m pip install -r requirements.txt
python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
# → http://localhost:8000/docs
python -m pytest -q                # parser + API tests
```
- Activate the venv in every new terminal (Android Studio's included). Without it, `pip` and `uvicorn` are "not found".
- Use `python -m pip` / `python -m uvicorn` so packages land in the same interpreter the venv runs. If `python -m uvicorn` says "No module named uvicorn" after activating, the venv is mixed (e.g. `python` is 3.12 but the packages went to 3.14): delete `.venv` and recreate it.
- Ubuntu/Debian: `python3 -m venv` needs `sudo apt install python3-venv` first. Windows: if PowerShell blocks `Activate.ps1`, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once. Windows PowerShell 5 has no `&&`, so give commands one per line.
- If `python -m venv` fails at `ensurepip`, that Python install is broken (seen with Homebrew `python@3.12` on macOS 26: `pyexpat` "Symbol not found"). Use another version (`python3.14`) or `brew reinstall python@3.12`.
Optional environment variables:
| Var | Default | Purpose |
| --- | --- | --- |
| `DATABASE_URL` | `sqlite:///./duetoday.db` | Supabase: Project → Connect → *Transaction pooler* URI (`postgresql://…:6543/postgres`). `postgres://` / `postgresql://` are rewritten to `postgresql+psycopg://`. |
| `ALLOWED_ORIGINS` | `*` | Comma-separated CORS origins (only matters for web clients and the docs UI). |
| `PORT` | `8000` | Used by the Docker image. |
| `RATE_LIMIT_PARSE_PER_MINUTE` | `30` | Per client IP. `0` disables. |
| `RATE_LIMIT_SHARE_PER_HOUR` | `20` | `POST /api/courses`. |
| `RATE_LIMIT_LOOKUP_PER_MINUTE` | `60` | `GET /api/courses/{code}` and `.ics`. |

Migrations (Postgres; SQLite dev databases are created automatically):
```bash
alembic upgrade head                                  # apply
alembic revision --autogenerate -m "add expires_at"   # after editing app/database.py, then review the file
pytest -q test_migrations.py                          # proves models == migrations
```
On Windows, if pytest can't create its temp folder, add `--basetemp=.pytest-tmp`.

Docker:
```bash
cd backend
docker build -t duetoday-api .
docker run -p 8000:8000 -e DATABASE_URL="postgresql://..." duetoday-api
```

### Mobile (Flutter stable ≥ 3.47; JDK 17–25; Android SDK 35)
Android Studio users: Flutter uses Android Studio's bundled JDK (Java 25 in recent releases). Gradle 9.5.0 supports it, so don't downgrade the Gradle wrapper below 9.1, or the build fails with a Java/Gradle incompatibility error. `mobile/pubspec.lock` is committed, so run `flutter pub get` rather than `flutter pub upgrade` unless you mean to bump dependencies.

```bash
cd mobile
flutter pub get
flutter analyze
flutter test
flutter emulators --launch <emulator_id>     # or start one from Android Studio
flutter run                                   # talks to http://10.0.2.2:8000 by default
flutter run --dart-define=API_BASE_URL=https://<your-api>.onrender.com
flutter build appbundle --release             # → build/app/outputs/bundle/release/app-release.aab
```
- **The default `http://10.0.2.2:8000` only works on the Android emulator.** On any other target, pass `API_BASE_URL`. Otherwise parse and PDF upload spin until the timeout (2 min for PDFs) and look like they hang forever.
- **Physical phone + local backend:** `adb reverse tcp:8000 tcp:8000`, then `flutter run --dart-define=API_BASE_URL=http://localhost:8000`. `adb` lives in the SDK's `platform-tools` (`~/Library/Android/sdk`, `~/Android/Sdk`, or `%LOCALAPPDATA%\Android\Sdk`); add it to PATH if it's not found.
- **Browser (Flutter web server) + local backend:** `mobile/web/` is git-ignored, so generate it once with `flutter create --platforms=web .`. Then delete the template files it adds (`README.md`, `.gitignore`, `.metadata`, `*.iml`) and revert `analysis_options.yaml`. Run `flutter run -d web-server --web-port 8080 --dart-define=API_BASE_URL=http://localhost:8000` and open `http://localhost:8080`. The backend's default `ALLOWED_ORIGINS=*` already allows it. "Add to calendar" (`add_2_calendar`) has no web implementation. Every web build adds `web/**` to `analysis_options.yaml`, so don't commit that line by accident.
- Cleartext HTTP is allowed only for `10.0.2.2`, `localhost` and `127.0.0.1` (`res/xml/network_security_config.xml`). Deployed backends must use HTTPS.
- The Gradle wrapper scripts (`gradlew`, wrapper jar) are git-ignored; the Flutter tool generates them on first build.
- To check the zero-permission rule locally after a release build:
  `grep uses-permission build/app/intermediates/merged_manifest/release/*/AndroidManifest.xml`

---

## 5. Team work breakdown (agent next actions)

Each agent works on its own branch (§6). Coordinate through PRs; don't edit another area's files without tagging its owner.

### Agent 1: DevOps
Owns: `.github/`, `mobile/android/app/build.gradle.kts` (signing), deployment config. **The Google Play launch is the critical path. Work through §7 in order; the steps below are the DevOps details behind it.**
1. Generate an upload keystore (`keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`). **Never commit it.**
2. Add repo secrets: `ANDROID_KEYSTORE_BASE64` (`base64 -w0 upload-keystore.jks`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. CI already consumes them (step "Configure release signing").
3. Deploy the backend (Render web service from `backend/Dockerfile`, or `fly launch`), connect Supabase with `DATABASE_URL`, then set the repo **variable** `API_BASE_URL` to the HTTPS URL.
4. Create the Play Console app (`com.duetoday.app`), enroll in Play App Signing, and upload the first CI `.aab` to the **Internal testing** track. Add the team as testers.
5. Optional: add a job that uploads to the internal track automatically on `main` (e.g. `r0adkll/upload-google-play` with a service-account JSON secret).
6. Data safety form: see §7 B7. Syllabus text and PDFs are sent to the server for parsing (processed only to extract dates, not kept); shared courses are stored on the server; nothing else leaves the device.

### Agent 2: Backend
Owns: `backend/`.
✅ Done: Alembic migrations, `.ics` feed, rate limiting, PDF upload, prose filtering from one real syllabus (see §2). Remaining:
1. Collect 5–10 more real syllabi from classmates (different departments and formats), upload each PDF at `/docs` → `POST /api/parse-pdf`, and turn every wrong or missed item into a failing pytest case **using made-up text in the same shape** (never commit someone's real syllabus) before fixing the parser. This is still the highest-value backend work left.
2. Optional `expires_at` on `courses` (e.g. end of semester + 30 days) with a cleanup job. Write it as a new Alembic revision, never by editing `0001`.
3. If the API ever runs more than one instance, move rate limits to Redis or the proxy.
4. Any contract change: update §3 and tell Agents 3/4.

### Agent 3: Frontend UX
Owns: `mobile/lib/views/`, `mobile/lib/widgets/`, `mobile/lib/theme.dart`.
✅ Done: swipe-to-complete/delete with Undo, edit screen with container transform, course filter chips + color/name/delete sheet, shared-axis transitions, animated completion (see §2). Remaining:
1. Real launcher icon and Play listing graphics (512×512 icon, 1024×500 feature graphic, 4–8 phone screenshots).
2. Run the app on an emulator and a real phone: check dark mode, large font sizes (Settings → Display → Font size), TalkBack, and small screens (the dashboard card row is the tightest layout).
3. Optional: `AnimatedList` so cards slide between buckets instead of re-rendering; onboarding tip on first launch.
4. Keep `mobile/test/widget_test.dart` passing. Note that `OpenContainer` draws the closed card with no `Material` ancestor during its transition, so keep the `Material(type: transparency)` wrapper in `AssignmentCard`. Also, a `tooltip` on the course chips would claim long-press and break the course sheet.

### Agent 4: Export & integrations
Owns: `mobile/lib/services/export_service.dart` and its UI entry points (coordinate with Agent 3).

✅ Done: Markdown checklist and Notion CSV (`Name,Course,Type,Due,Weight,Points,Priority,Status,Notes`), shared through `share_plus`, exported from the dashboard's download menu (all courses or the filtered course), with golden-string tests. `share_plus` 13.3.1 was confirmed to add no permissions. Remaining:
1. Import the CSV into a real Notion database and the Markdown into Notion/Obsidian on a phone, and adjust column formats if anything maps wrong.
2. Optional: a "Save to Files" option via the Storage Access Framework (`ACTION_CREATE_DOCUMENT`, still no storage permission). After adding any plugin, run a release build and confirm the CI permission check still passes.

---

## 6. Git hygiene rules

- **Never push directly to `main`.** All changes land through PRs with ≥ 1 teammate approval and green CI.
- **Branch names:** `<type>/<short-kebab-description>`
  - `feat/` new functionality (`feat/ics-export`, `feat/swipe-to-complete`)
  - `fix/` bug fixes (`fix/parser-ordinal-dates`)
  - `docs/` documentation only (`docs/handover-api-update`)
  - Also allowed when they fit better: `chore/` (deps, config), `ci/` (workflow changes), `test/` (tests only), `refactor/` (no behaviour change).
- **Commits:** imperative mood, ≤ 72-char subject, optional body explaining *why* (`Add .ics endpoint for shared courses`). Small, focused commits; no "wip" commits on `main`.
- **PRs:**
  - Title follows the commit style; description says what changed, why, how it was tested, and links the issue if any.
  - One concern per PR; keep it reviewable (< ~400 changed lines when possible).
  - Rebase on or merge `main` before requesting review; resolve conflicts on your branch.
  - Squash-merge into `main`; delete the branch after merge.
  - Contract changes (§3) or new Android dependencies call this out at the top of the PR description.
- **Never commit:** keystores (`*.jks`, `*.keystore`), `key.properties`, `.env`, real `DATABASE_URL`s, `*.db` files, `build/` output. `.gitignore` covers these; double-check `git status` before committing.
- **Agents specifically:** before starting, `git pull` `main`, re-read this file, and run both test suites. Before opening a PR, run `pytest -q` (backend) and `flutter analyze && flutter test` (mobile), and update §2 "Current system state" to reflect what you finished.

---

## 7. Google Play launch checklist

**Goal:** public on Google Play around **mid-to-late November 2026**. The long pole isn't code: new *personal* Play developer accounts must run a **closed test with at least 12 testers opted in for 14 days in a row** before they can apply for production. Every task that can run in parallel with that clock should.

Legend: 🧑 = a person must do it (accounts, payment, ID verification, legal agreements, real devices); agents **must not** create accounts, enter passwords or payment details, or accept agreements, but they prepare files and step-by-step instructions. 🤖 = an agent can do it end to end. ⬜ = not started, ✅ = done. **Update the Status column as tasks finish.**

### Constraints to plan around
- **Android only.** There is no iOS build. iPhone users can't install the app, and **can't count toward the 12 testers**.
- **Jack (account owner) has no Android phone.** Google asks new personal accounts to verify access to a real Android device by signing in to the **Play Console app** on one. **Borrow a teammate's Android phone** for that step (sign out afterwards). Check Play Console's current instructions when you get there; Google changes them from time to time.
- **Backend is live (2026-11-03):** `https://duetoday-api.onrender.com`. CI release builds point at it through the `API_BASE_URL` repo variable. Local `flutter run` still defaults to `http://10.0.2.2:8000`; add `--dart-define=API_BASE_URL=https://duetoday-api.onrender.com` to test against production. The free plan sleeps after about 15 min idle, so the first request after a nap takes 30–50 s. The smoke-test course `TEST 0000` ("Deployment smoke test") in Supabase is safe to delete.
- **`com.duetoday.app` is permanent** once the first build is uploaded. Change it in `mobile/android/app/build.gradle.kts` (`namespace` + `applicationId`) and the Kotlin package *before* the first upload if the team wants a different ID.

### Phase A: start now (no code needed)
| # | Task | Owner | Status |
| --- | --- | --- | --- |
| A1 | **Create the Play Console developer account**: play.google.com/console → **Personal** account (an Organization account skips the 12-tester rule but needs a D-U-N-S number, which takes weeks) → pay **$25** once → identity verification with a government ID (hours to a few days). Use a Google account the team will still have after graduation. The developer name is public on the listing: enter **DueToday Team** as the developer name and **duetoday.app@gmail.com** as the contact email so they match the privacy policy exactly (your personal Gmail can stay the private login). | 🧑 Jack | ⬜ |
| A2 | **Device verification for A1**: install the Play Console app on a teammate's Android phone, sign in as the developer account, complete the check, sign out. | 🧑 Jack + a teammate with Android | ⬜ |
| A3 | **Recruit at least 12 Android testers** (aim for 15–20; people drop out). Collect the Gmail address each uses on their phone. Teammates with Android count. A Google Group makes the tester list easy to manage in Play Console. Testers must **opt in via the link and install**, then keep it installed for 14 days. | 🧑 whole team | ⬜ |
| A4 | **Find at least one real Android phone** for pre-launch testing (haptics, Samsung/Google calendar intents, performance). A teammate's phone is fine. | 🧑 team | ⬜ |

### Phase B: this week (make a release-quality build)
| # | Task | Owner | Status |
| --- | --- | --- | --- |
| B1 | **Deploy the backend to Render + Supabase.** 🤖 adds `render.yaml` (Docker service from `backend/Dockerfile`, health check `/health`, `alembic upgrade head` on start, env var placeholders). 🧑 creates a free **Supabase** project → Project settings → Connect → copies the **Transaction pooler** URI; creates a free **Render** account with GitHub login → New → Blueprint → picks this repo → pastes the URI as `DATABASE_URL`. 🤖 then smoke-tests parse, PDF upload, share codes, and `.ics` against the live URL. Free tier sleeps after about 15 min idle (first request takes 30–50 s; the app allows 60 s). Consider the $7/mo plan before public launch. | 🤖 + 🧑 (sign-ups) | ✅ live at https://duetoday-api.onrender.com (Render free plan, Supabase Postgres in East US via the transaction pooler). Smoke-tested 2026-11-03: parse, PDF, share/import, .ics, 404s |
| B2 | **Point builds at the live server**: set the GitHub repo *variable* `API_BASE_URL` to the Render HTTPS URL (`gh variable set API_BASE_URL --body https://…`). CI already passes it as `--dart-define`. | 🤖 | ✅ repo variable `API_BASE_URL=https://duetoday-api.onrender.com` set 2026-11-03; CI builds from then on use the live server |
| B3 | **Release signing**: generate the upload keystore (`keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`), store the keystore file **and** both passwords in the team's password manager plus an offline backup, and add the 4 repo secrets listed in §5 Agent 1. **Never commit the keystore.** With Play App Signing a lost upload key can be reset, but it's slow. | 🧑 runs `keytool` and holds the passwords; 🤖 sets up secrets and verifies a signed CI build | ⬜ |
| B4 | **Privacy policy page** (required: the app sends syllabus text to our server). 🤖 drafts it and hosts it with GitHub Pages from `/docs`. It must say: syllabus text and PDFs are sent to the DueToday server only to extract dates and are not kept after the request (large uploads touch a temporary file that is deleted when the request ends); **shared courses** (course code/name, assignment titles, dates, weights, notes) are stored on the server under a public 5-character code; assignments otherwise live only on the device; no accounts, analytics, ads, or third-party tracking; HTTPS in transit; a contact email for deletion requests. 🧑 reviews it and supplies the contact email. | 🤖 + 🧑 review | ✅ live at https://jdugan415.github.io/DueToday/privacy (DueToday Team, duetoday.app@gmail.com) |
| B5 | **App icon and store graphics**: 512×512 icon PNG (also replace the placeholder vector launcher icon), 1024×500 feature graphic, 4–8 phone screenshots (dashboard, review, PDF upload, share sheet; light and dark). The UI is final as of 2026-10-27, so screenshots can be taken on the emulator now. | 🤖 drafts, 🧑 approves | ⬜ |
| B6 | **Store listing text**: app name (≤ 30 chars), short description (≤ 80), full description (≤ 4000), category *Productivity*, contact email. | 🤖 drafts, 🧑 approves | ⬜ |
| B7 | **Play Console forms** (answers drafted by 🤖, submitted by 🧑): **Data safety** (user-provided content is sent to our server: processed ephemerally for parsing, stored only when a user shares a course, encrypted in transit, not sold or used for ads), **Content rating** questionnaire (utility/productivity, no objectionable content), **Target audience** 13+ (stay out of the under-13 Families program), **Ads**: none, **App access**: no login required. | 🤖 + 🧑 | ⬜ |
| B8 | **Real-device check** on the phone from A4: full flow against the live server (paste, PDF, review, calendar, share/import, export). File bugs as GitHub issues. | 🧑 + 🤖 fixes | ⬜ |

### Phase C: testing tracks (needs A1 + B1–B3)
| # | Task | Owner | Status |
| --- | --- | --- | --- |
| C1 | Create the app in Play Console, enroll in **Play App Signing**, upload the signed `.aab` from CI to **Internal testing**, add the team. Internal builds are available within hours, so use this track for fast team checks. | 🧑 (Console UI) + 🤖 (build) | ⬜ |
| C2 | Promote the build to **Closed testing**, add the testers from A3, share the opt-in link. **The 14-day clock starts once 12 testers have opted in.** Track the date here. | 🧑 | ⬜ |
| C3 | During the 14 days: fix reported bugs and ship updates (bump `version:` in `mobile/pubspec.yaml`; CI sets the build number automatically). Keep notes on tester feedback, because the production-access application asks about it. | 🤖 + 🧑 | ⬜ |
| C4 | Optional: automate uploads to the internal track on merges to `main` (e.g. `r0adkll/upload-google-play` with a service-account JSON secret). | 🤖 | ⬜ |

### Phase D: production (after the 14 days)
| # | Task | Owner | Status |
| --- | --- | --- | --- |
| D1 | **Apply for production access** in Play Console (questions about the closed test and feedback). Review takes a few days. | 🧑 | ⬜ |
| D2 | Create the production release with a staged rollout (e.g. 20%), watch Play Console's crash and ANR reports, then go to 100%. | 🧑 + 🤖 | ⬜ |

### Getting the app onto a phone *without* Play (demos, quick tests)
- **USB, using the dev machine's backend (no deployment needed):** enable Developer options + USB debugging on the phone, plug in, run `adb reverse tcp:8000 tcp:8000`, then `flutter run --release --dart-define=API_BASE_URL=http://localhost:8000` from `mobile/`.
- **Sideloaded APK (needs B1):** `flutter build apk --release --dart-define=API_BASE_URL=https://…`, send `build/app/outputs/flutter-apk/app-release.apk`, and allow "Install unknown apps" on the phone. Google has announced developer verification for sideloaded apps (rolling out by country from late 2026); a verified Play account covers that.
- **iPhone users:** not supported. A Flutter **web build** could serve as an iPhone-friendly demo, but calendar intents and file sharing behave differently in a browser, and it isn't an installable app. A real iOS app (Mac or cloud build service, $99/yr Apple account, App Store review) is out of scope for this capstone.
