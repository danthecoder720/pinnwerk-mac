#!/bin/zsh
# Snapshots of every page in light and dark, with seed data, on a fresh test store.
# Usage: tools/snap.sh            all pages
#        APP_SNAPSHOT_PAGES=board-karten,board-leer tools/snap.sh
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
set -u
app=~/Applications/Pinnwerk.app/Contents/MacOS/Pinnwerk
store=/tmp/Pinnwerk-test.store
shots=/tmp/Pinnwerk-shots
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/com.danielhengst.pinnwerk.savedState
# Seed data only fills an empty store, so start from nothing.
rm -f $store $store-shm $store-wal; rm -rf $store-Images $store-Audio $store-Sicherungen
rm -rf $shots
APP_STORE=$store APP_SEED=1 APP_SNAPSHOT=$shots $app "$@" &
pid=$!
# macOS lässt eine App aus dem Hintergrund nicht immer nach vorne (z. B. mit Stage Manager).
# Ein Fenster in der Stage-Manager-Leiste wird nur als kleines Vorschaubild fotografiert.
for i in 1 2 3 4 5 6; do
  sleep 1
  osascript -e 'tell application id "com.danielhengst.pinnwerk" to activate' 2>/dev/null
done &
wait $pid
