#!/usr/bin/env bash
set -eu
atlas_project_dir="$(cd "$(dirname "$0")/.." && pwd)"
atlas_godot_executable="${GODOT_BIN:-godot}"
"$atlas_godot_executable" --headless --path "$atlas_project_dir" --editor --quit
"$atlas_godot_executable" --headless --path "$atlas_project_dir" --script tools/prepare_android_assets.gd
"$atlas_godot_executable" --headless --path "$atlas_project_dir" --export-pack "Android Resources" "$atlas_project_dir/android_launcher/app/src/main/assets/editor.pck"
cd "$atlas_project_dir/android_launcher"
./gradlew :app:assembleDebug
