# مشترك بين السكربتات. يعمل على Windows PowerShell 5.1.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$env:NO_COLOR = '1'
$env:PYTHONUTF8 = '1'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$Repo = 'alshayeksa/mobile-dive-ios'
$Bundle = 'ai.alshaye.mobiledive'
$Venv = Join-Path (Split-Path $Root -Parent) '.tools\pmd3'
$Python = Join-Path $Venv 'Scripts\python.exe'

function Write-Step([string]$Text) { Write-Host "==> $Text" -ForegroundColor Cyan }

# يشغّل برنامجًا ويوقف السكربت إن فشل
function Invoke-Tool([string]$Exe, [string[]]$Arguments, [string]$Failure) {
    $output = & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Failure (exit $LASTEXITCODE)" }
    $output
}

function Install-Tools {
    foreach ($name in 'git', 'gh', 'python') {
        if (-not (Get-Command $name -ErrorAction SilentlyContinue)) { throw "الأداة $name غير مثبتة." }
    }
    if (-not (Test-Path $Python)) {
        Write-Step 'تثبيت pymobiledevice3 من PyPI'
        Invoke-Tool 'python' @('-m', 'venv', $Venv) 'تعذر إنشاء بيئة Python' | Out-Null
        Invoke-Tool $Python @('-m', 'pip', 'install', '-q', 'pymobiledevice3') 'تعذر تثبيت pymobiledevice3' | Out-Null
    }
    Invoke-Tool 'gh' @('api', "repos/$Repo", '--jq', '.name') 'لا يوجد وصول إلى المستودع. نفّذ: gh auth login' | Out-Null
}

function Get-IPhone {
    $text = & $Python -m pymobiledevice3 usbmux list --usb
    if ($LASTEXITCODE -ne 0) { throw 'خدمة USB من Apple لا تعمل. افتح تطبيق Apple Devices ووصّل الآيفون ثم أعد المحاولة.' }
    # في PowerShell 5.1 تعيد ConvertFrom-Json المصفوفة كعنصر واحد، والأقواس تفكّها
    $all = ConvertFrom-Json ($text -join "`n")
    $phones = @($all | Where-Object { $_.DeviceClass -eq 'iPhone' })
    if ($phones.Count -eq 0) { throw 'لا يوجد آيفون موصول. وصّله بكابل USB وافتح قفله واضغط Trust.' }
    if ($phones.Count -gt 1) { throw 'يوجد أكثر من آيفون موصول. اترك واحدًا فقط.' }
    $phones[0]
}
