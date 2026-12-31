<#
.SYNOPSIS
يجلب تحديثات المشروع الأصلي ويفحص توافقها ثم يدمجها ويبني ويثبت.
.EXAMPLE
.\update-ios.ps1 -CheckOnly
#>
param(
    # يعرض التحديثات والفحص دون أي تغيير
    [switch]$CheckOnly,
    # يتابع رغم الملاحظات بعد أن تراجعها
    [switch]$Accept,
    [ValidateSet('adhoc', 'development')][string]$Mode = 'adhoc'
)
. "$PSScriptRoot\Tools\ci\common.ps1"
Install-Tools
function Invoke-Git([string[]]$Arguments) { Invoke-Tool 'git' (@('-C', $Root) + $Arguments) "فشل git $($Arguments[0])" }
function Get-Match([string]$Text, [string]$Pattern) { @([regex]::Matches($Text, $Pattern) | ForEach-Object { $_.Value.Trim() } | Sort-Object -Unique) -join ' | ' }

if ((Invoke-Git @('branch', '--show-current')) -ne 'main') { throw 'انتقل إلى الفرع main أولًا.' }
if (Invoke-Git @('status', '--porcelain')) { throw 'توجد تعديلات غير محفوظة. نفّذ commit أولًا.' }
Invoke-Git @('fetch', '-q', '--no-tags', 'upstream', 'main') | Out-Null
$count = [int](Invoke-Git @('rev-list', '--count', 'HEAD..upstream/main'))
if ($count -eq 0) { Write-Step 'لا توجد تحديثات جديدة'; return }

Write-Step "$count تحديث جديد"
Invoke-Git @('log', '--oneline', '--no-merges', '-n', '25', 'HEAD..upstream/main') | Out-Host

Write-Step 'فحص التوافق'
$base = Invoke-Git @('merge-base', 'HEAD', 'upstream/main')
$notes = @()
foreach ($check in @(
        @('iOS/project.yml', '(?m)^        PRODUCT_BUNDLE_IDENTIFIER: .+$', 'تغيرت المعرفات أو الامتدادات'),
        @('iOS/project.yml', '(?m)^ +(com\.apple\.|keychain-access|- "\$\(AppId).*$', 'تغيرت الصلاحيات، وقد تحتاج Profiles جديدة'),
        @('iOS/project.yml', "(?m)^    iOS: .+$", 'تغير أدنى إصدار iOS'),
        @('iOS/Flight.entitlements', '(?s).+', 'تغيرت صلاحيات VPN'),
        @('Docs/Development.md', 'Xcode [\d.]+|Rust [\d.]+', 'تغير إصدار Xcode أو Rust، فحدّث build-ios.yml'))) {
    $old = Get-Match ((Invoke-Git @('show', "${base}:$($check[0])")) -join "`n") $check[1]
    $new = Get-Match ((Invoke-Git @('show', "upstream/main:$($check[0])")) -join "`n") $check[1]
    if ($old -ne $new) { $notes += $check[2] }
}
$packages = @(Invoke-Git @('diff', '--name-only', $base, 'upstream/main', '--', 'iOS/Voice/Package.swift', 'iOS/Mind/Package.swift', 'iOS/Mind/coreai-models.patch', 'Tools/prepare.sh'))
if ($packages.Count) { $notes += 'تغيرت الحزم، فقد يلزم تحديث iOS/Package.resolved من نسخة Package.resolved المرفقة مع البناء' }
$tree = & git -C $Root merge-tree --write-tree --name-only HEAD upstream/main
$conflict = $LASTEXITCODE -ne 0
if ($conflict) {
    $tree | Out-Host
    throw 'يوجد تعارض مع تخصيصاتك في الملفات أعلاه. لم يتغير شيء في مشروعك.'
}
# أي أثر للمعرف الأصلي في النتيجة المدموجة يعني مرجعًا جديدًا لم نخصصه
$left = & git -C $Root grep -l 'io.github.pallavag.skydive' "$($tree | Select-Object -First 1)" -- iOS Tests Tools
if ($left) { $notes += "بقي المعرف الأصلي في: $($left -join ', ')" }

if ($notes) { $notes | ForEach-Object { Write-Warning $_ } } else { Write-Host 'لا توجد ملاحظات' -ForegroundColor Green }
if ($CheckOnly) { return }
if ($notes -and -not $Accept) { throw 'راجع الملاحظات ثم أعد التشغيل مع -Accept. لم يتغير شيء في مشروعك.' }

Write-Step 'الدمج والرفع إلى مستودعك'
Invoke-Git @('merge', '--no-edit', '-q', 'upstream/main') | Out-Null
Invoke-Git @('push', '-q', 'origin', 'main') | Out-Null
& "$PSScriptRoot\build-ios.ps1" -Mode $Mode
& "$PSScriptRoot\install-ios.ps1" -Mode $Mode
