# Android launcher

Godot 4.4.1 Android library hosts `editor.pck`; no WebView. All editing/rendering logic is the sibling Godot project.

Install Android SDK platform/build-tools 35 and JDK 17+, set the SDK path through Android Studio or `local.properties`, and use Godot 4.4.1:

```sh
GODOT_BIN=/path/to/godot ./build.sh
```

APK: `app/build/outputs/apk/debug/app-debug.apk`. The debug APK is signed with the standard local debug key, includes ARM64/ARMv7, and requires Android 8+ with OpenGL ES 3. This does not publish to a store.

`AtlasFilesPlugin` uses Android's document picker for import/export. It copies in a background thread and limits map imports to 64 MiB. Maps stay private to the app unless the user chooses an export destination. Removing the app removes internal maps; export important `.atlasmap` files first.

PCK, generated raw copies, Gradle caches, SDK paths, keystores and APKs are build outputs and are excluded from the distributed source.
