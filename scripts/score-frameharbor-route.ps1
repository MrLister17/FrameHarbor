[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Csv,
    [Parameter(Mandatory = $true)][ValidateRange(1, 2147483647)][int]$ProcessId,
    [Parameter(Mandatory = $true)][string]$SwapChain,
    [ValidateRange(0, 86400)][double]$StartSeconds = 0,
    [ValidateRange(1, 3600)][double]$DurationSeconds = 300
)
$ErrorActionPreference = 'Stop'
$rows = @(Import-Csv -LiteralPath $Csv)
if (!$rows.Count) { throw 'Capture is empty.' }
$columns = $rows[0].PSObject.Properties.Name
foreach ($column in 'ProcessID','SwapChainAddress','TimeInSeconds','MsBetweenPresents') {
    if ($column -notin $columns) { throw "Missing $column. Capture with PresentMon --v1_metrics." }
}
$culture = [Globalization.CultureInfo]::InvariantCulture
$style = [Globalization.NumberStyles]::Float
$endSeconds = $StartSeconds + $DurationSeconds
$values = [Collections.Generic.List[double]]::new()
$first = $null
$previous = $null
foreach ($row in $rows) {
    if ($row.ProcessID -ne [string]$ProcessId -or $row.SwapChainAddress -ne $SwapChain) { continue }
    $t = 0.0
    if (![double]::TryParse($row.TimeInSeconds, $style, $culture, [ref]$t) -or ![double]::IsFinite($t)) {
        throw 'Invalid capture timestamp.'
    }
    if ($t -lt $StartSeconds -or $t -gt $endSeconds) { continue }
    if ($null -eq $first) { $first = $t; $previous = $t; continue }
    if ($t -le $previous) { throw 'Selected frame timestamps are not strictly increasing.' }
    $ms = 0.0
    if (![double]::TryParse($row.MsBetweenPresents, $style, $culture, [ref]$ms) -or ![double]::IsFinite($ms) -or $ms -le 0) {
        throw 'Invalid app frame interval.'
    }
    $values.Add($ms)
    $previous = $t
}
if ($values.Count -eq 0) { throw 'No frame intervals in that process/swap-chain/time window.' }
$values.Sort()
function Percentile([double]$p) { $values[[int][math]::Ceiling($values.Count * $p) - 1] }
$span = $previous - $first
$rendered = $values.Count / $span
$p95 = Percentile 0.95
$p99 = Percentile 0.99
$hitches100 = @($values | Where-Object { $_ -gt 100 }).Count
$hitches500 = @($values | Where-Object { $_ -gt 500 }).Count
# Allow only boundary samples lost by starting/stopping the capture, not a short run.
$complete = $span -ge $DurationSeconds - 0.25
[pscustomobject]@{
    ProcessId = $ProcessId
    SwapChain = $SwapChain
    CapturedSeconds = [math]::Round($span, 3)
    CompleteWindow = $complete
    Intervals = $values.Count
    RenderedFps = [math]::Round($rendered, 2)
    P50Ms = Percentile 0.50
    P95Ms = $p95
    P99Ms = $p99
    WorstMs = $values[$values.Count - 1]
    Over100Ms = $hitches100
    Over500Ms = $hitches500
    TimingGatePassed = $complete -and ($rendered -ge 29.7) -and ($p95 -le 35) -and ($p99 -le 40) -and ($hitches100 -eq 0)
}
