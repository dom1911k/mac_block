#!/bin/bash
# Copies the shared numbers, examples and test cases from a checkout of the private repository, and puts the
# numbers into the program. Then run the tests.
#
#   scripts/contract.sh ../kekkai
set -euo pipefail
FROM="$(cd "${1:?where is kekkai?}" && pwd)/contract"
cd "$(dirname "$0")/.."
[ -f "$FROM/rules.json" ] || { echo "$FROM/rules.json isn't there"; exit 1; }
rm -rf contract
cp -R "$FROM" contract
{
  echo '// Copied from contract/rules.json, so the numbers are part of the program. A test checks that both are the same.'
  echo 'let contractRulesJSON = #"""'
  cat contract/rules.json
  echo '"""#'
} > Sources/KekkaiRules/ContractRules.swift
git status --short contract Sources/KekkaiRules
