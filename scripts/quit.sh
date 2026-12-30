#!/bin/bash
# Quits a running Verba politely, so a recording in progress is saved.
pgrep -x Verba >/dev/null || exit 0
osascript -e 'quit app id "com.verba.app"'
for _ in {1..50}; do
  pgrep -x Verba >/dev/null || exit 0
  sleep 0.1
done
echo "Verba did not quit; close it and try again." >&2
exit 1
