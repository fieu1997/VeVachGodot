package com.atlas.cliffeditor;

import java.io.*;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Map;
import java.util.zip.*;
import org.json.*;

/** Portable, versioned Godot bake. No Android, GLES, browser or JNI dependency. */
public final class GodotExport {
  public static final String[] ASSETS = {
    "grass-source-atlas.png", "rock-gray.png", "rock-warm.png", "brick.png", "water-packed.png"
  };

  public static byte[] encode(
      Core.State state, int[] land, int[] soil, int[] waterAtlas, Map<String, byte[]> assets)
      throws Exception {
    Core.Mesh terrain = Core.mesh(state, null);
    GroundBlendCache ground = new GroundBlendCache(land, soil);
    ground.update(state);
    WaterFields water = new WaterFields(state);
    water.update(state, true, waterAtlas);
    JSONObject manifest =
        new JSONObject()
            .put("format", "terrain-atlas-godot")
            .put("version", 1)
            .put("mapVersion", 8)
            .put("cell", 4)
            .put("step", 36)
            .put("width", state.w)
            .put("height", state.h)
            .put("coordinates", "native-x-y-height_to_godot-x-height-z")
            .put("terrainStride", 10)
            .put("terrainVertices", terrain.vertices.n / 10)
            .put("waterVertices", water.vertexCount)
            .put("waterStarts", ints(water.starts))
            .put("waterCounts", ints(water.counts));
    JSONObject files = new JSONObject(), textures = new JSONObject();
    manifest.put("files", files).put("textures", textures);
    ByteArrayOutputStream bytes = new ByteArrayOutputStream();
    try (ZipOutputStream zip = new ZipOutputStream(bytes)) {
      put(zip, files, "map.json", MapIO.encode(state).getBytes(StandardCharsets.UTF_8));
      put(zip, files, "terrain.bin", floats(terrain.vertices.a, terrain.vertices.n));
      put(zip, files, "water.bin", floats(water.vertices, water.vertexCount * 3));
      byte[] field = new byte[state.n * 4];
      for (int i = 0; i < state.n; i++) {
        field[i * 4] = state.height[i];
        field[i * 4 + 1] = state.ground[i];
        field[i * 4 + 2] = state.groundMaterial[i];
        field[i * 4 + 3] = state.grassTint[i];
      }
      texture(zip, files, textures, "state", state.nx + 1, state.ny + 1, 4, field);
      texture(zip, files, textures, "contact", state.sw, state.sh, 1, terrain.shadow);
      texture(zip, files, textures, "water", state.wnx, state.wny * 5, 4, water.field);
      texture(zip, files, textures, "shore", state.sw, state.sh * 5, 4, water.shore);
      texture(zip, files, textures, "profile", state.sw, state.sh * 5, 4, water.profile);
      int bankW = Math.max(1024, state.w), bankH = 512 + state.h;
      byte[] bank = new byte[bankW * bankH * 4];
      for (int y = 0; y < 512; y++)
        for (int x = 0; x < 1024; x++) {
          int argb = land[y * 1024 + x], p = (y * bankW + x) * 4;
          bank[p] = (byte) (argb >> 16);
          bank[p + 1] = (byte) (argb >> 8);
          bank[p + 2] = (byte) argb;
          bank[p + 3] = (byte) (argb >>> 24);
        }
      for (int y = 0; y < state.h; y++)
        System.arraycopy(
            ground.pixels, y * state.w * 4, bank, ((512 + y) * bankW) * 4, state.w * 4);
      texture(zip, files, textures, "tops", bankW, bankH, 4, bank);
      for (String name : ASSETS) {
        byte[] data = assets.get(name);
        if (data == null || data.length == 0) throw new IOException("Missing asset " + name);
        put(zip, files, name, data);
      }
      put(zip, null, "manifest.json", manifest.toString(2).getBytes(StandardCharsets.UTF_8));
    }
    return bytes.toByteArray();
  }

  static JSONArray ints(int[] values) {
    JSONArray a = new JSONArray();
    for (int v : values) a.put(v);
    return a;
  }

  static byte[] floats(float[] values, int n) {
    ByteBuffer b = ByteBuffer.allocate(n * 4).order(ByteOrder.LITTLE_ENDIAN);
    for (int i = 0; i < n; i++) b.putFloat(values[i]);
    return b.array();
  }

  static void texture(
      ZipOutputStream z,
      JSONObject files,
      JSONObject textures,
      String name,
      int w,
      int h,
      int channels,
      byte[] data)
      throws Exception {
    String path = name + ".rgba";
    if ((long) w * h * channels != data.length) throw new IOException("Texture length " + name);
    textures.put(
        name,
        new JSONObject()
            .put("path", path)
            .put("width", w)
            .put("height", h)
            .put("channels", channels));
    put(z, files, path, data);
  }

  static void put(ZipOutputStream z, JSONObject files, String name, byte[] data) throws Exception {
    if (files != null) {
      byte[] digest = MessageDigest.getInstance("SHA-256").digest(data);
      StringBuilder sha = new StringBuilder();
      for (byte b : digest) sha.append(String.format(java.util.Locale.ROOT, "%02x", b & 255));
      files.put(name, new JSONObject().put("bytes", data.length).put("sha256", sha.toString()));
    }
    ZipEntry entry = new ZipEntry("terrain_map/" + name);
    entry.setTime(0);
    z.putNextEntry(entry);
    z.write(data);
    z.closeEntry();
  }

  private GodotExport() {}
}
