#!/bin/bash
# What the files in the download do: practice, test, install and remove.
# The part with "root-" in front runs after the password.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PKG="$HERE/package"
ID=com.intentmode
BASE="/Library/Application Support/IntentMode"
ME=/Users/Shared/intentoff
MARK="/Library/Preferences/$ID.recovery"
DAEMON="/Library/LaunchDaemons/$ID.daemon.plist"
AGENT="/Library/LaunchAgents/$ID.screen.plist"

leave() { echo; [ -t 0 ] && read -r -p "  Press Enter, then you can close this window. " _; exit "$1"; }
problem() { echo; echo "  ✗ $1"; leave 1; }
practised() { [ "$(cat "$MARK" 2>/dev/null)" = "recovered booted" ]; }
title() { clear 2>/dev/null; echo; echo "  $1"; echo "  ────────────────────────────────────────"; echo; }
as_root() {
  echo "  The Mac asks for your password now. You see nothing while you type. That's normal."
  echo
  sudo bash "$HERE/setup.sh" "$@"
}
check_mac() {
  [ "$(uname -m)" = arm64 ] || problem "This needs a Mac with an Apple chip (M1 or newer)."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || problem "This needs macOS 14 or newer."
  "$PKG/bin/intentmode" verify "$PKG" --key "$PKG/Resources/update_pubkey.b64" >/dev/null 2>&1 \
    || problem "The download is damaged. Download it again."
}

steps() {
  cat <<'TXT'
  Now try the way out. Take a photo of this window first.

   1. Shut the Mac down: Apple menu, Shut Down.
   2. Press the power button and HOLD it until you see "Loading startup options".
   3. Click Options, then Continue. Choose your account and type your password.
   4. In the menu bar at the top: Utilities, then Terminal.
   5. Type this line and press Enter:

        sh /Volumes/*/Users/Shared/intentoff

      It has to say DONE.
   6. Apple menu, Restart.
   7. Wait a minute, check that a website opens, and open "1 Practice the way out" again.

  Is the keyboard wrong? The layout is at the top right of the menu bar.
  Does it say "No such file"? Close Terminal, open Disk Utility, click "Data" on the left,
  then Mount. After that try the line again.
TXT
}

case "${1:-}" in
# ------------------------------------------------------------------ practice
practice)
  title "Practice the way out"
  check_mac
  case "$(cat "$MARK" 2>/dev/null)" in
    "recovered booted")
      echo "  ✓ It worked. The way out in Recovery Mode is practised, and everything was tidied up."
      echo "    You can go on with \"2 Try for 20 minutes\"."
      leave 0 ;;
    recovered)
      problem "Recovery Mode worked, but tidying up after the restart didn't. Restart the Mac once more and open this file again. If it still says this, stop here." ;;
    practice)
      echo "  The practice has begun, but the line in Recovery Mode hasn't run yet."
      echo
      steps
      leave 0 ;;
  esac
  if [ -f "$BASE/uninstall.sh" ]; then
    echo "  An old version of Intent Mode is on this Mac. It's removed first."
    echo
  elif [ -e "$DAEMON" ] || [ -e "$BASE" ]; then
    problem "Intent Mode is on this Mac already. Open \"Remove everything\" first."
  fi
  echo "  This puts something harmless where Intent Mode would be. It does nothing."
  echo "  You then remove it in Recovery Mode, so you know that it works before you ever need it."
  echo
  as_root root-practice || problem "That didn't work. Nothing was changed."
  echo
  steps
  leave 0 ;;

root-practice)
  [ -f "$BASE/uninstall.sh" ] && bash "$BASE/uninstall.sh" --yes >/dev/null 2>&1
  trap 'sh "$PKG/Resources/intentoff" --now >/dev/null 2>&1; exit 1' ERR
  mkdir -p "$BASE"
  # The internet settings as they are now. Putting them back changes nothing, but shows that it works.
  networksetup -listallnetworkservices | tail -n +2 | sed 's/^\*//' | while read -r service; do
    servers="$(networksetup -getdnsservers "$service" | grep -E '^[0-9a-fA-F:.]+$' | tr '\n' ' ' || true)"
    printf '%s\t%s\n' "$service" "${servers:-Empty}"
  done > "$BASE/dns-backup.txt"
  cat > "$DAEMON" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>$ID.daemon</string><key>Program</key><string>/usr/bin/true</string></dict></plist>
EOF
  chown root:wheel "$DAEMON"; chmod 644 "$DAEMON"
  rm -f "$ME"; install -m 755 -o root -g wheel "$PKG/Resources/intentoff" "$ME"
  # Last, so it's only there when everything else is.
  echo practice > "$MARK"
  chmod 644 "$MARK"
  ;;

# ------------------------------------------------------------------ test and install
test|install)
  if [ "$1" = test ]; then title "Try Intent Mode for 20 minutes"; else title "Install Intent Mode"; fi
  check_mac
  practised || problem "First practise the way out: open \"1 Practice the way out\"."
  cat <<'TXT'
  Your screen is replaced by "What are you here for?". One tap opens a door.
  "I need this now" opens the web at once, always.

  Programs that aren't on your lists are closed. SAVE YOUR WORK FIRST.

TXT
  if [ "$1" = test ]; then
    echo "  After 20 minutes everything is removed by itself. Also when you restart the Mac,"
    echo "  or when you click \"Stop the test\" in the yellow bar."
  else
    echo "  This stays. To remove it: My page, Remove Intent Mode."
  fi
  echo
  read -r -p "  Press Enter to start, or close this window to stop here. " _
  echo
  as_root "root-$1" || problem "That didn't work. Everything was removed again."
  leave 0 ;;

root-test|root-install)
  practised || { echo "  First practise the way out."; exit 1; }
  if [ -f "$DAEMON" ] && [ ! -f "$BASE/config.json" ]; then
    echo "  Intent Mode is installed already. It updates itself. To install it again, remove it on My page first."
    exit 1
  fi
  # The version before 0.5 brings its own remover. Then whatever is left of a test.
  [ -f "$BASE/uninstall.sh" ] && bash "$BASE/uninstall.sh" --yes >/dev/null 2>&1
  sh "$PKG/Resources/intentoff" --now >/dev/null 2>&1

  give_up() { echo "  $1"; sh "$PKG/Resources/intentoff" --now >/dev/null 2>&1; exit 1; }
  "$PKG/bin/intentmoded" --self-test >/tmp/intentmode-self-test.txt 2>&1 || give_up "$(tail -3 /tmp/intentmode-self-test.txt)"
  VER="$(tr -d ' \n' < "$PKG/VERSION")"
  mkdir -p "$BASE/versions" "$BASE/launchd"
  ditto "$PKG" "$BASE/versions/$VER" || give_up "The files couldn't be copied."
  xattr -cr "$BASE/versions/$VER"
  ln -sfn "versions/$VER" "$BASE/current"
  cp "$PKG/bin/intentguard" "$BASE/intentguard"
  cp "$PKG/Resources/update_pubkey.b64" "$BASE/update_pubkey.b64"
  cp "$PKG/Resources/launchd/"*.plist "$BASE/launchd/"
  echo "{ \"current\": \"$VER\", \"knownGood\": [\"$VER\"] }" > "$BASE/update-state.json"
  chown -R root:wheel "$BASE"; chmod -R go-w "$BASE"; chmod 755 "$BASE" "$BASE/intentguard"
  rm -f "$ME"; install -m 755 -o root -g wheel "$PKG/Resources/intentoff" "$ME"
  mkdir -p /usr/local/bin; ln -sfn "$BASE/current/bin/intentmode" /usr/local/bin/intentmode

  if [ "$1" = root-test ]; then
    START_DAEMON="$BASE/launchd/$ID.daemon.plist"; START_SCREEN="$BASE/launchd/$ID.screen.plist"
    MINUTES="${2:-20}"
    echo "{ \"endsAt\": $(($(date +%s) + MINUTES * 60)) }" > "$BASE/test-mode.json"
    # Nothing starts again after a restart, except this one job that removes everything.
    CLEANUP="/Library/LaunchDaemons/$ID.cleanup.plist"
    cat > "$CLEANUP" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$ID.cleanup</string><key>RunAtLoad</key><true/>
<key>ProgramArguments</key><array><string>/bin/sh</string><string>$ME</string><string>--boot</string></array>
</dict></plist>
EOF
    chown root:wheel "$CLEANUP"; chmod 644 "$CLEANUP"
    # A second clock, in case Intent Mode itself has a fault.
    nohup /bin/sh -c "sleep $((MINUTES * 60 + 30)); [ -f '$BASE/test-mode.json' ] && exec /bin/sh $ME --now --quiet" >/dev/null 2>&1 </dev/null &
    echo $! > "$BASE/test-timer.pid"
  else
    install -m 644 -o root -g wheel "$BASE/launchd/$ID.daemon.plist" "$DAEMON"
    install -m 644 -o root -g wheel "$BASE/launchd/$ID.screen.plist" "$AGENT"
    START_DAEMON="$DAEMON"; START_SCREEN="$AGENT"
  fi

  launchctl enable "system/$ID.daemon"
  launchctl bootstrap system "$START_DAEMON"
  n=0
  until "$BASE/current/bin/intentmode" status >/dev/null 2>&1; do
    sleep 1; n=$((n + 1))
    [ $n -lt 30 ] || give_up "Intent Mode didn't start."
  done
  WHO="$(stat -f %u /dev/console)"
  if [ "$WHO" != 0 ]; then
    launchctl enable "gui/$WHO/$ID.screen"
    launchctl bootstrap "gui/$WHO" "$START_SCREEN"
  fi
  echo "  ✓ Intent Mode $VER is running."
  if profiles list -all 2>/dev/null | grep -q com.intentmode.chrome; then
    echo "    The old Chrome profile isn't needed any more. Remove it during Maintenance:"
    echo "    System Settings, General, Device Management, \"Intent Mode – Chrome policies\"."
  fi
  ;;

# ------------------------------------------------------------------ remove
remove)
  title "Remove Intent Mode"
  as_root root-remove || problem "That didn't work. While lock-down is on, use My page or Recovery Mode."
  echo
  echo "  ✓ Intent Mode is removed. The Mac is normal again."
  leave 0 ;;
root-remove) sh "$PKG/Resources/intentoff" --now ;;
*) echo "Open one of the numbered files instead."; exit 1 ;;
esac
