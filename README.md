# PDFOneClick

**Fusionner des PDF, découper des pages et transformer des images en PDF d'un simple clic droit sous Windows.**

- **100 % gratuit et open source**
- **Aucun mot de passe administrateur nécessaire**
- **Aucune dépendance à installer** (fonctionne directement sur Windows 10 et Windows 11)
- **Zéro `.exe` maison** (scripts en texte clair + bibliothèque officielle `PdfSharp.dll`, pour éviter les faux positifs antivirus / SmartScreen)

---

## Sommaire

1. [Guide pour les secrétaires et utilisateurs](#1-guide-pour-les-secrétaires-et-utilisateurs)
   - [Installer PDFOneClick (en 3 étapes)](#installer-pdfoneclick-en-3-étapes)
   - [Comment l'utiliser au quotidien](#comment-lutiliser-au-quotidien)
   - [Comment désinstaller PDFOneClick](#comment-désinstaller-pdfoneclick)
2. [Guide technique pour les personnels informatiques / DSI](#2-guide-technique-pour-les-personnels-informatiques--dsi)
   - [Architecture et sécurité](#architecture-et-sécurité)
   - [Fichiers installés et clés de registre modifiées](#fichiers-installés-et-clés-de-registre-modifiées)
   - [Déploiement et désinstallation silencieux (GPO / script d'ouverture de session)](#déploiement-et-désinstallation-silencieux-gpo--script-douverture-de-session)
   - [Compilation et tests automatisés](#compilation-et-tests-automatisés)

---

# 1. Guide pour les secrétaires et utilisateurs

Cette partie explique pas à pas comment installer, utiliser et retirer PDFOneClick sur votre ordinateur de travail, **sans avoir besoin d'appeler l'informatique ni de mot de passe administrateur**.

## Installer PDFOneClick (en 3 étapes)

1. **Téléchargez le dossier** : allez sur la page [**Releases**](../../releases) et cliquez sur **`PDFOneClick-Windows.zip`** (tout petit fichier d'environ 230 Ko).
2. **Extrayez le dossier** : faites un clic droit sur `PDFOneClick-Windows.zip` → cliquez sur **« Extraire tout… »** → **« Extraire »**.
3. **Lancez l'installation** : ouvrez le dossier extrait et **double-cliquez sur `Installer_PDFOneClick.bat`**.
   - Une fenêtre colorée s'ouvre : cliquez sur le gros bouton vert **« Installer dans le menu clic droit »**.
   - Dès que le message **« Bravo ! Installation réussie ! »** s'affiche, vous pouvez fermer la fenêtre (et même supprimer le fichier ZIP téléchargé si vous voulez).

## Comment l'utiliser au quotidien

Vos documents d'origine ne sont **jamais modifiés ni supprimés** : PDFOneClick crée toujours un nouveau fichier à côté.

### Fusionner plusieurs PDF en un seul
1. Sélectionnez **2 fichiers PDF ou plus** (en maintenant la touche `Ctrl` ou `Maj`).
2. Faites un **clic droit** → **« Fusionner les PDF (PDFOneClick) »**.
3. Un nouveau fichier `<nom_du_premier_fichier>_fusion.pdf` apparaît aussitôt dans le même dossier (dans l'ordre logique : `doc1`, `doc2`, `doc10`).

### Couper un PDF / extraire des pages
1. Faites un **clic droit** sur le fichier PDF → **« Couper / Extraire des pages (PDFOneClick) »**.
2. Une petite fenêtre vous indique le nombre total de pages :
   - **Pour extraire toutes les pages une par une (le plus courant)** : ne tapez rien et appuyez directement sur **Entrée** (ou cliquez sur *Couper / Extraire*). Un dossier `<nom>_pages` est créé et s'ouvre tout seul avec chaque page séparée !
   - **Pour choisir des pages précises** : tapez par exemple :
     - `1-3, 4-6` → crée 2 fichiers PDF (pages 1 à 3, et pages 4 à 6)
     - `2, 5, 8` → extrait uniquement les pages 2, 5 et 8
     - `3-` → extrait de la page 3 jusqu'à la fin
   - Vous pouvez aussi cocher **« Regrouper toutes les pages choisies dans un seul PDF »** si vous voulez tout réunir dans un seul fichier.

### Transformer une ou plusieurs images en PDF
1. Sélectionnez **une photo / image** (`.jpg`, `.png`, `.bmp`, `.gif`, `.tif`) ou **plusieurs images à la fois**.
2. Faites un **clic droit** → **« Convertir en PDF (PDFOneClick) »**.
3. Un fichier PDF propre est créé immédiatement à côté (si vous avez sélectionné plusieurs images, elles sont réunies dans un seul PDF, une image par page, dans le bon sens automatiquement).

> **Astuce si vous êtes sur Windows 11** : le nouveau menu clic droit de Windows 11 cache certaines options. Si vous ne voyez pas PDFOneClick tout de suite, cliquez sur **« Afficher plus d'options »** tout en bas du menu (ou faites **Maj + Clic droit** directement).

## Comment désinstaller PDFOneClick

Vous pouvez désinstaller PDFOneClick proprement à tout moment, **de 3 façons au choix** (au plus pratique pour vous) :

- **Méthode 1 (la plus simple, même sans le ZIP)** : ouvrez le **Menu Démarrer** → recherchez **PDFOneClick** → cliquez dessus → cliquez sur le bouton **« Désinstaller »**.
- **Méthode 2 (comme n'importe quel logiciel Windows)** : ouvrez **Paramètres Windows → Applications → Applications installées** → recherchez **PDFOneClick** → **Désinstaller**.
- **Méthode 3 (depuis le dossier téléchargé)** : double-cliquez sur **`Desinstaller_PDFOneClick.bat`** (ou cliquez sur *Désinstaller* dans `Installer_PDFOneClick.bat`).

---

# 2. Guide technique pour les personnels informatiques / DSI

## Architecture et sécurité

PDFOneClick a été conçu pour les environnements contraints (établissements scolaires, collectivités, postes sans droits administrateur) :

- **Aucun binaire compilé maison (pas de `.exe` PyInstaller)** : évite les faux positifs heuristiques (ransomware/trojan) et les blocages SmartScreen sur les postes utilisateurs.
- **100 % natif Windows** :
  - Moteur de script : **Windows PowerShell 5.1** (natif Windows 10/11) + **Windows Forms / GDI+** (`.NET Framework 4.8`, natif Windows 10/11).
  - Lanceur silencieux sans console : `wscript.exe` + `launcher.vbs` (17 lignes en clair).
  - Manipulation PDF : **`PdfSharp.dll` v1.50.5147**, récupérée directement depuis le dépôt officiel NuGet (`https://www.nuget.org/api/v2/package/PdfSharp/1.50.5147`) lors du build GitHub Actions.
- **100 % auditable** : l'ensemble du code (`windows/app/pdfoneclick.ps1` et `windows/app/launcher.vbs`) est lisible en texte clair dans ce dépôt.
- **Zéro élévation de privilèges** : toutes les écritures disque et registre se font exclusivement dans le profil utilisateur courant (`%LOCALAPPDATA%`, `%APPDATA%` et `HKEY_CURRENT_USER`).
- **Traitement 100 % local (hors ligne)** : aucun fichier n'est envoyé sur Internet, aucune télémétrie, aucune connexion réseau à l'exécution.
- **Gestion de la sélection multiple Windows** : le menu contextuel Windows invoquant un processus par fichier sélectionné (`"%1"`), `pdfoneclick.ps1` synchronise les instances via un `System.Threading.Mutex` nommé (`Local\PDFOneClick_Batch_<sha256>`) et une file temporaire dans `%TEMP%\pdfoneclick_batches\` (fenêtre de regroupement de 450 ms).

## Fichiers installés et clés de registre modifiées

### Fichiers créés dans le profil utilisateur
- `%LOCALAPPDATA%\PDFOneClick\pdfoneclick.ps1`
- `%LOCALAPPDATA%\PDFOneClick\launcher.vbs`
- `%LOCALAPPDATA%\PDFOneClick\lib\PdfSharp.dll`
- `%APPDATA%\Microsoft\Windows\Start Menu\Programs\PDFOneClick.lnk`

### Clés de registre créées (`HKEY_CURRENT_USER` uniquement)
- **Menu contextuel PDF** :
  - `HKCU\Software\Classes\SystemFileAssociations\.pdf\shell\PDFOneClick_Merge` (`MultiSelectModel = Player`)
  - `HKCU\Software\Classes\SystemFileAssociations\.pdf\shell\PDFOneClick_Split` (`MultiSelectModel = Single`)
- **Menu contextuel Images** (`.jpg`, `.jpeg`, `.png`, `.bmp`, `.gif`, `.tif`, `.tiff`) :
  - `HKCU\Software\Classes\SystemFileAssociations\<ext>\shell\PDFOneClick_Img2Pdf` (`MultiSelectModel = Player`)
- **Limite de sélection multiple Explorateur** (augmentée à `100` uniquement si absente ou `< 100`, pour permettre de fusionner plus de 15 fichiers) :
  - `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\MultipleInvokePromptMinimum` (`REG_DWORD = 100`)
- **Entrée « Applications installées » Windows** :
  - `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\PDFOneClick`

La désinstallation supprime l'intégralité de ces fichiers et clés registre (à l'exception de `MultipleInvokePromptMinimum` qui reste sans impact).

## Déploiement et désinstallation silencieux (GPO / script d'ouverture de session)

Après extraction de `PDFOneClick-Windows.zip` (par exemple sur un partage réseau ou en local) :

```powershell
# Installation silencieuse pour l'utilisateur courant (sans fenêtre)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\app\pdfoneclick.ps1" install -NoGui

# Désinstallation silencieuse pour l'utilisateur courant (sans fenêtre)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\app\pdfoneclick.ps1" uninstall -NoGui
```

> **Note GPO** : le script utilise `powershell.exe -ExecutionPolicy Bypass` et `wscript.exe`. Si Windows Script Host (`wscript.exe`) est désactivé par GPO sur votre parc, il suffit de remplacer `wscript.exe "<launcher.vbs>"` par `powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "<pdfoneclick.ps1>"` dans `Install-PdfOneClick`.

## Compilation et tests automatisés

Le workflow GitHub Actions [`.github/workflows/build-windows.yml`](.github/workflows/build-windows.yml) exécute à chaque push / tag sur `windows-latest` :
1. Téléchargement de `PdfSharp.dll` (`1.50.5147`) depuis NuGet.
2. Exécution de la suite de tests end-to-end [`tests/test_windows.ps1`](tests/test_windows.ps1) sous **Windows PowerShell 5.1** :
   - Fusion multi-PDF (tri naturel + non-écrasement)
   - Découpage page par page + plages personnalisées
   - Conversion image unique et multi-images → PDF
   - Regroupement multi-instances concurrent (3 processus simultanés)
   - Installation et désinstallation complètes dans `HKCU` (menu contextuel, entrée `Uninstall`, raccourci Menu Démarrer)
3. Empaquetage de `PDFOneClick-Windows.zip` et publication automatique dans GitHub Releases sur tag `v*`.
