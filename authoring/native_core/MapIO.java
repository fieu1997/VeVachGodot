package com.atlas.cliffeditor;

import org.json.*;

public final class MapIO {
  static JSONArray array(byte[] a) {
    JSONArray v = new JSONArray();
    for (byte b : a) v.put(Core.u(b));
    return v;
  }

  public static String encode(Core.State s) throws JSONException {
    JSONObject o = new JSONObject();
    o.put("version", 8);
    o.put("grid", new JSONObject().put("nx", s.nx).put("ny", s.ny).put("cell", 4).put("step", 36));
    o.put(
        "waterGrid",
        new JSONObject().put("nx", s.wnx).put("ny", s.wny).put("cell", 16).put("levels", 5));
    o.put("height", array(s.height));
    o.put("material", array(s.material));
    o.put("surface", array(s.surface));
    o.put("ground", array(s.ground));
    o.put("grassTint", array(s.grassTint));
    o.put("groundMaterial", array(s.groundMaterial));
    o.put("groundBlend", java.util.Base64.getEncoder().encodeToString(s.groundBlend));
    o.put("water", array(s.water));
    o.put("flow", array(s.flow));
    return o.toString();
  }

  static void read(JSONObject o, String name, byte[] target, int max) throws JSONException {
    JSONArray a = o.getJSONArray(name);
    if (a.length() != target.length) throw new JSONException("Sai kích thước lớp " + name);
    for (int i = 0; i < a.length(); i++) {
      Object v = a.get(i);
      if (!(v instanceof Number) || ((Number) v).doubleValue() != ((Number) v).intValue())
        throw new JSONException("Dữ liệu không phải số nguyên");
      int n = ((Number) v).intValue();
      if (n < 0 || n > max) throw new JSONException("Giá trị ngoài phạm vi");
      target[i] = (byte) n;
    }
  }

  static int integer(JSONObject o, String key) throws JSONException {
    Object v = o.get(key);
    if (!(v instanceof Number) || ((Number) v).doubleValue() != ((Number) v).intValue())
      throw new JSONException("Số nguyên không hợp lệ: " + key);
    return ((Number) v).intValue();
  }

  public static Core.State decode(String text, byte[] legacy) throws JSONException {
    JSONObject o = new JSONObject(text), g = o.getJSONObject("grid");
    int v = integer(o, "version");
    int nx = integer(g, "nx"), ny = integer(g, "ny");
    if (v < 1
        || v > 8
        || integer(g, "cell") != 4
        || integer(g, "step") != 36
        || nx < Core.NX
        || ny < Core.NY
        || nx > Core.MAX_W / 4
        || ny > Core.MAX_H / 4
        || nx % 4 != 0
        || ny % 4 != 0
        || (v < 8 && (nx != Core.NX || ny != Core.NY)))
      throw new JSONException("Tệp map không đúng định dạng");
    Core.State s = new Core.State(nx * 4, ny * 4);
    read(o, "height", s.height, 4);
    read(o, "material", s.material, 3);
    if (v >= 2) read(o, "surface", s.surface, v >= 7 ? 31 : v >= 5 ? 25 : 5);
    else for (int i = 0; i < s.n; i++) s.surface[i] = (byte) (s.height[i] != 0 ? 1 : 0);
    if (v >= 3) read(o, "ground", s.ground, 255);
    else System.arraycopy(legacy, 0, s.ground, 0, s.n);
    if (v >= 5) read(o, "groundMaterial", s.groundMaterial, 20);
    if (v >= 7) {
      read(o, "grassTint", s.grassTint, 9);
      for (byte tint : s.grassTint) if (tint == 0) throw new JSONException("Màu cỏ không hợp lệ");
    }
    if (v >= 6) {
      try {
        Object data = o.get("groundBlend");
        if (!(data instanceof String)) throw new JSONException("Lớp hòa trộn không hợp lệ");
        byte[] blend = java.util.Base64.getDecoder().decode((String) data);
        if (blend.length != s.groundBlend.length)
          throw new JSONException("Sai kích thước lớp hòa trộn");
        System.arraycopy(blend, 0, s.groundBlend, 0, blend.length);
        for (int i = 0; i < s.n; i++) {
          int sum = 0,
              dominant = Core.u(s.groundBlend[i * Core.LANDS + Core.u(s.groundMaterial[i])]);
          for (int id = 0; id < Core.LANDS; id++) {
            int weight = Core.u(s.groundBlend[i * Core.LANDS + id]);
            sum += weight;
            if (weight > dominant)
              throw new JSONException("Chất liệu chính không khớp lớp hòa trộn");
          }
          if (sum != 255) throw new JSONException("Tổng tỉ lệ hòa trộn không hợp lệ");
        }
      } catch (IllegalArgumentException e) {
        throw new JSONException("Mã hóa lớp hòa trộn không hợp lệ");
      }
    } else s.migrateGroundBlend();
    if (v >= 4) {
      JSONObject w = o.getJSONObject("waterGrid");
      if (integer(w, "nx") != s.wnx
          || integer(w, "ny") != s.wny
          || integer(w, "cell") != 16
          || integer(w, "levels") != 5) throw new JSONException("Sai lưới nước");
      read(o, "water", s.water, 5);
      read(o, "flow", s.flow, 8);
    }
    for (int i = 0; i < s.n; i++) {
      int x = i % (s.nx + 1),
          y = i / (s.nx + 1),
          h = Core.u(s.height[i]),
          m = Core.u(s.material[i]),
          t = Core.u(s.surface[i]);
      if (h == 0 ? (m != 0 || t != 0) : (m == 0 || t == 0))
        throw new JSONException("Độ cao và chất liệu không khớp");
      if ((x == 0 || y == 0 || x == s.nx || y == s.ny) && h != 0)
        throw new JSONException("Biên ngoài phải ở mặt đất");
    }
    for (int i = 0; i < s.wt; i++)
      if (s.water[i] == 0 && s.flow[i] != 0) throw new JSONException("Hướng chảy không có nước");
    return s;
  }
}
