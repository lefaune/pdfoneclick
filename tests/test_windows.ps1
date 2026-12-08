#Requires -Version 5.1
<#
.SYNOPSIS
    Tests end-to-end sous Windows PowerShell 5.1 pour PDFOneClick (merge, split, img2pdf, multi-instance, HKCU).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$Script   = Join-Path $RepoRoot "windows\app\pdfoneclick.ps1"
$DllPath  = Join-Path $RepoRoot "windows\app\lib\PdfSharp.dll"

Add-Type -Path $DllPath
Add-Type -AssemblyName System.Drawing

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) {
        throw "ASSERTION FAILED: $Message"
    }
    Write-Host "  [OK] $Message" -ForegroundColor Green
}

function New-TestPdf([string]$Path, [int]$PageCount) {
    $doc = New-Object PdfSharp.Pdf.PdfDocument
    try {
        for ($i = 0; $i -lt $PageCount; $i++) {
            $page = $doc.AddPage()
            $page.Width  = [PdfSharp.Drawing.XUnit]::FromPoint(200)
            $page.Height = [PdfSharp.Drawing.XUnit]::FromPoint(200 + $i * 10)
        }
        $doc.Save($Path)
    } finally {
        $doc.Dispose()
    }
}

function Get-PdfPageCount([string]$Path) {
    $doc = [PdfSharp.Pdf.IO.PdfReader]::Open($Path, [PdfSharp.Pdf.IO.PdfDocumentOpenMode]::InformationOnly)
    try { return $doc.PageCount } finally { $doc.Dispose() }
}

function New-TestImage([string]$Path, [int]$Width, [int]$Height, [System.Drawing.Imaging.ImageFormat]$Format) {
    $bmp = New-Object System.Drawing.Bitmap($Width, $Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.Clear([System.Drawing.Color]::CornflowerBlue)
        $bmp.Save($Path, $Format)
    } finally {
        $g.Dispose()
        $bmp.Dispose()
    }
}

$WorkDir = Join-Path ([System.IO.Path]::GetTempPath()) ("pdfoneclick_test_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

try {
    Write-Host "1. Test fusion PDF (ordre naturel + non-ecrasement)..." -ForegroundColor Cyan
    $p10 = Join-Path $WorkDir "doc10.pdf"
    $p2  = Join-Path $WorkDir "doc2.pdf"
    $p1  = Join-Path $WorkDir "doc1.pdf"
    New-TestPdf $p10 1
    New-TestPdf $p2  2
    New-TestPdf $p1  3

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script merge $p10 $p2 $p1 -NoGui -NoContextBatch | Out-Null
    $merged1 = Join-Path $WorkDir "doc1_fusion.pdf"
    Assert-True (Test-Path $merged1) "doc1_fusion.pdf cree"
    Assert-True ((Get-PdfPageCount $merged1) -eq 6) "doc1_fusion.pdf contient 6 pages"

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script merge $p1 $p2 -NoGui -NoContextBatch | Out-Null
    $merged2 = Join-Path $WorkDir "doc1_fusion_2.pdf"
    Assert-True (Test-Path $merged2) "Non-ecrasement : doc1_fusion_2.pdf cree"

    Write-Host "2. Test decoupage PDF (par defaut page par page + plages)..." -ForegroundColor Cyan
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script split $merged1 -NoGui | Out-Null
    $pagesDir = Join-Path $WorkDir "doc1_fusion_pages"
    $splitFiles = @(Get-ChildItem -Path $pagesDir -Filter "*.pdf")
    Assert-True ($splitFiles.Count -eq 6) "Decoupage par defaut : 6 fichiers PDF crees"

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script split $merged1 -Pages "1-2, 4-6" -NoSubfolder -NoGui | Out-Null
    Assert-True (Test-Path (Join-Path $WorkDir "doc1_fusion_pages_01-02.pdf")) "Plage 1-2 creee"
    Assert-True (Test-Path (Join-Path $WorkDir "doc1_fusion_pages_04-06.pdf")) "Plage 4-6 creee"
    Assert-True ((Get-PdfPageCount (Join-Path $WorkDir "doc1_fusion_pages_04-06.pdf")) -eq 3) "Plage 4-6 contient 3 pages"

    Write-Host "3. Test conversion image(s) -> PDF..." -ForegroundColor Cyan
    $img1 = Join-Path $WorkDir "photo1.png"
    $img2 = Join-Path $WorkDir "photo2.jpg"
    New-TestImage $img1 320 200 ([System.Drawing.Imaging.ImageFormat]::Png)
    New-TestImage $img2 200 400 ([System.Drawing.Imaging.ImageFormat]::Jpeg)

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script img2pdf $img1 -NoGui -NoContextBatch | Out-Null
    $imgPdf1 = Join-Path $WorkDir "photo1.pdf"
    Assert-True (Test-Path $imgPdf1) "Image unique convertie en photo1.pdf"
    Assert-True ((Get-PdfPageCount $imgPdf1) -eq 1) "photo1.pdf contient 1 page"

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script img2pdf $img2 $img1 -NoGui -NoContextBatch | Out-Null
    $imgPdfMulti = Join-Path $WorkDir "photo1_images.pdf"
    Assert-True (Test-Path $imgPdfMulti) "Multi-images converties en photo1_images.pdf"
    Assert-True ((Get-PdfPageCount $imgPdfMulti) -eq 2) "photo1_images.pdf contient 2 pages"

    Write-Host "4. Test regroupement multi-instances concurrent (menu contextuel)..." -ForegroundColor Cyan
    $batchDir = Join-Path $WorkDir "multi"
    New-Item -ItemType Directory -Force -Path $batchDir | Out-Null
    $m1 = Join-Path $batchDir "a.pdf"
    $m2 = Join-Path $batchDir "b.pdf"
    $m3 = Join-Path $batchDir "c.pdf"
    New-TestPdf $m1 1
    New-TestPdf $m2 2
    New-TestPdf $m3 1

    $procs = @(
        Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Script`" merge `"$m1`" -NoGui"
        Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Script`" merge `"$m2`" -NoGui"
        Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Script`" merge `"$m3`" -NoGui"
    )
    $procs | Wait-Process
    $batchOut = Join-Path $batchDir "a_fusion.pdf"
    Assert-True (Test-Path $batchOut) "Regroupement multi-instances : a_fusion.pdf cree"
    Assert-True ((Get-PdfPageCount $batchOut) -eq 4) "Regroupement multi-instances : 4 pages fusionnees"

    Write-Host "5. Test installation et desinstallation HKCU..." -ForegroundColor Cyan
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script install -NoGui | Out-Null
    Assert-True (Test-Path "HKCU:\Software\Classes\SystemFileAssociations\.pdf\shell\PDFOneClick_Merge\command") "Cle registre Merge creee"
    Assert-True (Test-Path "HKCU:\Software\Classes\SystemFileAssociations\.pdf\shell\PDFOneClick_Split\command") "Cle registre Split creee"
    Assert-True (Test-Path "HKCU:\Software\Classes\SystemFileAssociations\.jpg\shell\PDFOneClick_Img2Pdf\command") "Cle registre Img2Pdf (.jpg) creee"
    Assert-True (Test-Path "HKCU:\Software\Classes\SystemFileAssociations\.png\shell\PDFOneClick_Img2Pdf\command") "Cle registre Img2Pdf (.png) creee"
    Assert-True (Test-Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PDFOneClick") "Entree Applications installees (Uninstall) creee"

    $startLnk = Join-Path ([Environment]::GetFolderPath("Programs")) "PDFOneClick.lnk"
    Assert-True (Test-Path $startLnk) "Raccourci Menu Demarrer cree"

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script uninstall -NoGui | Out-Null
    Assert-True (-not (Test-Path "HKCU:\Software\Classes\SystemFileAssociations\.pdf\shell\PDFOneClick_Merge")) "Cle registre Merge supprimee"
    Assert-True (-not (Test-Path "HKCU:\Software\Classes\SystemFileAssociations\.jpg\shell\PDFOneClick_Img2Pdf")) "Cle registre Img2Pdf supprimee"
    Assert-True (-not (Test-Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PDFOneClick")) "Entree Applications installees supprimee"
    Assert-True (-not (Test-Path $startLnk)) "Raccourci Menu Demarrer supprime"

    Write-Host "`nTOUS LES TESTS WINDOWS POWERSHELL 5.1 ONT REUSSI !" -ForegroundColor Green
} finally {
    Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
}
