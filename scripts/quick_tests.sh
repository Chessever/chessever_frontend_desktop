#!/usr/bin/env bash
# The check to run before a push: the tests your change affects and a fixed core
# set, compiled together, usually in under a minute.
#
#   scripts/quick_tests.sh                    against origin/main
#   scripts/quick_tests.sh --list             show what it would run
#   scripts/quick_tests.sh test/a_test.dart   just these files, combined
#
# GitHub runs the whole suite after the merge (scripts/ci_tests.sh runs it for a
# branch).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[[ -f .dart_tool/package_config.json ]] || flutter pub get
exec python3 scripts/ci/quick_tests.py "$@"
