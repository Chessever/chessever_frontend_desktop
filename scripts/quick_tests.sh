#!/usr/bin/env bash
# The whole test suite: the web Worker's tests and the Dart tests. Run it before
# a push; GitHub runs the same script after a merge to main.
#
#   scripts/quick_tests.sh                    everything
#   scripts/quick_tests.sh test/a_test.dart   just these Dart files
#
# Flutter compiles every test file on its own, and half of them import the whole
# app. So the files are imported into three generated entry points: the app is
# compiled once, and three processes run the tests. Files that start Flutter's
# test binding, Supabase or the app database stay apart from the plain ones,
# because those live as long as the process.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[[ -f .dart_tool/package_config.json ]] || flutter pub get

if (($#)); then
  exec flutter test --no-pub "$@"
fi

log=.dart_tool/quick_tests.txt
node --test --test-reporter=dot $(git ls-files 'test/*_test.mjs' 'web_worker/*.test.mjs') > "$log.node" 2>&1 &
worker=$!

folder=test/.bundles
rm -rf "$folder"
mkdir -p "$folder"
entry() { # name, files
  local out="$folder/$1_test.dart" file n=0
  shift
  {
    echo "import 'package:flutter_test/flutter_test.dart';"
    for file; do echo "import '../${file#test/}' as t$((n++));"; done
    echo 'void main() {'
    n=0
    for file; do echo "  group('$file', t$((n++)).main);"; done
    echo '}'
  } > "$out"
}
shared='ensureInitialized\(|Supabase\.initialize\(|AppDatabase\.'
all="$(git ls-files -co --exclude-standard 'test/*_test.dart' | while read -r f; do [[ ! -f "$f" ]] || echo "$f"; done)"
entry app $(grep -lE "$shared" $all)
# Largest first and dealt in turn, which makes two halves of similar length.
plain="$(ls -S $(grep -LE "$shared" $all))"
entry plain_1 $(awk 'NR % 2' <<< "$plain")
entry plain_2 $(awk 'NR % 2 == 0' <<< "$plain")
failed=0
if ! flutter test --no-pub --no-test-assets --concurrency=3 --reporter=failures-only "$folder"/*_test.dart > "$log" 2>&1; then
  failed=1
  grep -F -A 15 ' [E]' "$log" || tail -n 40 "$log"
fi
if ! wait "$worker"; then
  failed=1
  cat "$log.node"
fi
((failed)) && { echo "FAIL (full output: $log)"; exit 1; }
tail -n 1 "$log"
echo "PASS in $SECONDS s$(grep -qs 'shared Mac queue' "$log" && echo ', after waiting for another test run on this Mac')"
