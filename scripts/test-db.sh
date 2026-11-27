#!/usr/bin/env bash
#
# Runs the pgTAP files in supabase/tests against the LOCAL Supabase database, the way the
# SQL editor does: "begin;" and then the file. Prints each file's transcript and a
# PASS or FAIL line, then a summary. Exits 1 if any file fails.
#
#   scripts/test-db.sh                run every file, 01 to the last
#   scripts/test-db.sh 25             run one file by number
#   scripts/test-db.sh 11 20 24       run several, in the order given
#   scripts/test-db.sh -q             print a transcript only for files that FAIL
#   npm run test:db -- -q 25          the same, through npm
#
# LOCAL ONLY. It talks to the Postgres container of the local Docker stack (the one
# `supabase start` runs) through `docker exec`, and to nothing else: there is no host,
# no port and no URL in it that could point at a hosted project. It does not use the
# Supabase CLI. If the container is not running it stops and says how to start it.
#
# Every file ends by raising on purpose (or with rollback), so each run leaves the
# database as it found it. Do not run these against production: they create fixture
# members and tracks (docs/WORKFLOW.md).
#
# A file PASSES when its plan was seen, no line says "not ok", and the number of distinct
# "ok N" lines equals the plan. Anything else is FAIL, including a file that stopped on
# an error before it finished.

set -u

cd "$(dirname "$0")/.." || exit 2

QUIET=0
ARGS=()
for arg in "$@"; do
  case "$arg" in
    -q|--quiet) QUIET=1 ;;
    -h|--help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) ARGS+=("$arg") ;;
  esac
done

PROJECT_ID=$(sed -n 's/^project_id *= *"\(.*\)".*/\1/p' supabase/config.toml | head -1)
if [ -z "$PROJECT_ID" ]; then
  echo "No project_id in supabase/config.toml. Run: supabase init" >&2
  exit 2
fi
CONTAINER="supabase_db_${PROJECT_ID}"

DOCKER=$(command -v docker || true)
if [ -z "$DOCKER" ]; then
  # Docker Desktop keeps its command-line tools here until they are linked into the PATH.
  DOCKER=/Applications/Docker.app/Contents/Resources/bin/docker
fi
if [ ! -x "$DOCKER" ]; then
  echo "Docker is not installed or not on the PATH." >&2
  exit 2
fi

if [ "$("$DOCKER" ps --filter "name=^${CONTAINER}\$" --format '{{.Names}}' 2>/dev/null)" != "$CONTAINER" ]; then
  echo "The local database (${CONTAINER}) is not running." >&2
  echo "Start it: open Docker Desktop, then run: supabase start" >&2
  exit 2
fi

FILES=()
if [ "${#ARGS[@]}" -eq 0 ]; then
  for f in supabase/tests/[0-9][0-9]_*.sql; do
    [ -f "$f" ] && FILES+=("$f")
  done
else
  for a in "${ARGS[@]}"; do
    case "$a" in
      *.sql)
        if [ ! -f "$a" ]; then echo "No such file: $a" >&2; exit 2; fi
        FILES+=("$a")
        ;;
      *[!0-9]*|"")
        echo "Give a test number (25) or a path to a .sql file, not: $a" >&2
        exit 2
        ;;
      *)
        n=$(printf '%02d' "$((10#$a))")
        found=""
        for f in supabase/tests/${n}_*.sql; do
          [ -f "$f" ] && found="$f"
        done
        if [ -z "$found" ]; then echo "No test file numbered $n in supabase/tests." >&2; exit 2; fi
        FILES+=("$found")
        ;;
    esac
  done
fi

if [ "${#FILES[@]}" -eq 0 ]; then
  echo "No test files found in supabase/tests." >&2
  exit 2
fi

SUMMARY=()
FAILED=0

for file in "${FILES[@]}"; do
  name=$(basename "$file")

  if grep -q 'DO NOT wrap this file in BEGIN' "$file"; then
    # Test 02, the two-connection race. Its fixtures must be COMMITTED so that both dblink
    # sessions can see them, so it runs with no "begin;" and cleans up after itself (a
    # failed run can leave its fixtures behind: `supabase db reset` clears them). The other
    # files create pgTAP inside their own rolled-back transaction; this one expects it to
    # exist, so it is installed for this run and dropped again, along with dblink, which the
    # file creates. Neither extension is part of the database the migrations build.
    #
    # dblink refuses to connect for a non-superuser without a password, and the file's
    # connection string has none, so this file alone runs as the local stack's superuser
    # (supabase_admin) over the container's own loopback. PGPASSWORD is the local stack's
    # default password, the one `supabase start` prints in its Database URL: it exists only
    # inside this throwaway local container and opens nothing else.
    build_input() {
      echo 'create extension if not exists pgtap with schema extensions;'
      echo 'set search_path = public, extensions;'
      cat "$file"
      echo 'reset search_path;'
      echo 'drop extension if exists dblink;'
      echo 'drop extension if exists pgtap;'
    }
    psql_cmd=("$DOCKER" exec -i -e PGPASSWORD=postgres "$CONTAINER" psql -X -q -h 127.0.0.1 -U supabase_admin -d postgres -v ON_ERROR_STOP=0)
  else
    build_input() { echo 'begin;'; cat "$file"; }
    psql_cmd=("$DOCKER" exec -i "$CONTAINER" psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=0)
  fi

  out=$(build_input | "${psql_cmd[@]}" 2>&1)

  plan=$(printf '%s\n' "$out" | sed -n 's/^[[:space:]]*1\.\.\([0-9][0-9]*\)[[:space:]]*$/\1/p' | head -1)
  ok=$(printf '%s\n' "$out" | grep -oE '^[[:space:]]*ok [0-9]+' | awk '{print $2}' | sort -un | wc -l | tr -d ' ')
  bad=$(printf '%s\n' "$out" | grep -oE '^[[:space:]]*not ok [0-9]+' | awk '{print $3}' | sort -un | wc -l | tr -d ' ')

  if [ -n "$plan" ] && [ "$bad" -eq 0 ] && [ "$ok" -eq "$plan" ]; then
    verdict="PASS ${ok}/${plan}"
    status=0
  else
    verdict="FAIL (plan ${plan:-none}, ok ${ok}, not ok ${bad})"
    status=1
    FAILED=$((FAILED + 1))
  fi

  if [ "$QUIET" -eq 0 ] || [ "$status" -ne 0 ]; then
    echo "================================================================"
    echo "== $name"
    echo "================================================================"
    printf '%s\n' "$out"
    echo
  fi

  echo "$verdict  $name"
  SUMMARY+=("$verdict  $name")
done

echo
echo "================================ summary ================================"
for line in "${SUMMARY[@]}"; do
  echo "$line"
done
echo "$(( ${#FILES[@]} - FAILED )) of ${#FILES[@]} files passed."

[ "$FAILED" -eq 0 ]
