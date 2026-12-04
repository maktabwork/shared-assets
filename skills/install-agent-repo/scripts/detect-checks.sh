#!/usr/bin/env bash
# Detect the stack and the verification commands for a repository.
# Usage: detect-checks.sh /path/to/repo
# Prints one JSON object: {"stack":"php","checks":["..."],"installed":true}
# Exit 3 when nothing can be detected. Never installs anything.

set -u

ROOT="${1:-}"
if [ -z "$ROOT" ] || [ ! -d "$ROOT" ]; then
  echo "usage: detect-checks.sh /path/to/repo" >&2
  exit 2
fi
cd "$ROOT" || exit 2

CHECKS=()
STACK="unknown"
INSTALLED="true"

add() { # add a check only once
  local c
  for c in "${CHECKS[@]:-}"; do [ "$c" = "$1" ] && return; done
  CHECKS+=("$1")
}

has() { [ -f "$1" ]; }
node_has() { # node_has <script-name>
  has package.json || return 1
  node -e "const s=require('./package.json').scripts||{};process.exit(s['$1']?0:1)" 2>/dev/null
}

# ---- PHP / Laravel ----
if has composer.json; then
  STACK="php"
  [ -d vendor ] || [ -f vendor/autoload.php ] || INSTALLED="false"
  [ -x vendor/bin/pint ] && add "vendor/bin/pint -q"
  [ -x vendor/bin/phpstan ] && add "vendor/bin/phpstan analyse --no-progress"
  has artisan && add "php -d memory_limit=1G artisan test"
  if has package.json; then
    node_has lint && add "npm run -s lint"
    node_has build && add "npx vite build"
  fi
fi

# ---- Node / JS ----
if has package.json && [ "$STACK" = "unknown" ]; then
  STACK="node"
  [ -d node_modules ] || INSTALLED="false"
  node_has lint && add "npm run -s lint"
  node_has typecheck && add "npm run -s typecheck"
  node_has build && add "npm run -s build"
  node_has test && add "npm test --silent"
fi

# ---- Python ----
if has pyproject.toml || has requirements.txt; then
  [ "$STACK" = "unknown" ] && STACK="python"
  if [ -x .venv/bin/python ] || [ -d .venv ]; then :; else INSTALLED="false"; fi
  command -v ruff >/dev/null 2>&1 && add "ruff check ."
  command -v pytest >/dev/null 2>&1 && add "pytest -q"
  command -v uv >/dev/null 2>&1 && has pyproject.toml && add "uv run pytest -q"
fi

# ---- Go ----
if has go.mod; then
  [ "$STACK" = "unknown" ] && STACK="go"
  add "go vet ./..."
  add "go test ./..."
fi

# ---- Make fallback ----
if [ ${#CHECKS[@]} -eq 0 ] && has Makefile && grep -qE '^test:' Makefile 2>/dev/null; then
  STACK="make"
  add "make test"
fi

if [ ${#CHECKS[@]} -eq 0 ]; then
  echo "no checks detected in $ROOT" >&2
  exit 3
fi

# ---- JSON ----
json_escape() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
LIST=""
for c in "${CHECKS[@]}"; do
  [ -n "$LIST" ] && LIST="$LIST,"
  LIST="$LIST\"$(json_escape "$c")\""
done

printf '{"stack":"%s","installed":%s,"checks":[%s]}\n' \
  "$(json_escape "$STACK")" "$INSTALLED" "$LIST"
