# FAAPS Docker

Two commands and the whole FAAPS stack runs in Docker.

**1. Fetch everything:**

```bash
curl -fsSL https://raw.githubusercontent.com/chauducthn/faaps-docker/main/install.sh | bash
```

**2. Start it:**

```bash
cd faaps && docker compose up -d --build
```

That is the whole flow. The installer clones the five FAAPS repositories into a
single `faaps` folder, writes the environment, and the second command builds the
images and starts the stack.

## What you get

```
faaps/
├── docker-compose.yml             the stack
├── .env                          the environment
├── .env.secrets                  the Admin password hash
├── Dockerfile.backend
├── Dockerfile.frontend
├── Dockerfile.nginx
├── nginx.conf
├── 03-local-admin-and-defaults.sql
├── faaps-be/                     Spring Boot backend
├── faaps-fe/                     React frontend
├── faaps-doc/                    documentation
├── faaps-ext/                    browser extensions
└── faaps-docker/                 this repository
```

## Services

| Service | URL | Notes |
| --- | --- | --- |
| Frontend | http://localhost:5174 | Vite dev server with hot reload |
| Backend API | http://localhost:8081 | Spring Boot |
| API docs | http://localhost:8081/swagger-ui.html | Swagger UI |
| Nginx | http://localhost:8080 | Production build of the frontend |
| Mailpit | http://localhost:8025 | Catches outbound mail locally |
| MySQL | localhost:3306 | Database `faaps` |

Every port is configurable through `.env`.

## Accounts

The seed creates exactly one account: the Admin.

| Role | Email | Password |
| --- | --- | --- |
| Admin | `admin@fpt.edu.vn` (the alias `admin` also works) | `FAAPS_ADMIN_PASSWORD` |

The password in `FAAPS_ADMIN_PASSWORD` is generated randomly by the installer on
the first run and printed when it finishes. The installer also writes the
matching BCrypt hash into the seed SQL, so the account really does use it.

There are no demo advisors, students or sample courses. Advisors and students
are created through the app, and the Admin imports the real course catalogue
from FLM through **Admin > Courses > Import**.

Google sign-in for Students and Advisors needs `GOOGLE_CLIENT_ID` and
`GOOGLE_CLIENT_SECRET` in the optional project-root `.env.oauth` file, plus a redirect URI registered with Google of
`http://localhost:8081/login/oauth2/code/google`. Without them the backend
starts with Google sign-in disabled.

Google Meet creation for appointments additionally needs the Google Calendar API enabled
on that Cloud project. Add `http://localhost:8080/api/advisor/google-calendar/callback`
to the OAuth client's redirect URIs and the `openid`, `email`, and
`https://www.googleapis.com/auth/calendar.events` scopes to its consent screen.
The basic email scope displays the connected Google account in the app.
If the app is in Testing, add advisor accounts as test users.
Put `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, and `FAAPS_TOKEN_ENC_KEY` in the optional
project-root `.env.oauth` file; Compose passes that file to the backend container.
The Compose stack includes Redis for the short-lived OAuth state used during Calendar connection.
Compose runs the backend in Vietnam time and sets its MySQL sessions to UTC through Connector/J,
so appointment times, reminders, and Calendar events agree.
`FAAPS_TOKEN_ENC_KEY` must be a base64-encoded random 32-byte key, for example generated
with `openssl rand -base64 32`. Preserve this key across deployments so existing
Calendar connections remain decryptable. Without it, advisors can still paste Meet links.

## Requirements

- Docker with Compose v2 (`docker compose version`)
- Git
- macOS or Linux; WSL2 works on Windows

The installer checks both and stops with a clear message if something is missing.

## Installer options

Flags go after `--`:

```bash
curl -fsSL https://raw.githubusercontent.com/chauducthn/faaps-docker/main/install.sh | bash -s -- --help
```

| Flag | Meaning |
| --- | --- |
| `--dir <path>` | Where to create the project (default: `./faaps`) |
| `--branch <name>` | Branch to check out in every repository (default: `main`) |
| `--no-env` | Do not generate a random Admin password |
| `--no-pull` | Skip pulling the base images |
| `--force` | Replace an existing target folder |

Re-running the installer keeps the existing `.env`, so the Admin password does
not change. MySQL seeds the accounts only when its volume is created, so
rotating that password would lock the Admin out.

## Managing the stack

```bash
cd faaps
docker compose ps              # status
docker compose logs -f backend # follow the backend log
docker compose up -d --build   # rebuild after a code change
docker compose down            # stop
docker compose down -v         # stop and delete the database volume
```

The backend and frontend sources are bind-mounted into their containers, so a
local edit is picked up without a rebuild. Only a dependency change needs
`docker compose up -d --build`.

Container names are prefixed with the project name, so several installs can run
side by side. The published ports are the thing to watch: two stacks on one
machine need different ports in `.env`.

## Configuration

Everything is driven from `.env`:

| Key | Purpose |
| --- | --- |
| `FRONTEND_PORT`, `BACKEND_PORT`, `NGINX_PORT`, `MYSQL_PORT` | Published ports |
| `MAILPIT_HTTP_PORT`, `MAILPIT_SMTP_PORT` | Mailpit ports |
| `MYSQL_ROOT_PASSWORD`, `DB_PASSWORD` | Database credentials |
| `FAAPS_FRONTEND_URL` | Frontend URL used for the post-login redirect |
| `FAAPS_ADMIN_PASSWORD` | Password of the seeded accounts |
| `FAAPS_MAIL_ENABLED`, `MAIL_*` | Mail delivery; off by default because Mailpit catches it |
| `FAAPS_GEMINI_API_KEY` | Optional AI key |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Optional Google OAuth |
| `FAAPS_TOKEN_ENC_KEY` | Optional 32-byte base64 key for Calendar refresh tokens (in `.env.oauth`) |

The BCrypt hash of the Admin password lives in `.env.secrets`, not `.env`,
because Compose would try to interpolate the `$` signs in a hash.

## Files

| File | Purpose |
| --- | --- |
| `install.sh` | The installer; the entry point of the one-line command |
| `docker-compose.yml` | The stack: MySQL, Mailpit, backend, frontend, Nginx |
| `Dockerfile.backend` | Builds the Spring Boot jar |
| `Dockerfile.frontend` | Node image that runs the Vite dev server |
| `Dockerfile.nginx` | Builds the frontend and serves it through Nginx |
| `nginx.conf` | Nginx routing and the API proxy |
| `env.example` | The `.env` template |
| `03-local-admin-and-defaults.sql` | Seeds the Admin, Advisor and Student accounts |

The MySQL init directory loads three files in order: the schema from
`faaps-be/sql/`, the local seed, then the accounts above.

## Related repositories

| Repository | Contents |
| --- | --- |
| [faaps-be](https://github.com/chauducthn/faaps-be) | Spring Boot backend |
| [faaps-fe](https://github.com/chauducthn/faaps-fe) | React frontend |
| [faaps-ext](https://github.com/chauducthn/faaps-ext) | Browser extensions for FAP and FLM export |
| [faaps-doc](https://github.com/chauducthn/faaps-doc) | Documentation |
