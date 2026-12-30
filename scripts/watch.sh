#!/bin/bash
# Runs the app, then rebuilds and relaunches it on every change. Ctrl-C stops watching.
cd "$(dirname "$0")/.."

snapshot() { find Sources Resources Package.swift -type f -exec stat -f '%m %N' {} + | sort | shasum; }

last=
while true; do
  now=$(snapshot)
  if [ "$now" != "$last" ]; then
    last=$now
    make run || echo "Build failed: waiting for the next change."
    echo "Watching for changes…"
  fi
  sleep 1
done
