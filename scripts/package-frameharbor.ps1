[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[0-9a-f]{40}$')]
    [string] $Commit,

    [string] $OutputDirectory = 'dist'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$runner = Join-Path $root 'target/release/victory.exe'
if (-not (Test-Path -LiteralPath $runner -PathType Leaf)) {
    throw 'Build the Windows runner with cargo build --locked --release -p victory first.'
}
$destination = (New-Item -ItemType Directory -Force -Path $OutputDirectory).FullName
$zip = Join-Path $destination 'FrameHarbor-win-x64.zip'
$stage = Join-Path ([IO.Path]::GetTempPath()) ('frameharbor-package-' + [Guid]::NewGuid())
$names = @('FrameHarbor.exe', 'START-HERE.txt', 'BUILD.txt', 'LICENSE.txt', 'AMD-FidelityFX-LICENSE.txt')
try {
    New-Item -ItemType Directory -Path $stage | Out-Null
    Copy-Item -LiteralPath $runner -Destination (Join-Path $stage $names[0])
    @'
FRAMEHARBOR WINDOWS PREVIEW

1. Extract this ZIP to a new folder. Double-click FrameHarbor.exe.
2. In Game & Tools, browse to the executable from your own compatible game files.
3. In Performance, you can enable FrameHarbor Low Memory. It is experimental.
4. If prompted, choose Warm First. Initial shader preparation can take a while.
   After it completes, choose Play.

No game files or saves are in this ZIP. This preview is not an installer and is
not code-signed. Do not turn off Windows security protections to run it.
Keep your previous build so you can roll back. FrameHarbor currently shares
ReVIctory's per-user settings and cache locations.

Source and project information: https://github.com/MrLister17/FrameHarbor
Upstream: ReVIctory by ReTerryDavis and its contributors; see repository credits.
'@ | Set-Content -LiteralPath (Join-Path $stage $names[1]) -Encoding utf8
    @(
        "Commit: $Commit"
        "Source: https://github.com/MrLister17/FrameHarbor/tree/$Commit"
        'Target: x86_64-pc-windows-msvc'
        'Command: cargo build --locked --release -p victory'
    ) | Set-Content -LiteralPath (Join-Path $stage $names[2]) -Encoding utf8
    Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination (Join-Path $stage $names[3])
    Copy-Item -LiteralPath (Join-Path $root 'bin/fidelityfx-2.4.0/LICENSE.txt') -Destination (Join-Path $stage $names[4])
    $files = @($names | ForEach-Object { Join-Path $stage $_ })
    Compress-Archive -LiteralPath $files -DestinationPath $zip -CompressionLevel Optimal -Force

    $entries = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $difference = Compare-Object -ReferenceObject $names -DifferenceObject @($entries.Entries.FullName)
        if ($difference) { throw 'The package does not match its file allowlist.' }
        $packed = $entries.GetEntry('FrameHarbor.exe')
        if ($packed.Length -ne (Get-Item -LiteralPath $runner).Length) {
            throw 'The executable in the ZIP is not the expected size.'
        }
        $packedStream = $packed.Open()
        try {
            $sourceHash = (Get-FileHash -LiteralPath $runner -Algorithm SHA256).Hash
            if ((Get-FileHash -InputStream $packedStream -Algorithm SHA256).Hash -ne $sourceHash) {
                throw 'The packaged executable does not match the build output.'
            }
        } finally {
            $packedStream.Dispose()
        }
    } finally {
        $entries.Dispose()
    }
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  FrameHarbor-win-x64.zip" | Set-Content -LiteralPath "$zip.sha256" -Encoding ascii
    Write-Host "Verified package: $zip"
} finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
