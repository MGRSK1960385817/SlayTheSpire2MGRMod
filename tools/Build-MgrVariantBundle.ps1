[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$V107DataDir,

    [Parameter(Mandatory)]
    [string]$V111DataDir,

    [Parameter(Mandatory)]
    [string]$V113DataDir,

    [Parameter(Mandatory)]
    [string]$V114DataDir,

    [Parameter(Mandatory)]
    [string]$RitsuLibReferenceRoot,

    [string]$PckPath,

    [string]$OutputDir,

    [ValidateSet('Debug', 'Release')]
    [string]$Configuration = 'Release'
)

$ErrorActionPreference = 'Stop'
$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))

function Get-Sha256Hex {
    param(
        [Parameter(Mandatory)]
        [string]$LiteralPath
    )

    $stream = [System.IO.File]::OpenRead(
        [System.IO.Path]::GetFullPath($LiteralPath))
    try {
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        try {
            return [System.BitConverter]::ToString(
                $sha256.ComputeHash($stream)).Replace('-', '').ToLowerInvariant()
        }
        finally {
            $sha256.Dispose()
        }
    }
    finally {
        $stream.Dispose()
    }
}

function Set-ExactChildName {
    param(
        [Parameter(Mandatory)]
        [string]$ParentDirectory,

        [Parameter(Mandatory)]
        [string]$ExpectedName,

        [Parameter(Mandatory)]
        [ValidateSet('File', 'Directory')]
        [string]$EntryType
    )

    if (-not (Test-Path -LiteralPath $ParentDirectory -PathType Container)) {
        return $false
    }

    $matches = @(
        Get-ChildItem -LiteralPath $ParentDirectory -Force |
            Where-Object {
                $_.Name.Equals(
                    $ExpectedName,
                    [System.StringComparison]::OrdinalIgnoreCase) -and
                (($EntryType -eq 'Directory' -and $_.PSIsContainer) -or
                 ($EntryType -eq 'File' -and -not $_.PSIsContainer))
            }
    )
    if ($matches.Count -eq 0) {
        return $false
    }
    if ($matches.Count -ne 1) {
        throw "Multiple case-insensitive matches for $ExpectedName in $ParentDirectory."
    }

    $entry = $matches[0]
    if ($entry.Name -ceq $ExpectedName) {
        return $true
    }

    # A direct case-only rename is not reliable on case-insensitive Windows
    # filesystems. Move through a unique sibling name so the directory entry
    # is recreated with the exact release spelling.
    $temporaryName = ".mgr-case-$([Guid]::NewGuid().ToString('N'))"
    $temporaryPath = Join-Path $ParentDirectory $temporaryName
    $expectedPath = Join-Path $ParentDirectory $ExpectedName
    Move-Item -LiteralPath $entry.FullName -Destination $temporaryPath
    try {
        Move-Item -LiteralPath $temporaryPath -Destination $expectedPath
    }
    catch {
        if (Test-Path -LiteralPath $temporaryPath) {
            Move-Item -LiteralPath $temporaryPath -Destination $entry.FullName
        }
        throw
    }
    return $true
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $repoRoot '.artifacts\MGRMod-cross-version'
}
if ([string]::IsNullOrWhiteSpace($PckPath)) {
    $PckPath = Join-Path $repoRoot '..\MGRWorkshop\content\MGRMod.pck'
}

$outputRoot = [System.IO.Path]::GetFullPath($OutputDir)
$v107Dir = [System.IO.Path]::GetFullPath($V107DataDir)
$v111Dir = [System.IO.Path]::GetFullPath($V111DataDir)
$v113Dir = [System.IO.Path]::GetFullPath($V113DataDir)
$v114Dir = [System.IO.Path]::GetFullPath($V114DataDir)
$targets = [ordered]@{
    '0.107.1' = $v107Dir
    '0.111.0' = $v111Dir
    '0.113.0' = $v113Dir
    '0.114.0' = $v114Dir
}
$ritsuLibRoot = [System.IO.Path]::GetFullPath($RitsuLibReferenceRoot)
$pckFullPath = [System.IO.Path]::GetFullPath($PckPath)

$outputParent = Split-Path -Parent $outputRoot
$outputLeaf = Split-Path -Leaf $outputRoot
[void](Set-ExactChildName $outputParent $outputLeaf 'Directory')

$pckParent = Split-Path -Parent $pckFullPath
$pckLeaf = Split-Path -Leaf $pckFullPath
[void](Set-ExactChildName $pckParent $pckLeaf 'File')

foreach ($compatTarget in $targets.Keys) {
    $dataDir = $targets[$compatTarget]
    if (-not (Test-Path -LiteralPath (Join-Path $dataDir 'sts2.dll'))) {
        throw "Missing sts2.dll in compatibility reference directory: $dataDir"
    }
    $releaseInfo = Get-Content -LiteralPath (Join-Path $dataDir 'release_info.json') -Raw | ConvertFrom-Json
    if ($releaseInfo.version -ne "v$compatTarget") {
        throw "Expected STS2 v$compatTarget in $dataDir, found $($releaseInfo.version)."
    }
    foreach ($assemblyName in @('STS2-RitsuLib.dll', 'STS2-RitsuLib.Runtime.dll')) {
        $referencePath = Join-Path $ritsuLibRoot "compat\$compatTarget\$assemblyName"
        if (-not (Test-Path -LiteralPath $referencePath)) {
            throw "Missing RitsuLib reference: $referencePath"
        }
    }
}
if (-not (Test-Path -LiteralPath $pckFullPath)) {
    throw "Missing MGRMod.pck: $pckFullPath"
}

[void](New-Item -ItemType Directory -Path $outputRoot -Force)
foreach ($compatTarget in $targets.Keys) {
    [void](New-Item -ItemType Directory -Path (Join-Path $outputRoot "lib\$compatTarget") -Force)
}

function Build-Payload {
    param(
        [string]$CompatTarget,
        [string]$DataDir
    )

    & dotnet build (Join-Path $repoRoot 'MGRMod.csproj') `
        -c $Configuration `
        "/p:Sts2CompatTarget=$CompatTarget" `
        "/p:Sts2DataDir=$DataDir" `
        "/p:RitsuLibReferenceRoot=$ritsuLibRoot" `
        /p:BuildCrossVersionBundle=false `
        /p:CopyModOnBuild=false `
        /p:RunPckExport=false | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "MGR payload build failed for $CompatTarget."
    }

    $payload = Join-Path $repoRoot ".godot\mono\temp\bin\$Configuration\MGRMod.dll"
    if (-not (Test-Path -LiteralPath $payload)) {
        throw "Build succeeded but payload was not found: $payload"
    }
    $destination = Join-Path $outputRoot "lib\$CompatTarget\MGRMod.dll"
    Copy-Item -LiteralPath $payload -Destination $destination -Force
    return $destination
}

# Build newest first so each payload is copied before the next isolated build
# replaces Godot's shared temporary output.
$payloads = @{}
foreach ($compatTarget in ($targets.Keys | Sort-Object { [version]$_ } -Descending)) {
    $payloads[$compatTarget] = Build-Payload -CompatTarget $compatTarget -DataDir $targets[$compatTarget]
}

& dotnet build (Join-Path $repoRoot 'Loader\MGRMod.Loader.csproj') `
    -c $Configuration `
    "/p:Sts2DataDir=$v107Dir"
if ($LASTEXITCODE -ne 0) {
    throw 'MGR variant loader build failed.'
}

$loader = Join-Path $repoRoot "Loader\bin\$Configuration\net9.0\MGRMod.Loader.dll"
Copy-Item -LiteralPath $loader -Destination (Join-Path $outputRoot 'MGRMod.dll') -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'MGRMod.json') -Destination $outputRoot -Force
$pckDestination = [System.IO.Path]::GetFullPath((Join-Path $outputRoot 'MGRMod.pck'))
if (-not $pckFullPath.Equals(
        $pckDestination,
        [System.StringComparison]::OrdinalIgnoreCase)) {
    Copy-Item -LiteralPath $pckFullPath -Destination $pckDestination -Force
}

$variantManifest = [ordered]@{
    schema = 1
    variants = @(foreach ($compatTarget in $targets.Keys) {
        [ordered]@{
            compatTarget = $compatTarget
            directory = "lib/$compatTarget"
            assembly = 'MGRMod.dll'
            sha256 = Get-Sha256Hex -LiteralPath $payloads[$compatTarget]
        }
    })
}
$manifestJson = $variantManifest | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText(
    (Join-Path $outputRoot 'mgrmod-variants.manifest'),
    $manifestJson + [Environment]::NewLine,
    [System.Text.UTF8Encoding]::new($false))

# Copying over an older local installation on Windows preserves the existing
# directory-entry casing. Normalize every case-sensitive release path after
# writing so a later ZIP cannot inherit stale mgrmod/MGRMod variants.
foreach ($entry in @(
    @($outputRoot, 'MGRMod.dll', 'File'),
    @($outputRoot, 'MGRMod.json', 'File'),
    @($outputRoot, 'MGRMod.pck', 'File'),
    @($outputRoot, 'mgrmod-variants.manifest', 'File'),
    @($outputRoot, 'lib', 'Directory')
)) {
    if (-not (Set-ExactChildName $entry[0] $entry[1] $entry[2])) {
        throw "Missing release entry after bundle build: $($entry[0])\$($entry[1])"
    }
}

$loaderIdentity = [System.Reflection.AssemblyName]::GetAssemblyName(
    (Join-Path $outputRoot 'MGRMod.dll')).Name
if ($loaderIdentity -ne 'MGRMod.Loader') {
    throw "Unexpected loader assembly identity: $loaderIdentity"
}
foreach ($compatTarget in $targets.Keys) {
    $payloadDirectory = Split-Path -Parent $payloads[$compatTarget]
    if (-not (Set-ExactChildName $payloadDirectory 'MGRMod.dll' 'File')) {
        throw "Missing release payload for v$compatTarget in $payloadDirectory"
    }
    $identity = [System.Reflection.AssemblyName]::GetAssemblyName($payloads[$compatTarget]).Name
    if ($identity -ne 'MGRMod') {
        throw "Unexpected v$compatTarget payload assembly identity: $identity"
    }
}

Write-Host "MGR cross-version bundle prepared: $outputRoot"
Write-Host "  Loader:  MGRMod.Loader"
foreach ($variant in $variantManifest.variants) {
    Write-Host "  v$($variant.compatTarget): $($variant.sha256)"
}
