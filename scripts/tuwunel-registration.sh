#!/usr/bin/env sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
TOKEN_FILE="$REPO_DIR/tuwunel/.reg_token"

cd -- "$REPO_DIR"

usage() {
  echo "Usage: $0 on|off" >&2
  exit 1
}

gen_token() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 24
  else
    od -An -tx1 -N24 /dev/urandom | tr -d ' \n'
    printf '\n'
  fi
}

case "${1:-}" in
  on)
    TOKEN=$(gen_token)
    (
      umask 077
      printf '%s\n' "$TOKEN" > "$TOKEN_FILE"
    )
    docker compose -f compose.yaml -f compose.register.yaml up -d tuwunel
    printf '\nRegistration is OPEN (token-gated).\n'
    printf 'Registration token: %s\n\n' "$TOKEN"
    printf '1. Open your Matrix client (Element, Element X, Cinny, Fluffychat).\n'
    printf '2. Choose "Create account", set homeserver to <MATRIX_SERVER_NAME> (or https://<MATRIX_PUBLIC_HOST>), and enter the token above.\n'
    printf '   (The very first account automatically becomes server admin in #admins.)\n'
    printf '3. Close registration when finished: ./scripts/tuwunel-registration.sh off\n'
    ;;
  off)
    docker compose -f compose.yaml up -d --force-recreate tuwunel
    if [ -e "$TOKEN_FILE" ]; then
      : > "$TOKEN_FILE"
      if command -v trash-put >/dev/null 2>&1; then
        trash-put -- "$TOKEN_FILE"
      fi
    fi
    printf 'Registration is CLOSED.\n'
    ;;
  *)
    usage
    ;;
esac
