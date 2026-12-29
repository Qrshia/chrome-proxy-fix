@echo off
setlocal EnableExtensions
chcp 65001 >nul
title Fix Chrome Internet - Proxy Reset
color 0A

set "LOG=%~dp0ChromeProxy_log.txt"
set "ERRORS=0"

:: =====================================================
::  Admin check + self-elevation (Enter -> UAC -> Yes)
:: =====================================================
net session >nul 2>&1
if %errorlevel% equ 0 goto :elevated

echo [!] Not running as Administrator.
echo     Press Enter to relaunch as admin, then click "Yes" on the prompt...
pause >nul

:: Remember the real user's SID so we fix HIS proxy, not the admin account's
for /f "tokens=2 delims=," %%S in ('whoami /user /fo csv /nh') do set "USERSID=%%~S"

powershell -NoProfile -Command "try { Start-Process -FilePath '%~f0' -ArgumentList '%USERSID%' -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
if %errorlevel% neq 0 (
    echo [X] Admin request was cancelled. Nothing was changed.
    pause
)
exit /b

:elevated
:: Target user: SID passed from the non-admin launch, otherwise current user
set "TARGETSID=%~1"
if "%TARGETSID%"=="" for /f "tokens=2 delims=," %%S in ('whoami /user /fo csv /nh') do set "TARGETSID=%%~S"
set "INET=HKU\%TARGETSID%\Software\Microsoft\Windows\CurrentVersion\Internet Settings"

> "%LOG%" echo ===== ChromeProxy run %date% %time% =====
>>"%LOG%" echo Target SID: %TARGETSID%

echo ============================================
echo   Chrome No-Internet Fix (VPN leftovers)
echo   Log: %LOG%
echo ============================================
echo.

:: ---------- BEFORE snapshot (for debugging) ----------
>>"%LOG%" echo.
>>"%LOG%" echo ----- BEFORE -----
reg query "%INET%" /v ProxyEnable   >>"%LOG%" 2>&1
reg query "%INET%" /v ProxyServer   >>"%LOG%" 2>&1
reg query "%INET%" /v AutoConfigURL >>"%LOG%" 2>&1
netsh winhttp show proxy            >>"%LOG%" 2>&1
reg query "HKLM\SOFTWARE\Policies\Google\Chrome" >>"%LOG%" 2>&1
reg query "HKU\%TARGETSID%\Software\Policies\Google\Chrome" >>"%LOG%" 2>&1
>>"%LOG%" echo ----- STEPS -----

:: --- 1) WinHTTP proxy ---
call :log [1/8] Resetting WinHTTP proxy...
netsh winhttp reset proxy >>"%LOG%" 2>&1
call :check "WinHTTP reset"

:: --- 2) WinINET proxy of the real user ---
call :log [2/8] Resetting user proxy (WinINET)...
reg add "%INET%" /v ProxyEnable /t REG_DWORD /d 0 /f >>"%LOG%" 2>&1
call :check "ProxyEnable=0"
reg add "%INET%" /v ProxyServer /t REG_SZ /d "" /f >>"%LOG%" 2>&1
call :check "ProxyServer cleared"
reg add "%INET%" /v ProxyOverride /t REG_SZ /d "<local>" /f >>"%LOG%" 2>&1
call :check "ProxyOverride set"
reg delete "%INET%" /v AutoConfigURL /f >nul 2>&1
call :log      AutoConfigURL removed (or was not set)

:: --- 3) Chrome policy proxy (often left by VPNs) ---
call :log [3/8] Checking Chrome policy proxy...
set "POLFOUND=0"
for %%K in ("HKLM\SOFTWARE\Policies\Google\Chrome" "HKU\%TARGETSID%\Software\Policies\Google\Chrome") do (
    for %%V in (ProxyMode ProxyServer ProxyPacUrl ProxySettings ProxyBypassList) do (
        reg query %%K /v %%V >nul 2>&1 && (
            set "POLFOUND=1"
            echo      Found: %%~K\%%V
            >>"%LOG%" echo      Found policy: %%~K\%%V
        )
    )
)
if "%POLFOUND%"=="0" (
    call :log      No Chrome proxy policy. OK
) else (
    choice /c YN /m "     Remove these Chrome proxy policies"
    if errorlevel 2 (
        call :log      Skipped by user
    ) else (
        for %%K in ("HKLM\SOFTWARE\Policies\Google\Chrome" "HKU\%TARGETSID%\Software\Policies\Google\Chrome") do (
            for %%V in (ProxyMode ProxyServer ProxyPacUrl ProxySettings ProxyBypassList) do (
                reg delete %%K /v %%V /f >nul 2>&1
            )
        )
        call :log      Chrome proxy policies removed
    )
)

:: --- 4) DNS ---
call :log [4/8] Flushing DNS cache...
ipconfig /flushdns >>"%LOG%" 2>&1
call :check "DNS flush"

:: --- 5) Close Chrome (asks first) ---
call :log [5/8] Closing Chrome...
tasklist /fi "imagename eq chrome.exe" | find /i "chrome.exe" >nul
if errorlevel 1 (
    call :log      Chrome is not running
) else (
    choice /c YN /m "     Chrome is open. Close it now (unsaved tabs may be lost)"
    if errorlevel 2 (
        call :log      Skipped by user - restart Chrome yourself later
    ) else (
        taskkill /F /IM chrome.exe >>"%LOG%" 2>&1
        timeout /t 2 >nul
        call :log      Chrome closed
    )
)

:: --- 6) Tell Windows the proxy settings changed ---
call :log [6/8] Applying settings...
powershell -NoProfile -Command "$s='[DllImport(\"wininet.dll\")] public static extern bool InternetSetOption(int a,int b,int c,int d);'; $t=Add-Type -MemberDefinition $s -Name W -Namespace N -PassThru; [void]$t::InternetSetOption(0,39,0,0); [void]$t::InternetSetOption(0,37,0,0)" >>"%LOG%" 2>&1
call :check "Settings refresh"

:: --- 7) Optional Winsock reset ---
call :log [7/8] Winsock reset (optional)...
choice /c YN /t 15 /d N /m "     Reset Winsock too? Needs a restart. Auto-No in 15s"
if errorlevel 2 (
    call :log      Skipped
) else (
    netsh winsock reset >>"%LOG%" 2>&1
    call :check "Winsock reset"
    set "NEEDREBOOT=1"
)

:: --- 8) Verify + connectivity test ---
call :log [8/8] Verifying...
>>"%LOG%" echo ----- AFTER -----
reg query "%INET%" /v ProxyEnable   >>"%LOG%" 2>&1
reg query "%INET%" /v AutoConfigURL >>"%LOG%" 2>&1 || >>"%LOG%" echo AutoConfigURL: not set
netsh winhttp show proxy            >>"%LOG%" 2>&1

set "HTTP="
for /f "delims=" %%C in ('curl -s -o nul -m 10 -w "%%{http_code}" https://www.google.com/generate_204 2^>nul') do set "HTTP=%%C"
if "%HTTP%"=="204" (
    call :log      Internet test: OK
) else (
    call :log      Internet test: FAILED [HTTP code: %HTTP%]
    set /a ERRORS+=1
)

echo.
echo ============================================
if "%ERRORS%"=="0" (
    echo   DONE! No errors. Open Chrome and test.
) else (
    echo   Finished with %ERRORS% problem(s^). See the log.
)
if defined NEEDREBOOT echo   Restart Windows to finish the Winsock reset.
echo ============================================
>>"%LOG%" echo ===== Errors: %ERRORS% =====

choice /c YN /m "Open the log file"
if errorlevel 2 exit /b
start "" notepad "%LOG%"
exit /b


:: ================= helpers =================
:log
echo %*
>>"%LOG%" echo [%time%] %*
exit /b

:check
if %errorlevel% neq 0 (
    call :log      FAILED: %~1 [code %errorlevel%]
    set /a ERRORS+=1
) else (
    call :log      OK
)
exit /b
