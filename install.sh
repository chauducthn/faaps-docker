#!/usr/bin/env bash
#
# FAAPS one-line installer.
#
#   curl -fsSL https://raw.githubusercontent.com/chauducthn/faaps-docker/main/install.sh | bash
#
# Clones the four FAAPS repositories into a single `faaps` folder, writes a
# ready-to-use .env, and starts the whole stack with Docker Compose.
#
# Options (passed as arguments to the script, e.g. `... | bash -s -- --no-start`):
#   --dir <path>     Where to put the project (default: $PWD/faaps)
#   --branch <name>  Branch to check out in every repository (default: main)
#   --no-start       Clone and configure, but do not run `docker compose up`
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

BRANCH="main"
TARGET_DIR=""
DO_START=1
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
    --no-start) DO_START=0; shift ;;
    --no-pull)  DO_PULL=0; shift ;;
    --force)    FORCE=1; shift ;;
    -h|--help)  usage ;;
    *) die "Unknown option: $1 (try --help)" ;;
  esac
done

# --- prerequisites -----------------------------------------------------------

need() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

need git
need docker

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
    hash="$(htpasswd -bnBC 10 "" "$password" 2>/dev/null | tr -d '\n' | sed 's/^\://')"
  elif command -v python3 >/dev/null 2>&1; then
    # The password travels through the environment so the helper never prompts.
    FAAPS_HASH_INPUT="$password" python3 - <<'PY' 2>/dev/null || true
import os
try:
    import bcrypt
except Exception:
    raise SystemExit(0)
raw = os.environ.get("FAAPS_HASH_INPUT", "").encode()
if raw:
    print(bcrypt.hashpw(raw, bcrypt.gensalt()).decode())
PY
  fi
  # htpasswd's $2y$ prefix is accepted by Spring Security, but normalise to $2a$.
  printf '%s' "$hash" | sed 's/^\$2y\$/\$2a\$/'
}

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

if [ -e "$TARGET_DIR" ]; then
  if [ "$FORCE" -eq 1 ]; then
    warn "Removing existing folder: $TARGET_DIR"
    rm -rf "$TARGET_DIR"
  else
    die "Target folder already exists: $TARGET_DIR
Re-run with --force to replace it, or pass --dir <path> to use another location."
  fi
fi

mkdir -p "$TARGET_DIR"
log "Project folder: $TARGET_DIR"

# --- clone the four repositories --------------------------------------------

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

# The Docker assets live in this repository. When the script runs from a clone,
# copy them next to the other repositories; when it is piped from curl, the
# folder does not exist yet, so download the files instead.
log "Copying Docker assets..."
mkdir -p "$TARGET_DIR/docker"

if [ -d "$SCRIPT_DIR/docker" ]; then
  cp -R "$SCRIPT_DIR/docker/." "$TARGET_DIR/docker/"
fi

# When the script is piped from curl, the assets were fetched next to the
# script; fall back to downloading them.
if [ ! -f "$TARGET_DIR/docker/docker-compose.yml" ]; then
  log "Fetching Docker assets from GitHub..."
  mkdir -p "$TARGET_DIR/docker"
  curl -fsSL "https://raw.githubusercontent.com/${GITHUB_USER}/faaps-docker/main/docker/docker-compose.yml" \
    -o "$TARGET_DIR/docker/docker-compose.yml" || die "Could not download docker-compose.yml"
  curl -fsSL "https://raw.githubusercontent.com/${GITHUB_USER}/faaps-docker/main/docker/Dockerfile.backend" \
    -o "$TARGET_DIR/docker/Dockerfile.backend" || true
  curl -fsSL "https://raw.githubusercontent.com/${GITHUB_USER}/faaps-docker/main/docker/Dockerfile.frontend" \
    -o "$TARGET_DIR/docker/Dockerfile.frontend" || true
  curl -fsSL "https://raw.githubusercontent.com/${GITHUB_USER}/faaps-docker/main/docker/Dockerfile.nginx" \
    -o "$TARGET_DIR/docker/Dockerfile.nginx" || true
  curl -fsSL "https://raw.githubusercontent.com/${GITHUB_USER}/faaps-docker/main/docker/nginx.conf" \
    -o "$TARGET_DIR/docker/nginx.conf" || true
  curl -fsSL "https://raw.githubusercontent.com/${GITHUB_USER}/faaps-docker/main/docker/03-local-admin-and-defaults.sql" \
    -o "$TARGET_DIR/docker/03-local-admin-and-defaults.sql" || true
  curl -fsSL "https://raw.githubusercontent.com/${GITHUB_USER}/faaps-docker/main/docker/env.example" \
    -o "$TARGET_DIR/docker/env.example" || true
fi

# The env template sits next to the compose file; the project root needs its
# own copy so the .env ends up one level above docker/.
[ -f "$TARGET_DIR/docker/env.example" ] && cp "$TARGET_DIR/docker/env.example" "$TARGET_DIR/.env.example"

# --- environment -------------------------------------------------------------

if [ -f "$TARGET_DIR/.env" ]; then
  log "Keeping the existing .env"
elif [ -f "$TARGET_DIR/.env.example" ]; then
  cp "$TARGET_DIR/.env.example" "$TARGET_DIR/.env"
  log "Wrote .env from .env.example"
fi

# Generate the Admin password and its BCrypt hash unless one is already set.
ADMIN_PASSWORD="${FAAPS_ADMIN_PASSWORD:-}"
ADMIN_HASH="${FAAPS_ADMIN_HASH:-}"

if [ -z "$ADMIN_PASSWORD" ] && [ -f "$TARGET_DIR/.env" ]; then
  ADMIN_PASSWORD="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 12)"
  set_env_value FAAPS_ADMIN_PASSWORD "$ADMIN_PASSWORD"
fi

# The SQL seed stores a BCrypt hash, so the password and the hash have to be
# generated together. htpasswd ships with Apache on macOS and Linux; python3
# with the bcrypt module is the fallback.
if [ -z "$ADMIN_HASH" ] && [ -n "$ADMIN_PASSWORD" ]; then
  ADMIN_HASH="$(bcrypt_hash "$ADMIN_PASSWORD")"
  if [ -n "$ADMIN_HASH" ]; then
    set_env_value FAAPS_ADMIN_HASH "$ADMIN_HASH"
    # Template the hash into the seed SQL so the seeded account uses it.
    SQL_FILE="$TARGET_DIR/docker/03-local-admin-and-defaults.sql"
    if [ -f "$SQL_FILE" ]; then
      sed -i '' "s|\\\$2a\\\$10\\\$[A-Za-z0-9./]*|${ADMIN_HASH}|g" "$SQL_FILE" 2>/dev/null \
        || sed -i "s|\\\$2a\\\$10\\\$[A-Za-z0-9./]*|${ADMIN_HASH}|g" "$SQL_FILE"
    fi
  else
    warn "Could not generate a BCrypt hash; the seeded Admin keeps the default password 'Admin@123'."
  fi
fi

# --- start ------------------------------------------------------------------

# The compose file lives in docker/ and its relative paths (../faaps-be, ../faaps-fe)
# are resolved from there, so every compose call runs inside that folder.
cd "$TARGET_DIR/docker"

if [ "$DO_PULL" -eq 1 ]; then
  log "Pulling base images..."
  docker compose pull --ignore-buildable || true
fi

if [ "$DO_START" -eq 1 ]; then
  log "Building and starting the stack..."
  docker compose up -d --build
  log ""
  log "FAAPS is starting up."
  printf '  Frontend  -> http://localhost:5174\n'
  printf '  Backend   -> http://localhost:8081\n'
  printf '  API docs  -> http://localhost:8081/swagger-ui.html\n'
  printf '  Mailpit   -> http://localhost:8025\n'
  printf '  Nginx     -> http://localhost:8080\n'
  printf '\n'
  printf '  Admin login: admin@fpt.edu.vn / %s\n' "${ADMIN_PASSWORD:-<see .env>}"
  printf '  Stop with:  cd %s/docker && docker compose down\n' "$TARGET_DIR"
else
  log "Setup complete. Start it with: cd $TARGET_DIR/docker && docker compose up -d --build"
fi

printf '\n'
log "Done."
