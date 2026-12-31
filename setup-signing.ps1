<#
.SYNOPSIS
إعداد التوقيع لمرة واحدة (ويُعاد عند انتهاء الصلاحية أو تغيير الآيفون).
.DESCRIPTION
يستخدم App Store Connect API الرسمي. ينشئ الناقص فقط لمعرفات ai.alshaye.mobiledive،
ولا يستطيع إلغاء شهادة أو تعديل تطبيق آخر. لا يطبع أسرارًا.
.EXAMPLE
.\setup-signing.ps1 -KeyPath C:\path\AuthKey_XXXX.p8 -KeyId XXXX -IssuerId xxxxxxxx-... -TeamId XXXXXXXXXX
#>
param(
    [Parameter(Mandatory)][string]$KeyPath,
    [Parameter(Mandatory)][string]$KeyId,
    [Parameter(Mandatory)][string]$IssuerId,
    [Parameter(Mandatory)][string]$TeamId,
    [ValidateSet('adhoc', 'store', 'development')][string]$Kind = 'adhoc'
)
. "$PSScriptRoot\Tools\ci\common.ps1"
Install-Tools
$key = (Resolve-Path $KeyPath).Path
if ($key.StartsWith($Root, [StringComparison]::OrdinalIgnoreCase)) { throw 'انقل ملف المفتاح خارج مجلد المشروع أولًا.' }
$phone = Get-IPhone
if ([version]$phone.ProductVersion -lt [version]'27.0') { throw "الآيفون على iOS $($phone.ProductVersion). التطبيق يحتاج iOS 27 أو أحدث." }
& $Python (Join-Path $Root 'Tools\ci\apple_setup.py') --key $key --key-id $KeyId --issuer $IssuerId --team $TeamId --udid $phone.UniqueDeviceID --repo $Repo --kind $Kind
if ($LASTEXITCODE -ne 0) { throw 'لم يكتمل إعداد التوقيع.' }
