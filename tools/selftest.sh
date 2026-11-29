#!/bin/zsh
# Selbsttest der App auf frischen Testdatenbanken in /tmp. Exit-Code 0, wenn alles bestanden ist.
#  1. Hauptlauf (Boards, Fläche, Textkarten)
#  2. Neustart-Test (S-013): Text tippen und sofort beenden, dann neu starten und prüfen.
set -u
app=~/Applications/Pinnwerk.app/Contents/MacOS/Pinnwerk
rm -rf ~/Library/Saved\ Application\ State/com.danielhengst.pinnwerk.savedState
store=/tmp/Pinnwerk-self.store
rm -f $store $store-shm $store-wal; rm -rf $store-Images $store-Audio $store-Sicherungen
APP_STORE=$store $app --selftest || exit 1
store=/tmp/Pinnwerk-persist.store
rm -f $store $store-shm $store-wal; rm -rf $store-Images $store-Audio $store-Sicherungen
APP_STORE=$store $app --selftest-persist-write || exit 1
APP_STORE=$store $app --selftest-persist-read || exit 1
echo "SELFTEST ALLE LÄUFE BESTANDEN"
