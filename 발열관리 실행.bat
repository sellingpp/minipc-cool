@echo off
rem MiniPC thermal manager - double click to run
if /i "%~1"=="/failed" goto failed
if not exist "%~dp0MiniPC-Cool.ps1" goto missing
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0MiniPC-Cool.ps1"
if "%errorlevel%"=="1" start "MiniPC-Cool" /D "%~dp0." "%ComSpec%" /c "".\%~nx0" /failed"
exit /b 0

:missing
chcp 65001 >nul
echo.
echo  [미니PC 발열관리] 프로그램 파일(MiniPC-Cool.ps1)을 찾지 못했어요.
echo.
echo  압축 파일(zip) 안에서 바로 실행하면 이렇게 됩니다.
echo  zip 파일을 먼저 "압축 풀기" 한 다음, 풀린 폴더 안에서 다시 실행해 주세요.
echo.
echo  (MiniPC-Cool.ps1 not found. Please extract the zip first, then run this file again.)
echo.
pause
exit /b 1

:failed
chcp 65001 >nul
echo.
echo  [미니PC 발열관리] 윈도우가 프로그램 실행을 막아서 창을 띄우지 못했어요.
echo.
echo  1. 받은 zip 파일을 마우스 오른쪽 버튼으로 눌러 [속성]을 열고,
echo     아래쪽 [차단 해제]에 체크한 뒤 다시 압축을 풀어 실행해 보세요.
echo  2. 백신이 막았다면 백신의 알림이나 기록을 확인해 보세요.
echo  3. 회사나 학교 PC는 관리자가 스크립트 실행을 막아 둔 경우가 있어요.
echo.
echo  (Windows blocked the script. Unblock the zip in its Properties, extract again and retry.)
echo.
pause
exit /b 1
