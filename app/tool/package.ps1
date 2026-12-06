# Builds the Windows installer and the manifest the updater reads.
#
#   tool\package.ps1                 build, then package
#   tool\package.ps1 -SkipBuild      package what is already built
#   tool\package.ps1 -ManifestOnly   write the manifest again
#
# Leaves two files in build\installer:
#   Watson-<version>-setup.exe   the installer
#   watson-update.json           what a release publishes beside it
#
# Needs Inno Setup 6 (winget install JRSoftware.InnoSetup). A local
# package is unsigned. The release workflow signs watson.exe before
# packaging and the installer after, then runs -ManifestOnly, because
# the manifest must hold the hash of the file people download.
param(
    [switch]$SkipBuild,
    [switch]$ManifestOnly
)
$ErrorActionPreference = 'Stop'
$app = Split-Path $PSScriptRoot -Parent
Set-Location $app

$line = Select-String -Path pubspec.yaml -Pattern '^version:\s*(\d+\.\d+\.\d+)\+' | Select-Object -First 1
if (-not $line) { throw 'pubspec.yaml has no version like 2.0.0+1.' }
$version = $line.Matches[0].Groups[1].Value
$inDart = Select-String -Path lib\version.dart -Pattern "watsonVersion = '([^']+)'"
if ($inDart.Matches[0].Groups[1].Value -ne $version) {
    throw "lib\version.dart does not say $version; keep it in step with pubspec.yaml."
}
$name = "Watson-$version-setup.exe"
$setup = "build\installer\$name"

if (-not $ManifestOnly) {
    if (-not $SkipBuild) {
        flutter build windows --release
        if ($LASTEXITCODE -ne 0) { throw 'The build failed.' }
    }
    $exe = 'build\windows\x64\runner\Release\watson.exe'
    if (-not (Test-Path $exe)) { throw "There is no $exe; build first." }

    $iscc = @(
        (Get-Command iscc -ErrorAction SilentlyContinue).Source,
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if (-not $iscc) { throw 'Inno Setup 6 was not found: winget install JRSoftware.InnoSetup' }

    & $iscc /Qp "/DAppVersion=$version" installer\watson.iss
    if ($LASTEXITCODE -ne 0) { throw 'Inno Setup failed.' }
}
if (-not (Test-Path $setup)) { throw "There is no $setup; package first." }

$hash = (Get-FileHash $setup -Algorithm SHA256).Hash.ToLower()
$manifest = [ordered]@{
    version   = $version
    notes     = "https://github.com/William-Long-II/watson/releases/tag/v$version"
    platforms = [ordered]@{
        'windows-x64' = [ordered]@{
            url    = "https://github.com/William-Long-II/watson/releases/download/v$version/$name"
            sha256 = $hash
        }
    }
}
# The Mac app is built on a Mac; when its zip has been put beside the
# installer, the manifest offers it too.
$macName = "Watson-$version-macos.zip"
if (Test-Path "build\installer\$macName") {
    $manifest.platforms['macos'] = [ordered]@{
        url    = "https://github.com/William-Long-II/watson/releases/download/v$version/$macName"
        sha256 = (Get-FileHash "build\installer\$macName" -Algorithm SHA256).Hash.ToLower()
    }
}
# The same for the Linux build, which is made on Linux.
$linuxName = "Watson-$version-linux-x64.tar.gz"
if (Test-Path "build\installer\$linuxName") {
    $manifest.platforms['linux-x64'] = [ordered]@{
        url    = "https://github.com/William-Long-II/watson/releases/download/v$version/$linuxName"
        sha256 = (Get-FileHash "build\installer\$linuxName" -Algorithm SHA256).Hash.ToLower()
    }
}
$json = $manifest | ConvertTo-Json -Depth 5
[System.IO.File]::WriteAllText("$app\build\installer\watson-update.json", $json)

"{0}  {1:N1} MB" -f $setup, ((Get-Item $setup).Length / 1MB)
"sha256 $hash"
"version $version"
