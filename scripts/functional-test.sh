#!/bin/bash
# The real thing on one of GitHub's throwaway Macs, in three parts that run side by side:
#
#   ways-out   the practice, the 20-minute test, installing, what is closed when locked, removing
#   doors      every door, "Something else", "I need this now", programs
#   guarding   what happens when something breaks, lock-down, Emergency off, updates, Recovery Mode
#
# Needs a build made with --ci. Not for your own Mac.
set -u
PART="${1:?which part?}"
cd "$(dirname "$0")/.."
VER="$(tr -d ' \n' < VERSION)"
FILES="$PWD/build/Intent Mode"
SETUP="$FILES/files/setup.sh"
BASE="/Library/Application Support/IntentMode"
ART="$PWD/ci-artifacts"; mkdir -p "$ART"
PASS=0; FAIL=0; FAILED=""
# The name first, so a hanging check can be seen.
try()  { printf '  %s … ' "$1"; T0=$SECONDS; }
took() { [ $((SECONDS - T0)) -gt 5 ] && printf ' (%s s)' $((SECONDS - T0)); echo; }
good() { printf '✓'; took; PASS=$((PASS+1)); }
bad()  { printf '✗'; took; FAIL=$((FAIL+1)); FAILED="$FAILED
  ✗ $1"; }
# No check may take longer than 90 seconds.
limited() {
  "$@" >/dev/null 2>&1 </dev/null &
  local p=$!
  ( sleep 90; sudo pkill -P $p; sudo kill $p ) >/dev/null 2>&1 </dev/null &
  local w=$!
  wait $p; local r=$?
  { pkill -P $w; kill $w; wait $w; } 2>/dev/null
  return $r
}
yes()  { try "$1"; local n="$1"; shift; if limited "$@"; then good; else bad "$n"; fi; }
no()   { try "$1"; local n="$1"; shift; if limited "$@"; then bad "$n"; else good; fi; }
send() { intentmode send "$@"; }
# get <python expression about the status s>
get()  { intentmode status | python3 -c "import json,sys; s=json.load(sys.stdin)['status']; print($1)"; }
is()   { [ "$(get "$1")" = "$2" ]; }
name() { dig @127.0.0.1 +time=4 +tries=1 "$1" A; }
opens()   { name "$1" | grep -qE 'IN[[:space:]]+A[[:space:]]+[0-9]'; }
refused() { name "$1" | grep -q 'status: NXDOMAIN'; }
loads()   { curl -s -o /dev/null -m 10 "$1"; }
runs()    { pgrep -f "$1" >/dev/null; }
until_ok() { local n="$1"; shift; for _ in $(seq "$n"); do "$@" >/dev/null 2>&1 && return 0; sleep 1; done; return 1; }
shot() { screencapture -x "$ART/$1.png" 2>/dev/null || true; }
SVC="$(networksetup -listallnetworkservices | tail -n +2 | sed 's/^\*//' | head -1)"
dns() { networksetup -getdnsservers "$SVC"; }
DNS_BEFORE="$(dns)"
normal() {
  no  "the daemon is gone"           sudo launchctl print system/com.intentmode.daemon
  no  "the screen is gone"           runs IntentScreen.app/Contents/MacOS/IntentScreen
  no  "the firewall rules are gone"  bash -c "sudo pfctl -a com.apple/000.intentmode -s rules 2>/dev/null | grep -q block"
  yes "the name setting is as before" test "$(dns)" = "$DNS_BEFORE"
  no  "the folder is gone"           test -e "$BASE"
  no  "Chrome's settings are gone"   test -e "/Library/Managed Preferences/com.google.Chrome.plist"
  no  "the sudo rule is gone"        sudo test -e /etc/sudoers.d/zz-intentmode-lockdown
  no  "no job is left"               bash -c "ls /Library/LaunchDaemons /Library/LaunchAgents | grep -q com.intentmode"
  yes "the internet works"           until_ok 20 loads https://example.com
}

CLOCK=""
clock() { sudo date -u "$(date -u -v"$1" +%m%d%H%M%Y.%S)" >/dev/null; }
finish() {
  trap - EXIT TERM
  [ -n "$CLOCK" ] && clock -3H
  sudo sh "$PWD/Resources/intentoff" --now >/dev/null 2>&1 </dev/null
  cp /Library/Logs/IntentMode/* "$ART"/ 2>/dev/null
  for f in daemon guard screen remove; do [ -f "$ART/$f.log" ] && { echo "== $f.log"; tail -n 60 "$ART/$f.log"; }; done
  echo
  echo "RESULT of $PART: $PASS passed, $FAIL failed$FAILED"
  # With a number, because a bare "exit" in here would give back whatever came before.
  if [ "$FAIL" = 0 ] && [ "$PASS" -gt 0 ] && [ "${1:-}" != late ]; then exit 0; else exit 1; fi
}
trap finish EXIT
# If something hangs, stop early enough to still see where.
trap 'echo; echo "✗ TOOK TOO LONG"; shot too-long; ps -axo pid,etime,command | grep -iE "intentmode|setup.sh|dig|curl|open|swift" | grep -v grep | cut -c1-200; finish late' TERM
( sleep 720; kill -TERM $$; sudo pkill -P $$ ) >/dev/null 2>&1 </dev/null &

# What the first part tests: practised, installed.
start() {
  echo "recovered booted" | sudo tee /Library/Preferences/com.intentmode.recovery >/dev/null
  sudo bash "$SETUP" root-install </dev/null || { echo "  ✗ it didn't start"; FAIL=1; exit 1; }
  until_ok 15 bash -c "networksetup -getdnsservers '$SVC' | grep -q '^127.0.0.1$'"
}

# GitHub's Macs run at any hour. Around noon every door except Reselling is open.
OFFSET=$((12 - 10#$(date -u +%H)))
if [ $OFFSET -ge 0 ]; then ZONE="Etc/GMT-$OFFSET"; else ZONE="Etc/GMT+$((-OFFSET))"; fi
sudo ln -sf "/var/db/timezone/zoneinfo/$ZONE" /etc/localtime
echo "It's $(date) on this Mac"

case "$PART" in
ways-out)
echo "== Practice"
no  "the test refuses before the practice"      "$FILES/2 Try for 20 minutes.command"
no  "the installer refuses too"                 "$FILES/3 Install.command"
no  "…also without its first questions"         sudo bash "$SETUP" root-test 5
yes "the practice puts its stand-in there"      "$FILES/1 Practice the way out.command"
yes "opened again too early, it explains"       bash -c "'$FILES/1 Practice the way out.command' | grep -q \"hasn't run yet\""
yes "…a job that does nothing"                  plutil -lint /Library/LaunchDaemons/com.intentmode.daemon.plist
no  "the installer still refuses"               sudo bash "$SETUP" root-install
yes "the line for Recovery Mode"                bash -c "sudo sh /System/Volumes/Data/Users/Shared/intentoff | grep -q ^DONE"
no  "the installer still refuses"               sudo bash "$SETUP" root-install
sudo launchctl bootstrap system /Library/LaunchDaemons/com.intentmode.cleanup.plist   # what the restart would do
yes "the job after the restart tidies up"       until_ok 40 grep -q "recovered booted" /Library/Preferences/com.intentmode.recovery
yes "the practice file says that it worked"     bash -c "'$FILES/1 Practice the way out.command' | grep -q 'It worked'"
normal

echo "== The 20-minute test"
"$FILES/2 Try for 20 minutes.command" </dev/null || { echo "  ✗ it didn't start"; FAIL=1; exit 1; }
yes "the screen runs"                 until_ok 15 runs IntentScreen.app/Contents/MacOS/IntentScreen
yes "locked"                          is "s['state']" locked
yes "it says that it's a test"        is "1100 < s['testEndsIn'] <= 1200" True
no  "no lock-down during the test"    sudo intentmode send lockdown_on --user imtest
yes "names go through Intent Mode"    until_ok 15 bash -c "networksetup -getdnsservers '$SVC' | grep -q '^127.0.0.1$'"
yes "https://example.com is closed"   refused example.com
sleep 3; shot 1-locked
yes "Stop the test"                   send stop_test
until_ok 30 bash -c "! test -e '$BASE'"; sleep 2; normal

echo "== Install"
"$FILES/3 Install.command" </dev/null || { echo "  ✗ it didn't start"; FAIL=1; exit 1; }
yes "it starts with the Mac"          sudo launchctl print system/com.intentmode.daemon
yes "the screen runs"                 until_ok 15 runs IntentScreen.app/Contents/MacOS/IntentScreen
no  "installing twice is refused"     sudo bash "$SETUP" root-install
until_ok 15 bash -c "networksetup -getdnsservers '$SVC' | grep -q '^127.0.0.1$'"

echo "== Locked"
yes "the doors, without an empty Get a book" is "','.join(d['id'] for d in s['doors'] if d['id'] != 'reselling')" claude,mail,japanese,chess
for n in example.com reddit.com mail.google.com claude.ai chess.com ebay.de; do yes "$n is closed" refused $n; done
for n in time.apple.com sync.ankiweb.net gateway.icloud.com; do yes "$n is open" opens $n; done
no  "a fixed address doesn't work either"     loads https://1.1.1.1
no  "another name server doesn't either"      dig @8.8.8.8 +time=2 +tries=1 example.com A
yes "the call ports are open"                 bash -c "sudo pfctl -a com.apple/000.intentmode -s rules | grep -q 3478"
cat > /tmp/chrome.swift <<'S'
import Foundation
let id = "com.google.Chrome" as CFString
CFPreferencesAppSynchronize(id)
func forced(_ k: String) -> Bool { CFPreferencesAppValueIsForced(k as CFString, id) }
let list = CFPreferencesCopyAppValue("ExtensionInstallBlocklist" as CFString, id) as? [String]
exit(forced("DnsOverHttpsMode") && forced("IncognitoModeAvailability") && list == ["*"] ? 0 : 1)
S
yes "Chrome follows the settings"             swift /tmp/chrome.swift
no  "…which that check would notice"          bash -c "sed 's/com.google.Chrome/com.example.none/' /tmp/chrome.swift > /tmp/none.swift && swift /tmp/none.swift"

echo "== Removing it on My page"
no  "not without the password"         send uninstall
yes "with it, at once"                 sudo intentmode send uninstall
until_ok 40 bash -c "! test -e '$BASE'"; sleep 2; normal

echo "== Installing again, and removing it with the file"
yes "it installs again"                "$FILES/3 Install.command"
yes "nothing is left of before"        is "s['doors'][0]['detail']" "45 min · 3 h left today"
yes "Remove everything"                "$FILES/Remove everything.command"
sleep 1; normal
;;
doors)
start
echo "== Doors"
yes "Mail opens with one tap"          send open --door mail
yes "…mail.google.com"                 opens mail.google.com
yes "…docs.google.com loads"           loads https://docs.google.com
yes "…not claude.ai"                   refused claude.ai
yes "…the open web stays closed"       refused example.com
yes "it was recorded"                  bash -c "sudo grep -q '\"door\":\"mail\"' '$BASE/history.jsonl'"
sleep 2; shot 2-mail
# Drags the small timer like a hand would. "still": is it where it was left?
cat > /tmp/drag.swift <<'S'
import CoreGraphics
import Foundation
func timer() -> CGRect {
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let own = all.filter { ($0[kCGWindowOwnerName as String] as? String ?? "").hasPrefix("Intent") }
    return own.compactMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary) }.first { $0.width == 300 } ?? .zero
}
let file = "/tmp/timer.txt", a = timer()
if CommandLine.arguments.contains("still") {
    exit((try? String(contentsOfFile: file, encoding: .utf8)) == "\(a.maxX) \(a.minY)" ? 0 : 1)
}
func mouse(_ t: CGEventType, _ p: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(60_000)
}
let from = CGPoint(x: a.midX + 20, y: a.minY + 6)
mouse(.mouseMoved, from); mouse(.leftMouseDown, from)
for i in 1...20 { mouse(.leftMouseDragged, CGPoint(x: from.x - CGFloat(i * 15), y: from.y + CGFloat(i * 10))) }
mouse(.leftMouseUp, CGPoint(x: from.x - 300, y: from.y + 200))
sleep(3)
let b = timer()
try? "\(b.maxX) \(b.minY)".write(toFile: file, atomically: true, encoding: .utf8)
print(a, b)
exit(a.width == 300 && abs(b.minX - a.minX + 300) < 30 && abs(b.minY - a.minY - 200) < 30 ? 0 : 1)
S
swiftc -o /tmp/drag /tmp/drag.swift
yes "the timer can be dragged"         /tmp/drag
yes "the refused site is offered"      bash -c "intentmode send mypage | grep -q example.com"
yes "Claude opens, Mail closes"        send open --door claude
yes "…the timer is where it was left"  until_ok 5 /tmp/drag still
yes "…claude.ai"                       opens claude.ai
yes "…pypi.org loads"                  loads https://pypi.org
yes "…not mail.google.com"             refused mail.google.com
yes "Done"                             send end
no  "pypi.org is closed again"         loads https://pypi.org
yes "Chess opens"                      send open --door chess
yes "…chess.com"                       opens www.chess.com
yes "Done"                             send end
no  "Get a book is refused"            send open --door book

echo "== Something else"
no  "two words are refused"            send open --door something_else --text "two words"
yes "three are fine"                   send open --door something_else --text "opening hours museum"
yes "it waits"                         is "s['waiting']['readyIn'] <= 10 and s['state'] == 'locked'" True
yes "it opens by itself"               until_ok 15 is "s['state']" open
yes "example.com loads"                loads https://example.com
yes "www.wikipedia.org loads"          loads https://www.wikipedia.org
for n in www.reddit.com www.youtube.com netflix.com chess.com claude.ai ebay.de archive.ph dns.google mask.icloud.com www.pornhub.com mangafire.to; do yes "$n is closed" refused $n; done
first() { name "$1" | awk '/IN[[:space:]]+A/ {print $5}' | sort | head -1; }
yes "Google searches safely"           test "$(first www.google.com)" = "$(first forcesafesearch.google.com)"
sleep 1; shot 3-something-else
yes "Done"                             send end
yes "it asks how it went"              is "s['question']['kind']" answer
yes "an answer"                        send answer --text found
yes "the week knows it"                bash -c "intentmode send week | grep -q '\"found\" : 1'"

echo "== I need this now, and an exception"
yes "at once"                          send open --door urgent
yes "…open"                            is "s['open']['door']" urgent
yes "…example.com loads"               loads https://example.com
yes "…claude.ai too"                   opens claude.ai
yes "…reddit.com stays closed"         refused www.reddit.com
no  "a short reason is refused"        send open --door exception --place youtube.com --text short
yes "an exception for YouTube"         send open --door exception --place youtube.com --text "one video about the repair"
yes "…waits a minute"                  is "50 < s['waiting']['readyIn'] <= 60" True
yes "it can be taken back"             send cancel
yes "Done"                             send end

echo "== Programs"
# Otherwise macOS asks whether this download may be opened, and waits for a click.
sudo xattr -dr com.apple.quarantine "/Applications/Google Chrome.app" 2>/dev/null
limited open -a TextEdit; sleep 3
yes "TextEdit stays open"              runs TextEdit.app/Contents/MacOS/TextEdit
limited open -a "Google Chrome" --args --no-first-run; sleep 5
no  "Chrome is closed without a door"  runs "Google Chrome.app/Contents/MacOS/Google Chrome"
limited open -a "System Settings"; sleep 4
no  "System Settings is closed"        runs "System Settings.app/Contents/MacOS"
mkdir -p "$HOME/Applications"; cp -R /System/Applications/Calculator.app "$HOME/Applications/Unknown.app" 2>/dev/null
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.example.unknown" "$HOME/Applications/Unknown.app/Contents/Info.plist"
# A real program of its own, because a copy of Apple's isn't allowed to start.
printf 'import AppKit\nNSApplication.shared.setActivationPolicy(.regular)\nNSApplication.shared.run()\n' > /tmp/u.swift
swiftc -o "$HOME/Applications/Unknown.app/Contents/MacOS/Calculator" /tmp/u.swift && codesign --force --deep --sign - "$HOME/Applications/Unknown.app"
unknown() { "$HOME/Applications/Unknown.app/Contents/MacOS/Calculator" >/dev/null 2>&1 & sleep 3; }
unknown
no  "a program on no list is closed"   runs Unknown.app/Contents/MacOS
yes "…and offered"                     is "[a['id'] for a in s['closedApps'] if a['canOpen']]" "['com.example.unknown']"
yes "Open today"                       send mistake --id com.example.unknown
unknown
yes "…now it stays"                    runs Unknown.app/Contents/MacOS
pkill -f Unknown.app
yes "Maintenance"                      send open --door maintenance
limited open -a "System Settings"; sleep 4
yes "…opens System Settings"           runs "System Settings.app/Contents/MacOS"
yes "Done"                             send end
until_ok 10 bash -c "! pgrep -f 'System Settings.app/Contents/MacOS'"
no  "…and closes them again"           runs "System Settings.app/Contents/MacOS"
send open --door mail >/dev/null
limited open -a "Google Chrome" --args --no-first-run; sleep 5
yes "Chrome opens with a door"         until_ok 30 runs "Google Chrome.app/Contents/MacOS/Google Chrome"
sleep 5
yes "…and stays open"                  runs "Google Chrome.app/Contents/MacOS/Google Chrome"
sleep 3; shot 5-chrome
yes "Done"                             send end
yes "…and closes with it"              until_ok 10 bash -c "! pgrep -f 'Google Chrome.app/Contents/MacOS/Google Chrome'"
;;
guarding)
start
echo "== When something breaks"
send open --door mail >/dev/null
sudo pkill -9 -x intentmoded
yes "the daemon comes back"            until_ok 20 send status
yes "…with the same visit"             is "s['open']['door']" mail
yes "…and its sites"                   until_ok 10 opens mail.google.com
sudo pfctl -a com.apple/000.intentmode -F all 2>/dev/null
yes "the firewall rules come back"     until_ok 15 bash -c "sudo pfctl -a com.apple/000.intentmode -s rules 2>/dev/null | grep -q block"
sudo networksetup -setdnsservers "$SVC" 9.9.9.9
yes "the name setting comes back"      until_ok 15 bash -c "networksetup -getdnsservers '$SVC' | grep -q '^127.0.0.1$'"
sudo rm -f "/Library/Managed Preferences/com.google.Chrome.plist"
yes "Chrome's settings come back"      until_ok 20 test -f "/Library/Managed Preferences/com.google.Chrome.plist"
LEFT="$(get "s['open']['remaining']")"
clock +3H; CLOCK=moved; sleep 3
yes "a changed clock changes nothing"  is "0 < $LEFT - s['open']['remaining'] < 60" True
clock -3H; CLOCK=""
send end >/dev/null

echo "== Lock-down (for a made-up account, so this Mac keeps sudo)"
no  "not without the password"         send lockdown_on --user imtest
yes "on"                               sudo intentmode send lockdown_on --user imtest
yes "the sudo rule is valid"           bash -c "sudo grep -q '^imtest ' /etc/sudoers.d/zz-intentmode-lockdown && sudo visudo -c"
yes "a site for everywhere"            send site_add --text neverssl.com --place everywhere
yes "…isn't open yet"                  refused neverssl.com
no  "the aimless list can't be added"  send site_add --text reddit.com --place mail
no  "the category filter neither"      send site_add --text pornhub.com --place everywhere
sudo rm /etc/sudoers.d/zz-intentmode-lockdown
yes "the sudo rule comes back"         until_ok 15 sudo test -f /etc/sudoers.d/zz-intentmode-lockdown

echo "== Emergency off"
no  "not without the password"         send off
no  "not with a wrong one"             send off --user root
yes "off, also during lock-down"       sudo intentmode send off
yes "…everything is normal"            until_ok 20 loads https://example.com
yes "…the name setting too"            test "$(dns)" = "$DNS_BEFORE"
no  "…and the firewall"                bash -c "sudo pfctl -a com.apple/000.intentmode -s rules 2>/dev/null | grep -q block"
sleep 1; shot 4-off
sudo pkill -9 -x intentmoded; until_ok 20 send status
yes "it stays off after a restart"     is "s['state']" off
yes "on again"                         send on
yes "…locked"                          until_ok 20 refused example.com
yes "lock-down is still on"            is "s['lockdown']" True

echo "== Update"
yes "a changed package is refused"     bash -c "cd build && rm -rf t && mkdir t && tar -xzf IntentMode-9.9.9.tar.gz -C t && echo x >> t/IntentMode-9.9.9/VERSION && tar -C t -czf t.tar.gz IntentMode-9.9.9 && ! sudo intentmode send update_file --text \$PWD/t.tar.gz"
yes "the new version is accepted"      sudo intentmode send update_file --text "$PWD/build/IntentMode-9.9.9.tar.gz"
yes "Update available"                 is "s['updateVersion']" 9.9.9
yes "one click, also during lock-down" send update_install
yes "the new version runs"             until_ok 30 is "s['version']" 9.9.9
yes "lock-down is still on"            is "s['lockdown']" True
yes "it's trusted after a few seconds" until_ok 20 bash -c "sudo grep -q '9.9.9 is healthy' '$BASE/guard.log'"
# A version that doesn't start.
sudo mkdir -p "$BASE/versions/9.9.10/bin"
printf '#!/bin/sh\nexit 1\n' | sudo tee "$BASE/versions/9.9.10/bin/intentmoded" >/dev/null; sudo chmod 755 "$BASE/versions/9.9.10/bin/intentmoded"
echo '{"current":"9.9.10","pending":"9.9.10","previous":"9.9.9","knownGood":["'"$VER"'","9.9.9"]}' | sudo tee "$BASE/update-state.json" >/dev/null
sudo ln -sfn versions/9.9.10 "$BASE/current"; sudo pkill -9 -x intentmoded
yes "a broken version goes back by itself" until_ok 40 is "s['version']" 9.9.9

echo "== Removing"
no  "not without the password"         send uninstall
yes "during lock-down it waits"        sudo intentmode send uninstall
yes "…24 hours"                        is "s['uninstallIn'] > 86000" True
yes "it can be cancelled"              send uninstall_cancel
yes "Recovery Mode works at once"      bash -c "sudo sh /System/Volumes/Data/Users/Shared/intentoff | grep -q ^DONE"
sudo launchctl bootstrap system /Library/LaunchDaemons/com.intentmode.cleanup.plist
until_ok 40 bash -c "! test -e '$BASE'"; sleep 2; normal
;;
*) echo "there is no part $PART"; exit 1 ;;
esac
