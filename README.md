# PDFOneClick

**Vos 3 outils PDF du quotidien dans le clic droit Windows — zéro dépendance, zéro droit administrateur, zéro `.exe` non signé.**

Conçu spécialement pour les postes de travail standards (secrétariats, établissements scolaires, bureaux) : **100 % natif Windows** (PowerShell + Windows Forms + bibliothèque officielle `PdfSharp.dll` issue de NuGet), entièrement lisible en texte clair pour éviter les faux positifs antivirus/ransomware.

---

## Installation simplissime (Windows 10 & 11)

1. Téléchargez **`PDFOneClick-Windows.zip`** depuis la page [**Releases**](../../releases) (~250 Ko).
2. Extrayez le dossier ZIP.
3. **Double-cliquez sur `Installer_PDFOneClick.bat`** → la fenêtre colorée s'ouvre → cliquez sur **« Installer dans le menu clic droit »**.

C'est tout ! Aucune dépendance à installer, aucun mot de passe administrateur, et aucune fenêtre noire à l'utilisation.

---

## Les 3 fonctionnalités en un clic droit

### 1. Fusionner plusieurs PDF
- Sélectionnez **2 fichiers PDF ou plus** (`Ctrl` ou `Maj`) → **Clic droit** → **« Fusionner les PDF (PDFOneClick) »**.
- Crée immédiatement `<premier_fichier>_fusion.pdf` dans l'ordre naturel (`doc1.pdf`, `doc2.pdf`, `doc10.pdf`), **sans jamais écraser vos fichiers d'origine**.

### 2. Couper / Extraire des pages d'un PDF
- **Clic droit** sur un PDF → **« Couper / Extraire des pages (PDFOneClick) »**.
- **Par défaut (appuyez simplement sur Entrée)** : extrait **chaque page une par une** dans un sous-dossier `<nom>_pages/` et ouvre automatiquement le dossier.
- **Plages personnalisées** : ex. `1-3, 4-6` (2 PDF), `2, 5, 8` (3 PDF), ou `3-` (de la page 3 à la fin), avec option pour tout regrouper dans un seul PDF.

### 3. Transformer une ou plusieurs images en PDF
- **Clic droit** sur une image (`.jpg`, `.jpeg`, `.png`, `.bmp`, `.gif`, `.tif`, `.tiff`) ou **plusieurs images sélectionnées** → **« Convertir en PDF (PDFOneClick) »**.
- Corrige automatiquement l'orientation des photos (EXIF) et crée un PDF propre aux dimensions exactes de chaque image, en un clic !

> **Astuce Windows 11** : si les options n'apparaissent pas directement dans le menu clic droit compact, cliquez sur **« Afficher plus d'options »** (ou faites **Maj + Clic droit**).

---

## Désinstallation

Relancez `Installer_PDFOneClick.bat` et cliquez sur **« Désinstaller »**. Les clés du menu contextuel et le dossier `%LOCALAPPDATA%\PDFOneClick` sont supprimés proprement.
