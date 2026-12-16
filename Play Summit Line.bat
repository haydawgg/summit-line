@echo off
cd /d "%~dp0"
if not exist "engine\Godot_v4.8-stable_win64.exe" (
  echo Godot 4.8 not found. Download it from https://godotengine.org/download
  echo and place Godot_v4.8-stable_win64.exe in the "engine" folder.
  pause
  exit /b 1
)
start "" "engine\Godot_v4.8-stable_win64.exe" --path ski_game
