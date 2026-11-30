<p align="center"><img src="docs/icon.png" width="128" alt="Icône Clawdping"></p>

<h1 align="center">Clawdping</h1>

<p align="center"><b>Clawd te fait signe quand Claude Code a fini.</b><br>
Une petite app native pour la barre de menus macOS : plus besoin de revenir voir toutes les 5 minutes.</p>

<p align="center">
  <a href="https://github.com/Akfavo/clawdping/releases/latest/download/Clawdping.dmg"><b>Télécharger pour macOS</b></a> ·
  <a href="https://clawdping.orbite.dev">Site</a> ·
  <a href="README.md">English</a>
</p>

---

## Ce qu'elle fait

| Barre de menus | Signification |
|---|---|
| Clawd qui marche + `Réflexion · 12m` / `Bash · 3m` | Claude travaille |
| Pastille rouge `!` + `Attend ta réponse` | Claude attend une autorisation ou une réponse |
| Pastille verte `1` + `Terminé` | Une tâche est finie et tu ne l'as pas encore vue |
| Clawd pâle | Rien en cours |

- **Notifications avec un son 8-bit** quand une tâche se termine, échoue ou t'attend. Rien si tu es déjà sur Claude.
- **Clic gauche** : ouvre la bonne session dans l'app Claude (ou ramène ton terminal). **Clic droit** : le menu.
- **Toutes les sessions, tous les projets** : app Claude et terminal, en parallèle.
- **Légère** : environ 14 Mo de RAM, 0 % de CPU au repos.
- **Privée** : aucun accès réseau. Tout reste sur ton Mac.
- Français et anglais, Apple Silicon et Intel, macOS 13 ou plus.

## Installation

1. [Télécharge Clawdping.dmg](https://github.com/Akfavo/clawdping/releases/latest/download/Clawdping.dmg), ouvre-le et glisse **Clawdping** dans **Applications**.
2. Ouvre Clawdping. macOS prévient qu'il ne peut pas vérifier le développeur : l'app est gratuite et n'est pas signée avec un certificat Apple payant.
   - Clique sur **Terminé**, puis va dans **Réglages Système → Confidentialité et sécurité**, descends et clique sur **Ouvrir quand même** à côté de Clawdping.
   - Ou dans le Terminal : `xattr -dr com.apple.quarantine /Applications/Clawdping.app`
3. Clawdping propose d'installer ses hooks Claude Code : clique sur **Installer**. Relance les sessions Claude Code déjà ouvertes.

### Depuis les sources

```bash
git clone https://github.com/Akfavo/clawdping && cd clawdping
./install.sh
```

## Désinstaller

Clic droit sur Clawd → **Désinstaller les hooks…**, puis quitte l'app et mets `Clawdping.app` à la corbeille.

## Licence

MIT. Projet indépendant, non affilié à Anthropic. Claude et Clawd appartiennent à Anthropic.
