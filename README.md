# DueToday

Paste a syllabus, get a prioritized assignment list, and push due dates to your phone's calendar without granting the app any calendar permissions.

| Part | Stack | Folder |
| --- | --- | --- |
| Mobile app | Flutter (Android, Material 3) | [`mobile/`](mobile) |
| API | Python 3.12+, FastAPI | [`backend/`](backend) |
| Database | Supabase Postgres (SQLite locally) | [`backend/app/database.py`](backend/app/database.py) |
| CI | GitHub Actions → release `.aab` | [`.github/workflows/build.yml`](.github/workflows/build.yml) |

**Start with [AGENT_HANDOVER.md](AGENT_HANDOVER.md)**: it covers the architecture, the API contract, local setup, team assignments, and git rules.

The public [privacy policy](docs/privacy.md) is published with GitHub Pages from [`docs/`](docs).

For the live backend, use the root [Render Blueprint](render.yaml) and follow
[the deployment guide](backend/DEPLOYMENT.md) to connect Supabase and configure Android builds.

## Quick start

### 1. Start the backend (every setup needs it)

Use Python 3.12 or newer (3.14 works too). Replace `python3` below with a specific version such as `python3.12` or `python3.14` if you need to. Keep the server running in its own terminal:

```bash
cd backend && python3 -m venv .venv && . .venv/bin/activate   # Windows: .venv\Scripts\activate
python -m pip install -r requirements.txt
python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Check it at <http://localhost:8000/health>. Every new terminal needs `. .venv/bin/activate` again before `uvicorn` or `pip` is found.

If `python -m uvicorn` says "No module named uvicorn" even after activating, the packages went into a different Python than the environment uses. Delete `.venv` and run the three lines again. If `pip` fails while setting up the environment, that Python install is broken: use another version (for example `python3.14`) or reinstall it (`brew reinstall python@3.12`).

### 2. Run the app

The app sends every parse and PDF upload to the backend. By default it uses `http://10.0.2.2:8000`, which reaches your computer **only from the Android emulator**. On any other device, pass `API_BASE_URL`. Otherwise uploads spin until the 2-minute timeout.

**In a browser (Flutter web server).** `mobile/web/` is git-ignored, so generate it once:

```bash
cd mobile && flutter pub get && flutter create --platforms=web .
```

Then remove the extra files that command adds (`README.md`, `.gitignore`, `.metadata`, `*.iml`) and run:

```bash
flutter run -d web-server --web-port 8080 --dart-define=API_BASE_URL=http://localhost:8000
```

Open <http://localhost:8080>. Press `r` in that terminal and refresh the page to see code changes. "Add to calendar" does not work on the web.

**Android emulator.** The default address works:

```bash
cd mobile && flutter pub get && flutter run
```

**Physical Android phone over USB.** Forward the port, then use `localhost`:

```bash
adb reverse tcp:8000 tcp:8000
cd mobile && flutter run --dart-define=API_BASE_URL=http://localhost:8000
```

Plain `http://` is allowed only to `10.0.2.2`, `localhost` and `127.0.0.1` (see `mobile/android/app/src/main/res/xml/network_security_config.xml`), so your computer's Wi-Fi IP will not work.
