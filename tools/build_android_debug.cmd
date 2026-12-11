@echo off
setlocal EnableExtensions

set "ANDROID_HOME=D:\software\AndroidSdk"
set "ANDROID_SDK_ROOT=D:\software\AndroidSdk"
set "JAVA_HOME=D:\software\Java"
if not defined GRADLE_USER_HOME if exist "%USERPROFILE%\.gradle\wrapper\dists\gradle-8.11.1-bin\eac4u065zwes5phgltp5f9b9e\gradle-8.11.1-bin.zip.ok" set "GRADLE_USER_HOME=%USERPROFILE%\.gradle"
if not defined GRADLE_USER_HOME set "GRADLE_USER_HOME=%~dp0..\.gradle"
if not "%~1"=="" set "GRADLE_USER_HOME=%~1"
set "PATH=%JAVA_HOME%\bin;%PATH%"
set "GODOT=D:\software\Godot_v4.5.1-stable_win64_console.exe"

if not exist "%~dp0..\build" mkdir "%~dp0..\build"
"%GODOT%" --headless --verbose --path "%~dp0.." --export-debug Android "%~dp0..\build\dale-dou-assistant.apk"
exit /b %ERRORLEVEL%
