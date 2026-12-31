<#
.SYNOPSIS
ينزّل آخر نسخة موقعة ناجحة ويتحقق منها ويثبتها على الآيفون الموصول ويشغّلها.
#>
param(
    [ValidateSet('adhoc', 'development')][string]$Mode = 'adhoc',
    # ينزّل ويتحقق فقط، دون آيفون
    [switch]$DownloadOnly
)
. "$PSScriptRoot\Tools\ci\common.ps1"
Install-Tools

Write-Step '1. البحث عن آخر بناء موقّع ناجح'
$list = Invoke-Tool 'gh' @('api', "repos/$Repo/actions/artifacts?name=MobileDive-$Mode&per_page=30") 'تعذر قراءة النسخ' | ConvertFrom-Json
$run = $null
foreach ($item in @($list.artifacts | Where-Object { -not $_.expired } | Sort-Object created_at -Descending)) {
    $candidate = Invoke-Tool 'gh' @('api', "repos/$Repo/actions/runs/$($item.workflow_run.id)") 'تعذر قراءة البناء' | ConvertFrom-Json
    if ($candidate.conclusion -eq 'success') { $run = $candidate; break }
}
if (-not $run) { throw "لا توجد نسخة $Mode موقعة ناجحة. نفّذ أولًا: .\build-ios.ps1 -Mode $Mode" }
Write-Host $run.html_url

Write-Step '2. تنزيل IPA'
$folder = Join-Path $Root "build\download\$($run.id)-$($run.run_attempt)"
if (-not (Test-Path (Join-Path $folder 'SHA256SUMS.txt'))) {
    Invoke-Tool 'gh' @('run', 'download', "$($run.id)", '-R', $Repo, '-n', "MobileDive-$Mode", '-D', $folder) 'فشل التنزيل' | Out-Null
}
$ipa = Join-Path $folder 'MobileDive.ipa'
if (-not (Test-Path $ipa)) {
    Invoke-Tool $Python @((Join-Path $Root 'Tools\ci\unseal.py'), "$ipa.enc", $ipa) 'تعذر فك تشفير النسخة الموقعة' | Out-Null
}

Write-Step '3. التحقق من SHA256'
$line = Get-Content (Join-Path $folder 'SHA256SUMS.txt') | Where-Object { $_ -match '^([0-9a-f]{64})\s+\*?MobileDive\.ipa$' }
if (-not $line) { throw 'لا توجد بصمة لملف IPA.' }
$expected = ($line -split '\s+')[0]
if ((Get-FileHash $ipa -Algorithm SHA256).Hash -ne $expected) { throw "البصمة لا تطابق. احذف المجلد $folder وأعد المحاولة." }
$info = Invoke-Tool $Python @('-I', (Join-Path $Root 'Tools\ci\ipa_info.py'), $ipa) 'تعذر قراءة IPA' | ConvertFrom-Json
if ($info.bundle -ne $Bundle) { throw "معرف غير متوقع: $($info.bundle)" }
if ($info.expired) { throw 'انتهت صلاحية التوقيع. نفّذ .\setup-signing.ps1 ثم .\build-ios.ps1' }
Write-Host "الإصدار $($info.version) ($($info.build))، التوقيع صالح حتى $($info.expires)"
if ($DownloadOnly) { Write-Host $ipa; return }

Write-Step '4. الاتصال بالآيفون'
$phone = Get-IPhone
$udid = $phone.UniqueDeviceID
Write-Host "iOS $($phone.ProductVersion)، $($phone.ProductType)"

Write-Step '5. توافق الجهاز والتوقيع'
if ([version]$phone.ProductVersion -lt [version]$info.minimum) { throw "يحتاج التطبيق iOS $($info.minimum) أو أحدث." }
if ($info.devices -notcontains $udid) { throw 'هذا الآيفون غير مسجل في التوقيع. نفّذ .\setup-signing.ps1 ثم .\build-ios.ps1' }

Write-Step '6. التثبيت'
$install = @('-m', 'pymobiledevice3', 'apps', 'install', $ipa, '--udid', $udid)
if ($info.developer) { $install += '--developer' }
Invoke-Tool $Python $install 'فشل التثبيت' | Out-Host

Write-Step '7. التحقق من وجود التطبيق'
$query = Invoke-Tool $Python @('-m', 'pymobiledevice3', 'apps', 'query', $Bundle, '--udid', $udid) 'تعذر قراءة التطبيقات'
$app = (ConvertFrom-Json ($query -join "`n")).$Bundle
if (-not $app) { throw 'التطبيق غير ظاهر على الجهاز بعد التثبيت.' }
if ("$($app.CFBundleVersion)" -ne "$($info.build)") { throw "المثبت هو البناء $($app.CFBundleVersion) وليس $($info.build)." }
Write-Host "مثبت: $($app.CFBundleShortVersionString) ($($app.CFBundleVersion))" -ForegroundColor Green

Write-Step '8. التشغيل'
$developerMode = "$(& $Python -m pymobiledevice3 amfi developer-mode-status --udid $udid)".Trim()
if ($developerMode -ne 'true') {
    Write-Warning 'Developer Mode غير مفعل، لذلك لم يُختبر التشغيل. فعّله من Settings > Privacy & Security > Developer Mode ثم افتح التطبيق بيدك.'
    return
}
& $Python -m pymobiledevice3 mounter auto-mount --udid $udid | Out-Null
$launched = & $Python -m pymobiledevice3 developer dvt launch $Bundle --udid $udid
if ($LASTEXITCODE -eq 0 -and "$launched" -match '\d+') {
    Start-Sleep 5
    $still = & $Python -m pymobiledevice3 developer dvt process-id-for-bundle-id $Bundle --udid $udid
    if ($LASTEXITCODE -eq 0 -and "$still" -match '[1-9]\d*') { Write-Host 'التطبيق يعمل على الآيفون.' -ForegroundColor Green; return }
    throw 'بدأ التطبيق ثم توقف خلال 5 ثوانٍ.'
}
Write-Warning 'ثُبت التطبيق لكن تعذر تشغيله من الكمبيوتر. افتح قفل الآيفون واضغط الأيقونة بيدك.'
