@echo off
setlocal
pushd "%~dp0" || exit /b 1
set "GODOT=engine\Godot_v4.8-stable_win64.exe"
if not exist "%GODOT%" (
  echo Godot 4.8 not found. Download it from https://godotengine.org/download
  echo and place Godot_v4.8-stable_win64.exe in the "engine" folder.
  pause
  popd
  exit /b 1
)
set "IMPORT_GODOT=%GODOT%"
if exist "engine\Godot_v4.8-stable_win64_console.exe" set "IMPORT_GODOT=engine\Godot_v4.8-stable_win64_console.exe"
echo Preparing Summit Line. The first launch can take a little longer.
start "" /wait "%IMPORT_GODOT%" --headless --path "ski_game" --import
if not "%ERRORLEVEL%"=="0" goto :import_failed
start "" /wait "%IMPORT_GODOT%" --headless --path "ski_game" --check-only --script res://scripts/main.gd
if not "%ERRORLEVEL%"=="0" goto :import_failed
start "" "%GODOT%" --path "ski_game"
set "LAUNCH_STATUS=%ERRORLEVEL%"
popd
exit /b %LAUNCH_STATUS%

:import_failed
echo Godot could not prepare Summit Line. Check that the project folder is writable,
echo then open ski_game\project.godot in the Godot 4.8 editor to see the error.
pause
popd
exit /b 1
