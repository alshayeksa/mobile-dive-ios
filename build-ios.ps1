<#
.SYNOPSIS
يبني Mobile Dive على GitHub Actions ويتابع البناء حتى ينتهي.
.EXAMPLE
.\build-ios.ps1
.EXAMPLE
.\build-ios.ps1 -Mode unsigned -Extended
#>
param(
    [ValidateSet('unsigned', 'development', 'adhoc', 'testflight')][string]$Mode = 'adhoc',
    [switch]$Extended,
    # مع testflight فقط: يرفع النسخة فعليًا إلى App Store Connect
    [switch]$Upload
)
. "$PSScriptRoot\Tools\ci\common.ps1"
Install-Tools
if ($Upload -and $Mode -ne 'testflight') { throw '-Upload يعمل مع -Mode testflight فقط.' }

if (Invoke-Tool 'git' @('-C', $Root, 'status', '--porcelain') 'فشل git status') { throw 'توجد تعديلات غير محفوظة. نفّذ commit أولًا.' }
Invoke-Tool 'git' @('-C', $Root, 'fetch', '-q', 'origin', 'main') 'فشل git fetch' | Out-Null
$local = Invoke-Tool 'git' @('-C', $Root, 'rev-parse', 'HEAD') 'فشل git'
$remote = Invoke-Tool 'git' @('-C', $Root, 'rev-parse', 'origin/main') 'فشل git'
if ($local -ne $remote) { throw 'نسختك المحلية تختلف عن origin/main. نفّذ git push أو git pull أولًا.' }

Write-Step "بدء البناء: $Mode"
$body = @{ ref = 'main'; return_run_details = $true
    inputs = @{ mode = $Mode; extended = "$([bool]$Extended)".ToLower(); upload = "$([bool]$Upload)".ToLower() } } | ConvertTo-Json -Compress
$reply = $body | & gh api -X POST "repos/$Repo/actions/workflows/build-ios.yml/dispatches" --input -
if ($LASTEXITCODE -ne 0) { throw 'تعذر بدء البناء.' }
$run = ($reply | ConvertFrom-Json).workflow_run_id
if (-not $run) { throw "بدأ البناء لكن لم يصل رقمه. تابعه في https://github.com/$Repo/actions" }
Write-Host "https://github.com/$Repo/actions/runs/$run"
& gh run watch $run -R $Repo --exit-status --interval 20 --compact
if ($LASTEXITCODE -ne 0) {
    & gh run view $run -R $Repo
    & gh run view $run -R $Repo --log-failed | Select-Object -Last 60
    throw 'فشل البناء. السبب أعلاه.'
}
Write-Step 'نجح البناء'
