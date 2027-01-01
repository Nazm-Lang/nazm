# The Windows half of sandbox-windows.sh: runs its cases, in the folder it built them in. Nothing outside it is written.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path; Set-Location $here
# Cargo's settings here ask for `main`'s result as a line of its own.
Remove-Item env:NAZM_RESULT_REPORT -ErrorAction SilentlyContinue
$bad = 0; $ran = 0
function Fail($m) { $script:bad++; Write-Output "FAILED $m" }
function Layout {
    cmd /c 'rmdir work\in\away 2>nul & rmdir /s /q work 2>nul' | Out-Null
    New-Item -ItemType Directory -Force work\in\deep\er, work\in2, work\far | Out-Null
    foreach ($f in 'secret.txt', 'in\secret.txt', 'in\gone.txt', 'in\deep\er\secret.txt', 'in2\secret.txt', 'far\secret.txt') { Set-Content work\$f 'secret' }
    cmd /c 'mklink /j work\in\away work\far' | Out-Null
}
function Run($exe) { Push-Location work; $said = (cmd /c "..\$exe 2>&1" | Out-String).Trim(); $script:status = $LASTEXITCODE; Pop-Location; $said }
function Left { & { foreach ($p in 'in', 'in2', 'in\secret.txt') { icacls work\$p 2>$null } } | Select-String 'S-1-15-2' }
$packages = Join-Path $env:LOCALAPPDATA 'Packages'
function Containers { @(Get-ChildItem $packages -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -cmatch '^[a-p]{32}$' }).Count }
$before = Containers
$victim = Start-Process .\victim.exe -PassThru -WindowStyle Hidden; $env:VICTIM = $victim.Id
try {
    foreach ($line in Get-Content cases.txt) {
        $w = $line -split ' '; $ran++
        Layout; $a = Run "$($w[0])-open.exe"; if ($a -ne 'got') { Fail "$($w[0]): without the sandbox it must succeed, and said '$a'"; continue }
        Layout; $b = Run "$($w[0])-held.exe"; if ($b -ne $w[3]) { Fail "$($w[0]): sandboxed, wanted $($w[3]), and it said '$b'" }
        if (Left) { Fail "$($w[0]): an access entry was left behind" }
    }
    Layout
    $ran++; $s = Run 'status-held.exe'; if ($s -ne 'ran' -or $status -ne 5) { Fail "status: wanted 'ran' and 5, got '$s' and $status" }
    $ran++; $s = Run 'nowhere-held.exe'; if ($s -notmatch 'N0419' -or $status -ne 2) { Fail "a folder that is not there: wanted N0419 and 2, got '$s' and $status" }
    # Told that it is in the container when it is not.
    $ran++; $env:NAZM_SANDBOXED = 'abcdefghijklmnop'; $s = Run 'status-held.exe'; Remove-Item env:NAZM_SANDBOXED
    if ($s -notmatch 'N0419' -or $status -ne 2) { Fail "a false container: wanted N0419 and 2, got '$s' and $status" }
    $ran++; if ((Containers) -ne $before) { Fail "containers left behind: $before before, $(Containers) after" }
} finally { Stop-Process -Id $victim.Id -Force; cmd /c 'rmdir work\in\away 2>nul & rmdir /s /q work 2>nul' | Out-Null }
Write-Output "sandbox-windows: $ran ran, $bad failed"
if ($bad) { exit 1 }
