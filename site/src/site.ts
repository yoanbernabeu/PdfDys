import changelog from '../../CHANGELOG.md?raw';

export const repo = 'https://github.com/yoanbernabeu/PdfDys';
export const siteUrl = 'https://yoanbernabeu.github.io/PdfDys';
export const tagline = 'PdfDys permet aux élèves dys de compléter leurs fiches de cours sur un Mac : PDF, scan ou photo. On clique, on écrit, le texte se cale sur la ligne.';
// Dernière version : premier titre « ## x.y.z » du CHANGELOG, lu à la compilation.
export const version = changelog.match(/^## (\d+\.\d+\.\d+)/m)?.[1] ?? '';
