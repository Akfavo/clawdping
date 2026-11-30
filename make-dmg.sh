#!/bin/zsh
# Fabrique dist/Clawdping.dmg : fenêtre mise en page (fond avec flèche, app à gauche, Applications à droite).
# Si le Finder ne peut pas être piloté (autorisation refusée), le DMG reste valable avec la mise en page par défaut.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh

VOL="Clawdping"
# Dossier de travail neutre : la mise en page du Finder garde le chemin de l'image, il ne doit rien révéler.
WORK=/tmp/clawdping-dmg
STAGE=$WORK/stage
RW=$WORK/rw.dmg
OUT="dist/Clawdping.dmg"   # nom stable : lien « latest » de GitHub Releases

# Fond : régénéré s'il manque (swift dmg/background.swift dmg).
if [[ ! -f dmg/background.tiff ]]; then
  swift dmg/background.swift dmg
  tiffutil -cathidpicheck dmg/bg.png dmg/bg@2x.png -out dmg/background.tiff >/dev/null
fi

rm -rf "$WORK"; mkdir -p "$STAGE/.background" dist
cp -R build.noindex/Clawdping.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp dmg/background.tiff "$STAGE/.background/background.tiff"

# Un volume du même nom déjà monté gênerait la mise en page.
[[ -d "/Volumes/$VOL" ]] && hdiutil detach "/Volumes/$VOL" -quiet -force || true

hdiutil create -quiet -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -size 20m -ov "$RW"
DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | grep -E '^/dev/' | head -1 | awk '{print $1}')
MNT="/Volumes/$VOL"

if osascript <<EOF 2>/dev/null
tell application "Finder"
  tell disk "$VOL"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    set bounds of w to {200, 120, 800, 528}
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 112
    set text size of o to 13
    set background picture of o to file ".background:background.tiff"
    set position of item "Clawdping.app" of w to {150, 190}
    set position of item "Applications" of w to {450, 190}
    set extension hidden of item "Clawdping.app" of w to true
    update without registering applications
    delay 1
    close
    -- Le Finder n'enregistre la taille qu'après une réouverture : on la remet et on attend l'écriture du .DS_Store.
    open
    set bounds of container window to {200, 120, 800, 528}
    delay 2
    close
  end tell
end tell
EOF
then
  echo "Mise en page du DMG appliquée."
else
  echo "⚠︎ Finder non pilotable : DMG avec la mise en page par défaut."
fi

chflags hidden "$MNT/.background" 2>/dev/null || true
rm -rf "$MNT/.fseventsd" 2>/dev/null || true
sync
hdiutil detach "$DEV" -quiet || hdiutil detach "$DEV" -quiet -force
rm -f "$OUT"
hdiutil convert "$RW" -quiet -format UDZO -imagekey zlib-level=9 -o "$OUT"
rm -rf "$WORK"
shasum -a 256 "$OUT"
echo "OK → $OUT ($(du -h "$OUT" | cut -f1))"
