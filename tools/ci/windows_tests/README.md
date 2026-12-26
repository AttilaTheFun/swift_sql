# The Windows tests, on Linux

`swift run --package-path tools/ci/windows_tests windows_tests <package> <out>` builds swift_sql's tests for Windows
with this machine's Swift and runs them under Wine, on Arm and on x86-64. release.yml's Windows step runs it on
Nimbus' `ci` image. For each, `<out>` gets the log and the exit status (`windows` is Arm's, `windows-x64` the other),
and the tool fails if either does.

- **Built** with a Swift SDK it makes out of swift.org's Windows SDK and Microsoft's headers and libraries, the two
  archives Isomer builds for Windows with (its tools/windows/README.md).
- **Run on Arm** by the image's Wine; **on x86-64** by WineHQ's own package, which Rosetta runs: the container has to
  have it (`"rosetta": true` in the runner's size). `xstate.c` is loaded into that Wine; it says why.
- What isn't Windows' own: Wine's file system, locks and, on x86-64, C runtime stand in for Microsoft's.

What it fetches comes from Nimbus' served files by SHA-256 (`Archive.swift`), since Microsoft's half may not be
redistributed and CI reaches few hosts. Off a CI runner, `WINDOWS_TESTS_FILES` is the address those files are under.

- Swift's Windows SDK and Microsoft's half: Isomer's.
- Swift's x86-64 runtime (`swift-6.4.2-windows-runtime-x86_64.tar.gz`): the DLLs of `rtl.shared.amd64.msm`, in
  swift.org's Arm installer for Windows, as Isomer's `make_swift_sdk.sh` takes a merge module apart, in a folder
  `runtime-x86_64`.
- x86-64 Wine: `wine-staging_11.23~resolute-1_amd64.deb` as WineHQ publishes it.

A new Swift in the image needs the first three made again; the tool refuses another release's.
