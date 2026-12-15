@echo off
rem  Social Diary companion -- double-click this to open the companion.
rem
rem  It starts a tiny local web server in THIS folder and opens your browser to
rem  it, so everything works: reading your diary AND building the real zone maps
rem  from your game folder. (The maps feature needs a localhost page -- browsers
rem  block the folder picker on a bare file:// double-click.) Nothing leaves your
rem  computer; the server only serves these files to your own browser.
rem
rem  Keep this window open while you use the companion. Close it to stop.

cd /d "%~dp0"
title Social Diary companion  (keep open; close to stop)

rem  Open the browser a couple of seconds from now, once the server is up.
start "" /b cmd /c "timeout /t 2 /nobreak >nul & start http://localhost:8000/"

echo.
echo   Social Diary companion
echo   ----------------------
echo   Your browser should open at http://localhost:8000/ in a moment.
echo   Keep this window open while you read your diary. Close it to stop.
echo.

rem  Prefer "python"; fall back to the "py" launcher if that's what's installed.
python -m http.server 8000 2>nul || py -m http.server 8000

echo.
echo   Could not start the server -- is Python installed and on your PATH?
echo   (You can still double-click index.html to read your diary; only the
echo    "build maps from my game folder" feature needs this local server.)
pause
