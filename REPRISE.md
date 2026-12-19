# Reprise : Clawdping

Fiche pour revenir sur le projet après une pause. Dernière mise à jour : 19/12/2026.

## Ce qu'il y a dans ce dépôt
1. **L'app macOS** (barre de menus + hook Claude Code), en Swift : `Sources/`, `Resources/`, `Info.plist`.
2. **Le site vitrine** : `site/` (HTML statique).

## En ligne
- Site : https://clawdping.orbite.dev (et https://clawdping.vercel.app). Hébergement : Vercel, projet `clawdping`.
- Le projet Vercel est relié à ce dépôt : **chaque push sur `main` remet le site en ligne automatiquement**.
- App : téléchargée depuis les Releases GitHub (`Clawdping.dmg`).

## Compiler l'app
Il faut un Mac avec les outils Xcode en ligne de commande.
```bash
git clone https://github.com/Akfavo/clawdping.git
cd clawdping
./build.sh        # crée build.noindex/Clawdping.app (Apple Silicon + Intel)
./make-dmg.sh     # crée le .dmg à joindre à une Release GitHub
./install.sh      # installe l'app sur ce Mac
```

## Secrets
Aucun. L'app est signée en local (signature ad hoc), sans compte développeur Apple.

## Dépanner vite
- Bug du site : petite correction possible depuis une session Claude Code dans le cloud.
- Bug de l'app : il faut un Mac pour la recompiler, donc recloner en local.
