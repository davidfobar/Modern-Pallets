#!/usr/bin/env bash
# Headless regression tests for the Modern Pallets mod (modern-pallets).
#
#   tests/run_tests.sh [--update] [vanilla] [py]     (default: both setups)
#
# For each setup: creates a fresh map (pallets-test disabled), then runs it
# for a while with pallets-test enabled. That logs
#   - a prototype fingerprint, sorted and diffed against tests/reference/<setup>.txt
#     (--update writes the reference instead), and
#   - "[PT] PASS/FAIL" behaviour test results.
# Exit status is non-zero on any FAIL, missing DONE line, or fingerprint diff.
#
#   vanilla: base + modern-pallets + pallets-test
#   py:      every mod zip in ~/.factorio/mods, enabled as in its mod-list.json
#
# Environment: FACTORIO (binary), PALLETS_TEST_WORK (work dir, default
# ~/.cache/pallets-tests), PALLETS_ZIP (test this release zip instead of the
# working folder). Never uses ~/.factorio as write-data.
#
# Release zip:  git archive --prefix=modern-pallets_<version>/ -o modern-pallets_<version>.zip HEAD

set -uo pipefail

FACTORIO=${FACTORIO:-$HOME/.local/share/Steam/steamapps/common/Factorio/bin/x64/factorio}
TESTS=$(cd "$(dirname "$0")" && pwd)
MOD_DIR=$(dirname "$TESTS")
USER_MODS=$HOME/.factorio/mods
WORK=${PALLETS_TEST_WORK:-${XDG_CACHE_HOME:-$HOME/.cache}/pallets-tests}
TICKS=2800

update=0
setups=()
for arg in "$@"; do
  case $arg in
    --update) update=1 ;;
    vanilla|py) setups+=("$arg") ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done
[ ${#setups[@]} -eq 0 ] && setups=(vanilla py)

# mod-list.json for a setup, with modern-pallets on and pallets-test on/off.
write_mod_list() {
  local setup=$1 test_enabled=$2 out=$3
  python3 - "$setup" "$test_enabled" "$USER_MODS/mod-list.json" "$out" <<'EOF'
import json, sys
setup, test_enabled, user_list, out = sys.argv[1:]
if setup == "py":
    mods = [m for m in json.load(open(user_list))["mods"] if m["name"] not in ("pallets", "modern-pallets", "pallets-test")]
else:
    mods = [{"name": "base", "enabled": True}] + [
        {"name": n, "enabled": False} for n in ("elevated-rails", "quality", "recycler", "space-age")]
mods += [{"name": "modern-pallets", "enabled": True}, {"name": "pallets-test", "enabled": test_enabled == "1"}]
json.dump({"mods": mods}, open(out, "w"), indent=1)
EOF
}

prepare() {
  local setup=$1 dir=$WORK/$1
  rm -rf "$dir/mods" "$dir/data"
  mkdir -p "$dir/mods" "$dir/data"
  cat > "$dir/config.ini" <<EOF
[path]
read-data=__PATH__executable__/../../data
write-data=$dir/data
EOF
  if [ -n "${PALLETS_ZIP:-}" ]; then
    ln -s "$(realpath "$PALLETS_ZIP")" "$dir/mods/"
  else
    ln -s "$MOD_DIR" "$dir/mods/modern-pallets"
  fi
  ln -s "$TESTS/pallets-test" "$dir/mods/pallets-test"
  if [ "$setup" = py ]; then
    for z in "$USER_MODS"/*.zip; do ln -s "$z" "$dir/mods/"; done
  fi
}

failed=0
for setup in "${setups[@]}"; do
  dir=$WORK/$setup
  echo "=== $setup"
  prepare "$setup"

  write_mod_list "$setup" 0 "$dir/mods/mod-list.json"
  if ! "$FACTORIO" -c "$dir/config.ini" --mod-directory "$dir/mods" --create "$dir/save.zip" > "$dir/create.log" 2>&1; then
    echo "map creation failed, see $dir/create.log"; tail -20 "$dir/create.log"; failed=1; continue
  fi

  write_mod_list "$setup" 1 "$dir/mods/mod-list.json"
  "$FACTORIO" -c "$dir/config.ini" --mod-directory "$dir/mods" \
    --benchmark "$dir/save.zip" --benchmark-ticks $TICKS --benchmark-runs 1 > "$dir/bench.log" 2>&1
  log=$dir/data/factorio-current.log

  grep -o '\[pallets\] .*' "$log" | sort -u
  grep -o '\[PT\] .*' "$log" > "$dir/results.txt"
  grep -E 'FAIL|DONE' "$dir/results.txt"
  echo "$(grep -c PASS "$dir/results.txt") PASS"
  if grep -q FAIL "$dir/results.txt" || ! grep -q DONE "$dir/results.txt"; then
    failed=1
    grep -q DONE "$dir/results.txt" || { echo "no DONE line; tail of $log:"; tail -20 "$log"; }
  fi

  grep -o '\[FP\] .*' "$log" | LC_ALL=C sort > "$dir/fingerprint.txt"
  echo "fingerprint: $(wc -l < "$dir/fingerprint.txt") lines"
  ref=$TESTS/reference/$setup.txt
  if [ $update = 1 ]; then
    mkdir -p "$TESTS/reference"
    cp "$dir/fingerprint.txt" "$ref"
    echo "reference updated: $ref"
  elif [ -f "$ref" ]; then
    if diff -u "$ref" "$dir/fingerprint.txt" > "$dir/fingerprint.diff"; then
      echo "fingerprint: identical to reference"
    else
      failed=1
      echo "fingerprint: DIFFERS ($(grep -c '^[-+][^-+]' "$dir/fingerprint.diff") lines), full diff: $dir/fingerprint.diff"
      head -40 "$dir/fingerprint.diff"
    fi
  else
    echo "fingerprint: no reference yet (run with --update)"
  fi
done

exit $failed
