#!/bin/bash
# Installe ou met à jour PdfDys depuis la dernière version publiée sur GitHub.
#
#   curl -fsSL https://raw.githubusercontent.com/yoanbernabeu/PdfDys/main/scripts/install.sh | bash
#
# PdfDys n'est pas notarisée par Apple : ce script retire la quarantaine pour que macOS accepte de l'ouvrir.
# Les fiches de l'élève (~/Library/Application Support/PdfDys) ne sont jamais touchées.
#
# Pour les essais : PDFDYS_ZIP_URL (zip à installer) et PDFDYS_DEST (dossier, l'app n'est alors pas ouverte).
set -euo pipefail

# Tout est dans une fonction : si le téléchargement du script est coupé, rien ne s'exécute à moitié.
main() {
  local repo="yoanbernabeu/PdfDys" app="PdfDys.app" dest url

  [ "$(uname)" = "Darwin" ] || fail "PdfDys fonctionne seulement sur Mac."
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "PdfDys demande macOS 14 (Sonoma) ou plus récent."

  # Sans droits d'administrateur (Mac du collège), on installe dans le dossier de l'élève.
  dest="${PDFDYS_DEST:-/Applications}"
  if [ ! -w "$dest" ]; then dest="$HOME/Applications"; mkdir -p "$dest"; fi

  url="${PDFDYS_ZIP_URL:-}"
  if [ -z "$url" ]; then
    echo "→ Recherche de la dernière version…"
    url=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" \
      | grep -o '"browser_download_url": *"[^"]*PdfDys-[^"]*\.zip"' | head -1 | sed 's/.*"\(https[^"]*\)"/\1/') || true
    [ -n "$url" ] || fail "Aucune version trouvée. Vérifie la connexion, ou regarde https://github.com/$repo/releases"
  fi

  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT
  echo "→ Téléchargement de $(basename "$url")…"
  curl -fsSL "$url" -o "$TMP/PdfDys.zip" || fail "Le téléchargement a échoué."
  ditto -x -k "$TMP/PdfDys.zip" "$TMP/app" || fail "Le fichier téléchargé est abîmé."
  codesign --verify --deep --strict "$TMP/app/$app" 2>/dev/null || fail "Le fichier téléchargé est abîmé."

  # Fermer proprement la version en cours : elle enregistre la fiche ouverte. On ne force jamais.
  if running "$dest/$app"; then
    echo "→ Fermeture de PdfDys…"
    osascript -e "tell application \"$dest/$app\" to quit" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do running "$dest/$app" || break; sleep 0.5; done
    ! running "$dest/$app" || fail "PdfDys est encore ouverte. Ferme-la, puis relance l'installation."
  fi

  # La nouvelle version est prête à côté avant de retirer l'ancienne.
  rm -rf "${dest:?}/.$app.nouveau"
  ditto "$TMP/app/$app" "$dest/.$app.nouveau" || fail "Impossible d'écrire dans $dest."
  xattr -dr com.apple.quarantine "$dest/.$app.nouveau" 2>/dev/null || true
  rm -rf "${dest:?}/$app"
  mv "$dest/.$app.nouveau" "$dest/$app"

  echo "✓ PdfDys est installée dans $dest"
  if [ -z "${PDFDYS_DEST:-}" ]; then open "$dest/$app"; fi
}

fail() { echo "✗ $1" >&2; exit 1; }
running() { pgrep -f "^$1/Contents/MacOS/PdfDys" >/dev/null; }

main "$@"
