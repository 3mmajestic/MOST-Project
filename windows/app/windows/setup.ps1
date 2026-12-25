$ErrorActionPreference = 'Stop'
$runner = 'generated/windows/runner'
$main = Join-Path $runner 'main.cpp'
$window = Join-Path $runner 'flutter_window.cpp'
$src = Get-Content $window -Raw
$register = 'RegisterPlugins(flutter_controller_->engine());'
$handler = 'LPARAM const lparam) noexcept {'
if (-not $src.Contains($register) -or -not $src.Contains($handler)) {
  throw 'The Flutter Windows window template changed. Review MOST shell integration.'
}
if (-not $src.Contains('most_shell::Bind')) {
  $src = '#include "most_shell.h"' + [Environment]::NewLine + $src
  $src = $src.Replace($register, $register + [Environment]::NewLine +
    '  most_shell::Bind(GetHandle(), flutter_controller_->engine()->messenger());')
  $src = $src.Replace($handler, $handler + [Environment]::NewLine +
    '  if (most_shell::Handle(hwnd, message, wparam, lparam)) return 0;')
  Set-Content $window -Value $src -Encoding utf8
}
$entry = Get-Content $main -Raw
$attach = '  // Attach to console when present'
if (-not $entry.Contains($attach)) {
  throw 'The Flutter Windows main template changed. Review MOST DLL search hardening.'
}
if (-not $entry.Contains('SetDllDirectoryW')) {
  # Never load a DLL from the current folder (for example Downloads).
  $entry = $entry.Replace($attach, '  ::SetDllDirectoryW(L"");' + [Environment]::NewLine + $attach)
}
$entry.Replace('L"most"', 'L"Flit"') | Set-Content $main -Encoding utf8
# Task Manager and notices show FileDescription. ProductName stays: the
# settings folder is named after it.
$rc = Join-Path $runner 'Runner.rc'
$info = Get-Content $rc -Raw
$described = $info -replace '(VALUE "FileDescription", )"most"', '$1"Flit"'
if ($described -eq $info) { throw 'The Flutter Windows resource template changed. Review the Flit description.' }
Set-Content $rc -Value $described -Encoding utf8
Copy-Item app/windows/most_shell.h $runner -Force
Copy-Item app/windows/most_clipboard.h $runner -Force
Copy-Item app/assets/most.ico "$runner/resources/app_icon.ico" -Force
Copy-Item app/lib/*.dart generated/lib/ -Force
Copy-Item app/test/*.dart generated/test/ -Force
# The code shared with Android (MOST-Project/shared).
Copy-Item ../shared/lib/*.dart generated/lib/ -Force
Copy-Item ../shared/test/*.dart generated/test/ -Force
# The letters of the interface. The template's pubspec ends with "flutter:".
New-Item -ItemType Directory generated/fonts -Force | Out-Null
Copy-Item ../shared/fonts/*.ttf, ../shared/fonts/*.txt generated/fonts/ -Force
$pubspec = Get-Content generated/pubspec.yaml -Raw
if (-not $pubspec.Contains('uses-material-design: true')) { throw 'The Flutter pubspec template changed. Review the fonts.' }
if (-not $pubspec.Contains('Bricolage Grotesque')) {
  $pubspec.TrimEnd() + [Environment]::NewLine + (Get-Content ../shared/fonts/fonts.yaml -Raw) | Set-Content generated/pubspec.yaml -Encoding utf8
}
