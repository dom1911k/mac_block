#!/bin/bash
# Checks the Recovery Mode half of intentoff on a made-up disk. Runs on any computer, as root or with sudo.
set -eu
cd "$(dirname "$0")/.."
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
for name in "Data" "Macintosh HD - Data"; do
  D="$T/Volumes/$name"
  mkdir -p "$D/Users/Shared" "$D/Library/LaunchDaemons" "$D/Library/LaunchAgents" "$D/Library/Managed Preferences" "$D/Library/Preferences" "$D/private/etc/sudoers.d"
  cp Resources/intentoff "$D/Users/Shared/"
  touch "$D/Library/LaunchDaemons/com.intentmode.daemon.plist" "$D/Library/LaunchDaemons/com.example.other.plist" \
        "$D/Library/LaunchAgents/com.intentmode.screen.plist" "$D/Library/Managed Preferences/com.google.Chrome.plist" \
        "$D/private/etc/sudoers.d/zz-intentmode-lockdown"
  # The line from the guide, only with another start of the path. Every sh that Recovery Mode could use.
  for sh in sh bash dash zsh; do
    command -v $sh >/dev/null || continue
    $sh "$T"/Volumes/*/Users/Shared/intentoff | grep "^DONE" >/dev/null
  done
  [ "$(cd "$D" && find . -type f | sort | tr '\n' ' ')" = "./Library/LaunchDaemons/com.example.other.plist ./Library/LaunchDaemons/com.intentmode.cleanup.plist ./Library/Preferences/com.intentmode.recovery ./Users/Shared/intentoff " ]
  [ "$(cat "$D/Library/Preferences/com.intentmode.recovery")" = recovered ]
  grep -q "<string>/Users/Shared/intentoff</string><string>--boot</string>" "$D/Library/LaunchDaemons/com.intentmode.cleanup.plist"
  rm -rf "$D"
done
# Started in macOS without --now it does nothing.
if sh Resources/intentoff >/dev/null; then exit 1; fi
echo "intentoff: the Recovery Mode half works"
