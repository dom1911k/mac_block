#!/bin/bash
cd "$(dirname "$0")" || exit 1
# macOS asked once whether this may be opened. The other files of this download don't have to ask again.
xattr -dr com.apple.quarantine . 2>/dev/null
exec bash files/setup.sh practice
