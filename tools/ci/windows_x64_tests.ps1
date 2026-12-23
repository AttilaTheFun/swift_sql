# swift_sql's tests built for x86-64 and run on Windows on Arm, which runs
# x86-64 programs: release.yml's Windows job, after `swift test` (Arm's).
#
# Swift's Arm toolchain for Windows has x86-64's SDK and test libraries, and
# its runtime as a merge module for apps' installers (Redistributables). The
# runtime is taken out of that, so nothing is downloaded.
#
# It relies on SwiftPM's older build system (--build-system native), which is
# deprecated: the default one ignores --triple (Swift 6.4.2: it builds for Arm
# and says nothing), so the program's processor is checked too. Once the
# default one honours --triple, delete this script if `swift test --triple
# x86_64-unknown-windows-msvc` then builds and runs the tests by itself.
$ErrorActionPreference = 'Stop'
$scratch = Join-Path $env:RUNNER_TEMP 'x64'
$runtime = Join-Path $env:RUNNER_TEMP 'x64-runtime'
$swift = Join-Path $env:LOCALAPPDATA 'Programs\Swift'
$version = Split-Path (Resolve-Path "$swift\Platforms\*") -Leaf
if (@($version).Count -ne 1) { throw "one Swift expected, not $version" }

function Invoke($object, $kind, $name, $arguments) {
    $object.GetType().InvokeMember($name, $kind, $null, $object, $arguments)
}
function Query($database, $sql) {
    $view = Invoke $database InvokeMethod OpenView @($sql)
    Invoke $view InvokeMethod Execute $null | Out-Null
    $view
}

# The runtime: the module's cabinet, whose files are named by their keys.
New-Item -ItemType Directory -Force -Path "$runtime\raw" | Out-Null
$installer = New-Object -ComObject WindowsInstaller.Installer
$module = Invoke $installer InvokeMethod OpenDatabase @("$swift\Redistributables\$version\rtl.shared.amd64.msm", 0)
$record = Invoke (Query $module "SELECT ``Data`` FROM ``_Streams`` WHERE ``Name``='MergeModule.CABinet'") InvokeMethod Fetch $null
$left = Invoke $record GetProperty DataSize @(1)
$cabinet = [IO.File]::Create("$runtime\runtime.cab")
while ($left -gt 0) {
    # Two bytes to a character (3: the bytes as they are).
    $count = [Math]::Min(1MB, $left)
    $text = Invoke $record InvokeMethod ReadStream @(1, $count, 3)
    $bytes = New-Object byte[] ($text.Length * 2)
    [Buffer]::BlockCopy($text.ToCharArray(), 0, $bytes, 0, $bytes.Length)
    $cabinet.Write($bytes, 0, $count)
    $left -= $count
}
$cabinet.Close()
expand.exe -F:* "$runtime\runtime.cab" "$runtime\raw" | Out-Null
if ($LASTEXITCODE) { throw 'the runtime''s cabinet did not expand' }
$files = Query $module 'SELECT `File`, `FileName` FROM `File`'
while ($record = Invoke $files InvokeMethod Fetch $null) {
    $name = (Invoke $record GetProperty StringData @(2)).Split('|')[-1]
    Move-Item -LiteralPath "$runtime\raw\$(Invoke $record GetProperty StringData @(1))" "$runtime\$name" -Force
}

# SwiftPM's progress is on stderr, which PowerShell would take for an error.
$ErrorActionPreference = 'Continue'
swift build --build-system native --build-tests --triple x86_64-unknown-windows-msvc --scratch-path $scratch
if ($LASTEXITCODE) { exit $LASTEXITCODE }
$ErrorActionPreference = 'Stop'

$tests = "$scratch\x86_64-unknown-windows-msvc\debug\swift_sqlPackageTests"
Copy-Item "$tests.xctest" "$tests.exe"
$header = [IO.File]::ReadAllBytes("$tests.exe")
$machine = [BitConverter]::ToUInt16($header, [BitConverter]::ToInt32($header, 60) + 4)
if ($machine -ne 0x8664) { throw ('the tests were built for {0:x}, not x86-64' -f $machine) }

# Only x86-64's libraries: Swift's own tools, Arm's, can't run from here on.
$libraries = "$swift\Platforms\$version\Windows.platform\Developer\Library"
$env:PATH = "$runtime;$libraries\Testing-$version\usr\bin64;$libraries\XCTest-$version\usr\bin64;$env:SystemRoot\System32"
Write-Output 'The tests, as an x86-64 program:'
$ErrorActionPreference = 'Continue'
& "$tests.exe"
exit $LASTEXITCODE
