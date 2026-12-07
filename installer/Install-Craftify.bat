@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Craftify installer
rem Put this file next to Craftify-*.zip and double-click it. Optional: drag the _forever_ folder onto it.
rem It removes old CraftPath / Craftify add-on folders, then unpacks the newest Craftify zip. Nothing else is touched.

set "HERE=%~dp0"
set "ZIP="
for /f "delims=" %%z in ('dir /b /o:d "%HERE%Craftify-*.zip" 2^>nul') do set "ZIP=%HERE%%%z"
if not defined ZIP (echo No Craftify-*.zip found next to this file. & goto :end)

if not defined CRAFTIFY_NO_GAMECHECK tasklist /fi "imagename eq Wow.exe" | find /i "Wow.exe" >nul && (echo Please close World of Warcraft first, then run this again. & goto :end)

set "WOW=%~1"
if defined WOW goto :check
for %%d in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do (
  if not defined WOW for %%p in ("World of Warcraft" "Games\World of Warcraft" "games\World of Warcraft" "Program Files (x86)\World of Warcraft" "Program Files\World of Warcraft" "Blizzard\World of Warcraft") do (
    if not defined WOW if exist "%%d:\%%~p\_forever_\Interface\AddOns" set "WOW=%%d:\%%~p\_forever_"
  )
)
if not defined WOW (
  echo Could not find WoW Forever automatically.
  set /p "WOW=Paste the path to the _forever_ folder and press Enter: "
)

:check
set "WOW=%WOW:"=%"
if not exist "%WOW%\Interface\AddOns" (echo Not a WoW Forever folder: "%WOW%" ^(no Interface\AddOns inside^). & goto :end)
echo Game folder: %WOW%
echo Package:     %ZIP%
echo.
set "RESET=N"
set /p "RESET=Also reset Craftify settings (tour, prices, plan)? [y/N]: "

for %%a in (CraftPath Craftify) do if exist "%WOW%\Interface\AddOns\%%a" (rmdir /s /q "%WOW%\Interface\AddOns\%%a" && echo Removed old %%a)
if /i "%RESET%"=="Y" (
  del /s /q "%WOW%\WTF\Account\CraftPath.lua*" "%WOW%\WTF\Account\Craftify.lua*" >nul 2>&1
  echo Settings reset.
)

powershell -NoProfile -Command "Expand-Archive -LiteralPath $env:ZIP -DestinationPath (Join-Path $env:WOW 'Interface\AddOns') -Force"
if exist "%WOW%\Interface\AddOns\Craftify\Craftify.toc" (
  echo.
  echo Done: Craftify installed. Start the game and type /craftify
) else (
  echo Something went wrong: Craftify.toc not found after unpacking.
)

:end
echo.
pause
