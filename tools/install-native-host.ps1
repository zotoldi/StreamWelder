param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-p]{32}$')]
    [string]$ChromeExtensionId,

    [string]$EdgeExtensionId,
    [string]$OperaExtensionId
)

$ErrorActionPreference = "Stop"
$hostName = "com.streamwelder.bridge"
$hostPath = Join-Path $PSScriptRoot "StreamWelder.NativeHost.exe"
$appPath = Join-Path $PSScriptRoot "StreamWelder.exe"
$manifestPath = Join-Path $PSScriptRoot "$hostName.json"

if (-not (Test-Path $hostPath)) { throw "Native Messaging host not found: $hostPath" }
if (-not (Test-Path $appPath)) { throw "StreamWelder.exe not found: $appPath" }

$origins = @()
foreach ($id in @($ChromeExtensionId, $EdgeExtensionId, $OperaExtensionId)) {
    if (-not [string]::IsNullOrWhiteSpace($id)) {
        if ($id -notmatch '^[a-p]{32}$') { throw "Invalid extension ID: $id" }
        $origin = "chrome-extension://$id/"
        if ($origins -notcontains $origin) { $origins += $origin }
    }
}

$manifest = @{
    name = $hostName
    description = "StreamWelder browser-to-desktop bridge"
    path = $hostPath
    type = "stdio"
    allowed_origins = $origins
} | ConvertTo-Json -Depth 4

[System.IO.File]::WriteAllText($manifestPath, $manifest, [System.Text.UTF8Encoding]::new($false))

$registryLocations = @(
    "HKCU:\Software\Google\Chrome\NativeMessagingHosts\$hostName",
    "HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\$hostName",
    "HKCU:\Software\Opera Software\NativeMessagingHosts\$hostName"
)

foreach ($key in $registryLocations) {
    $parent = Split-Path $key -Parent
    New-Item -Path $parent -Force | Out-Null
    New-Item -Path $key -Force | Out-Null
    Set-Item -Path $key -Value $manifestPath
}

Write-Host "StreamWelder Native Messaging host registered for Chrome, Edge and Opera."
Write-Host "Allowed extension origins:"
$origins | ForEach-Object { Write-Host "  $_" }
