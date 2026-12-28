#!/bin/sh
# Keeps the Grafana Cloud write token that Alloy uses current, without restarting Alloy. It is the refresh-credential
# container that runs beside Alloy in every collector pod, after the load-credential init container has loaded the token.
#
# Every REFRESH_SECONDS it reads the secret's current value from Secrets Manager and, only if that changed, swaps it into
# TOKEN_FILE. Alloy reads the file at /run/grafana/token on every request for metrics and logs, and watches it for traces,
# so it sends the new token without a reload. It depends on these rules:
#   * It swaps with a rename in the token's own directory, and never truncates, rewrites or deletes TOKEN_FILE. An empty
#     file makes metrics and logs send an empty password, which is rejected and the data is dropped. A deleted file makes
#     the traces exporter stop following the path until Alloy restarts.
#   * A failed or implausible read keeps the current token, and it tries again next time.
#   * It never prints the token. The log carries the AWS CLI's error text, which doesn't contain the secret's value.
#   * It exits promptly on SIGTERM, which a shell that is PID 1 in a container ignores unless it traps it.
# It needs what the init container does: the AWS CLI image, Pod Identity credentials and SECRET_ID. Run one per token
# directory, because on start it removes any '.token.*' temp file that a killed predecessor left.
#   usage: SECRET_ID=<secret name or ARN> [TOKEN_FILE=/tmp/token] [REFRESH_SECONDS=300] [ONCE=1] sh refresh-credential.sh
# ONCE=1 refreshes once and exits, for the tests.
set -u
umask 077
: "${SECRET_ID:?SECRET_ID is required}"
TOKEN_FILE=${TOKEN_FILE:-/tmp/token}
REFRESH_SECONDS=${REFRESH_SECONDS:-300}
ONCE=${ONCE:-}
case "$TOKEN_FILE" in /*) ;; *) echo "TOKEN_FILE must be an absolute path" >&2; exit 2 ;; esac
dir=${TOKEN_FILE%/*}
dir=${dir:-/}

# A blackholed endpoint must not hang the loop (or a SIGTERM) for the CLI's default 60s timeouts and retries.
export AWS_MAX_ATTEMPTS=2
AWS="aws --cli-connect-timeout 5 --cli-read-timeout 10"

log() { printf '%s refresher: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
oneline() {
  s=$(tr '\n' ' ' | cut -c1-300)
  printf '%s' "${s#"${s%%[![:space:]]*}"}" # without the leading blanks
}

arn=""

fetch_and_swap() {
  # Secrets Manager adds a random suffix to a secret's ARN, and the init container resolves it before reading across
  # accounts, so do the same. It is looked up every cycle and not cached: a secret that was deleted and recreated has a
  # new ARN, and a stale one would break every refresh until the pod restarted.
  if ! err=$($AWS secretsmanager describe-secret --secret-id "$SECRET_ID" --query ARN --output text 2>&1 > "$tmp"); then
    log "describe-secret failed: $(printf '%s' "$err" | oneline); keeping the current token"
    return 1
  fi
  arn=$(cat "$tmp")
  case "$arn" in
    arn:*) ;;
    *) log "describe-secret did not return an ARN; keeping the current token"; return 1 ;;
  esac

  if ! err=$($AWS secretsmanager get-secret-value --secret-id "$arn" --query SecretString --output text 2>&1 > "$tmp"); then
    log "get-secret-value failed: $(printf '%s' "$err" | oneline); keeping the current token"
    return 1
  fi

  # "None" is what the CLI prints for a secret with no SecretString, which is a binary secret
  value=$(cat "$tmp")
  case "$value" in
    ''|None|*[![:graph:]]*)
      log "the secret value is empty or not a single printable token; keeping the current token"
      return 1
      ;;
  esac

  current=$(cat "$TOKEN_FILE" 2>/dev/null || true)
  if [ "$value" = "$current" ]; then
    return 0
  fi

  # The trailing newline matches what the init container writes: aws ... --output text > /tmp/token
  if ! { printf '%s\n' "$value" > "$tmp" && mv -f "$tmp" "$TOKEN_FILE"; }; then
    log "swap failed; keeping the current token"
    return 1
  fi
  log "the token changed and was swapped into place"
}

refresh() {
  tmp=$(mktemp "$dir/.token.XXXXXX") || { log "mktemp failed; keeping the current token"; return 1; }
  fetch_and_swap
  rc=$?
  rm -f "$tmp" # a no-op after a successful mv
  return "$rc"
}

sleeper=""
trap 'kill "$sleeper" 2>/dev/null; exit 0' TERM INT
rm -f "$dir"/.token.* 2>/dev/null || true

while :; do
  refresh || true
  [ -n "$ONCE" ] && exit 0
  sleep "$REFRESH_SECONDS" &
  sleeper=$!
  wait "$sleeper"
done
