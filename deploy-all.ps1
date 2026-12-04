# deploy-all.ps1
# Menyebar isi player-website ke semua project Cloudflare Pages (Direct Upload).
# Jalankan lewat deploy-all.cmd supaya tidak terblokir execution policy Windows.
#
# Pemakaian:
#   .\deploy-all.cmd              -> deploy + verifikasi
#   .\deploy-all.cmd -SkipVerify  -> deploy saja
#   .\deploy-all.cmd -SkipDeploy  -> verifikasi saja (tanpa deploy)

param(
    [switch]$SkipVerify,
    [switch]$SkipDeploy
)

$ErrorActionPreference = "Stop"

$Projects = @(
    "vidring",
    "vidpulse",
    "vidbloom",
    "vidcanvas",
    "vidsphere",
    "vidharbor",
    "watchmint",
    "movibase",
    "tontonin",
    "tontonvid"
)

$SourceDir = $PSScriptRoot
if (-not $SourceDir) { $SourceDir = (Get-Location).Path }

$IndexPath = Join-Path $SourceDir "index.html"
$AssetsDir = Join-Path $SourceDir "assets"
$PlayerJsPath = Join-Path $AssetsDir "player.js"

if (-not (Test-Path -LiteralPath $IndexPath)) { throw "index.html tidak ditemukan di $SourceDir" }
if (-not (Test-Path -LiteralPath $PlayerJsPath)) { throw "assets/player.js tidak ditemukan di $SourceDir" }

function Read-TextUtf8 {
    param([string]$Path)
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Get-NormalizedHash {
    param([string]$Text)
    $normalized = $Text -replace "`r`n", "`n"
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($normalized)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($bytes)
    }
    finally {
        $sha.Dispose()
    }
    return ([System.BitConverter]::ToString($hash) -replace "-", "").Substring(0, 12)
}

Write-Host "Cek login Cloudflare..." -ForegroundColor DarkGray
$WhoAmI = (cmd /c "npx.cmd wrangler@latest whoami 2>&1") -join "`n"
if ($WhoAmI -notmatch "You are logged in") {
    throw "Belum login Cloudflare. Jalankan dulu: npx.cmd wrangler login"
}

# 1. Stage folder bersih (tanpa .git / .wrangler / README)
$StageDir = Join-Path ([System.IO.Path]::GetTempPath()) "player-deploy-stage"
if (Test-Path -LiteralPath $StageDir) { Remove-Item -LiteralPath $StageDir -Recurse -Force }
New-Item -ItemType Directory -Path $StageDir -Force | Out-Null
Copy-Item -LiteralPath $IndexPath -Destination $StageDir
Copy-Item -LiteralPath $AssetsDir -Destination $StageDir -Recurse

$StageFiles = @(Get-ChildItem -LiteralPath $StageDir -Recurse -File)
$StageSize = ($StageFiles | Measure-Object -Property Length -Sum).Sum
Write-Host ("Stage siap: {0} file, {1:N1} KB" -f $StageFiles.Count, ($StageSize / 1KB)) -ForegroundColor DarkGray
Write-Host ("Target: {0} domain" -f $Projects.Count) -ForegroundColor DarkGray

# 2. Deploy ke semua project
$Failed = @()
if ($SkipDeploy) {
    Write-Host "Deploy dilewati (-SkipDeploy)." -ForegroundColor DarkGray
}
else {
    foreach ($Project in $Projects) {
        Write-Host ("Deploy {0} ..." -f $Project) -ForegroundColor Cyan -NoNewline
        $Output = cmd /c "npx.cmd wrangler@latest pages deploy `"$StageDir`" --project-name=$Project --branch=main --commit-dirty=true 2>&1"
        $Text = ($Output -join "`n")
        if ($Text -match "Deployment complete") {
            Write-Host " OK" -ForegroundColor Green
        }
        else {
            Write-Host " GAGAL" -ForegroundColor Red
            Write-Host $Text -ForegroundColor DarkRed
            $Failed += $Project
        }
    }
}

# 3. Verifikasi hasil deploy
if (-not $SkipVerify) {
    Write-Host ""
    Write-Host "Verifikasi domain:" -ForegroundColor Cyan

    $LocalHtmlHash = Get-NormalizedHash (Read-TextUtf8 $IndexPath)
    $LocalJsHash = Get-NormalizedHash (Read-TextUtf8 $PlayerJsPath)
    $CacheBust = [DateTime]::UtcNow.Ticks
    $TempDir = Join-Path ([System.IO.Path]::GetTempPath()) "player-verify"

    foreach ($Project in $Projects) {
        $Base = "https://$Project.pages.dev"
        $Status = "ERR"
        $HtmlOk = $false
        $JsOk = $false

        try {
            if (Test-Path -LiteralPath $TempDir) { Remove-Item -LiteralPath $TempDir -Recurse -Force }
            New-Item -ItemType Directory -Path $TempDir -Force | Out-Null

            $HtmlFile = Join-Path $TempDir "index.html"
            $JsFile = Join-Path $TempDir "player.js"

            $HtmlResponse = Invoke-WebRequest -Uri "$Base/?cb=$CacheBust" -UseBasicParsing -TimeoutSec 30 -OutFile $HtmlFile -PassThru
            $Status = [int]$HtmlResponse.StatusCode
            $HtmlOk = (Get-NormalizedHash (Read-TextUtf8 $HtmlFile)) -eq $LocalHtmlHash

            Invoke-WebRequest -Uri "$Base/assets/player.js?cb=$CacheBust" -UseBasicParsing -TimeoutSec 30 -OutFile $JsFile | Out-Null
            $JsOk = (Get-NormalizedHash (Read-TextUtf8 $JsFile)) -eq $LocalJsHash
        }
        catch {
            $Status = "ERR"
        }

        $HtmlLabel = "BEDA"
        if ($HtmlOk) { $HtmlLabel = "ok" }
        $JsLabel = "BEDA"
        if ($JsOk) { $JsLabel = "ok" }

        $Line = "{0,-12} HTTP {1,-4} html={2,-4} player.js={3}" -f $Project, $Status, $HtmlLabel, $JsLabel
        if ($HtmlOk -and $JsOk) {
            Write-Host ("  " + $Line) -ForegroundColor Green
        }
        else {
            Write-Host ("  " + $Line) -ForegroundColor Red
            if ($Failed -notcontains $Project) { $Failed += $Project }
        }
    }

    if (Test-Path -LiteralPath $TempDir) { Remove-Item -LiteralPath $TempDir -Recurse -Force }
}

# 4. Ringkasan
Write-Host ""
if ($Failed.Count -eq 0) {
    Write-Host "SELESAI: semua domain berhasil dan identik dengan file lokal." -ForegroundColor Green
    exit 0
}

Write-Host ("SELESAI DENGAN MASALAH: {0}" -f ($Failed -join ", ")) -ForegroundColor Red
exit 1
