@echo off
setlocal
set FLUTTER=C:\Users\youssef\Desktop\flutter_windows_3.50.1-stable\flutter\bin\flutter.bat

echo === Youssef Tuto14 - build APK Flutter (release) ===
call "%FLUTTER%" build apk --release
if errorlevel 1 goto :error

set APK=build\app\outputs\flutter-apk\app-release.apk
copy /Y "%APK%" "%USERPROFILE%\Desktop\Youssef Tuto14 Android (Flutter).apk"
echo.
echo APK pret : %USERPROFILE%\Desktop\Youssef Tuto14 Android (Flutter).apk
goto :end

:error
echo ECHEC du build.
exit /b 1

:end
endlocal
