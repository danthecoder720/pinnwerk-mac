#!/bin/zsh
# S-014: Messlauf mit 500 Karten auf einer frischen Testdatenbank in /tmp.
# Schreibt die Messwerte in die Ausgabe und Bildschirmfotos nach /tmp/Pinnwerk-shots/board-500-*.png.
set -u
app=~/Applications/Pinnwerk.app/Contents/MacOS/Pinnwerk
rm -rf ~/Library/Saved\ Application\ State/com.danielhengst.pinnwerk.savedState
store=/tmp/Pinnwerk-bench.store
rm -f $store $store-shm $store-wal; rm -rf $store-Images $store-Audio $store-Sicherungen
APP_STORE=$store APP_SNAPSHOT=/tmp/Pinnwerk-shots $app --bench
