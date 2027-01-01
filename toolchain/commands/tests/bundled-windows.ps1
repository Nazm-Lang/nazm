# The Windows archive on a machine with no compiler: `nazm build` with the clang and the linker the archive carries
# (`openspec/changes/windows-linker`, D1 and D5). `Path` holds the archive's bin\ and Windows' own System32, nothing
# else, and the archive and the programs stand in a folder whose name has a space; at the end, in one whose name has a
# letter outside ASCII too.
#
#   powershell -File bundled-windows.ps1 DIR [CLANG_BIN]     (DIR holds bin\ and libexec\, as unpacked)
#
# CLANG_BIN, the bin\ of an installed clang for MinGW-w64, is used for the one case that falls back to `Path`; without it
# that case is skipped. DIR is copied and not changed; everything written is in one temporary folder, removed at the end.
param([Parameter(Mandatory)][string]$Dir, [string]$Clang = "")
$root = Join-Path $env:TEMP ("nazm cc " + [Guid]::NewGuid().ToString("N").Substring(0, 8))
$nazm = "$root\nazm"; $work = "$root\work"; $cc = "$nazm\libexec\nazm\cc"; $system = "$env:SystemRoot\System32"
New-Item -ItemType Directory $work, "$root\cache", "$root\broken" | Out-Null
Copy-Item -Recurse -LiteralPath $Dir $nazm
# A program named clang.exe that does nothing of a compiler's work: it ends with status 2.
Copy-Item "$system\find.exe" "$root\broken\clang.exe"
$programs = @{
    hello   = "fn main() { println(`"hi`") }`n"
    tasks   = @'
fn square(n: Int, out: Chan[Int]) ! {} { chan_send_of(out, n * n); }
fn main(sp: SpawnCap) ! { io, spawn } {
    let out = chan_new_of[Int](64)
    scope { for i in 0..50 { spawn square(i, out) } }
    chan_close_of(out)
    let mut sum = 0
    let got = vec_new[Int]()
    while chan_recv_of(out, got) { sum += vec_pop(got) }
    println(sum)
}
'@
    tls     = @'
use "@std/ioerror"
use "@std/net"
use "@std/tls"
fn main(net: NetCap) ! { io } {
    let sock = match tcp_connect(net, "1.1.1.1:443", 10000) { Ok(s) => s, Err(_) => { println("no network"); return } }
    let config = match tls_client_system() { Ok(c) => c, Err(e) => { println(tls_error_show(e)); return } }
    match tls_connect(config, sock, "one.one.one.one") {
        Ok(t) => { println("session"); tls_close(t); }
        Err(e) => println(tls_error_show(e)),
    }
}
'@
    names   = @'
fn main(io: IoCap) {
    for n in ["caf\u{e9}.txt", "\u{9ac}\u{9be}\u{982}\u{9b2}\u{9be}.txt", "\u{65e5}\u{672c}.txt", "\u{1f600}.txt"] {
        let before = file_exists(n)
        let wrote = write_file(n, n)
        println(if !before && wrote >= 0 && file_exists(n) && read_file(n) == n { "ok" } else { "no" })
    }
}
'@
    gdi     = "extern `"C`" fn batch() -> Int = `"GdiGetBatchLimit`"`nfn main(c: ForeignCap) ! { io, foreign } { println(if batch() > 0 { `"gdi32`" } else { `"none`" }) }`n"
    lib     = "pub extern `"C`" fn twice(n: Int) -> Int ! {} = `"twice`" { n * 2 }`n"
    tested  = "use `"@std/test`"`nfn add(a: Int, b: Int) -> Int ! {} { a + b }`nfn main() { println(add(1, 2)) }`n@test`nfn adds() -> Result[Int, Str] { assert_eq_int(`"add`", add(1, 2), 3) }`n"
}
$utf8 = New-Object Text.UTF8Encoding $false
foreach ($n in $programs.Keys) { [IO.File]::WriteAllText("$work\$n.nz", ($programs[$n] -replace "`r", ""), $utf8) }
[IO.File]::WriteAllText("$work\host.c", "long long twice(long long); int printf(const char *, ...);`nint main(void) { printf(`"%d\n`", (int)twice(21)); return 0; }`n", $utf8)

# A backquote is `-like`'s own sign, so `?` stands for one in what is wanted.
# `program arguments` in the work folder, `Path` being $path and the rest of the environment the test's: its status, and both
# its outputs as one line.
function Run($program, $arguments, $path = "$nazm\bin;$system", $named = "") {
    $i = New-Object Diagnostics.ProcessStartInfo $program, $arguments
    $i.WorkingDirectory = $work; $i.UseShellExecute = $false
    $i.RedirectStandardInput = $true; $i.RedirectStandardOutput = $true; $i.RedirectStandardError = $true
    $i.StandardOutputEncoding = $utf8; $i.StandardErrorEncoding = $utf8
    foreach ($v in @($i.EnvironmentVariables.Keys)) { if ($v -like "nazm_*" -or $v -eq "_" -or $v -ieq "path") { $i.EnvironmentVariables.Remove($v) } }
    if (-not (Test-Path -LiteralPath $program)) { return "$program is not there" }
    $i.EnvironmentVariables.Add("Path", $path); $i.EnvironmentVariables.Add("NAZM_USER_CACHE_DIR", "$root\cache")
    if ($named) { $i.EnvironmentVariables.Add("NAZM_CLANG", $named) }
    $p = [Diagnostics.Process]::Start($i)
    $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync(); $p.StandardInput.Close()
    if (-not $p.WaitForExit(600000)) { & "$system\taskkill.exe" /t /f /pid $p.Id 2>&1 | Out-Null; return "still running after 600 s" }
    "$($p.ExitCode):" + (($out.Result + $err.Result) -replace "`r", "" -replace "`n", "|")
}
$script:bad = 0; $script:ran = 0
function Check($name, $said, $want) {
    $script:ran++
    if ($said -like $want) { "ok       $name" } else { $script:bad++; "FAILED   ${name}: wanted $want, got " + $said.Substring(0, [Math]::Min(900, $said.Length)) }
}
# Builds NAME.nz fresh with the options, and runs it: what it says, or what the build said.
function Made($name, $options = "", $path = "$nazm\bin;$system", $named = "") {
    Remove-Item "$work\$name.exe" -ErrorAction SilentlyContinue
    $b = Run "$nazm\bin\nazm.exe" "build --no-cache $options $name.nz -o $name.exe" $path $named
    if (-not $b.StartsWith("0:")) { return "build $b" }
    Run "$work\$name.exe" ""
}
try {
    Check "doctor names the archive's own clang" (Run "$nazm\bin\nazm.exe" "doctor") "0:*ok*this archive's own: *\libexec\nazm\cc\bin\clang.exe|linker*?ld.lld*has what it needs here.|"
    Check "hello" (Made "hello") "0:hi|"
    Check "hello, cached twice" ((Run "$nazm\bin\nazm.exe" "build hello.nz -o hello.exe") + (Run "$nazm\bin\nazm.exe" "build --build-report hello.nz -o hello.exe")) '0:hello.exe|*0:*"compiled":0,"reused":*hello.exe*'
    Check "hello at --opt-level 2" (Made "hello" "--opt-level 2") "0:hi|"
    Check "hello by --backend nazm" (Made "hello" "--backend nazm") "0:hi|"
    Check "tasks" (Made "tasks") "0:40425|"
    $tls = Made "tls"
    if ($tls -eq "0:no network|") { "skipped  TLS, the handshake: built and started, but 1.1.1.1:443 was not reached" } else { Check "TLS by SChannel" $tls "0:session|" }
    Check "--sandbox" (Made "hello" "--sandbox") "0:hi|"
    Check "a static library" (Run "$nazm\bin\nazm.exe" "build --no-cache --lib lib.nz -o lib.a") "0:*"
    Check "a C program with it, by the archive's clang" ((Run "$cc\bin\clang.exe" "host.c lib.a -static -pthread -lws2_32 -lbcrypt -o host.exe") + (Run "$work\host.exe" "")) "0:0:42|"
    Check "a DLL is refused by name" (Run "$nazm\bin\nazm.exe" "build --lib --shared lib.nz -o lib.dll") "5:*builds no DLL for*"
    Check "--link of a Windows import library" (Made "gdi" "--link `"$cc\x86_64-w64-mingw32\lib\libgdi32.a`"") "0:gdi32|"
    Check "nazm test, native too" (Run "$nazm\bin\nazm.exe" "test tested.nz") "0:*"
    Check "nazm run" (Run "$nazm\bin\nazm.exe" "run hello.nz") "0:hi|"
    Check "provenance names it" ((Run "$nazm\bin\nazm.exe" "build hello.nz -o hello.exe --provenance p.json") + [IO.File]::ReadAllText("$work\p.json")) '0:*"driver": "libexec/nazm/cc/bin/clang.exe"*'
    Check "a broken clang earlier on Path is not used" (Made "hello" "" "$root\broken;$nazm\bin;$system") "0:hi|"

    # Files named in Latin, Bengali, Japanese and an emoji: by these names in the folder, not by others.
    Check "files with letters outside ASCII in their names" (Made "names") "0:ok|ok|ok|ok|"
    Check "... as Windows lists them" "$(@([char]0xE9, [char]0x9AC, [char]0x65E5, [char]::ConvertFromUtf32(0x1F600)) | ForEach-Object { $c = $_; @([IO.Directory]::GetFiles($work, '*.txt') | Where-Object { $_.Contains($c) }).Count })" "1 1 1 1"

    # The same with letters outside ASCII in every path.
    $there = "$root\$([char]0xE9) $([char]0x9AC)$([char]0x65E5)"; New-Item -ItemType Directory $there | Out-Null
    Move-Item -LiteralPath $nazm "$there\nazm"; Move-Item -LiteralPath $work "$there\work"
    $ascii = $nazm, $work; $nazm = "$there\nazm"; $work = "$there\work"
    Check "letters outside ASCII in the path" (Made "hello") "0:hi|"
    Check "... a cached build, and doctor" ((Run "$nazm\bin\nazm.exe" "build hello.nz -o hello.exe") + (Run "$nazm\bin\nazm.exe" "doctor")) "0:*0:*has what it needs here.|"
    Check "... and nazm test" (Run "$nazm\bin\nazm.exe" "test tested.nz") "0:*"
    Move-Item -LiteralPath $nazm $ascii[0]; Move-Item -LiteralPath $work $ascii[1]; $nazm, $work = $ascii

    Remove-Item "$work\hello.exe" -ErrorAction SilentlyContinue
    $gone = "$root\nowhere\clang.exe"
    Check "NAZM_CLANG, a wrong path" (Run "$nazm\bin\nazm.exe" "build hello.nz -o hello.exe" "$nazm\bin;$system" $gone) "4:*?NAZM_CLANG? names ?${gone}?, which is not a file*"
    Check "NAZM_CLANG, a name" (Run "$nazm\bin\nazm.exe" "build hello.nz -o hello.exe" "$nazm\bin;$system" "clang") "4:*which is not an absolute path*"
    Check "NAZM_CLANG, no compiler" (Run "$nazm\bin\nazm.exe" "build --no-cache hello.nz -o hello.exe" "$nazm\bin;$system" "$root\broken\clang.exe") "4:*"
    Check "... and nothing was built" "$(Test-Path "$work\hello.exe")" "False"
    Check "doctor, NAZM_CLANG wrong" (Run "$nazm\bin\nazm.exe" "doctor" "$nazm\bin;$system" $gone) "4:*MISSING*?NAZM_CLANG? names*Set ?NAZM_CLANG?*"
    Check "NAZM_CLANG, a right path" (Made "hello" "" "$root\broken;$nazm\bin;$system" "$cc\bin\clang.exe") "0:hi|"

    Move-Item -LiteralPath $cc "$root\cc-away"
    Check "without its own, and none on Path" (Run "$nazm\bin\nazm.exe" "build --no-cache hello.nz -o hello.exe") "4:*?clang? was not found on PATH*the release archive carries its own clang*"
    Check "doctor, the same" (Run "$nazm\bin\nazm.exe" "doctor") "4:*?clang? was not found on PATH*unpack the whole archive again*"
    if ($Clang) { Check "without its own, Path's is used" (Made "hello" "" "$nazm\bin;$Clang;$system") "0:hi|" } else { "skipped  without its own, Path's is used: no CLANG_BIN was given" }
} finally { Remove-Item -Recurse -Force -LiteralPath $root -ErrorAction SilentlyContinue }
"bundled-windows: $ran ran, $bad failed"
exit [int]($bad -gt 0)
