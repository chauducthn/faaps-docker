# FAAPS Docker

One command pulls all four FAAPS repositories into a single folder and runs the
whole stack in Docker.

```bash
curl -fsSL https://raw.githubusercontent.com/chauducthn/faaps-docker/main/install.sh | bash
```

The installer clones the repositories, writes a ready-to-use `.env`, and starts
the stack. You end up with one folder that contains everything:

```
faaps/
├── faaps-be/      Spring Boot backend
├── faaps-fe/      React frontend
├── faaps-doc/     documentation
├── faaps-ext/     browser extensions
├── docker/        compose file and Dockerfiles
└── .env           generated environment
```

## Requirements

- Docker with Compose v2 (`docker compose version`)
- Git
- macOS or Linux; WSL2 works on Windows

The installer checks both and stops with a clear message if something is missing.

## What comes up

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

The seed creates one account per role. All of them share the password in
`FAAPS_ADMIN_PASSWORD`, which the installer generates randomly on the first run
and writes into `.env`.

| Role | Email | Password |
| --- | --- | --- |
| Admin | `admin@fpt.edu.vn` (the alias `admin` also works) | `FAAPS_ADMIN_PASSWORD` |
| Advisor | `advisor@fpt.edu.vn` | `FAAPS_ADMIN_PASSWORD` |
| Student | `student@fpt.edu.vn` | `FAAPS_ADMIN_PASSWORD` |

The installer prints the generated password when it finishes, and the hash that
matches it is written into the seed SQL, so the accounts really do use it.

Google sign-in for Students and Advisors needs `GOOGLE_CLIENT_ID` and
`GOOGLE_CLIENT_SECRET` in `.env`, plus a redirect URI registered with Google of
`http://localhost:8081/login/oauth2/code/google`.

## Options

Flags go after `--`:

```bash
curl -fsSL https://raw.githubusercontent.com/chauducthn/faaps-docker/main/install.sh | bash -s -- --help
```

| Flag | Meaning |
| --- | --- |
| `--dir <path>` | Where to create the project (default: `./faaps`) |
| `--branch <name>` | Branch to check out in every repository (default: `main`) |
| `--no-start` | Clone and configure, but do not start the stack |
| `--no-pull` | Skip pulling the base images |
| `--force` | Replace an existing target folder |

## Managing the stack

Compose runs from the `docker/` folder, because that is where the relative
paths to the sibling repositories resolve.

```bash
cd faaps/docker
docker compose ps              # status
docker compose logs -f backend # follow the backend log
docker compose up -d --build   # rebuild after a code change
docker compose down            # stop
docker compose down -v         # stop and delete the database volume
```

The backend and frontend sources are bind-mounted into their containers, so a
local edit is picked up without a rebuild. Only a dependency change needs
`docker compose up -d --build`.

## Configuration

Everything is driven from `.env` in the project folder:

| Key | Purpose |
| --- | --- |
| `FRONTEND_PORT`, `BACKEND_PORT`, `NGINX_PORT`, `MYSQL_PORT` | Published ports |
| `MAILPIT_HTTP_PORT`, `MAILPIT_SMTP_PORT` | Mailpit ports |
| `MYSQL_ROOT_PASSWORD`, `DB_PASSWORD` | Database credentials |
| `FAAPS_FRONTEND_URL` | Frontend URL used for the post-login redirect |
| `FAAPS_ADMIN_PASSWORD`, `FAAPS_ADMIN_HASH` | Seeded Admin password and its BCrypt hash |
| `FAAPS_MAIL_ENABLED`, `MAIL_*` | Mail delivery; off by default because Mailpit catches it |
| `FAAPS_GEMINI_API_KEY` | Optional AI key |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | Optional Google OAuth |

## Files

| File | Purpose |
| --- | --- |
| `install.sh` | The installer; the entry point of the one-line command |
| `docker/docker-compose.yml` | The stack: MySQL, Mailpit, backend, frontend, Nginx |
| `docker/Dockerfile.backend` | Builds the Spring Boot jar |
| `docker/Dockerfile.frontend` | Node image that runs the Vite dev server |
| `docker/Dockerfile.nginx` | Builds the frontend and serves it through Nginx |
| `docker/nginx.conf` | Nginx routing and the API proxy |
| `docker/env.example` | The `.env` template |
| `docker/03-local-admin-and-defaults.sql` | Seeds the Admin, Advisor and Student accounts |

The MySQL init directory loads three files in order: the schema from
`faaps-be/sql/`, the local seed, then the accounts above.

## Related repositories

| Repository | Contents |
| --- | --- |
| [faaps-be](https://github.com/chauducthn/faaps-be) | Spring Boot backend |
| [faaps-fe](https://github.com/chauducthn/faaps-fe) | React frontend |
| [faaps-ext](https://github.com/chauducthn/faaps-ext) | Browser extensions for FAP and FLM export |
| [faaps-doc](https://github.com/chauducthn/faaps-doc) | Documentation |
