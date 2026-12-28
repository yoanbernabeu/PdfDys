# Sécurité

## Signaler une faille

N'ouvre **pas** d'issue publique. Utilise le formulaire privé de GitHub :
[Signaler une vulnérabilité](https://github.com/yoanbernabeu/PdfDys/security/advisories/new)

Indique ce que tu as trouvé, comment le reproduire et les conséquences possibles. Tu seras cité dans les notes de version une fois le problème corrigé, sauf si tu préfères rester anonyme.

*You can write in English.*

## Versions suivies

Seule la dernière version reçoit des correctifs.

## Ce qui est concerné

PdfDys fonctionne sur le Mac et n'a pas de serveur. Elle lit seulement sur GitHub la dernière version publiée, et n'installe qu'une app signée avec le même certificat. Sont utiles par exemple : un PDF ou une image piégés qui prennent le contrôle de l'app, des informations de l'élève présentes dans un PDF rendu sans qu'il l'ait voulu, ou un script d'installation ou un cask Homebrew qui récupère autre chose que la version officielle.
