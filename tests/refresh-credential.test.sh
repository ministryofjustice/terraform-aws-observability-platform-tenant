#!/bin/sh
# Tests modules/alloy/templates/refresh-credential.sh against a stand-in for the AWS CLI, so it needs no AWS access.
# Terraform's tests can only show that the script is wired in: this shows what it does with the token file that Alloy reads.
#   usage: sh tests/refresh-credential.test.sh
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
script=$root/modules/alloy/templates/refresh-credential.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

bin=$work/bin
secret=$work/secret # what the stand-in Secrets Manager does
dir=$work/credentials
token=$dir/token
mkdir -p "$bin" "$secret" "$dir"

# The stand-in resolves the partial ARN, as Secrets Manager does, and only reads a secret by its full ARN, as it must across accounts
export PARTIAL="arn:aws:secretsmanager:eu-west-2:123456789012:secret:grafana-cloud/ingest/test"
export FULL="$PARTIAL-AbCdEf"
export STUB_DIR="$secret"
cat > "$bin/aws" <<'STUB'
#!/bin/sh
# The files in $STUB_DIR: value is what `get-secret-value --query SecretString --output text` prints, and unreachable and
# get_fails make the calls fail like the CLI does
command=""
id=""
while [ $# -gt 0 ]; do
  case "$1" in
    describe-secret | get-secret-value) command=$1 ;;
    --secret-id) id=$2; shift ;;
  esac
  shift
done
if [ -e "$STUB_DIR/unreachable" ]; then
  echo 'Could not connect to the endpoint URL: "https://secretsmanager.eu-west-2.amazonaws.com/"' >&2
  exit 255
fi
case "$command" in
  describe-secret)
    [ "$id" = "$PARTIAL" ] || { echo "describe-secret was given $id" >&2; exit 254; }
    echo "$FULL"
    ;;
  get-secret-value)
    [ "$id" = "$FULL" ] || { echo "get-secret-value was given $id, not the full ARN" >&2; exit 254; }
    if [ -e "$STUB_DIR/get_fails" ]; then
      echo "An error occurred (ResourceNotFoundException) when calling the GetSecretValue operation: Secrets Manager can't find the specified secret value for staging label: AWSCURRENT" >&2
      exit 254
    fi
    cat "$STUB_DIR/value"
    ;;
  *)
    echo "unexpected call: $*" >&2
    exit 253
    ;;
esac
STUB
chmod +x "$bin/aws"

failures=0
output=""
out=""

# A single refresh of the token file. Sets out to what it logged, and output to everything logged so far.
refresh() {
  out=$(ONCE=1 SECRET_ID="$PARTIAL" TOKEN_FILE="$token" PATH="$bin:$PATH" sh "$script" 2>&1)
  output="$output$out"
}

# Reports the status of the command before it
check() {
  if [ "$2" -eq 0 ]; then
    printf 'ok   %s\n' "$1"
  else
    printf 'FAIL %s\n' "$1"
    failures=$((failures + 1))
  fi
}

contains() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
token_is() { [ "$(cat "$token")" = "$1" ]; }
same_file() { [ "$1" -ef "$2" ]; }
only_owner_can_read() { [ -n "$(find "$1" -perm 600)" ]; }
nothing_but_the_token() { [ -f "$token" ] && [ -z "$(find "$dir" -type f ! -name token)" ]; }

# Hard links keep the old file's inode, so -ef tells a file that was replaced from one that was left alone
printf 'tokA\n' > "$secret/value"
refresh
token_is tokA && only_owner_can_read "$token" && contains "$out" "the token changed and was swapped into place"
check "a first read writes the token, readable only by its owner" $?
ln "$token" "$work/first"

refresh
same_file "$token" "$work/first" && [ -z "$out" ]
check "an unchanged secret leaves the file alone and logs nothing" $?

printf 'tokB\n' > "$secret/value"
refresh
token_is tokB && ! same_file "$token" "$work/first"
check "a renewed token replaces the file with a rename, never a rewrite in place" $?
ln "$token" "$work/second"

# A binary secret, an empty one and ones with whitespace in them are not tokens
for bad in 'None' '' 'tok C' 'tok
C'; do
  label=$(printf '%s' "$bad" | tr '\n' '~')
  printf '%s\n' "$bad" > "$secret/value"
  refresh
  contains "$out" "keeping the current token" && token_is tokB && same_file "$token" "$work/second"
  check "the value '$label' is rejected, keeping the token" $?
done

printf 'tokC\n' > "$secret/value"
: > "$secret/unreachable"
refresh
contains "$out" "describe-secret failed: Could not connect" && contains "$out" "keeping the current token" && token_is tokB
check "Secrets Manager being unreachable keeps the token and logs the CLI's error" $?
rm "$secret/unreachable"

: > "$secret/get_fails"
refresh
contains "$out" "get-secret-value failed: An error occurred (ResourceNotFoundException)" && token_is tokB
check "a secret that can't be read keeps the token and logs the CLI's error" $?
rm "$secret/get_fails"

refresh
token_is tokC
check "it recovers on the next read" $?

# The pod passes the script's text to sh -c as its args, instead of running it as a file
printf 'tokS\n' > "$secret/value"
out=$(ONCE=1 SECRET_ID="$PARTIAL" TOKEN_FILE="$token" PATH="$bin:$PATH" sh -c "$(cat "$script")" 2>&1)
output="$output$out"
token_is tokS && contains "$out" "the token changed and was swapped into place"
check "it works as the pod runs it, with its text passed to sh -c" $?

! contains "$output" tokA && ! contains "$output" tokB && ! contains "$output" tokC && ! contains "$output" tokS
check "the log never has a token in it" $?

: > "$dir/.token.left-by-a-killed-refresher"
refresh
nothing_but_the_token
check "it clears a temp file that a killed refresher left, and leaves none of its own" $?

# The loop exits at once on SIGTERM, which PID 1 in a container would otherwise ignore, and leaves the token as it was
printf 'tokD\n' > "$secret/value"
ONCE='' REFRESH_SECONDS=300 SECRET_ID="$PARTIAL" TOKEN_FILE="$token" PATH="$bin:$PATH" sh "$script" > "$work/loop.log" 2>&1 &
loop=$!
tries=0
while ! token_is tokD && [ "$tries" -lt 20 ]; do
  sleep 1
  tries=$((tries + 1))
done
sleep 1
kill -TERM "$loop"
tries=0
while kill -0 "$loop" 2> /dev/null && [ "$tries" -lt 5 ]; do
  sleep 1
  tries=$((tries + 1))
done
if kill -0 "$loop" 2> /dev/null; then
  kill -KILL "$loop"
  status=killed
else
  wait "$loop"
  status=$?
fi
[ "$status" = 0 ] && token_is tokD
check "the loop reads the token, then exits 0 on SIGTERM" $?

if [ "$failures" -eq 0 ]; then
  echo "All passed"
else
  echo "$failures failed"
  exit 1
fi
