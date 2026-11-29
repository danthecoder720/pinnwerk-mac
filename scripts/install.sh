#!/bin/zsh
# Baut die Release-Version und installiert sie nach ~/Applications/Pinnwerk.app (S-030).
# Läuft nur auf diesem Mac: lokal signiert, ohne Apple-Entwicklerkonto und ohne Notarisierung.
# Eine selbst gebaute App bekommt keine Quarantäne-Markierung, darum warnt Gatekeeper nicht.
# Deine Daten bleiben, wo sie sind (~/Library/Application Support/Pinnwerk).
set -euo pipefail
cd "$(dirname "$0")/.."
was_running=0
if pgrep -xq Pinnwerk; then
  was_running=1
  echo "Pinnwerk wird beendet (alles ist gespeichert) …"
  osascript -e 'tell application id "com.danielhengst.pinnwerk" to quit' || true
  for _ in {1..50}; do pgrep -xq Pinnwerk || break; sleep 0.1; done
fi
./build.sh
app=~/Applications/Pinnwerk.app
if xattr -p com.apple.quarantine "$app" >/dev/null 2>&1; then
  echo "Hinweis: $app trägt eine Quarantäne-Markierung."
fi
touch "$app"   # damit Finder und Dock das neue Icon zeigen
echo "Installiert: $app"
[[ $was_running == 1 ]] && open "$app"
exit 0
