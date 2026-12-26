# The shared contract

What all guards agree on: the numbers, the files they exchange, and test cases that every guard has to pass. Contract version 1.

This folder is copied into public repositories. It holds no real sites, apps, notes or dates. Examples use names like `video.example` and the year 2031.

| File | What it is |
|---|---|
| `rules.json` | Every number, which direction is looser, and the hard limit |
| `examples/` | One example of each device's file, spread over lines for reading and without its `check` |
| `cases/` | Test cases for the rules, the same for every language |

## Numbers: `rules.json`

`rules` has one entry per setting:

- `value`: the number of this version. Times are local and count from 04:00, so 01:00 is later than 23:00. In a list of waits, the first is for the first use, and the last one repeats.
- `looser`: which change makes the guard easier to pass: `more`, `less`, or `any`. For lists, `added` or `removed`.
- `shared`: the phone's `policy` may change it. A change to any other entry is ignored and logged.
- `limit`: the hard limit. A guard uses it when the policy goes further.

`side_doors` lists what opens by itself beside an open door, such as `planned:claude`.

`closed`, `door_places` and `tools` hold entries like `aimless:video.example`, `mail:post.example`, and app names. A site includes its subdomains. An app name has to match exactly.

`protocol` holds the fixed times of the exchange. They change only together with the contract version.

## The files

One file per device: `phone.json`, `mac.json`, `pc.json`. A device writes only its own. All times are UTC in whole seconds. Texts have at most 1000 characters, numbers go up to 1,000,000,000,000 (use 64 bits).

| Field | Meaning |
|---|---|
| `check` | Always first: `{"check":"xxxxxxxx",` and then the rest of the file. The 8 hex digits are the FNV-1a hash (32 bit) of the UTF-8 bytes of that rest. It shows changes made by hand and is not a secret |
| `app`, `contract`, `device` | Always `kekkai-sync`, the contract version, the device's name |
| `seq` | The number of this upload, see below |
| `written_at`, `guard_version` | For the Devices screen |
| `policy_seen` | The policy version this device has read |
| `seen` | The highest `seq` this device has seen from each of the others |
| `sessions` | Every door opened in the last 7 days |
| `plans` | Planned sessions written on this device |
| `notes`, `notes_done` | Notes written on this device, and notes of other devices that were ticked here |
| `missing` | Other devices' files that should be in Drive but aren't: `device`, the `seq` it should have at least, and the `day` that was first noticed |
| `lost_day` | On this day the device found its own history deleted. Its meters stay closed until the next day |
| `tz`, `day` | Only the phone: its time zone, and the current day with the moment it began |
| `sits` | Only the phone: when a sit was long enough, and whether it was an evening sit in time for the last start |
| `policy` | Only the phone: the rules the owner wants, also those that still wait |

A session:

| Field | Meaning |
|---|---|
| `id` | Unique, begins with the device's name |
| `day` | The guard day it began on. It never changes |
| `kind` | The door |
| `state` | `claimed`, `open`, `ended` or `cancelled` |
| `claimed_at`, `started_at`, `beat_at` | When it was claimed, when it opened, the last sign of life |
| `place`, `plan` | The chosen app or site, the plan it belongs to |
| `granted_s`, `used_s` | Seconds allowed and used |
| `answer` | `found`, `not_yet` or `drifted`, if it was answered |

## Reading and writing

1. A file whose `check` doesn't fit can't be read. Unknown fields and sessions of an unknown kind are left out. Anything else that is wrong makes the whole file unreadable, and the last good copy stays.
2. A copy with the same or a lower `seq` is ignored. A device that sees a lower one uploads its own file again, so that the other one finds its number in `seen`. A device that finds a higher number than its own there uploads again, above it.
3. Before an upload a device takes the highest of: its own last `seq`, the `seq` of its file in Drive, and every `seen` for it. The new `seq` is Google's time in seconds, or that number plus one, whichever is higher.
4. **After a fresh install a device uploads nothing before it has read its own file** (`restore`). Otherwise it would overwrite its history. The same goes for a device where sync has just been set up.
5. If its own file in Drive is missing or isn't the one it wrote, a device uploads it again.
6. After every reading, put the result of `missingFiles` into `missing` of the own file, and upload it when it has changed. `mayOpen` closes aimless time for entries of today only.
7. A device has only one upload running at a time.

## Before sync is set up

`sync` is false until the owner has signed in on this device. Until then a guard calls `restore` with `sync: false` once, when it first runs, and works with that file alone. It reads and uploads nothing, never calls `missingFiles`, and asks `mayOpen` with `online: false`.

A computer then gets no aimless time, but the normal waits. `mayOpen` finds out by itself whether sync was ever set up: the `seq` of the own file is 0 until the first upload and never goes back to 0. So **store the new `seq` before the upload starts, and keep the own file when the owner signs out.** Signed out or with an expired sign-in, a guard goes on with `online: false`, and the longer waits apply.

When sync is set up, it calls `restore` once more at the first contact, with everything it has noted so far as `local`.

## Starting an aimless or chess session

1. Read the other files, then ask `mayOpen`.
2. Upload a session with `state` `claimed`.
3. When that upload has finished, wait 5 seconds, read the others again, and ask `settleClaim`.
4. Upload it as `open`, or as `cancelled`.
5. While it is open: call `beat` and upload once a minute.

Locking the phone or closing the lid on the way cancels the start. Otherwise a device that slept would take its interrupted upload for a lost connection and skip the check.

If the connection fails on the way, the phone goes on with its last known copies. A computer refuses aimless time and goes on with chess.

## Two sessions at once

Opening a door ends the session that was open before, with one exception. When a place comes to the front that the open door doesn't allow, ask `sideDoor`. If it names a door, ask `mayOpen` for that one and open it without a tap. The first session goes on, both count their own time, and a place may stay if either of them allows it. The time of the second one runs only while its place is in front, as with every meter.

## Test cases: `cases/`

Each file is a list of groups: `function`, a `base`, and `cases` with `name`, `in` and `out`. The input is `base` with `in` on top (only the first level is replaced). Every function takes one object.

To keep them short, cases leave out what doesn't matter:

- `rules`, `active` and `wanted` list only what differs from `rules.json`.
- Files (in `known`, `drive`, `copy`, `incoming`, `local`) are filled up from `file` in `defaults.json`, the phone's also from `phone_file`. Sessions are filled up from `session`.
- An `out` that is an object lists only the fields that matter. `null` means that the field is empty or not there. Lists have to have the same length and order.

`cases/parse.json` is different: take the example of that `device`, replace the fields in `set`, put the right `check` in front, and test whether the file can be read.

The text length of a purpose or reason counts Unicode code points after trimming, not bytes or UTF-16 units.
