<img src="docs/icone.png" width="96" alt="">

# PdfDys

Écrire sur ses fiches de cours, simplement. [PdfDys](https://yoanbernabeu.github.io/PdfDys/) est une app Mac pour les élèves dys qui complètent leurs fiches à l'ordinateur : on ouvre un PDF, un scan ou une photo, on clique, on écrit.

Gratuit et open source. Pas de compte, pas de cloud : les fiches et les informations de l'élève restent sur le Mac.

*In short: a native macOS app that lets dyspraxic and dysgraphic pupils fill in worksheets (PDF, scans, photos). The interface is in French.*

![Une fiche complétée dans PdfDys](docs/ecran.png)

## Installer

**En une ligne**, dans l'app Terminal :

```sh
curl -fsSL https://raw.githubusercontent.com/yoanbernabeu/PdfDys/main/scripts/install.sh | bash
```

**Avec Homebrew** :

```sh
brew install yoanbernabeu/tap/pdfdys
```

Le nom complet suffit : Homebrew ajoute le dépôt et fait confiance à PdfDys seulement. `brew tap` et `brew trust` ne sont pas nécessaires.

Il faut macOS 14 (Sonoma) ou plus récent, sur un Mac Apple silicon ou Intel.

### Mises à jour

PdfDys demande à GitHub, au plus une fois par jour, s'il existe une version plus récente. Rien n'est envoyé sur l'élève ni sur ses fiches. Un bandeau apparaît alors sur l'accueil, jamais pendant une fiche, et « Installer » fait le reste. Les fiches sont conservées.

Pour ne plus vérifier : menu PdfDys, « Vérifier chaque jour ». Sans connexion, l'app fonctionne normalement.

La version 0.1.0 n'a pas encore cette fonction : relancez la ligne d'installation une fois.

### Pourquoi le Terminal ?

PdfDys n'est pas notarisée par Apple (c'est un service payant). macOS met donc l'app « en quarantaine » et refuse de l'ouvrir. Les deux méthodes ci-dessus retirent cette quarantaine. Si vous téléchargez le zip depuis les [Releases](https://github.com/yoanbernabeu/PdfDys/releases), glissez l'app dans Applications, puis lancez :

```sh
xattr -dr com.apple.quarantine /Applications/PdfDys.app
```

Au premier usage, macOS demande l'autorisation d'utiliser la caméra ou de lire une clé USB.

## Ce qu'on peut faire

- **Écrire où l'on clique.** Le texte se cale tout seul sur la ligne imprimée. Il se déplace d'un glissement.
- **Annoter comme au stylo** : surligner, entourer, souligner, barrer, relier, flèches, étiquettes, images. Les traits sont toujours propres.
- **Poser les maths** : fractions, puissances, racines, opérations posées, tableaux, repères, droites graduées, courbes.
- **Faire de la géométrie** : figures avec mesures, perpendiculaires, parallèles, codage, symétries, solides.
- **Récupérer une feuille papier** : scannette ou clé USB, ou caméra du Mac. La page est recadrée et redressée.
- **Gérer les pages** : réunir plusieurs fichiers, changer l'ordre, pivoter.
- **Rendre son travail** : un PDF pour l'ENT ou un mail, une clé USB, ou l'impression en taille réelle.

Tout s'annule, tout s'enregistre seul, et le document d'origine n'est jamais modifié.

## Ce que PdfDys ne fait pas

C'est un outil de saisie. Il ne corrige pas, ne suggère pas de mots, ne calcule pas et ne répond pas à la place de l'élève. Il ne remplace pas un traitement de texte.

## Où sont les fiches ?

Dans `~/Library/Application Support/PdfDys/Fiches`. Désinstaller l'app ne les supprime pas.

## Compiler

Il faut Xcode 26 ou plus récent et [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open PdfDys.xcodeproj
```

- `PdfDysCore/` : le modèle, le rendu et l'export, sans interface. Tests : `cd PdfDysCore && swift test`.
- `App/` : l'interface, en SwiftUI et AppKit. Tests : `xcodebuild -project PdfDys.xcodeproj -scheme PdfDys test`. Ils ouvrent des fenêtres et simulent une clé USB nommée « PDFDYSTEST ».
- `scripts/release.sh` : construit le zip universel dans `dist/`.
- `site/` : le site, en Astro.

## Participer

Les bugs et les idées sont les bienvenus dans les [issues](https://github.com/yoanbernabeu/PdfDys/issues), surtout s'ils viennent d'élèves, de parents, d'enseignants ou d'ergothérapeutes. Les pull requests sont réservées aux mainteneurs : voir [CONTRIBUTING.md](CONTRIBUTING.md).

Pour un problème de sécurité, suivez [SECURITY.md](SECURITY.md).

## Licence

[MIT](LICENSE)
