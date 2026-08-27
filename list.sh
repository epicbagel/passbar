#!/bin/bash
# Print every entry in the password store, one per line, as pass names
# ("github.com/work" rather than "github.com/work.gpg").
#
# Listing never decrypts anything, so this stays a plain directory walk: no
# gpg-agent round trip, no YubiKey touch, nothing sensitive in the output.

set -uo pipefail

store=${PASSWORD_STORE_DIR:-$HOME/.password-store}
[[ -d $store ]] || exit 0

find "$store" -type f -name '*.gpg' -printf '%P\n' 2>/dev/null | sed 's/\.gpg$//' | sort
