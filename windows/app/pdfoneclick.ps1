#Requires -Version 5.1
<#
.SYNOPSIS
    PDFOneClick — Fusionner des PDF, couper des pages et convertir des images en PDF en un clic droit sous Windows.
    100 % natif Windows (PowerShell 5.1 + Windows Forms + PdfSharp.dll officielle).
    Zéro dépendance à installer, zéro droits administrateur, zéro .exe maison.
#>

param(
    [Parameter(Position = 0)]
    [ValidateSet("gui", "merge", "split", "img2pdf", "install", "uninstall")]
    [string]$Action = "gui",

    [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
    [string[]]$TargetArgs = @(),

    [string]$Pages = $null,
    [string]$OutputPath = $null,
    [string]$OutputDir = $null,
    [switch]$NoSubfolder,
    [switch]$SingleFile,
    [switch]$NoGui,
    [switch]$NoContextBatch
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$AppVersion             = "0.4.0"
$GitHubLatestReleaseApi = "https://api.github.com/repos/lefaune/pdfoneclick/releases/latest"
$ScriptDir              = Split-Path -Parent $MyInvocation.MyCommand.Path
$DllPath                = Join-Path $ScriptDir "lib\PdfSharp.dll"
$IconPath               = Join-Path $ScriptDir "pdfoneclick.ico"
$InstallDir      = Join-Path $env:LOCALAPPDATA "PDFOneClick"
$PdfShellBaseKey = "HKCU:\Software\Classes\SystemFileAssociations\.pdf\shell"
$MergeKeyName    = "PDFOneClick_Merge"
$SplitKeyName    = "PDFOneClick_Split"
$ImgKeyName      = "PDFOneClick_Img2Pdf"
$ImageExtensions = @(".jpg", ".jpeg", ".png", ".bmp", ".gif", ".tif", ".tiff")
$ExplorerKey     = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer"
$MinMultiSelect  = 100

# ============================================================================
# Chargement de PdfSharp.dll et Windows Forms / Drawing
# ============================================================================

function Initialize-PdfSharp {
    if (-not ([System.Management.Automation.PSTypeName]"PdfSharp.Pdf.PdfDocument").Type) {
        if (-not (Test-Path $DllPath)) {
            throw "Bibliothèque PdfSharp.dll introuvable : $DllPath"
        }
        try {
            Unblock-File -Path $DllPath -ErrorAction SilentlyContinue
        } catch {}
        Add-Type -Path $DllPath
    }
}

function Initialize-Drawing {
    Add-Type -AssemblyName System.Drawing
}

function Initialize-WinForms {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
}

function Show-InfoBox([string]$Title, [string]$Message) {
    if ($NoGui) {
        Write-Output "[INFO] $Title : $Message"
        return
    }
    Initialize-WinForms
    [System.Windows.Forms.MessageBox]::Show(
        $Message,
        $Title,
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information
    ) | Out-Null
}

function Show-ErrorBox([string]$Title, [string]$Message) {
    if ($NoGui) {
        Write-Error "$Title : $Message"
        return
    }
    Initialize-WinForms
    [System.Windows.Forms.MessageBox]::Show(
        $Message,
        $Title,
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
}

# ============================================================================
# Utilitaires métier (tri naturel, noms uniques, analyse des plages de pages)
# ============================================================================

function Get-NaturalSortKey([string]$FilePath) {
    $name = [System.IO.Path]::GetFileName($FilePath).ToLowerInvariant()
    return [regex]::Replace($name, '\d+', { param($m) $m.Value.PadLeft(20, '0') })
}

function Get-UniquePath([string]$CandidatePath) {
    if (-not (Test-Path -LiteralPath $CandidatePath)) {
        return $CandidatePath
    }
    $dir  = [System.IO.Path]::GetDirectoryName($CandidatePath)
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($CandidatePath)
    $ext  = [System.IO.Path]::GetExtension($CandidatePath)
    $i = 2
    while ($true) {
        $next = Join-Path $dir ("{0}_{1}{2}" -f $stem, $i, $ext)
        if (-not (Test-Path -LiteralPath $next)) {
            return $next
        }
        $i++
    }
}

function Convert-PageNumber([string]$Raw, [int]$TotalPages) {
    if ($Raw -notmatch '^\d+$') {
        throw "Numéro de page invalide '$Raw'. Utilisez des nombres (ex. 1-3, 5, 7-9)."
    }
    $num = [int]$Raw
    if ($num -lt 1 -or $num -gt $TotalPages) {
        throw "La page $num est hors limites (le document contient $TotalPages pages)."
    }
    return $num
}

function Parse-PageSpec {
    param(
        [string]$Spec,
        [int]$TotalPages,
        [bool]$CombineSingle = $false
    )

    if ($TotalPages -lt 1) {
        throw "Le document PDF ne contient aucune page."
    }

    $cleaned = if ($null -eq $Spec) { "" } else { $Spec.Trim() }
    if ([string]::IsNullOrWhiteSpace($cleaned) -or $cleaned.ToLowerInvariant() -in @("*", "all", "toutes", "tout")) {
        if ($CombineSingle) {
            $all = New-Object System.Collections.Generic.List[int]
            for ($p = 1; $p -le $TotalPages; $p++) { $all.Add($p) }
            $res = New-Object System.Collections.Generic.List[object]
            $res.Add($all.ToArray())
            return ,$res.ToArray()
        }
        $groups = New-Object System.Collections.Generic.List[object]
        for ($p = 1; $p -le $TotalPages; $p++) {
            $groups.Add([int[]]@($p))
        }
        return ,$groups.ToArray()
    }

    $tokens = @($cleaned -split '[,;]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
    if ($tokens.Count -eq 0) {
        return ,(Parse-PageSpec -Spec "" -TotalPages $TotalPages -CombineSingle $CombineSingle)
    }

    $groups = New-Object System.Collections.Generic.List[object]
    foreach ($token in $tokens) {
        if ($token.Contains("-")) {
            $parts = $token.Split("-")
            if ($parts.Length -ne 2) {
                throw "Plage invalide '$token'. Utilisez par exemple : 1-3, 5, 7-9."
            }
            $startRaw = $parts[0].Trim()
            $endRaw   = $parts[1].Trim()

            $start = if ($startRaw -eq "") { 1 } else { Convert-PageNumber $startRaw $TotalPages }
            $end   = if ($endRaw -eq "" -or $endRaw.ToLowerInvariant() -in @("fin", "end")) {
                $TotalPages
            } else {
                Convert-PageNumber $endRaw $TotalPages
            }

            if ($start -gt $end) {
                throw "Plage invalide '$token' : la page de début ($start) doit être inférieure ou égale à la page de fin ($end)."
            }
            $range = New-Object System.Collections.Generic.List[int]
            for ($p = $start; $p -le $end; $p++) { $range.Add($p) }
            $groups.Add($range.ToArray())
        } else {
            $page = Convert-PageNumber $token $TotalPages
            $groups.Add([int[]]@($page))
        }
    }

    if ($CombineSingle) {
        $combined = New-Object System.Collections.Generic.List[int]
        foreach ($g in $groups) {
            foreach ($p in $g) { $combined.Add($p) }
        }
        $single = New-Object System.Collections.Generic.List[object]
        $single.Add($combined.ToArray())
        return ,$single.ToArray()
    }

    return ,$groups.ToArray()
}

function Format-SplitFileName([string]$Stem, [int[]]$PageList, [int]$Pad) {
    if ($PageList.Length -eq 1) {
        return "{0}_page_{1}.pdf" -f $Stem, $PageList[0].ToString().PadLeft($Pad, '0')
    }
    $isContiguous = $true
    for ($i = 0; $i -lt $PageList.Length - 1; $i++) {
        if ($PageList[$i] + 1 -ne $PageList[$i + 1]) {
            $isContiguous = $false
            break
        }
    }
    if ($isContiguous) {
        $first = $PageList[0].ToString().PadLeft($Pad, '0')
        $last  = $PageList[$PageList.Length - 1].ToString().PadLeft($Pad, '0')
        return "{0}_pages_{1}-{2}.pdf" -f $Stem, $first, $last
    }
    return "{0}_extrait.pdf" -f $Stem
}

# ============================================================================
# Opérations PDF (PdfSharp + System.Drawing)
# ============================================================================

function Invoke-MergePdfs {
    param(
        [string[]]$InputFiles,
        [string]$CustomOutput = $null
    )

    Initialize-PdfSharp

    $resolved = @($InputFiles | ForEach-Object { [System.IO.Path]::GetFullPath($_) })
    if ($resolved.Count -lt 2) {
        throw "Veuillez sélectionner au moins 2 fichiers PDF à fusionner."
    }
    foreach ($f in $resolved) {
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) {
            throw "Fichier introuvable : $f"
        }
    }

    $sorted = @($resolved | Sort-Object { Get-NaturalSortKey $_ })

    if ([string]::IsNullOrWhiteSpace($CustomOutput)) {
        $baseDir   = [System.IO.Path]::GetDirectoryName($sorted[0])
        $firstStem = [System.IO.Path]::GetFileNameWithoutExtension($sorted[0])
        $candidate = Join-Path $baseDir ("{0}_fusion.pdf" -f $firstStem)
    } else {
        $candidate = $CustomOutput
    }

    $finalPath = Get-UniquePath $candidate
    $parentDir = [System.IO.Path]::GetDirectoryName($finalPath)
    if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) {
        New-Item -ItemType Directory -Force -Path $parentDir | Out-Null
    }

    $outDoc = New-Object PdfSharp.Pdf.PdfDocument
    try {
        foreach ($pdfFile in $sorted) {
            $inDoc = [PdfSharp.Pdf.IO.PdfReader]::Open($pdfFile, [PdfSharp.Pdf.IO.PdfDocumentOpenMode]::Import)
            try {
                for ($i = 0; $i -lt $inDoc.PageCount; $i++) {
                    $outDoc.AddPage($inDoc.Pages[$i]) | Out-Null
                }
            } finally {
                $inDoc.Dispose()
            }
        }
        $outDoc.Save($finalPath)
    } finally {
        $outDoc.Dispose()
    }

    return $finalPath
}

function Invoke-SplitPdf {
    param(
        [string]$InputFile,
        [string]$Spec = "",
        [string]$CustomOutputDir = $null,
        [bool]$UseSubfolder = $true,
        [bool]$CombineSingle = $false
    )

    Initialize-PdfSharp

    $src = [System.IO.Path]::GetFullPath($InputFile)
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        throw "Fichier introuvable : $src"
    }

    $srcDir  = [System.IO.Path]::GetDirectoryName($src)
    $srcStem = [System.IO.Path]::GetFileNameWithoutExtension($src)

    $inDoc = [PdfSharp.Pdf.IO.PdfReader]::Open($src, [PdfSharp.Pdf.IO.PdfDocumentOpenMode]::Import)
    $created = New-Object System.Collections.Generic.List[string]
    try {
        $totalPages = $inDoc.PageCount
        $groups = Parse-PageSpec -Spec $Spec -TotalPages $totalPages -CombineSingle $CombineSingle

        if (-not [string]::IsNullOrWhiteSpace($CustomOutputDir)) {
            $targetDir = $CustomOutputDir
        } elseif ($UseSubfolder) {
            $targetDir = Join-Path $srcDir ("{0}_pages" -f $srcStem)
        } else {
            $targetDir = $srcDir
        }

        if (-not (Test-Path -LiteralPath $targetDir)) {
            New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
        }

        $pad = [Math]::Max(2, $totalPages.ToString().Length)

        foreach ($group in $groups) {
            $fileName = Format-SplitFileName -Stem $srcStem -PageList $group -Pad $pad
            $outPath  = Get-UniquePath (Join-Path $targetDir $fileName)

            $outDoc = New-Object PdfSharp.Pdf.PdfDocument
            try {
                foreach ($pageNum in $group) {
                    $outDoc.AddPage($inDoc.Pages[$pageNum - 1]) | Out-Null
                }
                $outDoc.Save($outPath)
            } finally {
                $outDoc.Dispose()
            }
            $created.Add($outPath)
        }
    } finally {
        $inDoc.Dispose()
    }

    return ,$created.ToArray()
}

function Repair-ImageExifOrientation([System.Drawing.Image]$Img) {
    # Corrige la rotation EXIF (photos prises au téléphone) avant conversion en PDF
    $orientationId = 0x0112
    if ($Img.PropertyIdList -contains $orientationId) {
        $prop = $Img.GetPropertyItem($orientationId)
        if ($prop -and $prop.Value.Length -ge 2) {
            $val = [BitConverter]::ToUInt16($prop.Value, 0)
            switch ($val) {
                3 { $Img.RotateFlip([System.Drawing.RotateFlipType]::Rotate180FlipNone) }
                6 { $Img.RotateFlip([System.Drawing.RotateFlipType]::Rotate90FlipNone) }
                8 { $Img.RotateFlip([System.Drawing.RotateFlipType]::Rotate270FlipNone) }
            }
        }
    }
}

function Invoke-ImagesToPdf {
    param(
        [string[]]$InputImages,
        [string]$CustomOutput = $null
    )

    Initialize-Drawing
    Initialize-PdfSharp

    $resolved = @($InputImages | ForEach-Object { [System.IO.Path]::GetFullPath($_) })
    if ($resolved.Count -lt 1) {
        throw "Veuillez sélectionner au moins une image à convertir en PDF."
    }
    foreach ($f in $resolved) {
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) {
            throw "Image introuvable : $f"
        }
    }

    $sorted = @($resolved | Sort-Object { Get-NaturalSortKey $_ })

    if ([string]::IsNullOrWhiteSpace($CustomOutput)) {
        $baseDir   = [System.IO.Path]::GetDirectoryName($sorted[0])
        $firstStem = [System.IO.Path]::GetFileNameWithoutExtension($sorted[0])
        $suffix    = if ($sorted.Count -gt 1) { "_images.pdf" } else { ".pdf" }
        $candidate = Join-Path $baseDir ("{0}{1}" -f $firstStem, $suffix)
    } else {
        $candidate = $CustomOutput
    }

    $finalPath = Get-UniquePath $candidate
    $parentDir = [System.IO.Path]::GetDirectoryName($finalPath)
    if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) {
        New-Item -ItemType Directory -Force -Path $parentDir | Out-Null
    }

    $outDoc = New-Object PdfSharp.Pdf.PdfDocument
    try {
        foreach ($imgFile in $sorted) {
            $sysImg = [System.Drawing.Image]::FromFile($imgFile)
            $ms = New-Object System.IO.MemoryStream
            try {
                Repair-ImageExifOrientation $sysImg
                # Réencode proprement en mémoire (gère PNG, BMP, GIF, TIFF, JPEG et EXIF)
                $ext = [System.IO.Path]::GetExtension($imgFile).ToLowerInvariant()
                if ($ext -in @(".jpg", ".jpeg")) {
                    $sysImg.Save($ms, [System.Drawing.Imaging.ImageFormat]::Jpeg)
                } else {
                    $sysImg.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
                }
                $ms.Position = 0

                $xImg = [PdfSharp.Drawing.XImage]::FromStream($ms)
                try {
                    $page = $outDoc.AddPage()
                    $page.Width  = [PdfSharp.Drawing.XUnit]::FromPoint($xImg.PointWidth)
                    $page.Height = [PdfSharp.Drawing.XUnit]::FromPoint($xImg.PointHeight)

                    $gfx = [PdfSharp.Drawing.XGraphics]::FromPdfPage($page)
                    try {
                        $gfx.DrawImage($xImg, 0, 0, $page.Width.Point, $page.Height.Point)
                    } finally {
                        $gfx.Dispose()
                    }
                } finally {
                    $xImg.Dispose()
                }
            } finally {
                $ms.Dispose()
                $sysImg.Dispose()
            }
        }
        $outDoc.Save($finalPath)
    } finally {
        $outDoc.Dispose()
    }

    return $finalPath
}

# ============================================================================
# Collecteur multi-instances (menu contextuel Windows avec sélection multiple)
# ============================================================================

function Get-BatchKey([string]$ActionName, [string]$FilePath) {
    $parent = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($FilePath)).ToLowerInvariant()
    $raw    = "$ActionName|$parent"
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($raw)
        $hash  = $sha.ComputeHash($bytes)
        return ([BitConverter]::ToString($hash) -replace '-', '').Substring(0, 16).ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Collect-ContextBatchFiles {
    param(
        [string]$ActionName,
        [string]$FilePath,
        [int]$DebounceMs = 450,
        [int]$MaxWaitMs = 5000
    )

    $resolved  = [System.IO.Path]::GetFullPath($FilePath)
    $batchRoot = Join-Path ([System.IO.Path]::GetTempPath()) "pdfoneclick_batches"
    if (-not (Test-Path -LiteralPath $batchRoot)) {
        New-Item -ItemType Directory -Force -Path $batchRoot | Out-Null
    }

    $key       = Get-BatchKey $ActionName $resolved
    $queueFile = Join-Path $batchRoot ("{0}.queue" -f $key)
    $mutexName = "Local\PDFOneClick_Batch_$key"

    $mutex = New-Object System.Threading.Mutex($false, $mutexName)
    $isLeader = $false
    try {
        $acquired = $false
        try {
            $acquired = $mutex.WaitOne(5000)
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
        if (-not $acquired) {
            throw "Impossible de synchroniser la sélection multiple."
        }
        try {
            $isLeader = -not (Test-Path -LiteralPath $queueFile)
            [System.IO.File]::AppendAllText($queueFile, "$resolved`r`n", [System.Text.Encoding]::UTF8)
        } finally {
            $mutex.ReleaseMutex()
        }

        if (-not $isLeader) {
            return $null
        }

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($sw.ElapsedMilliseconds -lt $MaxWaitMs) {
            Start-Sleep -Milliseconds 50
            if (-not (Test-Path -LiteralPath $queueFile)) {
                return ,@()
            }
            $lastWrite = [System.IO.File]::GetLastWriteTimeUtc($queueFile)
            $idleMs = ([DateTime]::UtcNow - $lastWrite).TotalMilliseconds
            if ($idleMs -ge $DebounceMs) {
                break
            }
        }

        $acquired = $false
        try {
            $acquired = $mutex.WaitOne(5000)
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
        $lines = @()
        try {
            if (Test-Path -LiteralPath $queueFile) {
                $lines = [System.IO.File]::ReadAllLines($queueFile, [System.Text.Encoding]::UTF8)
                Remove-Item -LiteralPath $queueFile -Force -ErrorAction SilentlyContinue
            }
        } finally {
            if ($acquired) { $mutex.ReleaseMutex() }
        }

        $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $result = New-Object System.Collections.Generic.List[string]
        foreach ($line in $lines) {
            $trimmed = $line.Trim()
            if ($trimmed -ne "" -and $seen.Add($trimmed)) {
                $result.Add($trimmed)
            }
        }
        return ,$result.ToArray()
    } finally {
        $mutex.Dispose()
    }
}

# ============================================================================
# Installation / Désinstallation HKCU (zéro droit administrateur)
# ============================================================================

function Test-ContextMenuInstalled {
    $mergeCmd = Join-Path $PdfShellBaseKey "$MergeKeyName\command"
    $splitCmd = Join-Path $PdfShellBaseKey "$SplitKeyName\command"
    $imgCmd   = "HKCU:\Software\Classes\SystemFileAssociations\.jpg\shell\$ImgKeyName\command"
    return (Test-Path $mergeCmd) -and (Test-Path $splitCmd) -and (Test-Path $imgCmd)
}

function Install-PdfOneClick {
    $srcLauncher = Join-Path $ScriptDir "launcher.vbs"
    $srcScript   = Join-Path $ScriptDir "pdfoneclick.ps1"

    if (-not (Test-Path -LiteralPath $DllPath)) {
        throw "PdfSharp.dll introuvable : $DllPath"
    }

    $destLib = Join-Path $InstallDir "lib"
    New-Item -ItemType Directory -Force -Path $destLib | Out-Null

    $sameDir = ([System.IO.Path]::GetFullPath($ScriptDir).TrimEnd('\').ToLowerInvariant() -eq
                [System.IO.Path]::GetFullPath($InstallDir).TrimEnd('\').ToLowerInvariant())

    if (-not $sameDir) {
        Copy-Item -LiteralPath $srcScript   -Destination (Join-Path $InstallDir "pdfoneclick.ps1") -Force
        Copy-Item -LiteralPath $srcLauncher -Destination (Join-Path $InstallDir "launcher.vbs") -Force
        Copy-Item -LiteralPath $DllPath     -Destination (Join-Path $destLib "PdfSharp.dll") -Force
        if (Test-Path -LiteralPath $IconPath) {
            Copy-Item -LiteralPath $IconPath -Destination (Join-Path $InstallDir "pdfoneclick.ico") -Force
        }
    }

    # Supprime le Mark of the Web (Zone.Identifier) sur les fichiers installés
    Get-ChildItem -Path $InstallDir -Recurse -File | ForEach-Object {
        try { Unblock-File -Path $_.FullName -ErrorAction SilentlyContinue } catch {}
    }

    $installedLauncher = Join-Path $InstallDir "launcher.vbs"
    $installedIcon     = Join-Path $InstallDir "pdfoneclick.ico"
    $menuIcon          = if (Test-Path -LiteralPath $installedIcon) { $installedIcon } else { "shell32.dll,70" }

    # 1. PDF : Fusionner les PDF (sélection multiple)
    $mergeKey    = Join-Path $PdfShellBaseKey $MergeKeyName
    $mergeCmdKey = Join-Path $mergeKey "command"
    New-Item -Path $mergeCmdKey -Force | Out-Null
    Set-ItemProperty -Path $mergeKey    -Name "(Default)"        -Value "Fusionner les PDF (PDFOneClick)"
    Set-ItemProperty -Path $mergeKey    -Name "Icon"             -Value $menuIcon
    Set-ItemProperty -Path $mergeKey    -Name "MultiSelectModel" -Value "Player"
    Set-ItemProperty -Path $mergeCmdKey -Name "(Default)"        -Value "wscript.exe `"$installedLauncher`" merge `"%1`""

    # 2. PDF : Couper / Extraire des pages (fichier unique)
    $splitKey    = Join-Path $PdfShellBaseKey $SplitKeyName
    $splitCmdKey = Join-Path $splitKey "command"
    New-Item -Path $splitCmdKey -Force | Out-Null
    Set-ItemProperty -Path $splitKey    -Name "(Default)"        -Value "Couper / Extraire des pages (PDFOneClick)"
    Set-ItemProperty -Path $splitKey    -Name "Icon"             -Value $menuIcon
    Set-ItemProperty -Path $splitKey    -Name "MultiSelectModel" -Value "Single"
    Set-ItemProperty -Path $splitCmdKey -Name "(Default)"        -Value "wscript.exe `"$installedLauncher`" split `"%1`""

    # 3. Images -> PDF (1 ou plusieurs images)
    foreach ($ext in $ImageExtensions) {
        $imgKey    = "HKCU:\Software\Classes\SystemFileAssociations\$ext\shell\$ImgKeyName"
        $imgCmdKey = Join-Path $imgKey "command"
        New-Item -Path $imgCmdKey -Force | Out-Null
        Set-ItemProperty -Path $imgKey    -Name "(Default)"        -Value "Convertir en PDF (PDFOneClick)"
        Set-ItemProperty -Path $imgKey    -Name "Icon"             -Value $menuIcon
        Set-ItemProperty -Path $imgKey    -Name "MultiSelectModel" -Value "Player"
        Set-ItemProperty -Path $imgCmdKey -Name "(Default)"        -Value "wscript.exe `"$installedLauncher`" img2pdf `"%1`""
    }

    # Autoriser le menu contextuel au-delà de 15 fichiers sélectionnés
    if (-not (Test-Path $ExplorerKey)) {
        New-Item -Path $ExplorerKey -Force | Out-Null
    }
    $currentLimit = $null
    try {
        $currentLimit = Get-ItemPropertyValue -Path $ExplorerKey -Name "MultipleInvokePromptMinimum" -ErrorAction Stop
    } catch {}
    if ($null -eq $currentLimit -or [int]$currentLimit -lt $MinMultiSelect) {
        Set-ItemProperty -Path $ExplorerKey -Name "MultipleInvokePromptMinimum" -Type DWord -Value $MinMultiSelect
    }

    # 4. Entrée dans "Applications installées" Windows (HKCU, sans droits admin)
    $uninstallKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PDFOneClick"
    if (-not (Test-Path $uninstallKey)) {
        New-Item -Path $uninstallKey -Force | Out-Null
    }
    Set-ItemProperty -Path $uninstallKey -Name "DisplayName"     -Value "PDFOneClick"
    Set-ItemProperty -Path $uninstallKey -Name "DisplayVersion"  -Value $AppVersion
    Set-ItemProperty -Path $uninstallKey -Name "Publisher"       -Value "PDFOneClick (Open Source)"
    Set-ItemProperty -Path $uninstallKey -Name "InstallLocation" -Value $InstallDir
    Set-ItemProperty -Path $uninstallKey -Name "DisplayIcon"     -Value $menuIcon
    Set-ItemProperty -Path $uninstallKey -Name "UninstallString" -Value "wscript.exe `"$installedLauncher`" uninstall"
    Set-ItemProperty -Path $uninstallKey -Name "NoModify"        -Type DWord -Value 1
    Set-ItemProperty -Path $uninstallKey -Name "NoRepair"        -Type DWord -Value 1

    # 5. Raccourci dans le Menu Démarrer utilisateur (pour retrouver facilement la fenêtre ou désinstaller)
    try {
        $startMenuDir = [Environment]::GetFolderPath("Programs")
        if ($startMenuDir -and (Test-Path -LiteralPath $startMenuDir)) {
            $lnkPath = Join-Path $startMenuDir "PDFOneClick.lnk"
            $wsh = New-Object -ComObject WScript.Shell
            $sc  = $wsh.CreateShortcut($lnkPath)
            $sc.TargetPath       = "wscript.exe"
            $sc.Arguments        = "`"$installedLauncher`" gui"
            $sc.WorkingDirectory = $InstallDir
            $sc.IconLocation     = $menuIcon
            $sc.Description      = "Gérer ou désinstaller PDFOneClick"
            $sc.Save()
        }
    } catch {}
}

function Uninstall-PdfOneClick {
    foreach ($name in @($MergeKeyName, $SplitKeyName)) {
        $keyPath = Join-Path $PdfShellBaseKey $name
        if (Test-Path $keyPath) {
            Remove-Item -Path $keyPath -Recurse -Force
        }
    }
    foreach ($ext in $ImageExtensions) {
        $imgKey = "HKCU:\Software\Classes\SystemFileAssociations\$ext\shell\$ImgKeyName"
        if (Test-Path $imgKey) {
            Remove-Item -Path $imgKey -Recurse -Force
        }
    }
    $uninstallKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PDFOneClick"
    if (Test-Path $uninstallKey) {
        Remove-Item -Path $uninstallKey -Recurse -Force
    }
    try {
        $startMenuDir = [Environment]::GetFolderPath("Programs")
        if ($startMenuDir) {
            $lnkPath = Join-Path $startMenuDir "PDFOneClick.lnk"
            if (Test-Path -LiteralPath $lnkPath) {
                Remove-Item -LiteralPath $lnkPath -Force -ErrorAction SilentlyContinue
            }
        }
    } catch {}
    if (Test-Path -LiteralPath $InstallDir) {
        try {
            Remove-Item -LiteralPath $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
        } catch {}
    }
}

# ============================================================================
# Interfaces graphiques Windows Forms (lumineuses, gaies et accueillantes)
# ============================================================================

function New-FeatureIcon([string]$Kind, [int]$Size = 36, [System.Drawing.Color]$BgColor, [System.Drawing.Color]$AccentColor) {
    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.Size = New-Object System.Drawing.Size($Size, $Size)
    $pic.BackColor = $BgColor

    $bmp = New-Object System.Drawing.Bitmap($Size, $Size)
    $g   = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear($BgColor)

    $circleBrush = New-Object System.Drawing.SolidBrush($AccentColor)
    $g.FillEllipse($circleBrush, 1, 1, $Size - 2, $Size - 2)

    $whitePen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 2.2)
    $whiteBrush = [System.Drawing.Brushes]::White

    switch ($Kind) {
        "merge" {
            # Deux petites feuilles qui se rejoignent
            $g.DrawRectangle($whitePen, 9, 10, 10, 13)
            $g.FillRectangle($whiteBrush, 16, 13, 10, 13)
        }
        "split" {
            # Feuille coupée en deux par une ligne pointillée
            $g.FillRectangle($whiteBrush, 10, 9, 16, 7)
            $g.FillRectangle($whiteBrush, 10, 20, 16, 7)
            $dashPen = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 2.0)
            $dashPen.DashStyle = [System.Drawing.Drawing2D.DashStyle]::Dash
            $g.DrawLine($dashPen, 6, 18, 30, 18)
            $dashPen.Dispose()
        }
        "image" {
            # Cadre photo avec petite montagne et soleil
            $g.DrawRectangle($whitePen, 9, 10, 18, 15)
            $g.FillEllipse($whiteBrush, 12, 13, 4, 4)
            $pts = [System.Drawing.Point[]]@(
                (New-Object System.Drawing.Point(10, 24)),
                (New-Object System.Drawing.Point(16, 17)),
                (New-Object System.Drawing.Point(21, 21)),
                (New-Object System.Drawing.Point(24, 18)),
                (New-Object System.Drawing.Point(26, 24))
            )
            $g.FillPolygon($whiteBrush, $pts)
        }
    }

    $whitePen.Dispose()
    $circleBrush.Dispose()
    $g.Dispose()

    $pic.Image = $bmp
    return $pic
}

function Show-InstallerGui {
    Initialize-WinForms

    # Palette lumineuse et joyeuse
    $cGradStart   = [System.Drawing.Color]::FromArgb(244, 63, 94)    # Rose corail
    $cGradEnd     = [System.Drawing.Color]::FromArgb(251, 146, 60)   # Orange pêche chaleureux
    $cBtnPrimary  = [System.Drawing.Color]::FromArgb(16, 185, 129)   # Vert émeraude gai
    $cBtnHover    = [System.Drawing.Color]::FromArgb(5, 150, 105)
    $cBg          = [System.Drawing.Color]::FromArgb(255, 251, 247)  # Crème très doux
    $cText        = [System.Drawing.Color]::FromArgb(30, 41, 59)
    $cMuted       = [System.Drawing.Color]::FromArgb(100, 116, 139)

    $cSuccessBg   = [System.Drawing.Color]::FromArgb(209, 250, 229)
    $cSuccessFg   = [System.Drawing.Color]::FromArgb(6, 95, 70)
    $cInfoBg      = [System.Drawing.Color]::FromArgb(224, 242, 254)
    $cInfoFg      = [System.Drawing.Color]::FromArgb(7, 89, 133)
    $cDangerBg    = [System.Drawing.Color]::FromArgb(254, 226, 226)
    $cDangerFg    = [System.Drawing.Color]::FromArgb(153, 27, 27)

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "PDFOneClick v$AppVersion — Vos outils PDF en un clic !"
    $form.ClientSize = New-Object System.Drawing.Size(580, 520)
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $form.MaximizeBox = $false
    $form.BackColor = $cBg
    $form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    if (Test-Path -LiteralPath $IconPath) {
        try { $form.Icon = New-Object System.Drawing.Icon($IconPath) } catch {}
    }

    # En-tête en dégradé joyeux + bulles décoratives douces
    $header = New-Object System.Windows.Forms.Panel
    $header.Dock = [System.Windows.Forms.DockStyle]::Top
    $header.Height = 96
    $header.Add_Paint({
        param($sender, $e)
        $rect = $sender.ClientRectangle
        $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $cGradStart, $cGradEnd, 15.0)
        $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $e.Graphics.FillRectangle($grad, $rect)
        $grad.Dispose()

        # Cercles décoratifs translucides pour une touche gaie
        $b1 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(35, 255, 255, 255))
        $b2 = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(25, 255, 255, 255))
        $e.Graphics.FillEllipse($b1, 470, -25, 110, 110)
        $e.Graphics.FillEllipse($b2, 515, 45, 75, 75)
        $e.Graphics.FillEllipse($b2, 415, 58, 46, 46)
        $b1.Dispose()
        $b2.Dispose()

        # Petite icône feuille blanche à gauche
        $pts = [System.Drawing.Point[]]@(
            (New-Object System.Drawing.Point(26, 22)),
            (New-Object System.Drawing.Point(56, 22)),
            (New-Object System.Drawing.Point(68, 34)),
            (New-Object System.Drawing.Point(68, 72)),
            (New-Object System.Drawing.Point(26, 72))
        )
        $e.Graphics.FillPolygon([System.Drawing.Brushes]::White, $pts)
        $foldB = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(254, 215, 170))
        $fpts = [System.Drawing.Point[]]@(
            (New-Object System.Drawing.Point(56, 22)),
            (New-Object System.Drawing.Point(56, 34)),
            (New-Object System.Drawing.Point(68, 34))
        )
        $e.Graphics.FillPolygon($foldB, $fpts)
        $foldB.Dispose()

        $lineB = New-Object System.Drawing.SolidBrush($cGradStart)
        $e.Graphics.FillRectangle($lineB, 34, 43, 24, 4)
        $e.Graphics.FillRectangle($lineB, 34, 52, 18, 4)
        $e.Graphics.FillRectangle($lineB, 34, 61, 12, 4)
        $lineB.Dispose()
    })
    $form.Controls.Add($header)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = "PDFOneClick"
    $lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 18, [System.Drawing.FontStyle]::Bold)
    $lblTitle.ForeColor = [System.Drawing.Color]::White
    $lblTitle.BackColor = [System.Drawing.Color]::Transparent
    $lblTitle.Location = New-Object System.Drawing.Point(84, 18)
    $lblTitle.AutoSize = $true
    $header.Controls.Add($lblTitle)

    $lblSub = New-Object System.Windows.Forms.Label
    $lblSub.Text = "Vos 3 outils PDF du quotidien dans le clic droit — simple, rapide et sans droits admin !"
    $lblSub.Font = New-Object System.Drawing.Font("Segoe UI", 9.2)
    $lblSub.ForeColor = [System.Drawing.Color]::FromArgb(255, 247, 237)
    $lblSub.BackColor = [System.Drawing.Color]::Transparent
    $lblSub.Location = New-Object System.Drawing.Point(86, 54)
    $lblSub.AutoSize = $true
    $header.Controls.Add($lblSub)

    # Bandeau statut
    $statusPanel = New-Object System.Windows.Forms.Panel
    $statusPanel.Location = New-Object System.Drawing.Point(22, 112)
    $statusPanel.Size = New-Object System.Drawing.Size(536, 56)
    $statusPanel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $form.Controls.Add($statusPanel)

    $lblStatusHead = New-Object System.Windows.Forms.Label
    $lblStatusHead.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
    $lblStatusHead.Location = New-Object System.Drawing.Point(14, 8)
    $lblStatusHead.Size = New-Object System.Drawing.Size(508, 20)
    $statusPanel.Controls.Add($lblStatusHead)

    $lblStatusDesc = New-Object System.Windows.Forms.Label
    $lblStatusDesc.Font = New-Object System.Drawing.Font("Segoe UI", 8.8)
    $lblStatusDesc.Location = New-Object System.Drawing.Point(14, 30)
    $lblStatusDesc.Size = New-Object System.Drawing.Size(508, 18)
    $statusPanel.Controls.Add($lblStatusDesc)

    # Boutons d'action
    $btnInstall = New-Object System.Windows.Forms.Button
    $btnInstall.Location = New-Object System.Drawing.Point(22, 180)
    $btnInstall.Size = New-Object System.Drawing.Size(396, 44)
    $btnInstall.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnInstall.FlatAppearance.BorderSize = 0
    $btnInstall.FlatAppearance.MouseOverBackColor = $cBtnHover
    $btnInstall.BackColor = $cBtnPrimary
    $btnInstall.ForeColor = [System.Drawing.Color]::White
    $btnInstall.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $btnInstall.Cursor = [System.Windows.Forms.Cursors]::Hand
    $form.Controls.Add($btnInstall)

    $btnUninstall = New-Object System.Windows.Forms.Button
    $btnUninstall.Text = "Désinstaller"
    $btnUninstall.Location = New-Object System.Drawing.Point(428, 180)
    $btnUninstall.Size = New-Object System.Drawing.Size(130, 44)
    $btnUninstall.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnUninstall.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(203, 213, 225)
    $btnUninstall.BackColor = [System.Drawing.Color]::White
    $btnUninstall.ForeColor = $cMuted
    $btnUninstall.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $btnUninstall.Cursor = [System.Windows.Forms.Cursors]::Hand
    $form.Controls.Add($btnUninstall)

    # 3 jolies cartes colorées pour les 3 fonctionnalités
    $cards = @(
        @{
            Kind   = "merge"
            Title  = "Fusionner plusieurs PDF"
            Desc   = "Sélectionnez 2 PDF ou plus -> Clic droit -> « Fusionner les PDF ». Un nouveau fichier est créé aussitôt, sans toucher aux originaux."
            Bg     = [System.Drawing.Color]::FromArgb(245, 243, 255)   # Lavande doux
            Accent = [System.Drawing.Color]::FromArgb(124, 58, 237)    # Violet vif
            Y      = 240
        },
        @{
            Kind   = "split"
            Title  = "Couper / Extraire des pages"
            Desc   = "Clic droit sur 1 PDF -> « Couper / Extraire des pages ». Appuyez sur Entrée pour extraire page par page, ou saisissez des plages (ex. 1-3, 5)."
            Bg     = [System.Drawing.Color]::FromArgb(255, 247, 237)   # Pêche doux
            Accent = [System.Drawing.Color]::FromArgb(234, 88, 12)     # Orange vif
            Y      = 316
        },
        @{
            Kind   = "image"
            Title  = "Transformer une ou plusieurs images en PDF"
            Desc   = "Clic droit sur une photo (JPG, PNG, BMP...) ou plusieurs images -> « Convertir en PDF » pour obtenir un PDF propre en un clic !"
            Bg     = [System.Drawing.Color]::FromArgb(236, 253, 245)   # Menthe doux
            Accent = [System.Drawing.Color]::FromArgb(5, 150, 105)     # Émeraude vif
            Y      = 392
        }
    )

    foreach ($c in $cards) {
        $panel = New-Object System.Windows.Forms.Panel
        $panel.Location = New-Object System.Drawing.Point(22, $c.Y)
        $panel.Size = New-Object System.Drawing.Size(536, 66)
        $panel.BackColor = $c.Bg
        $panel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
        $form.Controls.Add($panel)

        $icon = New-FeatureIcon -Kind $c.Kind -Size 38 -BgColor $c.Bg -AccentColor $c.Accent
        $icon.Location = New-Object System.Drawing.Point(12, 13)
        $panel.Controls.Add($icon)

        $tLbl = New-Object System.Windows.Forms.Label
        $tLbl.Text = $c.Title
        $tLbl.Font = New-Object System.Drawing.Font("Segoe UI", 9.8, [System.Drawing.FontStyle]::Bold)
        $tLbl.ForeColor = $c.Accent
        $tLbl.BackColor = $c.Bg
        $tLbl.Location = New-Object System.Drawing.Point(62, 8)
        $tLbl.AutoSize = $true
        $panel.Controls.Add($tLbl)

        $dLbl = New-Object System.Windows.Forms.Label
        $dLbl.Text = $c.Desc
        $dLbl.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
        $dLbl.ForeColor = $cText
        $dLbl.BackColor = $c.Bg
        $dLbl.Location = New-Object System.Drawing.Point(62, 28)
        $dLbl.Size = New-Object System.Drawing.Size(462, 32)
        $panel.Controls.Add($dLbl)
    }

    # Note Windows 11 + bouton Vérifier les mises à jour
    $lblWin11 = New-Object System.Windows.Forms.Label
    $lblWin11.Text = "Astuce Windows 11 : clic droit -> « Afficher plus d'options » (ou Maj + Clic droit)."
    $lblWin11.Font = New-Object System.Drawing.Font("Segoe UI", 8.1)
    $lblWin11.ForeColor = $cMuted
    $lblWin11.Location = New-Object System.Drawing.Point(22, 476)
    $lblWin11.Size = New-Object System.Drawing.Size(370, 30)
    $form.Controls.Add($lblWin11)

    $btnUpdate = New-Object System.Windows.Forms.Button
    $btnUpdate.Text = "Vérifier les mises à jour"
    $btnUpdate.Location = New-Object System.Drawing.Point(398, 472)
    $btnUpdate.Size = New-Object System.Drawing.Size(160, 30)
    $btnUpdate.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnUpdate.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(203, 213, 225)
    $btnUpdate.BackColor = [System.Drawing.Color]::White
    $btnUpdate.ForeColor = $cInfoFg
    $btnUpdate.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $btnUpdate.Cursor = [System.Windows.Forms.Cursors]::Hand
    $form.Controls.Add($btnUpdate)

    $btnUpdate.Add_Click({
        $btnUpdate.Enabled = $false
        $btnUpdate.Text = "Vérification..."
        [System.Windows.Forms.Application]::DoEvents()
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $headers = @{ "User-Agent" = "PDFOneClick/$AppVersion" }
            $resp = Invoke-RestMethod -Uri $GitHubLatestReleaseApi -Headers $headers -TimeoutSec 6 -ErrorAction Stop
            $tag = ([string]$resp.tag_name).TrimStart("v", "V")
            $latestVer  = [version]$tag
            $currentVer = [version]$AppVersion
            if ($latestVer -gt $currentVer) {
                $ans = [System.Windows.Forms.MessageBox]::Show(
                    "Une nouvelle version de PDFOneClick (v$tag) est disponible sur GitHub !`n(Vous utilisez actuellement la version v$AppVersion.)`n`nVoulez-vous ouvrir la page de téléchargement ?",
                    "Mise à jour disponible — PDFOneClick",
                    [System.Windows.Forms.MessageBoxButtons]::YesNo,
                    [System.Windows.Forms.MessageBoxIcon]::Information
                )
                if ($ans -eq [System.Windows.Forms.DialogResult]::Yes -and $resp.html_url) {
                    Start-Process $resp.html_url
                }
            } else {
                Show-InfoBox "PDFOneClick est à jour" "Bravo ! Vous utilisez déjà la dernière version (v$AppVersion)."
            }
        } catch {
            Show-InfoBox "Vérification impossible" "Impossible de contacter GitHub pour le moment (poste hors-ligne ou proxy réseau).`n`nVous pouvez vérifier manuellement sur :`nhttps://github.com/lefaune/pdfoneclick/releases"
        } finally {
            $btnUpdate.Text = "Vérifier les mises à jour"
            $btnUpdate.Enabled = $true
        }
    })

    $refreshStatus = {
        param([string]$Mode = "auto", [string]$CustomHead = "", [string]$CustomDesc = "")
        $installed = Test-ContextMenuInstalled
        if ($Mode -eq "error") {
            $statusPanel.BackColor = $cDangerBg
            $lblStatusHead.ForeColor = $cDangerFg
            $lblStatusDesc.ForeColor = $cDangerFg
            $lblStatusHead.Text = $CustomHead
            $lblStatusDesc.Text = $CustomDesc
        } elseif ($Mode -eq "installed" -or ($Mode -eq "auto" -and $installed)) {
            $statusPanel.BackColor = $cSuccessBg
            $lblStatusHead.ForeColor = $cSuccessFg
            $lblStatusDesc.ForeColor = $cSuccessFg
            $lblStatusHead.Text = if ($CustomHead) { $CustomHead } else { "C'est tout bon ! PDFOneClick est installé dans votre clic droit" }
            $lblStatusDesc.Text = if ($CustomDesc) { $CustomDesc } else { "Fermez cette fenêtre et faites un clic droit sur vos PDF ou images." }
        } else {
            $statusPanel.BackColor = $cInfoBg
            $lblStatusHead.ForeColor = $cInfoFg
            $lblStatusDesc.ForeColor = $cInfoFg
            $lblStatusHead.Text = if ($CustomHead) { $CustomHead } else { "Prêt à installer en un clic sur votre session Windows" }
            $lblStatusDesc.Text = if ($CustomDesc) { $CustomDesc } else { "Aucun mot de passe administrateur ni logiciel à installer." }
        }

        if ($installed) {
            $btnInstall.Text = "Mettre à jour / Réinstaller"
            $btnUninstall.Enabled = $true
        } else {
            $btnInstall.Text = "Installer dans le menu clic droit"
            $btnUninstall.Enabled = $false
        }
    }

    $btnInstall.Add_Click({
        try {
            Install-PdfOneClick
            & $refreshStatus "installed" "Bravo ! Installation réussie !" "Vos 3 outils (Fusionner, Couper, Image -> PDF) sont prêts au clic droit."
        } catch {
            & $refreshStatus "error" "Oups, erreur lors de l'installation" $_.Exception.Message
        }
    })

    $btnUninstall.Add_Click({
        try {
            Uninstall-PdfOneClick
            & $refreshStatus "auto" "PDFOneClick a été désinstallé" "Les entrées du menu clic droit ont été retirées proprement."
        } catch {
            & $refreshStatus "error" "Erreur lors de la désinstallation" $_.Exception.Message
        }
    })

    & $refreshStatus
    $form.ShowDialog() | Out-Null
}

function Show-SplitDialog([string]$FileName, [int]$TotalPages) {
    Initialize-WinForms

    $cGradStart   = [System.Drawing.Color]::FromArgb(244, 63, 94)
    $cGradEnd     = [System.Drawing.Color]::FromArgb(251, 146, 60)
    $cBtnPrimary  = [System.Drawing.Color]::FromArgb(234, 88, 12)
    $cBtnHover    = [System.Drawing.Color]::FromArgb(194, 65, 12)
    $cBg          = [System.Drawing.Color]::FromArgb(255, 251, 247)
    $cText        = [System.Drawing.Color]::FromArgb(30, 41, 59)
    $cMuted       = [System.Drawing.Color]::FromArgb(100, 116, 139)

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "PDFOneClick — Couper / Extraire des pages"
    $form.ClientSize = New-Object System.Drawing.Size(500, 322)
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.TopMost = $true
    $form.BackColor = $cBg
    $form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    if (Test-Path -LiteralPath $IconPath) {
        try { $form.Icon = New-Object System.Drawing.Icon($IconPath) } catch {}
    }

    # En-tête dégradé
    $header = New-Object System.Windows.Forms.Panel
    $header.Dock = [System.Windows.Forms.DockStyle]::Top
    $header.Height = 68
    $header.Add_Paint({
        param($sender, $e)
        $rect = $sender.ClientRectangle
        $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $cGradStart, $cGradEnd, 15.0)
        $e.Graphics.FillRectangle($grad, $rect)
        $grad.Dispose()
    })
    $form.Controls.Add($header)

    $lblHead = New-Object System.Windows.Forms.Label
    $lblHead.Text = "Couper / Extraire des pages"
    $lblHead.Font = New-Object System.Drawing.Font("Segoe UI", 12.5, [System.Drawing.FontStyle]::Bold)
    $lblHead.ForeColor = [System.Drawing.Color]::White
    $lblHead.BackColor = [System.Drawing.Color]::Transparent
    $lblHead.Location = New-Object System.Drawing.Point(20, 10)
    $lblHead.AutoSize = $true
    $header.Controls.Add($lblHead)

    $pageWord = if ($TotalPages -eq 1) { "page" } else { "pages" }
    $lblFile = New-Object System.Windows.Forms.Label
    $lblFile.Text = "$FileName  •  $TotalPages $pageWord"
    $lblFile.Font = New-Object System.Drawing.Font("Segoe UI", 8.8)
    $lblFile.ForeColor = [System.Drawing.Color]::FromArgb(255, 247, 237)
    $lblFile.BackColor = [System.Drawing.Color]::Transparent
    $lblFile.Location = New-Object System.Drawing.Point(21, 38)
    $lblFile.Size = New-Object System.Drawing.Size(455, 20)
    $header.Controls.Add($lblFile)

    # Contenu
    $lblPrompt = New-Object System.Windows.Forms.Label
    $lblPrompt.Text = "Quelles pages souhaitez-vous couper / extraire ?"
    $lblPrompt.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
    $lblPrompt.ForeColor = $cText
    $lblPrompt.Location = New-Object System.Drawing.Point(20, 84)
    $lblPrompt.AutoSize = $true
    $form.Controls.Add($lblPrompt)

    $lblHint = New-Object System.Windows.Forms.Label
    $lblHint.Text = "Laissez vide et appuyez sur Entrée pour extraire chaque page une par une (par défaut)."
    $lblHint.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $lblHint.ForeColor = $cMuted
    $lblHint.Location = New-Object System.Drawing.Point(20, 107)
    $lblHint.AutoSize = $true
    $form.Controls.Add($lblHint)

    $txtSpec = New-Object System.Windows.Forms.TextBox
    $txtSpec.Font = New-Object System.Drawing.Font("Segoe UI", 11)
    $txtSpec.Location = New-Object System.Drawing.Point(20, 130)
    $txtSpec.Size = New-Object System.Drawing.Size(460, 28)
    $form.Controls.Add($txtSpec)

    $lblEx = New-Object System.Windows.Forms.Label
    $lblEx.Text = "Exemples :  1-3, 4-6  (2 PDF)   •   2, 5, 8  (3 PDF)   •   3-  (de la page 3 à la fin)"
    $lblEx.Font = New-Object System.Drawing.Font("Segoe UI", 8.2)
    $lblEx.ForeColor = $cMuted
    $lblEx.Location = New-Object System.Drawing.Point(20, 162)
    $lblEx.AutoSize = $true
    $form.Controls.Add($lblEx)

    $cbSubfolder = New-Object System.Windows.Forms.CheckBox
    $cbSubfolder.Text = "Placer les fichiers créés dans un sous-dossier"
    $cbSubfolder.Checked = $true
    $cbSubfolder.Location = New-Object System.Drawing.Point(20, 188)
    $cbSubfolder.AutoSize = $true
    $form.Controls.Add($cbSubfolder)

    $cbOpenFolder = New-Object System.Windows.Forms.CheckBox
    $cbOpenFolder.Text = "Ouvrir le dossier automatiquement une fois terminé"
    $cbOpenFolder.Checked = $true
    $cbOpenFolder.Location = New-Object System.Drawing.Point(20, 212)
    $cbOpenFolder.AutoSize = $true
    $form.Controls.Add($cbOpenFolder)

    $cbSingle = New-Object System.Windows.Forms.CheckBox
    $cbSingle.Text = "Regrouper toutes les pages choisies dans un seul PDF"
    $cbSingle.Checked = $false
    $cbSingle.Location = New-Object System.Drawing.Point(20, 236)
    $cbSingle.AutoSize = $true
    $form.Controls.Add($cbSingle)

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = "Couper / Extraire"
    $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btnOk.Location = New-Object System.Drawing.Point(330, 272)
    $btnOk.Size = New-Object System.Drawing.Size(150, 36)
    $btnOk.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnOk.FlatAppearance.BorderSize = 0
    $btnOk.FlatAppearance.MouseOverBackColor = $cBtnHover
    $btnOk.BackColor = $cBtnPrimary
    $btnOk.ForeColor = [System.Drawing.Color]::White
    $btnOk.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $btnOk.Cursor = [System.Windows.Forms.Cursors]::Hand
    $form.Controls.Add($btnOk)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = "Annuler"
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $btnCancel.Location = New-Object System.Drawing.Point(225, 272)
    $btnCancel.Size = New-Object System.Drawing.Size(95, 36)
    $btnCancel.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnCancel.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(203, 213, 225)
    $btnCancel.BackColor = [System.Drawing.Color]::White
    $btnCancel.ForeColor = $cMuted
    $btnCancel.Cursor = [System.Windows.Forms.Cursors]::Hand
    $form.Controls.Add($btnCancel)

    $form.AcceptButton = $btnOk
    $form.CancelButton = $btnCancel
    $form.Add_Shown({ $txtSpec.Focus() })

    $dialogRes = $form.ShowDialog()
    if ($dialogRes -ne [System.Windows.Forms.DialogResult]::OK) {
        return $null
    }

    return [pscustomobject]@{
        Spec          = $txtSpec.Text.Trim()
        UseSubfolder  = $cbSubfolder.Checked
        OpenFolder    = $cbOpenFolder.Checked
        CombineSingle = $cbSingle.Checked
    }
}

# ============================================================================
# Point d'entrée principal
# ============================================================================

switch ($Action) {
    "gui" {
        Show-InstallerGui
    }
    "install" {
        Install-PdfOneClick
        if (-not $NoGui) {
            Show-InfoBox "PDFOneClick" "Installation terminée avec succès !"
        }
    }
    "uninstall" {
        Uninstall-PdfOneClick
        if (-not $NoGui) {
            Show-InfoBox "PDFOneClick" "PDFOneClick a été désinstallé proprement."
        }
    }
    "merge" {
        $files = @($TargetArgs)
        if ($files.Count -eq 1 -and -not $NoContextBatch) {
            $collected = Collect-ContextBatchFiles -ActionName "merge" -FilePath $files[0]
            if ($null -eq $collected) {
                exit 0
            }
            $files = @($collected)
        }

        if ($files.Count -lt 2) {
            Show-InfoBox "PDFOneClick — Fusionner les PDF" "Veuillez sélectionner au moins 2 fichiers PDF pour les fusionner.`n(Maintenez Ctrl ou Maj pour sélectionner plusieurs fichiers.)"
            exit 1
        }

        try {
            $outFile = Invoke-MergePdfs -InputFiles $files -CustomOutput $OutputPath
            if ($NoGui) { Write-Output $outFile }
        } catch {
            Show-ErrorBox "PDFOneClick — Erreur de fusion" $_.Exception.Message
            exit 1
        }
    }
    "img2pdf" {
        $images = @($TargetArgs)
        if ($images.Count -eq 1 -and -not $NoContextBatch) {
            $collected = Collect-ContextBatchFiles -ActionName "img2pdf" -FilePath $images[0]
            if ($null -eq $collected) {
                exit 0
            }
            $images = @($collected)
        }

        if ($images.Count -lt 1) {
            Show-ErrorBox "PDFOneClick — Erreur" "Aucune image sélectionnée."
            exit 1
        }

        try {
            $outFile = Invoke-ImagesToPdf -InputImages $images -CustomOutput $OutputPath
            if ($NoGui) { Write-Output $outFile }
        } catch {
            Show-ErrorBox "PDFOneClick — Erreur de conversion" $_.Exception.Message
            exit 1
        }
    }
    "split" {
        if ($TargetArgs.Count -lt 1) {
            Show-ErrorBox "PDFOneClick — Erreur" "Aucun fichier PDF spécifié."
            exit 1
        }
        $pdfFile = $TargetArgs[0]
        if (-not (Test-Path -LiteralPath $pdfFile -PathType Leaf)) {
            Show-ErrorBox "PDFOneClick — Erreur" "Fichier introuvable : $pdfFile"
            exit 1
        }

        try {
            Initialize-PdfSharp
            $docCheck = [PdfSharp.Pdf.IO.PdfReader]::Open($pdfFile, [PdfSharp.Pdf.IO.PdfDocumentOpenMode]::InformationOnly)
            $totalPages = $docCheck.PageCount
            $docCheck.Dispose()
        } catch {
            Show-ErrorBox "PDFOneClick — Erreur de lecture" "Impossible de lire ce PDF :`n$($_.Exception.Message)"
            exit 1
        }

        $openFolder = $false
        if ($NoGui -or $PSBoundParameters.ContainsKey("Pages")) {
            $specVal       = if ($PSBoundParameters.ContainsKey("Pages")) { $Pages } else { "" }
            $useSub        = -not $NoSubfolder.IsPresent
            $combineSingle = $SingleFile.IsPresent
        } else {
            $choice = Show-SplitDialog -FileName ([System.IO.Path]::GetFileName($pdfFile)) -TotalPages $totalPages
            if ($null -eq $choice) {
                exit 0
            }
            $specVal       = $choice.Spec
            $useSub        = $choice.UseSubfolder
            $combineSingle = $choice.CombineSingle
            $openFolder    = $choice.OpenFolder
        }

        try {
            $created = Invoke-SplitPdf -InputFile $pdfFile -Spec $specVal -CustomOutputDir $OutputDir -UseSubfolder $useSub -CombineSingle $combineSingle
            if ($NoGui) {
                $created | ForEach-Object { Write-Output $_ }
            } elseif ($openFolder -and $created.Count -gt 0) {
                $destFolder = [System.IO.Path]::GetDirectoryName($created[0])
                Start-Process explorer.exe -ArgumentList "`"$destFolder`""
            }
        } catch {
            Show-ErrorBox "PDFOneClick — Erreur de découpage" $_.Exception.Message
            exit 1
        }
    }
}
