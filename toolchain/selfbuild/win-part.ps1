# The Windows half of a run `windows-selfbuild.sh` made with WSB_PART=make: its `bundle.tgz` unpacked in the
# directory the steps name (by default C:\Users\nazmci\nazm-w17), this script beside it.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File win-part.ps1
#
# The same as the script does over ssh: the runner's four probes, each of which must be stopped for its own reason,
# then every step of `a.txt`, then the built programs of `b.txt`. Everything runs through `win-run.ps1`, one at a time.
# Leaves `got.tgz` for `windows-compare.sh`, whose `host.txt` says which Windows it was and, last, `part: whole`
# if every step ran. Exit 0 only then.
$ErrorActionPreference = 'Stop'
$R = $PSScriptRoot
Set-Location $R
$os = Get-CimInstance Win32_OperatingSystem
$notes = New-Object Collections.Generic.List[string]
$notes.Add("host: $($os.Caption.Trim()) $($os.Version)")
function Note([string]$m) { $notes.Add($m); [Console]::Out.WriteLine($m) }
function Pack([int]$status) {
    [IO.File]::WriteAllLines("$R\host.txt", $notes)
    & "$env:SystemRoot\System32\tar.exe" -czf got.tgz got cb host.txt skipped.txt a.report b.report
    if ($LASTEXITCODE -ne 0) { exit 4 }
    exit $status
}
foreach ($f in 'skipped.txt', 'a.report', 'b.report') { [IO.File]::WriteAllText("$R\$f", '') }
foreach ($d in 'got', 'state', 'cb', 'cache', 'tree') { New-Item -ItemType Directory -Path "$R\$d" | Out-Null }
& "$env:SystemRoot\System32\tar.exe" -xf tree.tar -C tree
if ($LASTEXITCODE -ne 0) { Note 'the tree did not unpack'; Pack 1 }

# One win-run over a steps file: its last line.
function Steps([string]$name, [string[]]$more) {
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$R\win-run.ps1" -Steps "$R\$name.txt" -Report "$R\$name.report" -StateDir "$R\state" @more
    $out | Select-Object -Last 1
}
$probes = @(
    @('p1', @(), "ANOMALY at 'probe-spin': deadline"),
    @('p2', @('-MaxOutMiB', '8'), "ANOMALY at 'probe-flood': output"),
    @('p3', @('-CeilingMiB', '300'), "ANOMALY at 'probe-ceiling': ceiling"),
    @('p4', @(), 'refused [heap-limit-too-large]'))
foreach ($p in $probes) {
    $last = Steps $p[0] $p[1]
    Note "$($p[0]): $last"
    if (-not "$last".Contains($p[2])) { Note "the runner's probe $($p[0]) did not hold; nothing else is run"; Pack 1 }
}
Remove-Item "$R\got\probe-*"

$last = Steps 'a' @()
Note "phase 1: $last"
if ("$last" -notmatch '^win-run: \d+ steps run$') { Pack 1 }

# A built program is run where its executable exists here and carries the counted heap, as on the Mac.
$keep = New-Object Collections.Generic.List[string]
$skip = New-Object Collections.Generic.List[string]
$has = @{}
foreach ($line in [IO.File]::ReadAllLines("$R\b.txt")) {
    $f = $line.Split("`t")
    $exe = $f[7]
    if (-not $has.ContainsKey($exe)) {
        $has[$exe] = $false
        if (Test-Path -LiteralPath $exe) {
            & "$env:SystemRoot\System32\findstr.exe" /m /c:'nazm: error[N0406]: out of memory: the heap limit of ' $exe | Out-Null
            $has[$exe] = ($LASTEXITCODE -eq 0)
        }
    }
    if ($has[$exe]) { $keep.Add($line) } else { $skip.Add($f[0]) }
}
[IO.File]::WriteAllLines("$R\b.txt", $keep)
[IO.File]::WriteAllLines("$R\skipped.txt", $skip)
$last = Steps 'b' @()
Note "phase 2: $last ($($skip.Count) without an executable or its counted heap not run)"
if ("$last" -notmatch '^win-run: \d+ steps run$') { Pack 1 }
$notes.Add('part: whole')
Pack 0
