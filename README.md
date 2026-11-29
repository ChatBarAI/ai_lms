# AI LMS

[![CI](https://github.com/ChatBarAI/ai_lms/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ChatBarAI/ai_lms/actions/workflows/ci.yml?query=branch%3Amain)
[![Release](https://img.shields.io/github/v/release/ChatBarAI/ai_lms?include_prereleases&sort=semver)](https://github.com/ChatBarAI/ai_lms/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

An AI centric open-source Rails LMS/e-learning system with a built-in AI tutor on every lesson,
powered by [ChatBar AI](https://chatbar-ai.com). [Anam](https://anam.ai/) or your own embedded custom AI.
Instructors author courses and lessons, students enrol,
work through lesson videos and quizzes, and can ask the lesson-scoped AI tutor
follow-up questions in a popup or slide-in drawer.

Use Chatbar AI or provide your own endpoint to create lesson questions. Free-form Quiz and Test answers can be automatically marked by ChatBar AI or your own authenticated AI RAG end-point with callbacks.

## Contents

- [Roles](#roles) and [key features](#key-features)
- [Stack](#stack), [domain model](#domain-model), and [namespaces](#namespaces)
- [Authentication and SSO](#authentication-and-sso)
- [ChatBar AI integration](#chatbar-ai-integration)
- [Getting started](#getting-started) and [PWA](#pwa-chrome)
- [Deployment](#deployment) and [command reference](#command-reference)
- [Backups](#backups) and [cloning an instance](#cloning-an-instance)
- [Local Docker restore](#restore-locally-in-docker-recommended)
- [Native local restore](#restore-locally-without-docker)
- [Configuration](#configuration), [conventions](#conventions), and [known gotchas](#known-gotchas)

## Roles

| Role           | Description                                                                                                                                                                                                                      |
| -------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Guest**      | Unauthenticated visitor. Can browse subjects and read only published courses that have **Allow public access** enabled. Cannot enrol, rate, submit quizzes, or access private course assets. |
| **Student**    | Default role assigned on self-service registration (when enabled) or first SSO JIT sign-in. Can enrol in published courses, track lesson progress, submit quiz answers, rate lessons, view and acknowledge lesson materials, and download their own completion certificates. |
| **Instructor** | Can create and own courses. Manages the full lifecycle of their courses: CRUD for lessons, questions (including AI-generated), lesson materials, video sources, and certificate layout. Cannot manage other instructors' content. |
| **Admin**      | Full access to everything via the `/admin` namespace: catalogue CRUD, user management, site settings (branding, theme, terminology, auth policy), organization SSO setup, and certificate administration. |

## Key Features

**Quick setup**
- Less than 5 min to setup for LINUX with bin/setup

**AI Tutor**
- Per-lesson AI tutor widget powered by [ChatBar AI](https://chatbar-ai.com) — popup, drawer, or hidden per lesson.
- [Anam AI](https://anam.ai) avatar-based AI tutor as an alternative provider — configurable per lesson with a persona ID.
- [Tavus](https://tavus.io) avatars as lesson tutors — configure a server-side API key, PAL/persona ID, optional face/replica ID and conversation context.
- Free-text quiz and test answers automatically scored by ChatBar AI (or any authenticated callback endpoint) with live score updates via Action Cable.
- AI-generated questions via the ChatBar Task API — instructor reviews before publishing.

**Video**
- Multiple video sources per lesson: YouTube/URL, direct upload, [Synthesia](https://synthesia.io) AI video import, [HeyGen](https://heygen.com) AI video import, or ChatBar AI recording download.
- Poster image per lesson.

**Courses and Content**
- Full course and lesson authoring with rich-text body (ActionText), quizzes, and lesson materials (PDF, audio, HTML, external links).
- Required materials with per-student acknowledgement tracking before a lesson counts as complete.
- Customisable completion certificates per course — exportable as PDF.
- Tags for courses and lessons.

**Authentication and Organisations**
- Email/password (Devise) and SSO via [Kinde](https://kinde.com) — Google and Microsoft providers.
- Per-organisation SSO with JIT provisioning, domain-based auto-redirect, and optional SSO enforcement.
- Self-service sign-up toggle.

**Platform**
- Fully themeable: colours, brand name, logo, and per-term terminology overrides.
- PWA support: installable, offline fallback, configurable icons and manifest.
- Guest access toggle plus per-course **Allow public access** — courses are private to signed-in users by default, with explicit public opt-in.
- Admin panel for full catalogue, user, and site management.

## Stack

- Ruby `3.4.13`
- Rails `7.2.4`
- PostgreSQL
- ActiveJob via Sidekiq 7 + Redis (background AI scoring)
- Action Cable + Turbo Streams (live UI updates from background jobs)
- Devise 4.9 + Kinde SDK (primary SSO flow)
- CanCanCan (authorisation, see [`app/models/ability.rb`](app/models/ability.rb))
- Tailwind CSS via `tailwindcss-rails`
- Haml for views (no ERB)
- Importmap, Turbo, Stimulus
- ActiveStorage (course/lesson assets, lesson materials, ActionText/Trix embeds, site branding)
- `active_storage_validations` for content-type and size limits
- Ransack, Pagy, Rack::Attack, HTTParty (utility gems)

## Domain model

```
Subject ─< Course ─< Lesson ─< Question
                       │         └─ QuizAttempt  (per progress)
                       │
                       ├─ LessonMaterial ─< LessonMaterialAcknowledgement
                       ├─ Rating          (per user, per lesson)
                       └─ Progress        (per enrolment, per lesson)

User ─< Enrollment >─ Course
User ─< Certificate >─ Course
User >─ Organization
Course / Lesson ─< Tagging >─ Tag
```

- **Subject** and **Course** are routed publicly by `slug`. Both define
  `to_param` returning the slug and controllers fall back to id:
  `find_by(slug: params[:id]) || find(params[:id])`.
- **Course** public access is explicit. Published courses are visible to signed-in
  users by default, but anonymous users can read only courses where
  `public_access_enabled` is true and `SiteSetting#allow_guest_access` is enabled.
  Private course, lesson, lesson-material, and Trix/ActionText assets require a
  signed-in user even when someone has a signed ActiveStorage URL.
- **Lesson** key columns:
  `title, position, body, cbai_token, cbai_api_key, cbai_display_mode,
   video_url, published_at`.
  - `has_one_attached :intro_video` (mp4/webm/ogg, ≤100 MB)
  - `has_one_attached :poster_image` (image, ≤5 MB)
- **LessonMaterial** represents supplementary content attached to a lesson,
  including ChatBar conversation materials that store and submit their starting
  prompt and instance token independently of any EverLink URL. A lesson's token
  is only offered as the initial default when authoring the material; starting
  the conversation mounts ChatBar directly inside the material container.
  Material kinds cover PDFs, rich or imported HTML, audio, images, video, web
  pages, and ChatBar conversations. Materials can be marked `required`, in
  which case students must acknowledge them before the lesson counts as fully
  complete.
  - `has_one_attached :document` (PDF)
  - `has_one_attached :audio_file` (audio)
- **LessonMaterialAcknowledgement** records that a specific enrolled student
  has acknowledged a required material. Scoped to an `Enrollment` so the
  record is automatically invalidated if the student leaves and re-enrols.
- **Certificate** is issued to a student when they have fully completed every
  required lesson in a course (`Enrollment#fully_completed?`). Records are
  unique per `(user, course)` pair. Each certificate carries a
  `token` (URL-safe base64, 16 bytes) used for public verification at
  `/certificates/:token`. Instructors can customise the certificate layout
  (background colour, logo placement, signature line, etc.) per course via
  the `certificate_layout` member action on `Course`.
- **SiteSetting** is a singleton (`SiteSetting.current`) with `brand_name`
  and `has_one_attached :logo`. Used by the layout via `BrandingHelper`.
- **Publishing**: both `Course` and `Lesson` support `publish` / `unpublish`
  member actions. Drafts are visible to their owner but not to other users.

## Namespaces

| Surface       | Mounting                                                        | Notes                                                                                      |
| ------------- | --------------------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| Public        | `/courses/:slug`, `/courses/:slug/lessons/:id`                  | Anonymous reads are allowed only for published courses with **Allow public access** enabled, and only when site-wide guest access is enabled. |
| Authenticated | Enrolments, ratings, quiz submissions, lesson materials, certs  | Students manage their own enrolments, ratings, progress, acknowledgements, and certificates. |
| Instructor    | Same paths, gated via CanCanCan                                 | `can :manage, Course, owner_id: user.id` and equivalents for lessons, materials, questions. |
| Admin         | `/admin/...`                                                    | Full catalogue CRUD, user management, site settings, certificate administration.           |
| API           | `/api/...`                                                      | Public lesson lookup by `cbai_token`; question-generation task callback endpoint.          |
| Verification  | `/certificates/:token`                                          | Public, unauthenticated certificate verification page.                                     |

## Authentication and SSO

Authentication is configured in **Admin → Site settings → General → Authentication policy (Kinde)**.

- `Enable Google sign-in` controls whether the Google sign-in path is shown and accepted.
- `Enable Microsoft sign-in` controls whether the Microsoft/Entra sign-in path is shown and accepted.
- `Allow self-service sign up` controls whether `/users/sign_up` is available.
- Provider JIT toggles control auto-provisioning on first SSO login:
  - `Google via Kinde: auto-create LMS users (JIT)`
  - `Microsoft Entra via Kinde: auto-create LMS users (JIT)`

Provider sign-in toggles and provider JIT toggles are independent:

- If provider sign-in is disabled, that provider cannot be used at all.
- If provider sign-in is enabled but JIT is disabled, only pre-existing LMS users can sign in with that provider.

### Kinde Google connection

Configure the Google social connection in the same Kinde environment used by
the LMS:

1. In Kinde, open **Settings → Environment → Authentication** (shown as
   **Settings → Authentication** in some dashboard versions).
2. Under **Social connections**, select **Configure** on the Google tile.
3. Copy its Connection ID and store it in Rails credentials as
   `kinde.connections.google`.
4. In the connection's **Upstream params** field, enter:

   ```json
   {
     "prompt": {
       "value": "select_account"
     },
     "login_hint": {
       "alias": "login_hint"
     }
   }
   ```

5. Enable the connection for the LMS application and save it.

The relevant Rails credentials have this shape:

```yaml
kinde:
  domain: https://your-business.kinde.com
  client_id: your-kinde-client-id
  client_secret: your-kinde-client-secret
  host: https://lms.example.com
  connections:
    google: conn_your_google_connection_id
    microsoft: conn_your_microsoft_connection_id
```

The LMS passes the address entered on its sign-in page to Kinde as
`login_hint` and requests a fresh Kinde login. The upstream configuration then
forwards that hint to Google and uses `prompt=select_account` so an existing
browser Google session does not silently select the wrong account. A login
hint guides the provider UI; it is not authorization and must not be used as
proof of identity.

After deploying authentication changes, restart the production Rails process;
production does not reload controller classes. To troubleshoot, inspect the
LMS-to-Kinde redirect in the Rails log. A Google request should contain
`connection_id`, `prompt=login`, and `login_hint` (filtered in some log
contexts).

Official Kinde documentation:

- [Google social sign-in](https://docs.kinde.com/authenticate/social-sign-in/google/)
- [Pass parameters to identity providers](https://docs.kinde.com/authenticate/auth-guides/pass-params-idp/)

### Organization-specific SSO (optional)

Use **Admin → Organizations** to configure per-organization SSO (for org links and domain routing):

- `Kinde Connection ID`
- `Provider label` (`microsoft`, `google`, `other`)
- `Require SSO`
- `Email domain (for auto-redirect)`
- `Auto-create LMS account on first SSO sign-in`

Organization setup is required for org-specific SSO flows (`/auth/org/:org_slug`) and domain-based SSO routing. It is not required for global provider buttons.

## ChatBar AI integration

### Tutor embed

- The lesson show page mounts the tutor via
  [`app/views/lessons/_cbai_embed.html.haml`](app/views/lessons/_cbai_embed.html.haml).
- Loader script: `https://scripts.chatbar-ai.com/cb-ai-search.min.js`.
- Init signature:
  `_bl_ai_search.init(token, mountElement, { additional_context, callback })`.
- The partial is robust against Turbo navigation: the script is loaded once
  with a `data-cbai-loader="1"` marker, the mount runs on both
  `DOMContentLoaded` and `turbo:load`, and the mount node has a
  `data-initialised` guard.
- Display mode per lesson: `popup` (centred modal), `drawer` (slide-in), or
  `none` (tutor hidden for that lesson).

### Auto-resolving the tutor token

When an instructor enters a ChatBar AI **API key** on a lesson, the
controller calls `GET /api/cbai/details` and stores the returned token on
`Lesson#cbai_token`. The token field is therefore not directly editable in
the lesson form. See
[`app/services/cbai_client.rb`](app/services/cbai_client.rb) and the
`assign_lesson_form_attributes` flow in
[`app/controllers/lessons_controller.rb`](app/controllers/lessons_controller.rb).

### Recordings API (ChatBar download page)

- Service: [`app/services/cbai_client.rb`](app/services/cbai_client.rb).
- Auth header: `Authorization: <api_key>` (no scheme prefix).
- `GET https://dashboard.chatbar-ai.com/api/cbai/recordings` lists recordings.
- `GET .../recordings/<ID>/download` returns a 302 to a signed ActiveStorage
  blob URL. `download_to_tempfile` follows the redirect but **drops the
  Authorization header on the cross-host hop** (signature alone authenticates
  the blob URL).
- Allowed hosts: `dashboard.chatbar-ai.com`. Override with `CBAI_BASE_URL`
  for local testing.

### Task API (AI-generated questions)

The Questions index page exposes an "Generate questions with ChatBar AI"
card to lesson owners whenever the lesson has both a `cbai_api_key` and a
`cbai_id` (the latter is captured automatically from `/api/cbai/details`
when the API key is saved). Submitting the form creates a
`QuestionGenerationTask` row and POSTs to the ChatBar Task API:

- Endpoint: `POST https://api.chatbar-ai.com/v1/tasks` (override with
  `CBAI_TASK_API_URL`).
- Auth headers: `Authorization: Bearer <api_key>` plus `Cbai-Id: <cbai_id>`.
- Allowed hosts (strict, no localhost loophole): `api.chatbar-ai.com`.
- A unique `callback_secret` is generated per task and embedded in the
  callback URL (`POST /api/question_generation_tasks/:token/callback`).
  Unknown tokens return `404`. The second callback for the same task is a
  no-op so duplicates from ChatBar AI never double-create questions.
- The callback payload is parsed defensively — `questions`,
  `result.questions`, `output.questions`, top-level array, or a `summary`
  string containing JSON are all accepted. Unknown question kinds fall
  back to `free_text` so nothing is silently dropped.
- Generated questions are auto-created as draft `Question` records on the
  lesson; the instructor edits or deletes them after.

#### Public callback URL

ChatBar AI POSTs to the callback URL when the task finishes. In production
set `CALLBACK_HOST` so the helper resolves to a publicly reachable host:

```bash
CALLBACK_HOST=https://lms.example.com bin/dev
# in dev, point at an ngrok / cloudflared tunnel:
CALLBACK_HOST=https://xxx.ngrok.app bin/dev
```

Without `CALLBACK_HOST`, URLs fall back to the current request host.

## Getting started

### Prerequisites

| Requirement | Notes |
|---|---|
| Ruby `3.4.13` | See [`.ruby-version`](.ruby-version). RVM, rbenv, or asdf all work. |
| PostgreSQL `≥ 14` | Default dev DB: `ai_lms_development` |
| **libvips** | ActiveStorage image variants — `apt install libvips-tools` / `brew install vips` |
| **ImageMagick** | PWA icon generation — `apt install imagemagick` / `brew install imagemagick` |
| Redis _(optional)_ | Required in production for Action Cable + Sidekiq. Not needed for basic dev. |
| No Node toolchain | Tailwind compiles via `tailwindcss-rails` — no npm/yarn required. |

`bin/setup --help` will check these automatically before proceeding.

### Install and run

```bash
# Minimal — uses your OS user as the PostgreSQL role (peer auth)
bin/setup

# With options
bin/setup --db-user mydbuser \
          --admin-email alice@example.com \
          --admin-name "Alice" \
          --brand-name "My LMS" \
          --app-url https://learn.example.com

bin/dev   # Rails + Tailwind watcher (Procfile.dev)
```

Setup prints a clear summary of all seeded accounts and their passwords at the
end. Passwords are randomly generated unless you set env vars:
`SEED_ADMIN_PASSWORD`, `SEED_INSTRUCTOR_PASSWORD`, `SEED_STUDENT_PASSWORD`.

### Tests

```bash
bin/rails test
bin/rails test test/path/to/file.rb:42
```

### Static analysis

```bash
bin/brakeman --no-pager
bin/rubocop -f github
```

### JWT / Kinde security note

`kinde_sdk` `1.7.1` currently pins `jwt` to `~> 2.2`, so this app cannot yet
move to `jwt` `3.2.0+` without an upstream Kinde SDK update (or a fork).

To reduce risk while pinned, this app applies an app-level hardening patch in
[`config/initializers/kinde_jwt_hardening.rb`](config/initializers/kinde_jwt_hardening.rb):

- Kinde token validation only allows asymmetric algorithms (`RS*`, `PS*`, `ES*`, `EdDSA`).
- Tokens without `kid` are rejected.

This is a temporary mitigation. Remove the local patch and policy ignore once
`kinde_sdk` supports `jwt` `3.2.0+` and the lockfile is upgraded.

### JavaScript / Stimulus

JS is delivered via Importmap (no Node toolchain). The entry point is
[`app/javascript/application.js`](app/javascript/application.js), which
imports Turbo and auto-registers every Stimulus controller under
[`app/javascript/controllers/`](app/javascript/controllers). To add a
controller, create `app/javascript/controllers/<name>_controller.js` — it
will be picked up automatically on the next request. New external packages
are pinned with `bin/importmap pin <package>`.

## PWA (Chrome)

This app is wired for Chrome PWA installability and offline fallback:

- Manifest endpoint: `/manifest` via
  [`app/views/pwa/manifest.json.erb`](app/views/pwa/manifest.json.erb)
- Service worker endpoint: `/service-worker` via
  [`app/views/pwa/service-worker.js`](app/views/pwa/service-worker.js)
- Registration and install CTA:
  [`app/javascript/application.js`](app/javascript/application.js) and
  [`app/javascript/controllers/pwa_install_controller.js`](app/javascript/controllers/pwa_install_controller.js)
- Offline fallback page: [`public/offline.html`](public/offline.html)
- PWA icons in `public/`: `icon-192.png`, `icon-512.png`,
  `icon-maskable-512.png`, `apple-touch-icon.png`

### Validate in Chrome

1. Open DevTools -> Application -> Manifest and confirm no installability errors.
2. Open DevTools -> Application -> Service Workers and confirm it is active and controlling the page.
3. Run a Lighthouse report with the PWA category enabled.
4. In DevTools Network tab, toggle Offline and verify navigation falls back to `offline.html`.

## Deployment

The production stack is designed for a fresh Debian server with SSH access.
The deployment runs separate containers under the same Docker engine:

| Service | Container | Purpose |
| --- | --- | --- |
| `web` | `ai_lms-web-1` | Rails application |
| `worker` | `ai_lms-worker-1` | Sidekiq background jobs |
| `db` | `ai_lms-db-1` | PostgreSQL database |
| `redis` | `ai_lms-redis-1` | Job queue/cache |
| `mail` | `ai_lms-mail-1` | Postfix email relay, when configured |
| `caddy` | `ai_lms_edge-caddy-1` | Shared Caddy HTTPS proxy, one per server |

That means **five containers per instance with the local mail relay**, or
**four when using an external email provider such as SendGrid**, plus the one
shared proxy. The container names above are for the default instance; see
[Multiple instances on one server](#multiple-instances-on-one-server). Rails and the worker connect
to the separate mail container privately at `mail:25`; SMTP is not published on
the host. See [Docker mail relay](#docker-mail-relay) for configuration details.

Caddy obtains and renews the HTTPS certificates automatically.

Persistent state lives in named Docker volumes. Application releases live
under `/opt/ai_lms/releases`, and `/opt/ai_lms/current` points to the active
release (for a named instance, under `/opt/ai_lms/instances/NAME`).

### Command reference

Run `bin/` commands from your local checkout. The `deploy/` scripts operate
on the machine where they run.

| Command | Purpose |
| --- | --- |
| `bin/deploy [--instance NAME] root@HOST DOMAIN` | Deploy application code to the remote server; no automatic data backup. |
| `bin/redeploy-all [--dry-run] root@HOST` | Deploy the current commit to every existing instance on a server, keeping each one's domains; ends with a `bin/instances` check. |
| `bin/instances [--json] USER@HOST` | List the instances on a server: domains, release, proxy site, container health, and problems. |
| `bin/account [--instance NAME] USER@HOST --email EMAIL` | Create an admin account and print its ID and generated password. |
| `bin/check-deploy USER@HOST [GIT_REF]` | Compare production web/worker image tags with local `main` and check both are running. |
| `bin/backup USER@HOST [FILE]` | Create a remote snapshot and download one archive locally. |
| `bin/export USER@HOST [FILE]` | Same portable archive as `bin/backup`. |
| `bin/restore --force USER@HOST FILE` | Upload and restore onto a prepared remote Docker instance. |
| `bin/local-clone restore --force FILE` | Build and restore an isolated local Docker test instance. |
| `bin/local-clone start\|stop\|logs\|status` | Manage the local Docker clone. |
| `deploy/backup [FILE\|DIRECTORY]` | Back up the instance on this machine. |
| `deploy/export [FILE]` | Export the instance on this machine as one archive. |
| `deploy/restore --force FILE` | Restore into the instance on this machine. |

Backup, export, restore, and local-clone commands support `--help`.
Remote wrappers accept `SSH_PORT`, `DEPLOY_ROOT` and `--instance NAME`, as do
`bin/check-deploy` and `bin/check-email`.

Run `bin/check-deploy USER@HOST` to check a production server against the
latest committed local `main`, without switching branches. The SSH target is
required; `SSH_PORT` defaults to `22`. Override the port or ref with, for example,
`SSH_PORT=2222 bin/check-deploy root@server.example.com HEAD`. It prints each
container's image tag, status, and last start time (UTC). Exit status is `0`
when both match and are running, `1` for a mismatch or stopped container, and
`2` if the check fails. This compares deployment tags; it does not fetch remote
Git changes, verify file contents, or deploy code.

### Creating an account on an instance

From your local checkout, create an account without knowing any existing login:

```bash
bin/account --instance staging root@85.93.90.221 --email you@example.com --name "Your Name"
```

The default role is `admin`; use `--role instructor` or `--role student` for
other roles. The command prints the new ID, email, role and generated password
only after the account is saved. Store the password securely and sign in at
`https://YOUR_DOMAIN/users/sign_in`. Existing accounts with the same email are
rejected without changing them. Email verification follows the normal application
flow; the command does not mark the address as verified.

The helper runs over SSH inside the instance's running web container, so it also
works with releases deployed before this command was added. No redeploy is
needed. Omit `--instance` for the default instance; use `SSH_PORT` for a custom
SSH port. Run `bin/account --help` for options.

### Multiple instances on one server

One Debian server can run several independent LMS instances. Give each one a
name with `--instance`:

```bash
bin/deploy root@SERVER_IP learn.example.com                     # "default" instance
bin/deploy --instance acme root@SERVER_IP learn.acme.com
bin/deploy --instance beta root@SERVER_IP courses.beta.org
```

To update every instance on a server to the current commit, one at a time:

```bash
bin/redeploy-all --dry-run root@SERVER_IP   # show which instances would change
bin/redeploy-all root@SERVER_IP             # asks once for confirmation
```

It skips instances already on this commit (`--force` redeploys them) and
incomplete ones, stops at the first failure (`--keep-going` continues), and
asks for the SSH password only once.

Each instance has its own containers, PostgreSQL database, Redis, uploads,
private mail network, Rails credentials file and release history. Names use
1-30 lowercase letters, digits or inner hyphens (`edge` is reserved).

| Instance | Deployment root | Compose project | Volumes |
| --- | --- | --- | --- |
| `default` (no `--instance`) | `/opt/ai_lms` | `ai_lms` | `ai_lms_postgres`, `ai_lms_storage`, ... |
| `acme` | `/opt/ai_lms/instances/acme` | `ai_lms_acme` | `ai_lms_acme_postgres`, `ai_lms_acme_storage`, ... |

The default instance keeps the names used before multi-instance support, so an
existing server needs no data migration.

Only one process can listen on ports 80 and 443, so a single **edge proxy**
(`/opt/ai_lms/edge`, Compose project `ai_lms_edge`) serves every instance. Each
deploy writes that instance's `sites/NAME.caddy` file (its domains, routed to
its web container over the `ai_lms_edge` Docker network) and reloads Caddy
without interrupting the other sites. The deploy validates the whole edge
configuration first, so a domain already used by another instance stops the
deploy before anything changes.

Run `bin/instances root@SERVER_IP` to see every instance on a server, its
domains, deployed release and container health, plus anything inconsistent
(for example a folder left by a failed first deploy). Add `--json` for scripts.

The `Rails key` line also reports whether the saved `RAILS_MASTER_KEY` matches
the deploying computer's `config/credentials/production.key`, or the file set
by `RAILS_PRODUCTION_KEY_FILE`. It distinguishes a match, a different key,
no local key to compare, and instances using only `SECRET_KEY_BASE`. This
checks saved configuration, not the environment of an already running container
or whether the key decrypts the current release's credentials. Key differences
are informational and do not change the exit code. JSON includes
`rails_secret_mode` and `local_master_key_match` for each instance.

The comparison uses a fresh random salt and SHA-256 over the existing SSH
connection. The local key is never sent; neither keys nor digests are printed
or saved by the command. Reading server secrets requires access to each
instance's `shared/.env` (normally run as root); unreadable files report an
unavailable comparison. Local keys are expected to contain 32 hex characters.

Pass the same `--instance NAME` to the other commands, for example
`bin/backup --instance acme root@SERVER_IP`. On the server, the `deploy/`
scripts default to the deployment they are run from, such as
`/opt/ai_lms/instances/acme/current/deploy/backup`. An archive from one
instance can be restored into another.

Deployments of one instance are serialised with a lock; different instances
can deploy at the same time. Each instance needs roughly 1 GB of RAM (Puma,
Sidekiq, PostgreSQL and Redis).

#### Upgrading a server deployed before multi-instance support

Redeploy the existing site once without `--instance`. The deploy moves HTTPS
from the old per-instance proxy to the shared edge proxy, reusing the existing
`ai_lms_caddy_data` volume so certificates are kept. Expect a brief HTTPS
interruption while the web container restarts and the edge proxy takes over.
Until that redeploy, deploying a named instance on that server stops with a
message asking you to do so first.

Removing an instance is manual: delete its site file from
`/opt/ai_lms/edge/caddy/sites/`, reload the edge proxy
(`docker exec ai_lms_edge-caddy-1 caddy reload --config /etc/caddy/Caddyfile`),
then run `docker compose -p ai_lms_NAME down` from its `current` release
directory. Back it up first; deleting its volumes is permanent.

### Source-only sync for native installations

`bin/sync-source` is a small rsync wrapper for an existing native installation:

```bash
bin/sync-source USER@HOST /absolute/path/to/ai_lms
```

It mirrors the current working tree, including uncommitted source changes, but
protects remote `log`, `tmp`, `storage`, and compiled assets and excludes local
secrets, Git metadata, dependencies, clone bundles, and common database backup
files (`*.dump`, `*.sql`, `*.sql.gz`, and `*.backup`). It does not install gems,
migrate the database, compile assets, or restart Puma/Sidekiq.

Preview the exact changes first with:

```bash
bin/sync-source --dry-run USER@HOST /absolute/path/to/ai_lms
```

Set `SSH_PORT` when the target does not use port 22. Run any required native
maintenance separately after syncing:

```bash
RAILS_ENV=production bundle install
RAILS_ENV=production bin/rails db:migrate
RAILS_ENV=production bin/rails assets:precompile
sudo systemctl restart puma-ai_lms.service sidekiq-ai_lms.service
```

### Deployment prerequisites

The pre-commit Brakeman review reported that the pinned Rails 7.2.4 version
is past its support date (2026-08-09). Track the Rails upgrade separately;
backup tooling does not resolve this dependency warning. Do not extend the
EOL exception in `config/brakeman.ignore` without a maintenance decision.

- A Debian server reachable over SSH by root (or another account that is
  already able to run the deploy as root).
- Ports 22, 80, and 443 open at the provider/firewall.
- A DNS `A`/`AAAA` record for the application domain pointing at the server.
- No Rails production key is required for an independent installation. Without
  a local key, the first deploy generates a unique `SECRET_KEY_BASE` on the
  server and Rails treats encrypted credentials as empty. Integrations that
  require Rails credentials (such as Kinde) remain unconfigured.
- To deploy using your own encrypted production credentials, keep their matching
  `config/credentials/production.key` on the deploying computer, or set
  `RAILS_PRODUCTION_KEY_FILE=/secure/path/production.key`. The key stays ignored
  by Git and is transferred through SSH. Do not use the original operator's
  production key for an independent installation.
- A clean, committed local Git `HEAD`.

Docker does not need to be preinstalled. The first deployment installs Docker
using Docker's official Debian installer.

### Deploy

From the repository root:

```bash
bin/deploy root@SERVER_IP learn.example.com
```

SSH will prompt for the root password if no key is configured. A nonstandard
SSH port can be supplied with `SSH_PORT=2222`.

The first run:

1. Sends an archive of the committed local `HEAD` (repository access is not
   required on the server).
2. Installs Docker and Docker Compose.
3. Creates `/opt/ai_lms/shared/.env` (or the named instance's equivalent) with
   generated database credentials and a unique `SECRET_KEY_BASE`, or the Rails
   production key if one was supplied locally.
4. Builds the application image, prepares the database, starts the web,
   worker, database and Redis services, and publishes the instance's domains on
   the shared HTTPS edge proxy (starting the proxy if this is the server's
   first instance).

Subsequent runs repeat only the release, build, migration, and restart steps.
The five newest source releases are retained. Deploys intentionally refuse
tracked uncommitted changes so the deployed revision is reproducible.

Subsequent deploys preserve the existing `.env` and its secrets, even when no
local production key is available. Adding a local key later does not switch an
existing instance to different credentials. Back up the instance's `.env`
securely: losing or changing its signing secret also prevents decrypting
encrypted database fields. A data restore needs the source instance's matching
signing/encryption secrets. Independently generated instance secrets differ;
instances deployed with the same production credentials key share that key.

Before changing configuration or application data, deployment checks every
configured domain (including retained aliases) against public DNS resolvers
1.1.1.1 and 8.8.8.8. All returned A/AAAA addresses must belong to the server;
an IPv4-only domain does not need an AAAA record. This check expects domains
to point directly to the server, rather than a CDN or external load balancer.
The server needs outbound DNS access to those resolvers. The checks use Bash, dnsutils,
curl, and CA certificates are installed if the check tools are missing.

After the containers become healthy, deployment checks `https://DOMAIN/up`
for every domain using certificate verification and public hostname resolution.
It retries for up to five minutes to allow certificate issuance, and requires
HTTP 200 without following redirects. If HTTPS remains unavailable, it prints
the last connection errors and recent Caddy logs and exits unsuccessfully.
The new services remain running for diagnosis; the `current` symlink and release
cleanup are not advanced, and database migrations are not rolled back.
Caddy is not unconditionally restarted. DNS propagation beyond the checked
resolvers and public reachability from other networks cannot be guaranteed by
these server-side checks.

Finally, deployment checks outbound HTTPS from inside the web container to the
outside services the app calls: `configs.chatbar-ai.com` (saving ChatBar
tokens), `dashboard.chatbar-ai.com` (ChatBar recordings), `api.anam.ai` (Anam), `tavusapi.com` (Tavus)
and `api.stripe.com` (payments). Any HTTP response counts as reachable. This
check only warns: the deployment has already succeeded, and an instance that
doesn't use a service can ignore its line. To re-run it later:

```bash
docker exec ai_lms-web-1 bash deploy/check-readiness outbound
# Named instance: docker exec ai_lms_NAME-web-1 bash deploy/check-readiness outbound
```

For Cloudflare-proxied domains or another reverse proxy that hides the server's
IP, explicitly skip the DNS-to-server IP validation on each deployment:

```bash
SSH_PORT=2222 bin/deploy --skip-dns-check root@server.example.com lms.example.com
```

This flag applies to the canonical domain and all aliases for that invocation;
it is not saved as a server setting. DNS validation remains enabled by default.
The script prints a skip notice and still runs container health checks and
verified public HTTPS checks. When using Cloudflare, the public HTTPS check
validates the Cloudflare endpoint, not Caddy's origin certificate independently.
The `dig` dependency is not required or installed when DNS validation is skipped.

Standalone readiness checks (no Rails boot or database access):

```bash
ruby test/deploy/readiness_test.rb
ruby test/deploy/deploy_options_test.rb
ruby test/deploy/multi_instance_test.rb
ruby test/deploy/instances_test.rb
```

While developing the deployment mechanism itself, an explicit development mode
can package the current working tree:

```bash
bin/deploy --dirty root@SERVER_IP learn.example.com
```

This includes tracked modifications and non-ignored new files, but continues
to exclude ignored secrets such as `.env` files and Rails credential keys.
Dirty releases receive a timestamped `-dirty-` suffix and should not be used
for normal production releases.

#### Domain aliases

Point every alias domain at the same server, then include the aliases after the
canonical domain:

```bash
bin/deploy root@SERVER_IP learn.example.com academy.example.com courses.example.com
```

Caddy obtains certificates for all supplied names and serves the same
application on each. `APP_HOST` remains the canonical first domain for email
links and authentication callbacks. Once aliases have been configured, normal
deploy commands that omit them preserve the existing list. Supplying aliases
again replaces the complete alias list.

To change the canonical domain explicitly:

```bash
bin/deploy --change-domain root@SERVER_IP new.example.com
```

The previous canonical domain and configured aliases remain aliases unless a
new complete alias list is supplied on the same command. The change updates
`APP_HOST`, `CALLBACK_HOST`, and generated default mail/ACME addresses. Update
DNS first, and update allowed callback/logout URLs in external identity
providers such as Kinde.

For Kinde, update its permitted callback and logout URLs:

```text
https://new.example.com/kinde/callback
https://new.example.com/kinde/logout_callback
```

### Configuration and operations

The environment is stored on the server at `/opt/ai_lms/shared/.env` with mode
`0600`. Add SMTP provider settings there, for example:

```dotenv
MAIL_DELIVERY_METHOD=smtp
SMTP_ADDRESS=smtp.example.com
SMTP_PORT=587
SMTP_DOMAIN=example.com
SMTP_USERNAME=...
SMTP_PASSWORD=...
SMTP_AUTHENTICATION=plain
SMTP_ENABLE_STARTTLS_AUTO=true
```

After editing it, recreate the app processes:

```bash
cd /opt/ai_lms/current
export APP_IMAGE="ai_lms:$(basename "$(readlink -f /opt/ai_lms/current)")"
docker compose --env-file /opt/ai_lms/shared/.env up -d web worker
```

For a named instance, use `/opt/ai_lms/instances/NAME` in place of `/opt/ai_lms`.

Useful checks:

```bash
cd /opt/ai_lms/current
export APP_IMAGE="ai_lms:$(basename "$(readlink -f /opt/ai_lms/current)")"
docker compose --env-file /opt/ai_lms/shared/.env ps
docker compose --env-file /opt/ai_lms/shared/.env logs -f --tail=200 web worker
```

### Docker console and logs

Open a production Rails console inside the running web container:

```bash
ssh root@SERVER_IP
docker exec -it ai_lms-web-1 ./bin/rails console
```

Follow the Rails/Puma log (the Docker equivalent of following the native Puma
systemd journal):

```bash
docker logs --follow --tail=200 ai_lms-web-1
```

Inspect recent Rails, Sidekiq, or Caddy logs:

```bash
docker logs --since=10m ai_lms-web-1
docker logs --since=10m ai_lms-worker-1
docker logs --since=10m ai_lms_edge-caddy-1
```

A named instance's containers are `ai_lms_NAME-web-1` and `ai_lms_NAME-worker-1`.
The Caddy container is shared by all instances.

Native installations continue to use systemd, for example:

```bash
sudo journalctl -u puma-ai_lms.service -f
sudo journalctl -u sidekiq-ai_lms.service -f
```

### Rollback

List the retained releases and choose a full Git SHA:

```bash
ls -1t /opt/ai_lms/releases
```

Then recreate the application from that release:

```bash
release=FULL_GIT_SHA
cd "/opt/ai_lms/releases/$release"
export APP_IMAGE="ai_lms:$release"
docker compose --env-file /opt/ai_lms/shared/.env up -d
ln -sfn "/opt/ai_lms/releases/$release" /opt/ai_lms/current
```

This rolls back application containers, not PostgreSQL migrations. Restore the
pre-deploy database backup as well if the schema change is not backward
compatible.

### Backups

#### Run from your computer

The `bin/` commands connect over SSH, like `bin/deploy`. Updated scripts must
already be deployed on the remote Docker instance:

```bash
SSH_PORT=2222 bin/backup root@SERVER_IP
```

This creates a remote snapshot and downloads a single timestamped
`ai-lms-clone-*.tar.gz` into your current directory. To choose the local filename:

```bash
SSH_PORT=2222 bin/backup root@SERVER_IP ./ai-lms-clone.tar.gz
```

`bin/export HOST [LOCAL_OUTPUT.tar.gz]` does the same. Both wrappers call
`deploy/export` remotely, including on older deployments where `deploy/backup`
still creates two separate files.
Both archives work with either restore command. A successful download removes
the temporary remote copy; failed backups/downloads print the retained remote
staging path for recovery. Existing local files are never overwritten.

To restore onto another **already deployed** Docker server:

```bash
SSH_PORT=22 bin/restore --force root@NEW_SERVER ./ai-lms-clone.tar.gz
```

This uploads the archive and replaces the destination data. To restore on
your own computer, use [the local Docker clone](#restore-locally-in-docker-recommended)
or [the native restore](#restore-locally-without-docker) described below. All three wrappers support `--help`, `SSH_PORT` (default 22), and
`DEPLOY_ROOT` (default `/opt/ai_lms`), and `--instance NAME` for a named
instance (`/opt/ai_lms/instances/NAME`). They target Docker deployments;
use the `deploy/` scripts directly for native instances.

#### Run directly on the source instance

Run the bundled backup command on the server:

```bash
/opt/ai_lms/current/deploy/backup
```

It creates one `ai-lms-clone-TIMESTAMP.tar.gz` in `/opt/ai_lms/backups`,
containing a PostgreSQL custom-format dump, all local Active Storage files,
and metadata identifying the source release. An optional argument selects an
output `.tar.gz` file or a backup directory. Existing files are never overwritten;
the final filename appears only after the archive is complete, with mode `0600`.
`deploy/export` uses the same format and remains available.

For example, create a backup on the server and download it:

```bash
ssh root@SERVER_IP '/opt/ai_lms/current/deploy/backup /tmp/ai-lms-clone.tar.gz'
scp root@SERVER_IP:/tmp/ai-lms-clone.tar.gz .
```

Docker web and worker services are stopped during the snapshot; services that
were running are restarted even if the backup fails. Allow for this downtime
and do not deploy or run other database/storage writers during the backup.
For native installations, stop all writers yourself and set
`DEPLOY_MODE=native NATIVE_WRITES_STOPPED=1`.

The archive contains application data and stored API credentials. Keep it
private and copy it off the server. It does not include application source,
environment files, Rails credential keys, Redis queues, or external media
referenced by URL. Keep the matching code and required keys separately; set up
destination infrastructure before restoring.

Restore only archives from trusted instances: a PostgreSQL dump can contain
SQL executed with the restoring database user's privileges. Archive path and
file-type checks do not make an untrusted database dump safe. Archives are
not encrypted at rest; SSH protects transfers. Keep all backups private.

**Deploys do not automatically back up data.** Retained source releases are
not database backups. Run this command explicitly before a deploy or schedule
it separately.

Database migrations are applied before a release starts. Rolling application
code back after a migration is not universally safe, so take a backup before
deploying schema changes.

### Cloning an instance

`deploy/export` creates a portable clone bundle containing a custom-format
PostgreSQL dump and all Active Storage files. It auto-detects the Docker
deployment or a native Rails/PostgreSQL installation.

For a native source, first copy these files into the source application's
`deploy/` directory if that checkout does not have them:

```text
deploy/export
deploy/restore
deploy/database_transfer.rb
deploy/unpack-bundle
```

Stop the native Puma and Sidekiq services, then export as the application user:

```bash
cd /path/to/native/ai_lms
NATIVE_WRITES_STOPPED=1 DEPLOY_MODE=native \
  deploy/export /tmp/ai-lms-clone.tar.gz
```

Restart the source services immediately after the export. Copy the resulting
bundle through the deploying computer:

```bash
scp root@OLD_SERVER:/tmp/ai-lms-clone.tar.gz .
scp ai-lms-clone.tar.gz root@NEW_SERVER:/tmp/
```

Deploy the current code to the Docker destination before restoring so its
restore script and migrations are current. Then restore on the destination:

```bash
ssh root@NEW_SERVER
/opt/ai_lms/current/deploy/restore \
  --force /tmp/ai-lms-clone.tar.gz
```

The restore command deliberately replaces the entire destination database and
Active Storage volume. On Docker it stops and restarts Rails, Sidekiq, and
Caddy automatically. It retains destination infrastructure configuration from
`/opt/ai_lms/shared/.env`; cloned `SiteSetting#redis_url` and `app_url` values
are cleared so Redis uses the Docker service and generated links use the new
canonical hostname. Set `PRESERVE_INSTANCE_SETTINGS=1` only when those two
source settings should also be copied literally.

For a Docker source, `deploy/export /tmp/ai-lms-clone.tar.gz` pauses and
restarts web/worker processes automatically. Native service names vary, so the
operator must stop and restart those services and acknowledge this with
`NATIVE_WRITES_STOPPED=1`.

#### Restore locally in Docker (recommended)

Use the standalone local clone stack to avoid installing Ruby gems or matching
PostgreSQL client versions on your computer:

```bash
bin/local-clone restore --force ./ai-lms-clone-20260905T094642Z.tar.gz
```

This builds the current checkout using the production Dockerfile, starts
PostgreSQL 16 and Redis, restores the archive, runs migrations, and starts the
app at **http://localhost:3100**. The first build downloads Ruby gems and system
dependencies. Docker Compose with `up --wait` support is required.

The `ai_lms_local_clone` Compose project has its own database and storage
volumes. It does not use the production Compose file, `/opt/ai_lms`, or the
native development database/storage directory.

**Why `--force`?** Restore deletes the local clone's database and uploaded
files before importing the backup. Any courses, users, or uploads changed
while testing that clone will be lost. The flag explicitly acknowledges this
replacement and is required even for the first restore; it does not bypass
archive validation. To resume an existing clone with its data intact, use
`bin/local-clone start` instead of restoring again.

The web port binds only to loopback. Set `LOCAL_PORT=3101`
on each command if port 3100 is occupied.

```bash
bin/local-clone status
bin/local-clone logs
bin/local-clone stop
bin/local-clone start
```

Stopping preserves the Docker volumes. This is a production-mode test copy,
not a live-reloading development environment. Restore again after source
changes to rebuild it. Local HTTP is enabled, email delivery is disabled,
and no background worker runs. Source accounts and integration credentials
remain; SSO callbacks and external integrations may need local configuration.
The command reads `config/credentials/production.key` if present; alternatively
provide `RAILS_MASTER_KEY` for credentials required by your checkout.
The wrapper generates a private `.env.local-clone-secret` signing key, excluded
from Git and Docker builds. Existing clone sessions will be invalidated once
when switching from the earlier fixed signing key. Remote Docker endpoints
are refused; the wrapper requires a local Unix Docker socket. There is one
local clone stack per Docker daemon; run its restore/start/stop commands one
at a time, including across checkouts.

An `unsupported version (1.15) in file header` error from native `pg_restore`
means the local client cannot read that dump format. This Docker workflow
uses the PostgreSQL 16 client matching the deployed database.

#### Restore locally without Docker

For a native production installation copied with `bin/sync-source`, pull its
database and uploads directly into your existing development checkout:

```bash
# Stop Rails and background workers on both machines first.
NATIVE_WRITES_STOPPED=1 SSH_PORT=22 \
  bin/pull-production --force bl@example.com /home/bl/ai_lms
bin/dev
```

This keeps your code, `Gemfile.lock`, gems, environment files, and Rails keys.
It downloads a production snapshot over SSH/SCP, backs up existing development
data, restores locally, and runs your checkout's migrations in development mode.
Both snapshots are retained in `tmp/production-pulls/`. Restart production
services once the download completes; the script does not manage services.
`--force` acknowledges replacing local data. The destination must be local and
its database name must end in `_development`; unset `DATABASE_URL` for this
command. Production must have `deploy/export` and `deploy/database_transfer.rb`,
working Ruby/gems in the SSH shell, and local disk uploads in `storage/`.
PostgreSQL clients must be compatible with the production server/dump format.
Stored integration credentials remain, while copied `app_url` and `redis_url`
are cleared. Run `bin/pull-production --help` for details.

After a successful restore, the script creates or resets `admin@example.com`
in development, grants it the admin role, and clears any account lockout.
Set `SEED_ADMIN_EMAIL` to use a different account, or `SEED_ADMIN_PASSWORD` to choose its password;
otherwise the script generates a password and prints it once at completion.

Use a separate checkout of the source release (or a compatible newer release),
install its gems, and install PostgreSQL client tools compatible with the source
database (the Docker source uses PostgreSQL 16). These shell scripts require
Bash and GNU `tar`/`readlink`, as on the project's Linux development environment.
Configure the local database and required Rails keys first. Make sure
`DATABASE_URL`, if set, points to the intended local database.

Stop the local Rails server and background workers. From that checkout:

```bash
RAILS_ENV=development bin/rails db:create &&
DEPLOY_MODE=native RAILS_ENV=development NATIVE_WRITES_STOPPED=1 \
  deploy/restore --force /absolute/path/to/ai-lms-clone.tar.gz
bin/dev
```

This drops and recreates only the configured development database, replaces the
checkout's `storage/` files, then runs migrations. Recreating the database also
removes tables added since the backup, so their foreign keys cannot block the
restore. The database role must own the destination database and have `CREATEDB`.
Before replacing the database, the restore checks that the dump is readable
and that no other PostgreSQL sessions are connected. Blocking sessions are
listed with their PostgreSQL PID, database user, application name, and state;
idle connections block restores too. VS Code's Ruby LSP Rails helper can keep
such a connection open after `bin/dev` stops. Close VS Code temporarily and
rerun the restore from a separate terminal if its helper is blocking it.
The restore's own connection is excluded, and other sessions are never
terminated automatically. If a restore fails, keep Rails/workers stopped,
resolve the error, and rerun it.
`RAILS_ENV` defaults to `production`
when omitted. Set `STORAGE_PATH` only if the destination uses a custom Disk
storage root. The restore clears source `app_url` and `redis_url` settings by
default; other source settings, users, and integration credentials remain.
Review those integrations before using the clone with external services.

To offer local admin setup after the restore succeeds, add `--ask-admin`:

```bash
DEPLOY_MODE=native RAILS_ENV=development NATIVE_WRITES_STOPPED=1 \
  deploy/restore --force --ask-admin /absolute/path/to/ai-lms-clone.tar.gz
```

It asks `Create or reset local admin admin@example.com? [y/N]`. Answering yes
creates that account or resets its password if it already exists, grants the
admin role, and clears lockout and password-reset tokens. A generated password
is printed once after saving. Set `SEED_ADMIN_EMAIL` for a different account or
`SEED_ADMIN_PASSWORD` for a chosen password (a supplied password is not printed).
Enter, no, or end-of-input skips account changes. This option requires a native
development restore targeting a local database named `*_development`; it is
rejected for production and Docker deployment restores before replacing data.

If the data was already restored, run only the admin prompt:

```bash
RAILS_ENV=development bin/rails runner deploy/local_admin.rb --ask
```

Standalone backup script checks (no Rails boot or database access):

```bash
ruby test/deploy/backup_test.rb
ruby test/deploy/database_transfer_test.rb
ruby test/deploy/restore_test.rb
ruby test/deploy/local_admin_test.rb
ruby test/deploy/remote_transfer_test.rb
ruby test/deploy/local_clone_test.rb
ruby test/deploy/unpack_bundle_test.rb
```

### Rate limiting

Production request throttling is provided by Rack::Attack. Rules protect
password login and reset, Kinde and SSO routes, public token-based endpoints,
certificate verification, callbacks, video imports, and AI question
generation. Throttled requests return `429 Too Many Requests` with a
`Retry-After` header.

Rack::Attack stores its counters in Redis using the URL configured in
**Admin → Site settings → Integration**. If that setting is blank, it uses
`REDIS_URL`, then falls back to `redis://localhost:6379/0`. Counters use the
`ai_lms:rack_attack` namespace so they do not collide with Sidekiq or other
application keys in the same Redis database.

Each deployed LMS instance sharing a Redis server must use a unique Redis DB
number in its URL, for example `redis://localhost:6379/2`. All Puma processes
for one instance must use the same URL and DB so they share counters. Redis
configuration is read at boot; restart Puma and Sidekiq after changing it in
Admin. Moving an instance to another Redis DB also starts a fresh set of rate
limit counters.

Throttle names, limits, and periods are defined centrally in
[`config/initializers/rack_attack.rb`](config/initializers/rack_attack.rb).

## Configuration

### Docker mail relay

The production deployment includes an outbound-only Postfix service named `mail`.
Web and worker containers connect to `mail:25` on a dedicated Docker network;
no mail ports are published on the host, so an existing host Postfix listener
can remain running. The relay delivers directly to recipient MX servers using
outbound port 25 and opportunistic TLS. The private app-to-relay connection uses
no authentication or TLS. Only clients in the dedicated mail network are trusted;
do not attach unrelated containers to it.

`bin/deploy` prepares the database and runs `deploy/configure_mail.rb`, then
resolves the effective mail configuration (saved Admin values before environment
fallbacks). Only SMTP host `mail` enables the `local-mail` Compose profile:
deployment builds the mail image and waits for SMTP health before starting the
replacement app. External SMTP providers and other delivery methods skip the
Postfix build/start/readiness steps, so a broken Postfix image cannot block them.
The mail service and network attachments live in `compose.mail.yaml`, loaded
only for local mail. External-provider deployments do not create the mail network
or reserve its subnet. The selected `COMPOSE_FILE` and `COMPOSE_PROFILES` values
are saved in the shared `.env` for subsequent Compose operations; backup/restore
also loads the mail file when the local-mail profile is selected.
Changing from an external provider to `mail` in Admin needs
a deployment to start the relay. After a successful switch away from `mail`,
deployment stops the previous relay; its queue volume is retained. Inspect and
drain any pending mail before switching providers if continued retries are needed.
For an unconfigured instance or a credential-free localhost SMTP setup, it fills
the existing Admin -> Site settings -> Integration form with:

| Setting | Value |
| --- | --- |
| Delivery method | SMTP |
| SMTP host / port | `mail` / `25` |
| SMTP domain | Application domain |
| Authentication / credentials | Blank |
| STARTTLS / SSL / TLS | Off |
| Sender | Existing sender, or deployment `MAILER_SENDER` |

Existing external SMTP hosts and credentials are preserved. A previously saved
`mail` configuration is also preserved on later deployments. Deployment adds
`SMTP_ADDRESS=mail` to the shared environment only if no `SMTP_ADDRESS` entry
exists. The application defaults the `mail` host to port 25 without STARTTLS;
external hosts retain port 587 and STARTTLS defaults. Explicit settings still
override defaults. Set all connection settings explicitly when changing providers.

Optional values in `/opt/ai_lms/shared/.env`:

```dotenv
# Defaults to APP_DOMAIN; set this to the hostname matching your sending IP's PTR.
MAIL_HOSTNAME=mail.example.com
# Change if this subnet conflicts with another Docker or host network.
MAIL_NETWORK=172.30.25.0/24
```

The network must be an RFC1918 IPv4 subnet of /24 or smaller. This same value
configures Docker IPAM and Postfix relay authorization. The persistent named
volume `ai_lms_mail_queue` retains queued mail across releases and container
replacements. Do not remove it while mail is pending. Existing backup/export
archives cover the database and uploads, **not the Postfix queue**.

After deploying, inspect readiness and queued mail on the server:

```bash
docker logs --tail 100 ai_lms-mail-1
docker exec ai_lms-mail-1 postqueue -p
```

`bin/check-email USER@HOST` recognizes the configured private `mail:25` relay
and checks its SMTP greeting without requiring TLS. A healthy relay means it can
accept a connection; test a password-reset email to an account you control to
verify delivery. Monitor logs/queue for deferrals and bounces.

This service supplies outbound transport, not a mailbox service or automatic
DNS setup. Before relying on delivery, configure the sending hostname's A/PTR,
SPF and DMARC records and arrange DKIM signing (not included in this image).
Use a sender domain with working bounce handling. DNS, recipient acceptance,
and IP reputation cannot be established by the container health check.
The relay restrictions and logging follow the Postfix documentation for
[SMTP access control](https://www.postfix.org/SMTPD_ACCESS_README.html) and
[stdout logging](https://www.postfix.org/MAILLOG_README.html).

Local backup/clone deployments remain isolated and do not start the relay.
Standalone deployment checks (no Rails or network):

```bash
ruby test/deploy/mail_configuration_test.rb
ruby test/deploy/mail_compose_test.rb
```

### Email diagnostics

From your workstation, use the same SSH target as `bin/deploy`:

```bash
bin/check-email root@server.example.com
SSH_PORT=2222 bin/check-email root@server.example.com --host smtp.your-provider.com
# Discover reachable external providers before choosing one:
SSH_PORT=2222 bin/check-email root@server.example.com --providers
```

`--providers` checks SendGrid (`smtp.sendgrid.net`) and Mailjet
(`in-v3.mailjet.com`) on ports 587 and 465 and prints candidate settings for each
reachable provider. Endpoints follow the [SendGrid SMTP documentation](https://www.twilio.com/docs/sendgrid/for-developers/sending-email/integrating-with-the-smtp-api)
and [Mailjet SMTP documentation](https://dev.mailjet.com/docs/smtp-relay/configuration).
It checks the configured SMTP endpoint first, then probes alternatives. It can be combined with `--env-only` or
`--ports`, and cannot be combined with `--host`. With default timeouts, the four
probes take up to roughly 32 seconds. No provider account or credentials are
needed for these probes; successful connectivity does not establish delivery
readiness. Direct delivery is also checked, as described below.
Deploy the updated checker before using `--providers` remotely.
The final summary reports the configured endpoint separately from reachable
alternatives. A separate Docker relay requires neither local sendmail nor SMTP
credentials in the Rails container; their absence is not an email failure.

Remote mode first inventories mail servers on the SSH host, then runs the
deployed checker inside `ai_lms-web-1`, using that
container's environment, database access, and network. Deploy the checker first
with your normal deployment workflow. SSH access and permission to run Docker
are required; `--container NAME` selects another app container (for example,
`ai_lms-worker-1`). The app directory inside the container is `/rails`, matching
the deployment image. All diagnostic options are forwarded, and no local mail
credentials are copied. Remote mode does not upload files or restart services.
Diagnostic exit codes are preserved; SSH/transport failures return `2`.

The host inventory is streamed over the same SSH session (one password prompt)
and does not require Ruby on the host. It checks Postfix, Exim, Sendmail and
OpenSMTPD package/executable presence, systemd service states where available,
mail daemon process names, and listening TCP sockets on ports 25, 465 and 587.
Package detection supports dpkg and RPM. Missing tools are reported as unavailable;
other mail software and servers in separate containers may not be identified.
It never starts services or prints credentials, mail configuration, or process
arguments. Service/process evidence and listening sockets do not establish that
the app container can reach the host MTA or is authorized to relay through it.
Local invocation inventories its current environment; remote mode additionally
inventories inside the container when the updated checker is deployed. Inventory
results do not change connectivity-based exit codes. Standalone inventory tests:
`ruby test/deploy/email_host_check_test.rb`.

Run the read-only checker **on the deployed server or inside the app container**,
using the same environment as the app:

```bash
RAILS_ENV=production bin/check-email
# Check a provider before saving its settings:
RAILS_ENV=production bin/check-email --host smtp.your-provider.com
# Without Rails/database access (only exported environment is inspected):
bin/check-email --env-only --host smtp.your-provider.com --ports 587,465
```

Every run also tests **direct delivery connectivity on port 25**, without an
opt-in flag. It resolves MX records for `gmail.com` and `outlook.com` and reads
SMTP greetings from up to two preferred MX servers per domain. To choose a
different recipient domain, use `--recipient-domain example.com` (also supported
remotely). Null MX records are treated as no mail service; domains without MX
records are probed using the domain itself. Each DNS lookup and each connection
has the configured timeout, adding up to roughly 48 seconds at default settings.
This greeting-only test does not require or negotiate TLS, authenticate, or send
mail. It samples destinations, so failures do not prove a universal port block.

Direct connectivity does not establish a working local mail server, recipient
acceptance, or IP reputation. You still need a local MTA/relay and appropriate
PTR, SPF, DKIM and DMARC configuration. Inside Docker, the sendmail executable
check describes the container, not the host; a host MTA must be reachable from
the container. Never use a recipient MX as the application's SMTP relay.

The default mode reads the effective Rails mail configuration, including Admin
overrides. It reports credential presence without printing values, checks whether
the local sendmail executable exists, and probes the configured SMTP port plus
587 and 465. The configured endpoint honors its saved SSL/TLS and STARTTLS
settings, including plaintext and opportunistic STARTTLS. Alternative endpoints
use implicit TLS on port 465 and require STARTTLS on other ports. Certificates
and hostnames are verified even if the app currently disables verification.
Each endpoint has an eight-second deadline (`--timeout` changes it).

Successful configured/provider probes produce candidate environment settings to apply manually, or
enter under Admin -> Site settings -> Integration. Saved Admin values override
environment defaults. Restart app and worker processes after environment changes.
The checker never authenticates, sends email, or saves configuration. A successful
configured/provider probe proves SMTP connectivity in the reported mode, not valid credentials, sender-domain DNS
authentication, or inbox delivery. It cannot discover provider accounts or keys.
Local sendmail presence likewise does not establish working outbound delivery.
If SMTP probes fail, investigate DNS, firewall rules, and provider settings;
failure alone does not establish a cloud-wide port block. HTTPS mail delivery
would require a provider API integration in this app.

Exit codes: `0` = at least one SMTP endpoint passed its connection check;
`1` = none found; `2` = invalid input or configuration/runtime error. Exit `0`
reports connectivity only, even if the app itself is not ready to send mail.
Standalone checks require no Rails/database: `ruby test/lib/email_diagnostics_test.rb`.
The `_test.rb` wrapper also includes these checks in the normal Rails test suite
while isolating their protocol mocks in a subprocess.

### Application settings

- Outgoing email uses the brand name from Admin -> Site settings -> Branding
  as its sender display name, for example `ChatBar AI Learn <no-reply@example.com>`.
  The Integration tab's Sender email field remains an email address only.
- `config/database.yml` — Postgres connection. The username defaults to
  the current OS user (peer auth); override via `PGUSER` env var or
  `DATABASE_URL` in production.
- Production email:
  configure delivery from Admin -> Site settings -> Integration after the
  database migrations have run. Environment variables still work as bootstrap
  defaults and fallbacks.

  By default production uses the local `sendmail` command so a local MTA such
  as Postfix can deliver Devise emails without Rails connecting to
  `localhost:25` over SMTP. Override `SENDMAIL_LOCATION` or
  `SENDMAIL_ARGUMENTS` in the environment, or set the equivalent fields in the
  Admin panel, if your server uses non-standard paths.

  To use an SMTP provider instead, set `MAIL_DELIVERY_METHOD=smtp` and provide
  `SMTP_ADDRESS`, `SMTP_PORT`, `SMTP_DOMAIN`, `SMTP_USERNAME`,
  `SMTP_PASSWORD`, and `SMTP_AUTHENTICATION` as required by the provider.
  You can also enter these values in Admin -> Site settings -> Integration.
  `SMTP_ENABLE_STARTTLS_AUTO=false` disables STARTTLS for a trusted local relay;
  do not disable TLS verification for internet SMTP providers.
- `config/initializers/devise.rb` + `app/controllers/kinde_auth_controller.rb` — auth setup.
  Kinde is the primary SSO path; sign-in and JIT behavior are controlled by
  `SiteSetting` auth policy fields and, optionally, per-organization SSO settings.
- ChatBar AI integration: no global credentials are needed. Each lesson
  stores its own `cbai_api_key`. Use `CBAI_BASE_URL` to point the recordings
  client at a non-production host in development, `CBAI_TASK_API_URL` to
  point the Task API client elsewhere, and `CALLBACK_HOST` to control the
  public host used when generating Task API callback URLs.
- Imported videos are downloaded through an SSRF-safe, size-bounded downloader.
  Set `VIDEO_DOWNLOAD_ALLOWED_HOSTS` to a comma-separated list of exact storage
  hostnames to additionally restrict ChatBar, Synthesia, and HeyGen download
  redirects in production (for example, your S3 or CDN hostnames). Provider API
  hosts are added automatically. Downloads otherwise require public HTTPS
  destinations and are capped at 100 MB.
- Logs filter `:password`, `:api_key`, and similar parameters
  (`[FILTERED]`). Inspect stored credentials with
  `bin/rails runner` if you need to debug them.

## Conventions

- Haml everywhere for views.
- Tailwind utility classes inline; no app-specific SCSS beyond defaults.
- Path helpers use slugs for `Course`/`Subject` automatically — never
  construct `/courses/#{id}` manually.
- Forms post HTML, not Turbo Streams.
- Use `flash.now[:alert]` when rendering on error inside a GET action that
  fetched something; `flash[:alert]` only on redirects.

## Known gotchas

- CanCanCan defaults custom member actions to authorising `:<action_name>`
  unless aliased. Instructor video actions rely on `:manage` — don't
  tighten this to `:update` without re-aliasing.
- `bin/dev` caches the schema. Restart it after migrations or attribute
  additions.
- Rails `password_field` on `form_with model:` does not auto-populate from
  the model. Always pass `value: @lesson.cbai_api_key` explicitly when you
  want the field pre-filled.

### Tavus avatars

After pulling this change, run `bin/rails db:migrate` and restart `bin/dev`.
Select **Tavus Avatar** in the lesson's AI tutor provider.
Enter a Tavus API key and an existing PAL/persona ID. The optional face/replica
ID overrides the PAL's default face.

The PAL's system prompt (set in the Tavus dashboard) decides who the tutor is: role,
tone and guardrails, shared by every lesson using that PAL. The lesson's optional
conversation context is appended to it, so use it for what this lesson covers. Tavus
cannot replace the PAL's prompt per conversation. Only the instructor's context text
is sent; course and lesson titles are not.

Keys stay on the server, are encrypted at rest (Active Record encryption) and are
masked in edit forms. Blank key submissions keep the saved key; use Remove saved key
after choosing a different provider.

Calls start only when the student clicks Ask AI tutor. Each student
gets a private room with a meeting token. The participant display name comes
from the signed-in account's name on each call ("Learner" for accounts without a
name, "Guest" for anonymous visitors), overriding any remembered Daily lobby
name without sharing the account email. The avatar joins directly using Daily's
custom call object, like the ChatBar SDK, with no pre-join lobby or device-settings
panel. The tutor shows the avatar video and a microphone mute button; browser
microphone permissions still apply. Closing the avatar or navigating away
ends the conversation. Tavus also enforces a 30-minute call limit, a 10-second
participant-left timeout, and a 60-second participant-absent timeout.

The integration uses Tavus's current PAL/face API vocabulary. It leaves callback
settings on the PAL intact; this LMS does not ingest Tavus transcripts or
webhooks.
For local API testing, `TAVUS_BASE_URL` can point at a mock server. The browser
loads the Daily SDK from unpkg.com at the version set under Avatar tutor SDKs.

### Avatar tutor SDKs

The Anam and Tavus tutors load their browser SDKs from a CDN at an exact version:
Anam from `esm.sh/@anam-ai/js-sdk@<version>`, and Tavus calls through Daily from
`unpkg.com/@daily-co/daily-js@<version>`. Each defaults to the version the tutor
code was tested against (`SiteSetting::SDK_PACKAGES`).

To try a newer release, go to **Admin -> Site settings -> Integration -> Avatar
tutor SDKs** and enter an exact version such as `4.30.0` (`latest`, ranges and URLs
are rejected). On save, the LMS checks npm (`registry.npmjs.org`) that the version
exists and refuses unknown versions. If npm can't be reached, the version is saved
with a warning. Then open a lesson that uses that tutor to test it. Clear the field
to go back to the default. Both tutors also show a microphone mute button.

When you bump a default in `SiteSetting::SDK_PACKAGES`, update the matching
fallback URL at the top of `anam_embed_controller.js` / `tavus_embed_controller.js`.

### Avatar tutors and hidden tabs

When a student switches tab or app while an Anam or Tavus tutor is open, the
microphone is muted straight away. If they come back in time, the conversation
carries on but the microphone stays muted: the mic button shows it as muted and a
note under the avatar says "Your microphone was muted while you were away. Press
the mic button to unmute." The note clears when they unmute. Muting with the mic
button shows a grey reminder instead ("Your microphone is muted. Press the mic button
to unmute."), which also clears on unmute. If the tab stays
hidden past the timeout, the session ends, which saves avatar minutes, and the
lesson shows "The AI tutor closed because you left the tab." Set the timeout under
**Admin -> Site settings -> Integration -> Avatar tutors**. The default is 30
seconds, 0 ends the session immediately, and the maximum is 600. The logic lives in
`app/javascript/controllers/avatar_tab_guard.js`.


## License

Copyright (c) 2026 ChatBar AI PTE LTD. Released under the [MIT License](LICENSE).
