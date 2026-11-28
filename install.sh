#!/usr/bin/env bash
#
# FAAPS one-line installer.
#
#   curl -fsSL https://raw.githubusercontent.com/chauducthn/faaps-docker/main/install.sh | bash
#
# Clones the five FAAPS repositories into a single `faaps` folder, writes a
# ready-to-use .env and the Docker Compose stack, and prints the one command
# that starts everything:
#
#   cd faaps && docker compose up -d --build
#
# Options (passed as arguments to the script, e.g. `... | bash -s -- --no-env`):
#   --dir <path>     Where to put the project (default: $PWD/faaps)
#   --branch <name>  Branch to check out in every repository (default: main)
#   --no-env         Do not generate a random Admin password
#   --no-pull        Skip `docker compose pull` for the base images
#   --force          Overwrite an existing target folder
#   -h, --help       Show this help

set -euo pipefail

# Where this script lives, so it can find the Docker assets next to it.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "$PWD")"

GITHUB_USER="${FAAPS_GITHUB_USER:-chauducthn}"
REPO_DOC="faaps-doc"
REPO_EXT="faaps-ext"
REPO_BE="faaps-be"
REPO_FE="faaps-fe"
REPO_DOCKER="faaps-docker"

BRANCH="main"
TARGET_DIR=""
DO_ENV=1
DO_PULL=1
FORCE=0

log()  { printf '\033[1;34m[faaps]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[faaps]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[faaps]\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
  # Print the header comment block of this script, without the leading '# '.
  sed -n '2,/^$/p' "$0" | sed 's/^#\{1,\} \{0,1\}//'
  exit 0
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dir)      TARGET_DIR="${2:-}"; shift 2 ;;
    --branch)   BRANCH="${2:-}"; shift 2 ;;
    --no-env)   DO_ENV=0; shift ;;
    --no-pull)  DO_PULL=0; shift ;;
    --force)    FORCE=1; shift ;;
    -h|--help)  usage ;;
    *) die "Unknown option: $1 (try --help)" ;;
  esac
done

# --- helpers -----------------------------------------------------------------

# set_env_value KEY VALUE -- set or replace a key in the project's .env file.
set_env_value() {
  local key="$1" value="$2" env_file="$TARGET_DIR/.env"
  [ -f "$env_file" ] || return 0
  if grep -q "^${key}=" "$env_file"; then
    sed -i '' "s|^${key}=.*|${key}=${value}|" "$env_file" 2>/dev/null \
      || sed -i "s|^${key}=.*|${key}=${value}|" "$env_file"
  else
    printf '%s=%s\n' "$key" "$value" >> "$env_file"
  fi
}

# bcrypt_hash PASSWORD -- print a BCrypt hash for the password, or nothing if
# no tool on this machine can produce one.
bcrypt_hash() {
  local password="$1" hash=""
  if command -v htpasswd >/dev/null 2>&1; then
    # htpasswd emits $2y$; Spring's BCryptPasswordEncoder accepts $2a/$2b/$2y.
    hash="$(htpasswd -bnBC 10 "" "$password" 2>/dev/null | tr -d '\n' | sed 's/^\://' || true)"
  elif command -v python3 >/dev/null 2>&1; then
    # The password travels through the environment so the helper never prompts.
    hash="$(FAAPS_HASH_INPUT="$password" python3 - <<'PY' 2>/dev/null || true
import os
try:
    import bcrypt
except Exception:
    raise SystemExit(0)
raw = os.environ.get("FAAPS_HASH_INPUT", "").encode()
if raw:
    print(bcrypt.hashpw(raw, bcrypt.gensalt()).decode())
PY
)"
  fi
  # htpasswd's $2y$ prefix is accepted by Spring Security, but normalise to $2a$.
  printf '%s' "$hash" | sed 's/^\$2y\$/\$2a\$/'
}

# --- prerequisites -----------------------------------------------------------

need() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

need git
need docker

docker compose version >/dev/null 2>&1 || \
  docker-compose version >/dev/null 2>&1 || \
  die "Docker Compose v2 is required. Install Docker Desktop or the compose plugin."

if ! docker info >/dev/null 2>&1; then
  die "Docker is installed but not running. Start Docker and try again."
fi

# --- target folder -----------------------------------------------------------

[ -n "$TARGET_DIR" ] || TARGET_DIR="$PWD/faaps"
TARGET_DIR="$(cd "$(dirname "$TARGET_DIR")" 2>/dev/null && pwd)/$(basename "$TARGET_DIR")" || \
  TARGET_DIR="$PWD/faaps"

PRESERVED_ENV=""
PRESERVED_SECRETS=""
if [ -e "$TARGET_DIR" ]; then
  if [ "$FORCE" -eq 1 ]; then
    # The .env and .env.secrets carry the seeded Admin password and its hash.
    # The MySQL volume survives a folder wipe, so rotating either would lock
    # the Admin out.
    if [ -f "$TARGET_DIR/.env" ]; then
      PRESERVED_ENV="$(mktemp)"
      cp "$TARGET_DIR/.env" "$PRESERVED_ENV"
    fi
    if [ -f "$TARGET_DIR/.env.secrets" ]; then
      PRESERVED_SECRETS="$(mktemp)"
      cp "$TARGET_DIR/.env.secrets" "$PRESERVED_SECRETS"
    fi
    warn "Removing existing folder: $TARGET_DIR"
    rm -rf "$TARGET_DIR"
  else
    die "Target folder already exists: $TARGET_DIR
Re-run with --force to replace it, or pass --dir <path> to use another location."
  fi
fi

mkdir -p "$TARGET_DIR"
log "Project folder: $TARGET_DIR"

# Put the preserved .env back before anything reads it.
if [ -n "$PRESERVED_ENV" ] && [ -f "$PRESERVED_ENV" ]; then
  cp "$PRESERVED_ENV" "$TARGET_DIR/.env"
  rm -f "$PRESERVED_ENV"
  log "Kept the existing .env, so the Admin password does not change"
fi
if [ -n "$PRESERVED_SECRETS" ] && [ -f "$PRESERVED_SECRETS" ]; then
  cp "$PRESERVED_SECRETS" "$TARGET_DIR/.env.secrets"
  rm -f "$PRESERVED_SECRETS"
fi

# --- clone the five repositories --------------------------------------------

clone() {
  local name="$1"
  log "Cloning $name ($BRANCH)..."
  git clone --depth 1 --branch "$BRANCH" \
    "https://github.com/${GITHUB_USER}/${name}.git" \
    "$TARGET_DIR/$name" 2>/dev/null \
    || git clone --depth 1 \
       "https://github.com/${GITHUB_USER}/${name}.git" \
       "$TARGET_DIR/$name"
}

clone "$REPO_DOC"
clone "$REPO_EXT"
clone "$REPO_BE"
clone "$REPO_FE"
clone "$REPO_DOCKER"

# The Docker assets live in faaps-docker. They are copied to the project root so
# that `docker compose up` works directly in the faaps folder.
log "Copying the Docker stack..."
for asset in docker-compose.yml Dockerfile.backend Dockerfile.frontend Dockerfile.nginx \
              nginx.conf 03-local-admin-and-defaults.sql env.example; do
  if [ -f "$TARGET_DIR/$REPO_DOCKER/$asset" ]; then
    cp "$TARGET_DIR/$REPO_DOCKER/$asset" "$TARGET_DIR/$asset"
  fi
done

# --- environment -------------------------------------------------------------

if [ -f "$TARGET_DIR/.env" ]; then
  log "Keeping the existing .env"
  # An earlier version kept the BCrypt hash in .env, where Compose tried to
  # interpolate the $ signs. The hash now lives in .env.secrets.
  sed -i '' '/^FAAPS_ADMIN_HASH=/d' "$TARGET_DIR/.env" 2>/dev/null \
    || sed -i '/^FAAPS_ADMIN_HASH=/d' "$TARGET_DIR/.env"
elif [ -f "$TARGET_DIR/env.example" ]; then
  cp "$TARGET_DIR/env.example" "$TARGET_DIR/.env"
  log "Wrote .env from env.example"
fi

# An earlier version kept the BCrypt hash in .env, where Compose tried to
# interpolate the $ signs. The hash now lives in .env.secrets.
if [ -f "$TARGET_DIR/.env" ]; then
  sed -i '' '/^FAAPS_ADMIN_HASH=/d' "$TARGET_DIR/.env" 2>/dev/null \
    || sed -i '/^FAAPS_ADMIN_HASH=/d' "$TARGET_DIR/.env"
fi

# Generate the Admin password and its BCrypt hash unless one is already set.
#
# The password comes from the shell first, then from a .env that a previous run
# left behind. The template ships the default "Admin@123", so an empty hash is
# the signal that this is a fresh setup and a random password is wanted.
#
# The password must not be rotated on a re-run: MySQL seeds the accounts only
# when the data volume is created, so a new password would not match the
# stored hash and the Admin could no longer sign in.
ADMIN_PASSWORD="${FAAPS_ADMIN_PASSWORD:-}"
ADMIN_HASH="${FAAPS_ADMIN_HASH:-}"

if [ -f "$TARGET_DIR/.env" ]; then
  [ -n "$ADMIN_PASSWORD" ] || ADMIN_PASSWORD="$(grep '^FAAPS_ADMIN_PASSWORD=' "$TARGET_DIR/.env" | head -1 | cut -d= -f2- || true)"
  [ -n "$ADMIN_HASH" ] || ADMIN_HASH="$(grep '^FAAPS_ADMIN_HASH=' "$TARGET_DIR/.env.secrets" 2>/dev/null | head -1 | cut -d= -f2- || true)"
fi

if [ "$DO_ENV" -eq 1 ] && [ -z "$ADMIN_HASH" ] && [ -f "$TARGET_DIR/.env" ]; then
  # Fresh setup: pick a random password.
  # head closes the pipe early, so tr exits on SIGPIPE; the pipeline therefore
  # reports failure even though it produced the password.
  ADMIN_PASSWORD="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 12 || true)"
  ADMIN_PASSWORD="${ADMIN_PASSWORD:-Admin@123}"
  set_env_value FAAPS_ADMIN_PASSWORD "$ADMIN_PASSWORD"
fi

# The SQL seed stores a BCrypt hash, so the password and the hash have to be
# generated together. htpasswd ships with Apache on macOS and Linux; python3
# with the bcrypt module is the fallback.
if [ -z "$ADMIN_HASH" ] && [ -n "$ADMIN_PASSWORD" ]; then
  ADMIN_HASH="$(bcrypt_hash "$ADMIN_PASSWORD")"
  if [ -n "$ADMIN_HASH" ]; then
    # The hash lives outside .env: Compose would try to interpolate the $ signs
    # in a BCrypt hash, so it is kept in a file Compose never reads.
    printf 'FAAPS_ADMIN_HASH=%s\n' "$ADMIN_HASH" > "$TARGET_DIR/.env.secrets"
    # Template the hash into the seed SQL so the seeded account uses it.
    SQL_FILE="$TARGET_DIR/03-local-admin-and-defaults.sql"
    if [ -f "$SQL_FILE" ]; then
      sed -i '' "s|\\\$2a\\\$10\\\$[A-Za-z0-9./]*|${ADMIN_HASH}|g" "$SQL_FILE" 2>/dev/null \
        || sed -i "s|\\\$2a\\\$10\\\$[A-Za-z0-9./]*|${ADMIN_HASH}|g" "$SQL_FILE"
    fi
  else
    warn "Could not generate a BCrypt hash; the seeded Admin keeps the default password 'Admin@123'."
  fi
fi

# The Google OAuth variables are passed to the backend through a separate file.
# Spring refuses to start when the client id is present but empty, so the file
# is only written when both values are actually configured.
GOOGLE_CLIENT_ID="${GOOGLE_CLIENT_ID:-}"
GOOGLE_CLIENT_SECRET="${GOOGLE_CLIENT_SECRET:-}"
if [ -z "$GOOGLE_CLIENT_ID" ] && [ -f "$TARGET_DIR/.env" ]; then
  GOOGLE_CLIENT_ID="$(grep '^GOOGLE_CLIENT_ID=' "$TARGET_DIR/.env" | head -1 | cut -d= -f2- || true)"
fi
if [ -z "$GOOGLE_CLIENT_SECRET" ] && [ -f "$TARGET_DIR/.env" ]; then
  GOOGLE_CLIENT_SECRET="$(grep '^GOOGLE_CLIENT_SECRET=' "$TARGET_DIR/.env" | head -1 | cut -d= -f2- || true)"
fi

if [ -n "$GOOGLE_CLIENT_ID" ] && [ -n "$GOOGLE_CLIENT_SECRET" ]; then
  {
    printf 'SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_GOOGLE_CLIENT_ID=%s\n' "$GOOGLE_CLIENT_ID"
    printf 'SPRING_SECURITY_OAUTH2_CLIENT_REGISTRATION_GOOGLE_CLIENT_SECRET=%s\n' "$GOOGLE_CLIENT_SECRET"
  } > "$TARGET_DIR/.env.oauth"
  log "Google OAuth configured"
else
  rm -f "$TARGET_DIR/.env.oauth"
  log "Google OAuth not configured; Google sign-in stays disabled"
fi

# --- ready -------------------------------------------------------------------

cd "$TARGET_DIR"

if [ "$DO_PULL" -eq 1 ]; then
  log "Pulling base images..."
  docker compose pull --ignore-buildable || true
fi

printf '\n'
log "All five repositories are in $TARGET_DIR"
printf '\n'
printf '  Start the stack with:\n\n'
printf '      cd %s && docker compose up -d --build\n\n' "$TARGET_DIR"
printf '  Frontend  -> http://localhost:5174\n'
printf '  Backend   -> http://localhost:8081\n'
printf '  API docs  -> http://localhost:8081/swagger-ui.html\n'
printf '  Nginx     -> http://localhost:8080\n'
printf '  Mailpit   -> http://localhost:8025\n'
printf '\n'
printf '  Admin login: admin@fpt.edu.vn / %s\n' "${ADMIN_PASSWORD:-<see .env>}"
printf '\n'
log "Done."
