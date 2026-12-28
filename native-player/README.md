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

## Android release signing and link verification

Set the following in the build process environment, using the upload key registered to the VidLooma Play app. Keep the keystore and passwords out of Git and build logs.

- `VIDLOOMA_ANDROID_UPLOAD_STORE_FILE` (absolute path)
- `VIDLOOMA_ANDROID_UPLOAD_STORE_PASSWORD`
- `VIDLOOMA_ANDROID_UPLOAD_KEY_ALIAS`
- `VIDLOOMA_ANDROID_UPLOAD_KEY_PASSWORD`

Build with `flutter build appbundle --release`. For Android App Links, set `VIDLOOMA_ANDROID_APP_SIGNING_SHA256` on the web server to the **Play app signing certificate** SHA-256 fingerprint from Play Console. If Play lists multiple app signing certificates, use a comma-separated list with colons between bytes. Exclude local debug and upload keys. Deploy the server that supports lists before changing a single value to a list. A malformed value stops startup. An empty setting disables the association.

Check [the published JSON](https://vidlooma.onrender.com/.well-known/assetlinks.json) against the Play Console domain setup. It should return HTTP 200 directly and authorize only `delegate_permission/common.handle_all_urls` for `com.vidlooma.vidlooma`. Retry website verification in Play Console. Keep the browser fallback available while testing /s/ and /v/ links from another app on a Play-installed release.

Android Premium opens the viewer profile. When checkout is enabled, prices come from Google Play and the server verifies purchases. Use a Play license tester for checkout tests. Debug runs can opt into simulated ad placements with `--dart-define=VIDLOOMA_PREVIEW_ADS=true`.

## Android banner configuration

Set `VIDLOOMA_ADMOB_TEST=1` to build a phone test APK with Google's sample ad identifiers. This flag prevents bundling for Play. Debug and profile builds use only sample identifiers when ads are enabled. The test APK still needs the server's free-viewer signal and consent before a banner is requested. The existing visual preview flag is independent.

For a Play release, unset the test flag and specify both `VIDLOOMA_ADMOB_APP_ID` and `VIDLOOMA_ADMOB_WATCH_BANNER_ID` from the VidLooma Android app in AdMob. Verify the merged release manifest and signing certificate. Omitting both identifiers and the test flag builds without the ads SDK. Use the [Google test device instructions](https://developers.google.com/admob/android/next-gen/test-ads) before testing a bundled build. Never interact with live ads for QA.

## Android editor

Open the Video tools menu to cut, join, or enhance. Open a video first for Cut
and Enhance. Join lets you reorder multiple clips, preview the sequence, and
return to the same draft to export. Edited MP4 files are saved separately in
Movies/VidLooma. Export requires Android 10 or later and device codec support.

Enhance offers brightness and contrast adjustment. AI restoration and
mobile 4K export are not included in this build.
