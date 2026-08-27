#!/bin/bash
# Copy one entry's password to the clipboard.
#
# `pass show -c` pipes the decrypted line straight into wl-copy and clears the
# selection after PASSWORD_STORE_CLIP_TIME (45s default), so the password never
# passes through the shell process that invoked this script.
#
# The redirections matter: wl-copy forks into the background and inherits
# whatever stdio it was given, so handing it our pipes would keep them open for
# the full clip timeout and hang a StdioCollector waiting on EOF. stdout goes to
# /dev/null and stderr to a regular file; only this script writes to the caller.

set -uo pipefail

entry=${1:-}
[[ -n $entry ]] || { echo "No entry given" >&2; exit 2; }

err=$(mktemp) || { echo "Could not create a temp file" >&2; exit 1; }
trap 'rm -f "$err"' EXIT

pass show -c -- "$entry" >/dev/null 2>"$err"
code=$?

cat "$err" >&2
exit $code
