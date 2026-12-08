# PDFOneClick

**Fusionnez et découpez vos PDF en un clic droit sous Windows — zéro installation complexe, zéro dépendance, zéro droit administrateur.**

Conçu pour les postes de travail standards (secrétariats, établissements scolaires, bureaux) où les utilisateurs n'ont pas de droits administrateur.

---

## Installation en 2 clics (Windows 10 & 11)

1. Téléchargez **`PDFOneClick.exe`** depuis la page [**Releases**](../../releases) (ou depuis l'onglet **Actions**).
2. **Double-cliquez sur `PDFOneClick.exe`** → cliquez sur le bouton **« Installer dans le menu clic droit »**.

C'est terminé ! Vous pouvez même supprimer le fichier téléchargé ensuite : l'application s'installe proprement dans votre session (`%LOCALAPPDATA%\PDFOneClick`), sans mot de passe administrateur, sans Python, sans PowerShell et sans fenêtre noire.

---

## Utilisation au quotidien

### 1. Fusionner plusieurs PDF en une fois
- Sélectionnez **2 fichiers PDF ou plus** (avec `Ctrl` ou `Maj`).
- Faites un **clic droit** → **« Fusionner les PDF (PDFOneClick) »**.
- Un nouveau fichier `<premier_fichier>_fusion.pdf` est créé immédiatement dans le même dossier, dans l'ordre naturel (`doc1.pdf`, `doc2.pdf`, `doc10.pdf`), **sans jamais modifier ni écraser vos fichiers d'origine**.

### 2. Couper un PDF / extraire des pages
- Faites un **clic droit** sur un fichier PDF → **« Couper / Extraire des pages (PDFOneClick) »**.
- Une fenêtre simple s'ouvre en indiquant le nombre total de pages :
  - **Par défaut (appuyez simplement sur Entrée)** : extrait **chaque page une par une** dans un sous-dossier `<nom>_pages/` et ouvre automatiquement ce dossier.
  - **Plages personnalisées** : par exemple `1-3, 4-6` (crée 2 PDF), `2, 5, 8` (crée 3 PDF), ou `3-` (de la page 3 à la fin).
  - Option pour regrouper toutes les pages choisies dans un seul PDF.

> **Astuce Windows 11** : si les options n'apparaissent pas directement dans le menu clic droit compact, cliquez sur **« Afficher plus d'options »** (ou faites **Maj + Clic droit**).

---

## Désinstallation

Double-cliquez sur `PDFOneClick.exe` (ou sur `%LOCALAPPDATA%\PDFOneClick\PDFOneClick.exe`) puis cliquez sur **« Désinstaller »**.

---

## Architecture technique & dépendances

- **Zéro dépendance sur le PC utilisateur** : un seul exécutable autonome `PDFOneClick.exe` compilé automatiquement par GitHub Actions (`.github/workflows/build-windows.yml`).
- **1 seule dépendance Python** à la compilation : `pypdf` (pur Python). Tout le reste (`tkinter`, `winreg`, `shutil`, `hashlib`) fait partie de la bibliothèque standard Python.
- **Compatible avec les PC verrouillés (GPO)** : l'installation écrit uniquement dans `HKEY_CURRENT_USER` via `winreg`, sans lancer PowerShell ni `cmd.exe`.

### Tests (développement)

```bash
pytest -v
```
