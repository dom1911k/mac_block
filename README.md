# Intent Mode

The Mac is closed by default and opens through a door. A full-screen page asks "What are you here for?". One tap opens
a door with its own sites and programs for a fixed time, and one tap goes on. Everything else is closed meanwhile.

- **Doors:** Claude and coding, Mail with Docs and Sheets, Japanese, Get a book (hidden until it has sites), Reselling
  on Sundays, Chess, Maintenance.
- **Something else:** three words, a wait that grows during the day, then the open web without the aimless list.
- **I need this now:** the same at once. Always, also right after a restart.
- **Exception:** one aimless site for 5 minutes, with a reason and a wait.
- **My page:** own sites, programs, Chrome extensions and a document. Nothing of it is in this repository.
- **A category filter** is on behind every door.

It needs macOS 14 and an Apple chip. **To install it, read `Guide.html` in the download of the
[latest release](../../releases/latest).**

## Ways out

| Way | What it does |
|---|---|
| *Emergency off* on the screen | With an administrator's password. The Mac is normal until 04:00 |
| *Remove Intent Mode* on My page | For good. At once, or after 24 hours with lock-down |
| Recovery Mode | `sh /Volumes/*/Users/Shared/intentoff` in Terminal. Always works |

The installer refuses to start until the line for Recovery Mode was tried out with a harmless stand-in.

## How it works

```
IntentScreen (the user)  ── asks ──▶  intentmoded (root)
  full screen, small timer            decides, keeps the time, writes the history
intentmode (command line) ─ asks ─▶    ├─ name server on 127.0.0.1: answers only for open sites
                                       ├─ firewall (pf): only addresses that were looked up there
launchd ─▶ intentguard (root)          ├─ closes programs that aren't allowed now
             starts intentmoded,       ├─ keeps the name settings, Chrome's settings and the firewall in place
             goes back a version       └─ fetches signed updates
             if an update fails
```

If the daemon stops, everything stays closed until it's back, which takes a few seconds. An update never replaces
`intentguard`, so whatever an update breaks, the way back to the old version still works.

| Folder | What |
|---|---|
| `contract/` | Numbers, file format and test cases, shared with the versions for phone and PC. Copied with `scripts/contract.sh` |
| `Sources/KekkaiRules` | The shared rules. No Mac code |
| `Sources/IntentCore` | What this Mac decides: doors, waits, My page, lock-down, ways out. No Mac code either, so it's tested everywhere |
| `Sources/intentmoded`, `intentguard`, `intentmode`, `IntentScreen` | The daemon, its starter, the command line, the screen |
| `Resources/intentoff` | The one way out, for Recovery Mode and for removing it |
| `Download/`, `scripts/setup.sh` | What's in the download |

On the Mac everything is in `/Library/Application Support/IntentMode`: `state.json`, `history.jsonl`, the logs and
the installed versions. After removing it, the logs are in `/Library/Logs/IntentMode`.

## Never recorded

Full addresses, search terms, page titles, and the content of anything. What was typed into "Something else" or
*Exception* stays on the Mac.

## Working on it

`swift test` runs the rules on macOS and Linux. Every push is built and tested on GitHub's Macs, which install it for
real and try every door and every way out (`scripts/functional-test.sh`). Don't run that one on your own Mac.

**Releases** come only from `main`, and only the owner starts them: *Actions*, *Release*, *Run workflow*. The version is
in the file `VERSION`. Releases are signed with a key made from the secret `INTENTMODE_SIGNING_PASSWORD`. A Mac takes
updates only with the key of the version that was installed first.

**This repository is public.** No personal lists, links, names or reasons, also not in tests.

The category filter uses the lists of [OISD](https://oisd.nl) and [HaGeZi](https://github.com/hagezi/dns-blocklists).
