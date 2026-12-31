# The Windows archive as a person uses it: unpacked, its bin\ and clang put on `Path` as INSTALL.txt says, nothing
# else named. Every other Windows lane names the stages by variable and passes `PATH` in capitals, so none saw that an
# installed `nazm.exe` found no stage: Windows' own name is `Path` (0.13.1).
#
#   powershell -File installed-windows.ps1 DIR CLANG_BIN     (DIR holds bin\ and libexec\)
#
# With standard input a pipe nobody writes to (0.13.0 waited on it), one that ends, and one with input to pass on.
param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Clang)
$work = Join-Path $env:TEMP ("nazm-installed-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory $work | Out-Null
$utf8 = New-Object Text.UTF8Encoding $false
$programs = @{
    hello  = "fn main() { println(`"hi`") }`n"
    status = "fn main() -> Int {`n    println(`"x`")`n    7`n}`n"
    echo   = "use `"@std/io`"`nfn main(io: IoCap) {`n    for l in io_stdin_lines(io).unwrap_or([]) { println(l) }`n}`n"
}
foreach ($n in $programs.Keys) { [IO.File]::WriteAllText("$work\$n.nz", $programs[$n], $utf8) }
# A package with a dependency: until 0.13.3 its source root, a directory, was asked for as a file, which Windows opens none as.
$package = "schema = `"nazm.package/1`"`n`n[package]`nname = `"{0}`"`nversion = `"0.1.0`"`n"
foreach ($f in @(
        @("geo", "nazm.toml", ($package -f "geo")),
        @("geo\src", "lib.nz", "pub fn area(w: Int, h: Int) -> Int { w * h }`n"),
        @("app", "nazm.toml", (($package -f "app") + "main = `"main.nz`"`n`n[dependencies]`ngeo = { path = `"../geo`", version = `"0.1.0`" }`n")),
        @("app\src", "main.nz", "use `"geo:lib.nz`"`nfn main() { println(area(2, 3)) }`n"))) {
    New-Item -ItemType Directory -Force "$work\$($f[0])" | Out-Null
    [IO.File]::WriteAllText("$work\$($f[0])\$($f[1])", $f[2], $utf8)
}

function Run($name, $arguments, $feed, $end) {
    $i = New-Object Diagnostics.ProcessStartInfo "$Dir\bin\nazm.exe", $arguments
    $i.WorkingDirectory = $work; $i.UseShellExecute = $false
    $i.RedirectStandardInput = $true; $i.RedirectStandardOutput = $true; $i.RedirectStandardError = $true
    foreach ($v in @($i.EnvironmentVariables.Keys)) { if ($v -like "nazm_*" -or $v -eq "_" -or $v -ieq "path") { $i.EnvironmentVariables.Remove($v) } }
    $i.EnvironmentVariables.Add($name, "$Dir\bin;$Clang;$env:SystemRoot\system32;$env:SystemRoot")
    $p = [Diagnostics.Process]::Start($i)
    $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
    if ($feed) { $p.StandardInput.Write($feed) }
    if ($end) { $p.StandardInput.Close() }
    if (-not $p.WaitForExit(120000)) { & taskkill /t /f /pid $p.Id 2>&1 | Out-Null; return "still running after 120 s" }
    "$($p.ExitCode):" + (($out.Result -replace "`r", "") -replace "`n", "|") + $(if ($p.ExitCode -notin 0, 7) { $err.Result.Split("`n")[0] })
}

$bad = 0
foreach ($c in @(
        @("Path, input ends", "0:hi|", "Path", "run hello.nz", $null, $true, 3),
        @("Path, idle pipe", "0:hi|", "Path", "run hello.nz", $null, $false, 6),
        @("PATH, idle pipe", "0:hi|", "PATH", "run hello.nz", $null, $false, 2),
        @("exit status", "7:x|", "Path", "run status.nz", $null, $false, 2),
        @("input passed on", "0:a|b|", "Path", "run echo.nz", "a`nb`n", $true, 4),
        @("package, run", "0:6|", "Path", "run app\src\main.nz", $null, $true, 1),
        @("package, check", "0:ok|", "Path", "check --no-cache app\src\main.nz", $null, $true, 1),
        @("package, root", "0:ok|", "Path", "check --no-cache app\src\main.nz --source-root app\src", $null, $true, 1),
        @("package, build", "0:app.exe|", "Path", "build app\src\main.nz -o app.exe", $null, $true, 1),
        @("build", "0:hello.exe|", "Path", "build hello.nz -o hello.exe", $null, $true, 1))) {
    $wrong = @(1..$c[6] | ForEach-Object { Run $c[2] $c[3] $c[4] $c[5] } | Where-Object { $_ -ne $c[1] })
    $bad += $wrong.Count
    "{0,-18}{1} of {2}{3}" -f $c[0], ($c[6] - $wrong.Count), $c[6], $(if ($wrong) { "  first wrong: " + $wrong[0] })
}
if (-not (Test-Path "$work\hello.exe") -or (& "$work\hello.exe" | Out-String).Trim() -ne "hi") { $bad++; "the built program did not print hi" }
Remove-Item -Recurse -Force $work
"installed-windows: " + $(if ($bad) { "$bad wrong" } else { "all right" })
exit [int]($bad -gt 0)
