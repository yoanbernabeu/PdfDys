---
name: release
description: Publier une version de PdfDys — version, CHANGELOG, commit, tag, push et release GitHub, qui déclenche la compilation et la mise à jour Homebrew. À utiliser quand l'utilisateur demande une release ou une nouvelle version.
user-invocable: true
allowed-tools: Read, Edit, Bash, AskUserQuestion
---

# Publier PdfDys

La version vit à deux endroits : `MARKETING_VERSION` dans `project.yml`, et une section `## X.Y.Z — AAAA-MM-JJ` en haut de `CHANGELOG.md`.

1. **Choisir la version.** `git log <dernier tag>..HEAD --oneline` et `git status`. Correctif seul : patch. Nouvelle fonction : mineure. Majeure : seulement sur demande.
2. **Écrire le CHANGELOG**, en français, pour les familles : ce qu'elles voient, pas la technique.
3. **Mettre à jour `project.yml`.** Ne pas toucher à `CURRENT_PROJECT_VERSION` (la CI s'en charge).
4. **Vérifier.** `cd PdfDysCore && swift test`, puis `xcodegen generate && xcodebuild -project PdfDys.xcodeproj -scheme PdfDys test`. Contrôler qu'aucune vraie fiche ni aucun nom d'élève n'est ajouté (`git diff --stat`).
5. **Commit, tag, push**, avec la skill `commit-message` :
   ```sh
   git add CHANGELOG.md project.yml
   git commit -m "chore: release vX.Y.Z"
   git tag vX.Y.Z
   git push origin main && git push origin vX.Y.Z
   ```
6. **Publier.**
   ```sh
   awk '/^## X\.Y\.Z /{f=1;next} /^## /{f=0} f' CHANGELOG.md > /tmp/notes.md
   gh release create vX.Y.Z --title "PdfDys X.Y.Z" --notes-file /tmp/notes.md
   ```
7. **Suivre.** `gh run list --workflow release.yml --limit 1`, puis `gh run watch <id> --exit-status`. Vérifier que le zip est joint et que le cask du tap est à jour.

Jamais de `--force`, jamais de tag déplacé ou supprimé. Si une étape échoue, s'arrêter et expliquer.
