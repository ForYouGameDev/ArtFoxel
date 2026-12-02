# Release, updates and Play Store

## Why updates showed a "conflict"
Android only installs an APK over an installed app when
1. the **package name** is the same (`www.shadowarcgames.artfoxel`, unchanged),
2. it is signed with the **same key**, and
3. its **versionCode is higher**.

Old CI builds were signed with a throw-away debug key (different on every CI run) and
always had versionCode 1, so every new APK conflicted. Now:
- Builds are signed with ONE permanent release key (see below).
- versionCode = GitHub run number (always increases). versionName = `version:` in `pubspec.yaml`.

## One-time setup
1. Create the key (keep the file and passwords safe, NEVER commit them, never lose them):
   ```
   keytool -genkey -v -keystore artfoxel-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias artfoxel
   ```
2. Back it up in 2 places (password manager / private drive). If it is lost, installed users can never update.
3. GitHub repo -> Settings -> Secrets and variables -> Actions -> New secret:
   - `ANDROID_KEYSTORE_BASE64` = output of `base64 -w0 artfoxel-release.jks`
   - `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (artfoxel), `ANDROID_KEY_PASSWORD`
4. Local release builds: create `android/key.properties` (already git-ignored):
   ```
   storePassword=...
   keyPassword=...
   keyAlias=artfoxel
   storeFile=/full/path/artfoxel-release.jks
   ```

## Every update
- Bump the visible version in `pubspec.yaml` (`version: 0.2.0+1`; the number after `+` is overridden by CI).
- Push to `main` (or tag `vX.Y.Z`). CI produces `Art Foxel.apk` and `Art Foxel.aab` on GitHub Releases.
- Local build: `flutter build apk --release --build-number=<higher than last>`.

## Existing installs
Phones that have an APK from the old CI builds must **uninstall once**; after that every APK from this setup updates in place.

## Play Store
- Upload the `.aab` (not the APK). Use **Play App Signing** (default): the key above becomes the *upload key*, Google re-signs for users.
- Every upload needs a higher versionCode (CI handles it). Do not reuse a versionCode.
- A sideloaded APK signed with your upload key cannot update a Play-installed copy (different final key), and vice versa. Pick one channel for each tester.
- Needed in Play Console: privacy policy URL, data safety form, content rating, target API 35+ (this app targets 36).
- Keep the Supabase URL/key and any ad IDs in build config, not in the repo.


## Local builds
A local `flutter build apk --release` needs `android/key.properties` (see above). Without it the
build now stops with an error instead of silently using the debug key. For a throw-away test
build only: `set ALLOW_DEBUG_SIGNING=true` (Windows) before building.

## Stray files
A `build.gradle` in the project ROOT (next to `pubspec.yaml`) is not used by Android and still
contains the old debug-key setup. Delete it. The real one is `android/app/build.gradle`.
