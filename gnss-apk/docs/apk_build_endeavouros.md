# APK Build on EndeavourOS / Arch

These commands assume Flutter, Android SDK, platform tools, and a working JDK are already installed.

## Local Debug APK

```bash
flutter doctor -v
flutter pub get
flutter build apk --debug
```

The debug APK is created at:

```text
build/app/outputs/flutter-apk/app-debug.apk
```

Install it on a connected Android phone:

```bash
adb devices
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

## Local Release APK

For a quick unsigned/test release:

```bash
flutter pub get
flutter build apk --release
```

The release APK is created at:

```text
build/app/outputs/flutter-apk/app-release.apk
```

For Play Store or client distribution, add Android signing config in `android/key.properties` and `android/app/build.gradle.kts`, then rebuild.

## GitHub Workflow Build

This repo includes `.github/workflows/android-apk.yml`. Push to `main` or run it manually from GitHub Actions. It uploads the debug APK as an artifact named `GNSS TrackMap`; the ZIP contains `GNSS TrackMap.apk` and its SHA-256 checksum.

## Useful Arch Checks

```bash
archlinux-java status
flutter config --android-sdk "$ANDROID_HOME"
sdkmanager --list | rg "platforms;android|build-tools"
```

If Gradle complains about Java, use the JDK version Flutter recommends in `flutter doctor -v`.
