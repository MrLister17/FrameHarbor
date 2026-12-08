[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $Executable
)

$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Executable).ProviderPath

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class FrameHarborGuiSmoke {
    [DllImport("user32.dll")]
    public static extern uint GetDpiForWindow(IntPtr window);

    [DllImport("user32.dll", EntryPoint = "PostMessageW", SetLastError = true)]
    public static extern bool PostMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
}
'@

$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$root = Join-Path $temp ('FrameHarbor GUI smoke ' + [Guid]::NewGuid().ToString('N'))
$mock = Join-Path $root 'mock Larp-AMD release'
$local = Join-Path $root 'isolated appdata'
$locator = Join-Path $local 'revictory'
$marker = Join-Path $local 'mock-launches.txt'
$process = $null
$localBefore = $env:LOCALAPPDATA
try {
    $null = New-Item -ItemType Directory -Path (Join-Path $mock 'bin'), $locator -Force
    $wrapper = Join-Path $mock 'launcher.cmd'
    # CD is a cmd builtin and appends one line for each wrapper invocation.
    Set-Content -LiteralPath $wrapper -Value '@cd>>"%LOCALAPPDATA%\mock-launches.txt"' -Encoding ascii
    Set-Content -LiteralPath (Join-Path $mock 'bin\larp.exe') -Value 'Fixture, not executed' -Encoding ascii
    Set-Content -LiteralPath (Join-Path $mock 'bin\launcher.ps1') -Value '# Fixture, not executed' -Encoding ascii
    $locatorFile = Join-Path $locator 'frameharbor-larp-amd-launcher.txt'
    Set-Content -LiteralPath $locatorFile -Value $wrapper -NoNewline -Encoding utf8NoBOM

    $env:LOCALAPPDATA = $local
    $process = Start-Process -FilePath $exe -WorkingDirectory $root -WindowStyle Normal -PassThru
    $env:LOCALAPPDATA = $localBefore

    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        $process.Refresh()
        if ($process.HasExited) {
            throw "FrameHarbor exited before showing Play (exit $($process.ExitCode))."
        }
        $window = $process.MainWindowHandle
        if ($window -eq [IntPtr]::Zero) { Start-Sleep -Milliseconds 100 }
    } until ($window -ne [IntPtr]::Zero -or $clock.Elapsed.TotalSeconds -ge 30)
    if ($window -eq [IntPtr]::Zero -or $process.MainWindowTitle -ne 'FrameHarbor') {
        throw 'The packaged FrameHarbor Play window did not appear.'
    }

    $dpi = [FrameHarborGuiSmoke]::GetDpiForWindow($window)
    if ($dpi -lt 96) { throw "Unexpected FrameHarbor window DPI $dpi." }
    # Center of the owner-drawn Play > LARP-AMD button in window.rs.
    $x = [int][Math]::Floor(794 * $dpi / 96)
    $y = [int][Math]::Floor(610 * $dpi / 96)
    $point = [IntPtr]($x -bor ($y -shl 16))
    if ((Test-Path -LiteralPath $marker) -or
        -not [FrameHarborGuiSmoke]::PostMessage($window, 0x0201, [IntPtr]1, $point) -or
        -not [FrameHarborGuiSmoke]::PostMessage($window, 0x0202, [IntPtr]::Zero, $point)) {
        throw 'Could not send one left click to Play > LARP-AMD.'
    }

    $clock.Restart()
    while (!(Test-Path -LiteralPath $marker) -and $clock.Elapsed.TotalSeconds -lt 15) {
        Start-Sleep -Milliseconds 100
    }
    if (!(Test-Path -LiteralPath $marker)) {
        throw 'Play > LARP-AMD did not start the mock launcher.'
    }
    Start-Sleep -Milliseconds 1000
    $calls = @(Get-Content -LiteralPath $marker)
    if ($calls.Count -ne 1 -or $calls[0] -ne $mock) {
        throw "Expected one mock invocation in '$mock'; got $($calls.Count): $($calls -join ' | ')"
    }
    Write-Host "Play > LARP-AMD started exactly one mock launcher in '$($calls[0])'."
} finally {
    $env:LOCALAPPDATA = $localBefore
    if ($process -and !$process.HasExited) {
        if (!$process.CloseMainWindow() -or !$process.WaitForExit(3000)) {
            Stop-Process -Id $process.Id
            $process.WaitForExit()
        }
    }
    if ($root.StartsWith($temp, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $root)) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
