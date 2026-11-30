#!/bin/zsh
# Installation depuis les sources : compile, copie dans /Applications et lance.
# Au premier lancement, l'app propose elle-même d'installer les hooks Claude Code.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
pkill -x Clawdping 2>/dev/null || true
# Ancien nom (Claude Tracker) : on le retire
pkill -x ClaudeTracker 2>/dev/null || true
rm -rf /Applications/ClaudeTracker.app ~/Applications/ClaudeTracker.app
rm -rf /Applications/Clawdping.app
cp -R build.noindex/Clawdping.app /Applications/
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Clawdping.app
# Si les hooks étaient déjà là (ancien ou nouveau nom), on met le hook à jour directement.
if grep -qE "clawdping-hook|cctrack-hook" ~/.claude/settings.json 2>/dev/null; then
  mkdir -p ~/.clawdping/bin
  cp build.noindex/Clawdping.app/Contents/MacOS/clawdping-hook ~/.clawdping/bin/clawdping-hook
  ~/.clawdping/bin/clawdping-hook --install
  rm -rf ~/.claude-tracker
fi
open /Applications/Clawdping.app
echo "Clawdping installé dans /Applications."
