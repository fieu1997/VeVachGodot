package com.atlas.godoteditor;
import java.util.*;
import org.godotengine.godot.Godot;
import org.godotengine.godot.GodotActivity;
import org.godotengine.godot.plugin.GodotPlugin;
public final class MainActivity extends GodotActivity {
 // The pack is an APK asset, not a file in Android's working directory.
 // res:// selects Godot's Android AssetManager FileAccess implementation.
 @Override public List<String> getCommandLine() { return new ArrayList<>(Arrays.asList("--main-pack", "res://editor.pck", "--rendering-method", "gl_compatibility")); }
 @Override public Set<GodotPlugin> getHostPlugins(Godot godot) { return Collections.singleton(new AtlasFilesPlugin(godot)); }
}
