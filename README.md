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

Use Python 3.12 or newer (3.14 works too). Run these from the repo root, one line at a time, and keep the server running in its own terminal.

**macOS / Linux**

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

**Windows (PowerShell)**

```powershell
cd backend
py -3 -m venv .venv
.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

In Command Prompt, activate with `.venv\Scripts\activate.bat` instead. If PowerShell says running scripts is disabled, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once and try again.

Check it at <http://localhost:8000/health>. Every new terminal needs the activate line again before `pip` or `uvicorn` is found. Your prompt shows `(.venv)` while the environment is active.

If something goes wrong:

- **"No module named uvicorn" after activating:** the packages went into a different Python than the environment uses. Delete the `.venv` folder and run the setup again.
- **`python3 -m venv` fails on Ubuntu/Debian:** install venv support with `sudo apt install python3-venv`, then try again.
- **`python3` or `py` is not found, or picks the wrong version:** name the version explicitly, for example `python3.12` (macOS/Linux) or `py -3.12` (Windows). `py --list` shows what Windows has installed.
- **`pip` fails while creating the environment (`ensurepip` error):** that Python install is broken. Use a different version, or reinstall it (for example `brew reinstall python@3.12` with Homebrew on macOS).

### 2. Run the app

The app sends every parse and PDF upload to the backend. By default it uses `http://10.0.2.2:8000`, which reaches your computer **only from the Android emulator**. On any other device, pass `API_BASE_URL`. Otherwise uploads spin until the 2-minute timeout.

The Flutter commands below are the same on macOS, Linux and Windows. Run them one line at a time from the repo root, in a second terminal.

**In a browser (Flutter web server).** `mobile/web/` is git-ignored, so the first time only, generate it:

```bash
cd mobile
flutter pub get
flutter create --platforms=web .
```

That command also adds template files this repo doesn't use. Delete them and undo its edit to `analysis_options.yaml` so they don't end up in a commit:

```bash
# macOS / Linux
rm -f README.md .gitignore .metadata due_today.iml
git checkout -- analysis_options.yaml
```

```powershell
# Windows (PowerShell)
Remove-Item README.md, .gitignore, .metadata, due_today.iml -Force -ErrorAction SilentlyContinue
git checkout -- analysis_options.yaml
```

Run these inside `mobile/`. The repo's own `README.md` and `.gitignore` sit one folder up and are not touched. After the first time, skip straight to:

```bash
flutter run -d web-server --web-port 8080 --dart-define=API_BASE_URL=http://localhost:8000
```

Open <http://localhost:8080>. Press `r` in that terminal and refresh the page to see code changes. "Add to calendar" does not work on the web. Each web build adds a `web/**` line to `analysis_options.yaml` again; don't commit it.

**Android emulator.** The default address works:

```bash
cd mobile
flutter pub get
flutter run
```

**Physical Android phone over USB.** Turn on USB debugging on the phone, plug it in, forward the port, then use `localhost`:

```bash
adb reverse tcp:8000 tcp:8000
cd mobile
flutter run --dart-define=API_BASE_URL=http://localhost:8000
```

If `adb` is not found, it is in the Android SDK's `platform-tools` folder: `~/Library/Android/sdk/platform-tools` on macOS, `~/Android/Sdk/platform-tools` on Linux, `%LOCALAPPDATA%\Android\Sdk\platform-tools` on Windows. Add that folder to your PATH, or run `adb` from inside it.

Plain `http://` is allowed only to `10.0.2.2`, `localhost` and `127.0.0.1` (see `mobile/android/app/src/main/res/xml/network_security_config.xml`), so your computer's Wi-Fi IP will not work.
