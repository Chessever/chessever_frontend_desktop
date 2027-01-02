#!/usr/bin/env bash
# The whole test suite: the web Worker's tests and the Dart tests. Run it before
# a push; GitHub runs the same script after a merge to main.
#
#   scripts/quick_tests.sh                    everything
#   scripts/quick_tests.sh test/a_test.dart   just these Dart files
#
# Flutter compiles every test file on its own, about 2.5 s each. So the files are
# imported into two generated entry points and compiled once. Files that start
# Flutter's test binding, Supabase or the app database stay apart from the plain
# ones, because those live as long as the process.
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
entry plain $(grep -LE "$shared" $all)
failed=0
if ! flutter test --no-pub --concurrency=2 --reporter=failures-only "$folder"/*_test.dart > "$log" 2>&1; then
  failed=1
  grep -F -A 15 ' [E]' "$log" || tail -n 40 "$log"
fi
if ! wait "$worker"; then
  failed=1
  cat "$log.node"
fi
((failed)) && { echo "FAIL (full output: $log)"; exit 1; }
tail -n 1 "$log"
echo "PASS in $SECONDS s"
