# VidLooma native player

Offline media player for Android, Windows, macOS and iOS. Uses Flutter with native
media_kit video libraries. Select one or more files to play them locally.

## Build

Run flutter pub get on the target build machine.

- Android test APK: flutter build apk --debug
- Android Play Store: configure the upload signing key, then run flutter build appbundle --release.
- Windows: install Visual Studio with Desktop development with C++, then run flutter build windows --release.
  The executable requires the other files from build/windows/x64/runner/Release.
  For a distributable installer, place the app-local Visual C++ runtime DLLs
  in that release directory, then compile windows/installer.iss with Inno Setup
  6.3 or newer. The output is build/windows/installer/VidLooma-Setup-x64.exe.
  Pass /DAppVersion=VERSION to ISCC if overriding the default version.
- macOS: on a Mac with Xcode, run flutter build macos --release.
- iOS: on a Mac with Xcode, open ios/Runner.xcworkspace after Flutter generates dependencies.
  Set your signing team, then build on a simulator or device.

Codec and high-resolution playback depend on the media file, bundled decoders and device.
Test on each platform before distribution.

## Android editor

Open the Video tools menu to cut, join, or enhance. Open a video first for Cut
and Enhance. Join lets you reorder multiple clips, preview the sequence, and
return to the same draft to export. Edited MP4 files are saved separately in
Movies/VidLooma. Export requires Android 10 or later and device codec support.

Enhance offers brightness and contrast adjustment. AI restoration and
mobile 4K export are not included in this build.
