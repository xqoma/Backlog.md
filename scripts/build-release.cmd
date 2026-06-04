@echo off
setlocal EnableDelayedExpansion

REM Manual build script for GitHub Release binaries (Windows CMD)
REM Usage: scripts\build-release.cmd [version]
REM   version: optional, defaults to package.json version (e.g. 1.45.2-CN)

cd /d "%~dp0.."

REM Resolve version
if "%~1"=="" (
	for /f "delims=" %%i in ('node -p "require('./package.json').version"') do set "VERSION=%%i"
) else (
	set "VERSION=%~1"
)

REM Detect GitHub repo from git origin
for /f "delims=" %%i in ('git remote get-url origin 2^>nul') do set "REMOTE_URL=%%i"
for /f "delims=" %%i in ('node -e "const u = process.argv[1]; const m = u.match(/github\.com[/:](.+?)(?:\.git)?$/); console.log(m ? m[1] : '');" "!REMOTE_URL!"') do set "REPO=%%i"

if "!REPO!"=="" (
	echo Error: Could not detect GitHub repository from git origin.
	echo Please run: gh repo set-default owner/repo
	exit /b 1
)

echo Building GitHub Release binaries for v%VERSION%...

REM Build CSS first (required for compiled binary)
echo Building CSS...
call bun run build:css
if errorlevel 1 (
	echo CSS build failed
	exit /b 1
)

REM Output directory
set "OUTDIR=release-binaries"
if not exist "%OUTDIR%" mkdir "%OUTDIR%"
del /q "%OUTDIR%\backlog-*" 2>nul

REM Build each target
set "FAILED="

call :build_target bun-darwin-arm64 backlog-bun-darwin-arm64
call :build_target bun-darwin-x64 backlog-bun-darwin-x64
call :build_target bun-linux-arm64 backlog-bun-linux-arm64
call :build_target bun-linux-x64-baseline backlog-bun-linux-x64-baseline
call :build_target bun-windows-arm64 backlog-bun-windows-arm64.exe
call :build_target bun-windows-x64-baseline backlog-bun-windows-x64-baseline.exe

REM Summary
echo.
echo ========================================
echo Build Summary
echo ========================================
dir /b "%OUTDIR%"

if not "%FAILED%"=="" (
	echo.
	echo Warning: Failed targets:%FAILED%
)

REM GitHub Release via gh CLI
where gh >nul 2>nul
if errorlevel 1 (
	echo.
	echo gh CLI not found. Install from https://cli.github.com/
	echo Then publish with:
	echo   gh release create "v%VERSION%" "%OUTDIR%\*" --title "v%VERSION%" --notes "Release v%VERSION%" --repo !REPO!
	goto :eof
)

echo.
set /p RESPONSE="Create GitHub Release 'v%VERSION%' and upload binaries? [y/N] "
if /i "%RESPONSE%"=="y" (
	REM Build file list
	set "FILES="
	for %%f in ("%OUTDIR%\*") do (
		set "FILES=!FILES! %%~f"
	)

	gh release view "v%VERSION%" --repo !REPO! >nul 2>nul
	if errorlevel 1 (
		REM Create new release with all files
		gh release create "v%VERSION%" !FILES! --title "v%VERSION%" --notes "Release v%VERSION%" --repo !REPO!
		if errorlevel 1 (
			echo Failed to create release.
			exit /b 1
		)
	) else (
		echo Release v%VERSION% already exists. Uploading assets...
		gh release upload "v%VERSION%" !FILES! --clobber --repo !REPO!
		if errorlevel 1 (
			echo Failed to upload assets.
			exit /b 1
		)
	)
	echo Release v%VERSION% published.
) else (
	echo Skipped. Publish manually with:
	echo   gh release create "v%VERSION%" "%OUTDIR%\*" --title "v%VERSION%" --notes "Release v%VERSION%" --repo !REPO!
)

goto :eof

:build_target
set "TARGET=%~1"
set "OUTFILE=%~2"
set "OUTPATH=%OUTDIR%\%OUTFILE%"

echo.
echo Building %TARGET%...

REM Workaround for Windows x64 baseline cache issue on Windows hosts
REM https://github.com/oven-sh/bun/issues/13513
if "%TARGET%"=="bun-windows-x64-baseline" (
	echo    Priming Bun cache for Windows baseline target...
	set "PRIMERDIR=%TEMP%\bun-cache-primer-%RANDOM%"
	mkdir "!PRIMERDIR!" 2>nul
	echo console.log("cache primer") > "!PRIMERDIR!\index.js"
	bun build --compile --target=%TARGET% "!PRIMERDIR!\index.js" --outfile "!PRIMERDIR!\primer.exe" >nul 2>nul
	rmdir /s /q "!PRIMERDIR!" 2>nul
)

bun build src/cli.ts --compile --minify --target=%TARGET% --define __EMBEDDED_VERSION__=\"%VERSION%\" --outfile="%OUTPATH%"
if errorlevel 1 (
	echo    Failed: %TARGET%
	set "FAILED=%FAILED% %TARGET%"
	goto :eof
)

echo    Built: %OUTFILE%
goto :eof
