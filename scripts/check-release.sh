#!/bin/bash
# A release must not contain anything that is only for GitHub's tests.
set -eu
cd "$(dirname "$0")/.."
OUT="build/IntentMode-$(tr -d ' \n' < VERSION)"
for f in "$OUT"/bin/* "$OUT/IntentScreen.app/Contents/MacOS/IntentScreen"; do
  for word in intentmode-ci-build.example --pictures githubapp.com; do
    if grep -qa -- "$word" "$f"; then echo "$f contains \"$word\", which is only for tests"; exit 1; fi
  done
done
echo "Nothing from the tests is in this build"
