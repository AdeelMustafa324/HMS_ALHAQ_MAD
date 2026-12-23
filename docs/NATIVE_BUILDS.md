# Al-Haq HMS native builds

Run these commands in PowerShell from the Flutter project root. They build the disconnected preview. For a fresh checkout, restore the locked Flutter packages first with `flutter pub get`. If Windows reports that plugins require symlink support, run the Windows script below to prepare the plugin directories.

## Windows x64

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build_windows.ps1
```

Run `build\windows\x64\runner\Release\flutter_application_1.exe`. When copying the app, keep the entire Release folder together, including its DLLs and data directory. To make a new archive after a build, run the following command.

```powershell
Compress-Archive -Path .\build\windows\x64\runner\Release\* -DestinationPath .\build\windows\Al-Haq-HMS-Windows-x64.zip -Force
```

The [build script](../scripts/build_windows.ps1) uses directory junctions for Flutter plugins on Windows. It tries the standard Flutter build first. If Flutter cannot find a complete Visual Studio installation, the script uses the installed x64 MSVC compiler and the per-user tools prepared under `%LOCALAPPDATA%\AlHaqHMS\build-tools`. These include CMake, Ninja, ATL and Windows SDK 10.0.26100.0. Other PCs should install the Visual Studio Desktop development with C++ workload, including CMake, ATL and a Windows SDK. The printing plugin downloads PDFium on its first build.

## Android

The [connected staging release](../Documents/findings%20solutions/Done%20work/Deployment.md) on 23 December 2026 used `flutter build apk --release --no-pub --build-number=2 --dart-define-from-file=.env.flutter`. On 24 December, build 3 used revision 126 and the same command with `--build-number=3`. Both builds use the same test certificate. Use a higher build number for subsequent Android updates.

For the disconnected preview, run the following command.

```powershell
flutter build apk --release --no-pub
```

The APK is written to `build\app\outputs\flutter-apk\app-release.apk`. This project currently uses the debug signing key for release builds. Use the APK for testing only. Configure a private release key and a permanent application ID before distribution.

The current Flutter SDK and native plugins use Android platforms 34, 35 and 36, Build Tools 36.0.0, NDK 28.2.13676358 and CMake 3.22.1. The Android SDK installation is separate from the project's generated build folder.

## Connected builds

After verifying the deployment, add `-Connected` to the Windows script command or `--dart-define-from-file=.env.flutter` to the APK command. Use only the public settings described in the [project README](../README.md). Never compile server secrets into a client. Building an executable does not verify the hosted services.
