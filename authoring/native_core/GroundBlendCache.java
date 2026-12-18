package com.atlas.cliffeditor;

/** Bakes only invalidated ground pixels. The GL shader samples one cached RGB layer. */
public final class GroundBlendCache {
  public byte[] pixels = new byte[Core.W * Core.H * 4];
  int mapW = Core.W, mapH = Core.H;
  final int[] land, soil;
  public int x, y, width, height, builds, lastPixels;

  public GroundBlendCache(int[] atlas, int[] soilCrop) {
    if (atlas.length != 1024 * 512 || soilCrop.length != 128 * 128)
      throw new IllegalArgumentException("Ground atlas dimensions");
    land = atlas;
    soil = soilCrop;
  }

  public boolean update(Core.State s) {
    if (mapW != s.w || mapH != s.h) {
      mapW = s.w;
      mapH = s.h;
      pixels = new byte[mapW * mapH * 4];
      s.blendFull();
    }
    if (s.blendMaxX < s.blendMinX || s.blendMaxY < s.blendMinY) {
      lastPixels = 0;
      return false;
    }
    x = Math.max(0, (s.blendMinX - 1) * 4);
    y = Math.max(0, (s.blendMinY - 1) * 4);
    int right = Math.min(s.w, (s.blendMaxX + 1) * 4);
    int bottom = Math.min(s.h, (s.blendMaxY + 1) * 4);
    width = right - x;
    height = bottom - y;
    for (int py = y; py < bottom; py++) {
      int ny = py / 4;
      float fy = (py % 4 + .5f) / 4;
      fy = fy * fy * (3 - 2 * fy);
      for (int px = x; px < right; px++) {
        int nx = px / 4, a = s.at(nx, ny), b = a + 1, c = a + s.nx + 1, d = c + 1;
        int id = Core.u(s.groundMaterial[a]);
        float red = 0, green = 0, blue = 0;
        if (id == Core.u(s.groundMaterial[b])
            && id == Core.u(s.groundMaterial[c])
            && id == Core.u(s.groundMaterial[d])
            && Core.u(s.groundBlend[a * Core.LANDS + id]) == 255
            && Core.u(s.groundBlend[b * Core.LANDS + id]) == 255
            && Core.u(s.groundBlend[c * Core.LANDS + id]) == 255
            && Core.u(s.groundBlend[d * Core.LANDS + id]) == 255) {
          int color = color(id, px, py);
          red = (color >> 16) & 255;
          green = (color >> 8) & 255;
          blue = color & 255;
        } else {
          float fx = (px % 4 + .5f) / 4;
          fx = fx * fx * (3 - 2 * fx);
          float wa = (1 - fx) * (1 - fy), wb = fx * (1 - fy), wc = (1 - fx) * fy, wd = fx * fy;
          for (int layer = 0; layer < Core.LANDS; layer++) {
            float w =
                (Core.u(s.groundBlend[a * Core.LANDS + layer]) * wa
                        + Core.u(s.groundBlend[b * Core.LANDS + layer]) * wb
                        + Core.u(s.groundBlend[c * Core.LANDS + layer]) * wc
                        + Core.u(s.groundBlend[d * Core.LANDS + layer]) * wd)
                    / 255;
            if (w == 0) continue;
            int color = color(layer, px, py);
            red += ((color >> 16) & 255) * w;
            green += ((color >> 8) & 255) * w;
            blue += (color & 255) * w;
          }
        }
        int at = (py * s.w + px) * 4;
        pixels[at] = (byte) Math.round(red);
        pixels[at + 1] = (byte) Math.round(green);
        pixels[at + 2] = (byte) Math.round(blue);
        pixels[at + 3] = (byte) 255;
      }
    }
    s.blendMinX = s.nx + 1;
    s.blendMinY = s.ny + 1;
    s.blendMaxX = s.blendMaxY = -1;
    lastPixels = width * height;
    builds++;
    return true;
  }

  int color(int id, int x, int y) {
    if (id > 0) {
      int ox = (id - 1) % 5 * 98 + 1, oy = (id - 1) / 5 * 98 + 1;
      return land[(oy + y % 96) * 1024 + ox + x % 96];
    }
    // Match the existing source-earth mirrored sampler at world pixel centers.
    float sx = (1 - Math.abs(((x + .5f) / 128) % 2 - 1)) * 127;
    float sy = (1 - Math.abs(((y + .5f) / 128) % 2 - 1)) * 127;
    int ix = (int) sx, iy = (int) sy, ix1 = Math.min(127, ix + 1), iy1 = Math.min(127, iy + 1);
    float fx = sx - ix, fy = sy - iy;
    int a = soil[iy * 128 + ix], b = soil[iy * 128 + ix1];
    int c = soil[iy1 * 128 + ix], d = soil[iy1 * 128 + ix1], rgb = 0xff000000;
    for (int shift = 0; shift <= 16; shift += 8) {
      float upper = ((a >> shift) & 255) * (1 - fx) + ((b >> shift) & 255) * fx;
      float lower = ((c >> shift) & 255) * (1 - fx) + ((d >> shift) & 255) * fx;
      rgb |= Math.round(upper * (1 - fy) + lower * fy) << shift;
    }
    return rgb;
  }
}
