# Windows CI only. No user preferences are submitted, and discovery stays off.
$ErrorActionPreference = 'Stop'
$release = (Resolve-Path 'generated/build/windows/x64/runner/Release').Path
$executable = Join-Path $release 'most.exe'
$profilePath = (New-Item -ItemType Directory -Path (Join-Path $env:RUNNER_TEMP ([guid]::NewGuid().ToString()))).FullName
$children = [Collections.Generic.List[Diagnostics.Process]]::new()

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class MostTestWindow {
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  private static extern int GetClassName(IntPtr hwnd, StringBuilder buffer, int size);

  public static string ClassName(IntPtr handle) {
    var name = new StringBuilder(256);
    GetClassName(handle, name, name.Capacity);
    return name.ToString();
  }
}
'@

function Start-MostTestProcess {
  $info = [Diagnostics.ProcessStartInfo]::new()
  $info.FileName = $executable
  $info.WorkingDirectory = $release
  $info.UseShellExecute = $false
  $info.Environment['LOCALAPPDATA'] = $profilePath
  $child = [Diagnostics.Process]::Start($info)
  $children.Add($child)
  $clock = [Diagnostics.Stopwatch]::StartNew()
  while ($clock.Elapsed.TotalSeconds -lt 30) {
    $child.Refresh()
    if ($child.HasExited) { throw "Early exit ($($child.ExitCode))" }
    if ($child.MainWindowHandle -ne [IntPtr]::Zero -and $child.MainWindowTitle -eq 'Flit') {
      return $child
    }
    Start-Sleep -Milliseconds 200
  }
  throw 'No visible Flit window within 30 seconds.'
}

function Close-MostTestProcess([Diagnostics.Process] $Child, [int] $ExpectedCode) {
  if (-not $Child.CloseMainWindow()) { throw 'Window did not accept close request.' }
  if (-not $Child.WaitForExit(10000)) { throw 'Timed out waiting for exit.' }
  if ($Child.ExitCode -ne $ExpectedCode) {
    throw "Expected $ExpectedCode but received $($Child.ExitCode)."
  }
}

try {
  $primary = Start-MostTestProcess
  if (-not (Test-Path (Join-Path $profilePath 'MOST/instance.lock'))) {
    throw 'Missing lock in the isolated test profile.'
  }
  if ([MostTestWindow]::ClassName($primary.MainWindowHandle) -ne 'FLUTTER_RUNNER_WIN32_WINDOW') {
    throw 'Expected the primary Flutter window.'
  }
  Write-Host 'MOST primary window opened.'
  $duplicate = Start-MostTestProcess
  if ([MostTestWindow]::ClassName($duplicate.MainWindowHandle) -ne '#32770') {
    throw 'Expected a native Windows dialog for the duplicate instance.'
  }
  Close-MostTestProcess -Child $duplicate -ExpectedCode 1
  $primary.Refresh()
  if ($primary.HasExited -or -not $primary.Responding) { throw 'Primary instance stopped responding.' }
  Write-Host 'Second launch rejected. Primary window still responds.'
  Close-MostTestProcess -Child $primary -ExpectedCode 0
  $restarted = Start-MostTestProcess
  Close-MostTestProcess -Child $restarted -ExpectedCode 0
  Write-Host 'Restart after normal exit succeeded.'
} finally {
  foreach ($child in $children) {
    if (-not $child.HasExited) {
      $child.Kill()
      $null = $child.WaitForExit(5000)
    }
    $child.Dispose()
  }
  Remove-Item -LiteralPath $profilePath -Recurse -Force
}
