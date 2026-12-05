$ErrorActionPreference = 'Stop'
$fixture = [IO.Path]::GetTempFileName()
$score = Join-Path $PSScriptRoot 'score-frameharbor-route.ps1'
$culture = [Globalization.CultureInfo]::InvariantCulture
function Test-Capture([int]$frames, [switch]$Hitch) {
    $time = 0.0
    $lines = @('Application,ProcessID,SwapChainAddress,TimeInSeconds,MsBetweenPresents')
    $lines += 'FrameHarbor.exe,42,0xA,0,NA'
    for ($i = 1; $i -le $frames; $i++) {
        $step = if ($Hitch -and $i -eq 15) { 550.0 } else { 33.333 }
        $time += $step / 1000
        $stamp = $time.ToString('F6', $culture)
        $interval = $step.ToString('F3', $culture)
        $lines += "FrameHarbor.exe,42,0xA,$stamp,$interval"
        $lines += "FrameHarbor.exe,42,0xB,$stamp,NA"
        $lines += "FrameHarbor.exe,43,0xA,$stamp,NA"
    }
    $lines | Set-Content -LiteralPath $fixture -Encoding utf8
    & $score -Csv $fixture -ProcessId 42 -SwapChain 0xA -DurationSeconds 2
}
try {
    $clean = Test-Capture 60
    if (!$clean.TimingGatePassed -or $clean.Intervals -ne 60 -or $clean.RenderedFps -ne 30 -or $clean.P95Ms -ne 33.333) {
        throw 'Clean capture should pass and ignore other processes and swap chains.'
    }
    $hitch = Test-Capture 50 -Hitch
    if ($hitch.TimingGatePassed -or !$hitch.CompleteWindow -or $hitch.Over100Ms -ne 1 -or $hitch.Over500Ms -ne 1 -or $hitch.P99Ms -ne 550) {
        throw 'Complete capture with a 550 ms hitch must fail and count it.'
    }
    $short = Test-Capture 30
    if ($short.TimingGatePassed -or $short.CompleteWindow) {
        throw 'An incomplete capture must fail even at steady 30 FPS.'
    }
    'FrameHarbor route score: clean, hitch and incomplete cases passed.'
} finally {
    Remove-Item -LiteralPath $fixture
}
