package com.atlas.cliffeditor;

import java.util.*;

/** Native raster model with 21 normalized ground weights per node. */
public final class Core {
  public static final int NX = 192,
      NY = 128,
      CELL = 4,
      STEP = 36,
      LEVELS = 5,
      W = 768,
      H = 512,
      N = 193 * 129,
      WN = 49 * 33,
      WT = WN * LEVELS;
  public static final int MESH = 1, FIELD = 2, WATER = 4, HEIGHT = 8;
  public static final int LANDS = 21, MAX_W = 1536, MAX_H = 768;
  static final int[][][] POLY = {
    {},
    {{0, 4, 7}},
    {{1, 5, 4}},
    {{0, 1, 5, 7}},
    {{2, 6, 5}},
    {{0, 4, 7}, {2, 6, 5}},
    {{4, 1, 2, 6}},
    {{0, 1, 2, 6, 7}},
    {{3, 7, 6}},
    {{0, 4, 6, 3}},
    {{1, 5, 4}, {3, 7, 6}},
    {{0, 1, 5, 6, 3}},
    {{7, 5, 2, 3}},
    {{0, 4, 5, 2, 3}},
    {{4, 1, 2, 3, 7}},
    {{0, 1, 2, 3}}
  };
  static final float[][] P = {
    {0, 0}, {1, 0}, {1, 1}, {0, 1}, {.5f, 0}, {1, .5f}, {.5f, 1}, {0, .5f}
  };

  public static int at(int x, int y) {
    return y * 193 + x;
  }

  public static int wi(int x, int y, int l) {
    return l * WN + y * 49 + x;
  }

  public static int u(byte b) {
    return b & 255;
  }

  public static float clamp(float n, float a, float b) {
    return Math.max(a, Math.min(b, n));
  }

  public static final class State {
    public int w, h, nx, ny, n, wnx, wny, wn, wt, sw, sh, sn;
    public byte[] height,
        material,
        surface,
        ground,
        groundMaterial,
        grassTint,
        groundBlend,
        water,
        flow;
    int blendMinX, blendMinY, blendMaxX, blendMaxY;
    int fieldMinX, fieldMinY, fieldMaxX, fieldMaxY;

    public State() {
      this(W, H);
    }

    public State(int width, int height) {
      allocate(width, height);
    }

    private void allocate(int width, int height) {
      if (width < W
          || height < H
          || width > MAX_W
          || height > MAX_H
          || width % 16 != 0
          || height % 16 != 0) throw new IllegalArgumentException("Kích thước map không hợp lệ");
      w = width;
      h = height;
      nx = w / 4;
      ny = h / 4;
      n = (nx + 1) * (ny + 1);
      wnx = w / 16;
      wny = h / 16;
      wn = (wnx + 1) * (wny + 1);
      wt = wn * LEVELS;
      sw = w / 2 + 1;
      sh = h / 2 + 1;
      sn = sw * sh;
      this.height = new byte[n];
      material = new byte[n];
      surface = new byte[n];
      ground = new byte[n];
      groundMaterial = new byte[n];
      grassTint = new byte[n];
      groundBlend = new byte[n * LANDS];
      water = new byte[wt];
      flow = new byte[wt];
      Arrays.fill(ground, (byte) 255);
      Arrays.fill(grassTint, (byte) 1);
      for (int i = 0; i < n; i++) groundBlend[i * LANDS] = (byte) 255;
      blendFull();
    }

    public int at(int x, int y) {
      return y * (nx + 1) + x;
    }

    public int wi(int x, int y, int layer) {
      return layer * wn + y * (wnx + 1) + x;
    }

    public long bytes() {
      return (long) n * (6 + LANDS) + (long) wt * 2;
    }

    void blendDirty(int x, int y) {
      blendMinX = Math.min(blendMinX, x);
      blendMinY = Math.min(blendMinY, y);
      blendMaxX = Math.max(blendMaxX, x);
      blendMaxY = Math.max(blendMaxY, y);
    }

    void fieldDirty(int x, int y) {
      fieldMinX = Math.min(fieldMinX, x);
      fieldMinY = Math.min(fieldMinY, y);
      fieldMaxX = Math.max(fieldMaxX, x);
      fieldMaxY = Math.max(fieldMaxY, y);
    }

    void fieldClean() {
      fieldMinX = nx + 1;
      fieldMinY = ny + 1;
      fieldMaxX = fieldMaxY = -1;
    }

    void blendFull() {
      fieldMinX = fieldMinY = 0;
      fieldMaxX = nx;
      fieldMaxY = ny;
      blendMinX = blendMinY = 0;
      blendMaxX = nx;
      blendMaxY = ny;
    }

    public void migrateGroundBlend() {
      Arrays.fill(groundBlend, (byte) 0);
      for (int i = 0; i < n; i++) groundBlend[i * LANDS + u(groundMaterial[i])] = (byte) 255;
      blendFull();
    }

    public State copy() {
      State result = new State(w, h);
      result.set(this);
      return result;
    }

    public void set(State s) {
      if (w != s.w || h != s.h) allocate(s.w, s.h);
      System.arraycopy(s.height, 0, height, 0, n);
      System.arraycopy(s.material, 0, material, 0, n);
      System.arraycopy(s.surface, 0, surface, 0, n);
      System.arraycopy(s.ground, 0, ground, 0, n);
      System.arraycopy(s.groundMaterial, 0, groundMaterial, 0, n);
      System.arraycopy(s.grassTint, 0, grassTint, 0, n);
      System.arraycopy(s.groundBlend, 0, groundBlend, 0, groundBlend.length);
      System.arraycopy(s.water, 0, water, 0, wt);
      System.arraycopy(s.flow, 0, flow, 0, wt);
      blendFull();
    }
  }

  public static State expanded(State old, int width, int height) {
    if (width < old.w || height < old.h) throw new IllegalArgumentException("Chỉ được mở rộng map");
    State result = new State(width, height);
    byte[][] source = {
      old.height,
      old.material,
      old.surface,
      old.ground,
      old.groundMaterial,
      old.grassTint,
      old.groundBlend
    };
    byte[][] target = {
      result.height,
      result.material,
      result.surface,
      result.ground,
      result.groundMaterial,
      result.grassTint,
      result.groundBlend
    };
    for (int k = 0; k < source.length; k++) {
      int stride = k == 6 ? LANDS : 1;
      for (int y = 0; y <= old.ny; y++)
        System.arraycopy(
            source[k],
            old.at(0, y) * stride,
            target[k],
            result.at(0, y) * stride,
            (old.nx + 1) * stride);
    }
    for (int l = 0; l < LEVELS; l++)
      for (int y = 0; y <= old.wny; y++) {
        System.arraycopy(old.water, old.wi(0, y, l), result.water, result.wi(0, y, l), old.wnx + 1);
        System.arraycopy(old.flow, old.wi(0, y, l), result.flow, result.wi(0, y, l), old.wnx + 1);
      }
    return result;
  }

  public static final class Brush {
    public String mode = "raise";
    public boolean square = false;
    public float radius = 32;
    public boolean blending;
    public float strength = .35f, softness = .7f;
    // Only the active GL stroke uses these; UI copies never retain snapshots.
    State blendBase, heightBase;
    byte[] blendCoverage;
    public int level = 2, material = 3, surface = 1, grass = 1, land = 0, waterType = 1, flow = 0;

    public Brush copy() {
      Brush b = new Brush();
      b.mode = mode;
      b.square = square;
      b.radius = radius;
      b.level = level;
      b.material = material;
      b.surface = surface;
      b.grass = grass;
      b.land = land;
      b.blending = blending;
      b.strength = strength;
      b.softness = softness;
      b.waterType = waterType;
      b.flow = flow;
      return b;
    }
  }

  public static final class History {
    public final Deque<State> past = new ArrayDeque<>(),
        future = new ArrayDeque<>(),
        pool = new ArrayDeque<>();
    public int allocated;

    public State capture(State s) {
      State p = pool.pollLast();
      if (p == null) {
        p = new State(s.w, s.h);
        allocated++;
      }
      p.set(s);
      return p;
    }

    public void release(State s) {
      if (s != null) pool.addLast(s);
      trim();
    }

    public void push(State s) {
      while (!future.isEmpty()) release(future.removeLast());
      past.addLast(s);
      if (past.size() > 40) release(past.removeFirst());
      trim();
    }

    long retainedBytes() {
      long result = 0;
      for (State s : past) result += s.bytes();
      for (State s : future) result += s.bytes();
      for (State s : pool) result += s.bytes();
      return result;
    }

    void trim() {
      while (retainedBytes() > 64L * 1024 * 1024) {
        if (!pool.isEmpty()) pool.removeFirst();
        else if (past.size() > 1) past.removeFirst();
        else break;
      }
    }

    public boolean undo(State s) {
      if (past.isEmpty()) return false;
      future.addLast(capture(s));
      State p = past.removeLast();
      s.set(p);
      release(p);
      return true;
    }

    public boolean redo(State s) {
      if (future.isEmpty()) return false;
      past.addLast(capture(s));
      State p = future.removeLast();
      s.set(p);
      release(p);
      return true;
    }
  }

  public static int level(State s, float x, float y) {
    return u(s.height[s.at(Math.round(clamp(x / 4, 0, s.nx)), Math.round(clamp(y / 4, 0, s.ny)))]);
  }

  public static int waterMask(State s, int x, int y, int l) {
    if (x < 0 || y < 0 || x >= s.wnx || y >= s.wny) return 0;
    int i = s.wi(x, y, l);
    return (s.water[i] != 0 ? 1 : 0)
        | (s.water[i + 1] != 0 ? 2 : 0)
        | (s.water[i + s.wnx + 2] != 0 ? 4 : 0)
        | (s.water[i + s.wnx + 1] != 0 ? 8 : 0);
  }

  public static int paint(State s, float px, float py, float z, Brush b, Runnable beforeChange) {
    if (b.mode.equals("water") || b.mode.equals("waterErase")) {
      int l = Math.max(0, Math.min(4, Math.round(z / 36))), dirty = 0;
      float r = b.radius + 6.4f;
      for (int y = Math.max(0, (int) Math.ceil((py - r) / 16));
          y <= Math.min(s.wny, (int) Math.floor((py + r) / 16));
          y++)
        for (int x = Math.max(0, (int) Math.ceil((px - r) / 16));
            x <= Math.min(s.wnx, (int) Math.floor((px + r) / 16));
            x++) {
          float dx = x * 16 - px, dy = y * 16 - py;
          if (b.square ? Math.max(Math.abs(dx), Math.abs(dy)) > r : dx * dx + dy * dy > r * r)
            continue;
          if (!b.mode.equals("waterErase") && level(s, x * 16, y * 16) != l) continue;
          int i = s.wi(x, y, l),
              w = b.mode.equals("waterErase") ? 0 : b.waterType,
              f = w == 0 ? 0 : b.flow;
          if (u(s.water[i]) != w || u(s.flow[i]) != f) {
            if (beforeChange != null) beforeChange.run();
            s.water[i] = (byte) w;
            s.flow[i] = (byte) f;
            dirty = WATER;
          }
        }
      return dirty;
    }
    boolean ground = isGround(b.mode);
    int range = (int) Math.ceil((b.radius + (ground ? 2 : 0)) / 4),
        cx = Math.round(px / 4),
        cy = Math.round(py / 4),
        dirty = 0;
    for (int y = Math.max(ground ? 0 : 1, cy - range);
        y <= Math.min(ground ? s.ny : s.ny - 1, cy + range);
        y++)
      for (int x = Math.max(ground ? 0 : 1, cx - range);
          x <= Math.min(ground ? s.nx : s.nx - 1, cx + range);
          x++) {
        float dx = x * 4 - px, dy = y * 4 - py;
        int i = s.at(x, y);
        if (ground) {
          float d = b.square ? Math.max(Math.abs(dx), Math.abs(dy)) : (float) Math.hypot(dx, dy),
              cover = clamp((b.radius - d) / 4 + .5f, 0, 1);
          if (cover <= 0) continue;
          if (b.mode.equals("blend")) {
            float width = Math.max(2, b.radius * clamp(b.softness, 0, 1));
            float t = clamp((b.radius - d) / width, 0, 1);
            t = t * t * t * (t * (t * 6 - 15) + 10);
            int alpha = Math.round(255 * clamp(b.strength, 0, 1) * t);
            if (alpha == 0 || (b.blendCoverage != null && alpha <= u(b.blendCoverage[i]))) continue;
            if (b.blendCoverage != null) b.blendCoverage[i] = (byte) alpha;
            State base = b.blendBase == null ? s : b.blendBase;
            int offset = i * LANDS, total = 0, carry = 127;
            boolean changed = false;
            for (int id = 0; id < LANDS; id++) {
              if (id == b.land) continue;
              int raw = u(base.groundBlend[offset + id]) * (255 - alpha) + carry;
              int nextWeight = raw / 255;
              carry = raw % 255;
              total += nextWeight;
              if (nextWeight != u(s.groundBlend[offset + id])) changed = true;
            }
            int target = 255 - total;
            if (target != u(s.groundBlend[offset + b.land])) changed = true;
            // Softly uncover the painted ground as well as mixing its material weights.
            int nextGround = Math.min(u(base.ground[i]), Math.round((1 - t) * 255));
            if (changed || u(s.ground[i]) != nextGround) {
              if (beforeChange != null) beforeChange.run();
              s.fieldDirty(x, y);
              int dominant = b.land, best = target;
              carry = 127;
              for (int id = 0; id < LANDS; id++) {
                int weight = target;
                if (id != b.land) {
                  int raw = u(base.groundBlend[offset + id]) * (255 - alpha) + carry;
                  weight = raw / 255;
                  carry = raw % 255;
                }
                s.groundBlend[offset + id] = (byte) weight;
                if (weight > best) {
                  best = weight;
                  dominant = id;
                }
              }
              s.groundMaterial[i] = (byte) dominant;
              s.ground[i] = (byte) nextGround;
              if (changed) s.blendDirty(x, y);
              dirty |= FIELD;
            }
            continue;
          }
          int old = u(s.ground[i]),
              next =
                  b.mode.equals("grass")
                      ? Math.max(old, Math.round(cover * 255))
                      : Math.min(old, Math.round((1 - cover) * 255));
          boolean materialChanged =
              b.mode.equals("soil") && u(s.groundBlend[i * LANDS + b.land]) != 255;
          boolean tintChanged = b.mode.equals("grass") && u(s.grassTint[i]) != b.grass;
          if (old != next || materialChanged || tintChanged) {
            if (beforeChange != null) beforeChange.run();
            s.fieldDirty(x, y);
            s.ground[i] = (byte) next;
            if (b.mode.equals("grass")) s.grassTint[i] = (byte) b.grass;
            if (b.mode.equals("soil")) {
              s.groundMaterial[i] = (byte) b.land;
              if (materialChanged) {
                Arrays.fill(s.groundBlend, i * LANDS, (i + 1) * LANDS, (byte) 0);
                s.groundBlend[i * LANDS + b.land] = (byte) 255;
                s.blendDirty(x, y);
              }
            }
            dirty |= FIELD;
          }
          continue;
        }
        if (b.square
            ? Math.max(Math.abs(dx), Math.abs(dy)) > b.radius
            : dx * dx + dy * dy > b.radius * b.radius) continue;
        int h = u(s.height[i]),
            m = u(s.material[i]),
            top = u(s.surface[i]),
            nh = h,
            nm = m,
            nt = top;
        switch (b.mode) {
          case "erase":
            nh = nm = nt = 0;
            break;
          case "raiseStep":
            nh = Math.min(4, u((b.heightBase == null ? s : b.heightBase).height[i]) + 1);
            if (h == 0) {
              nm = b.material;
              nt = b.surface;
            }
            break;
          case "lowerStep":
            nh = Math.max(0, u((b.heightBase == null ? s : b.heightBase).height[i]) - 1);
            if (nh == 0) nm = nt = 0;
            break;
          case "lower":
            nh = Math.min(h, b.level);
            if (nh == 0) nm = nt = 0;
            break;
          case "material":
            if (h > 0) nm = b.material;
            break;
          case "surface":
            if (h > 0) nt = b.surface;
            break;
          default:
            nh = Math.max(h, Math.max(1, b.level));
            nm = b.material;
            nt = b.surface;
        }
        if (nh != h || nm != m || nt != top) {
          if (beforeChange != null) beforeChange.run();
          if (nh != h) s.fieldDirty(x, y);
          s.height[i] = (byte) nh;
          s.material[i] = (byte) nm;
          s.surface[i] = (byte) nt;
          dirty |= MESH;
          if (nh != h) dirty |= HEIGHT | FIELD | WATER;
        }
      }
    return dirty;
  }

  public static int stroke(
      State s, float ax, float ay, float bx, float by, float z, Brush b, Runnable before) {
    return stroke(s, ax, ay, bx, by, z, b, before, true);
  }

  public static int continueStroke(
      State s, float ax, float ay, float bx, float by, float z, Brush b, Runnable before) {
    if (ax == bx && ay == by) return 0;
    return stroke(s, ax, ay, bx, by, z, b, before, false);
  }

  private static int stroke(
      State s,
      float ax,
      float ay,
      float bx,
      float by,
      float z,
      Brush b,
      Runnable before,
      boolean start) {
    int
        steps =
            Math.max(
                1, (int) Math.ceil(Math.hypot(bx - ax, by - ay) / Math.max(4, b.radius * .22))),
        dirty = 0;
    for (int i = start ? 0 : 1; i <= steps; i++) {
      float t = (float) i / steps;
      dirty |= paint(s, ax + (bx - ax) * t, ay + (by - ay) * t, z, b, before);
    }
    return dirty;
  }

  public static boolean isGround(String mode) {
    return mode.equals("grass") || mode.equals("soil") || mode.equals("blend");
  }

  public static State demo(byte[] legacy, boolean water) {
    State s = new State();
    if (legacy != null && !water) System.arraycopy(legacy, 0, s.ground, 0, N);
    Brush b = new Brush();
    b.level = 2;
    b.radius = 76;
    paint(s, 155, 124, 0, b, null);
    b.level = 3;
    b.radius = 30;
    paint(s, 155, 124, 0, b, null);
    b.level = 2;
    b.radius = 70;
    b.square = true;
    b.surface = 5;
    paint(s, 594, 125, 0, b, null);
    b.level = 1;
    b.radius = 62;
    b.square = false;
    b.material = 1;
    b.surface = 2;
    paint(s, 162, 375, 0, b, null);
    if (water) {
      b.mode = "soil";
      b.radius = 116;
      paint(s, 594, 389, 0, b, null);
      b.radius = 32;
      stroke(s, 20, 254, 485, 254, 0, b, null);
      b.mode = "water";
      b.radius = 54;
      b.waterType = 2;
      paint(s, 380, 104, 0, b, null);
      b.waterType = 3;
      b.radius = 22;
      float[][] river = {{36, 246}, {174, 241}, {280, 277}, {377, 258}, {474, 294}};
      for (int i = 1; i < river.length; i++)
        stroke(s, river[i - 1][0], river[i - 1][1], river[i][0], river[i][1], 0, b, null);
      b.waterType = 1;
      b.radius = 39;
      b.square = false;
      paint(s, 594, 125, 72, b, null);
      b.square = false;
      b.waterType = 5;
      b.radius = 95;
      paint(s, 594, 389, 0, b, null);
      b.mode = "waterErase";
      b.radius = 27;
      paint(s, 594, 389, 0, b, null);
    } else {
      b.mode = "raise";
      b.square = true;
      b.radius = 74;
      b.level = 2;
      b.surface = 4;
      b.material = 2;
      paint(s, 594, 389, 0, b, null);
      b.mode = "erase";
      b.radius = 32;
      b.square = false;
      paint(s, 594, 389, 0, b, null);
    }
    return s;
  }

  public static State landDemo() {
    State s = new State();
    Brush b = new Brush();
    b.mode = "soil";
    b.land = 4;
    b.radius = 46;
    stroke(s, 25, 255, 285, 255, 0, b, null);
    b.land = 7;
    stroke(s, 285, 255, 450, 310, 0, b, null);
    b.land = 14;
    stroke(s, 450, 310, 740, 310, 0, b, null);
    b.square = true;
    b.radius = 78;
    b.land = 18;
    paint(s, 585, 125, 0, b, null);
    b.square = false;
    b.radius = 60;
    b.land = 16;
    paint(s, 190, 403, 0, b, null);
    b.mode = "raise";
    b.radius = 56;
    b.level = 2;
    b.surface = 1;
    paint(s, 155, 124, 0, b, null);
    b.radius = 44;
    b.surface = 5 + 14;
    b.material = 3;
    b.square = true;
    paint(s, 585, 125, 0, b, null);
    b.square = false;
    b.radius = 46;
    b.level = 1;
    b.surface = 5 + 18;
    b.material = 2;
    paint(s, 590, 419, 0, b, null);
    return s;
  }

  public static State blendDemo() {
    State s = landDemo();
    Brush b = new Brush();
    b.mode = "blend";
    b.radius = 94;
    b.strength = .55f;
    b.softness = .85f;
    b.land = 7;
    paint(s, 180, 260, 0, b, null);
    b.land = 5;
    b.radius = 75;
    paint(s, 230, 250, 0, b, null);
    b.land = 16;
    b.strength = .38f;
    b.radius = 70;
    paint(s, 265, 265, 0, b, null);
    b.land = 18;
    b.radius = 86;
    b.strength = .65f;
    paint(s, 555, 310, 0, b, null);
    b.land = 7;
    b.radius = 105;
    b.strength = .45f;
    paint(s, 650, 325, 0, b, null);
    return s;
  }

  public static State grassDemo() {
    State s = new State();
    Arrays.fill(s.ground, (byte) 0);
    Brush b = new Brush();
    for (int j = 0; j < GrassPalette.ORDER.length; j++) {
      int x = 150 + j % 3 * 234, y = 86 + j / 3 * 164;
      int palette = GrassPalette.ORDER[j];
      b.mode = "grass";
      b.grass = palette;
      b.radius = 74;
      paint(s, x, y, 0, b, null);
      b.mode = "raise";
      b.surface = GrassPalette.surface(palette);
      b.radius = 32;
      b.level = 1;
      b.material = 3;
      paint(s, x, y, 0, b, null);
    }
    return s;
  }

  public static final class Floats {
    public float[] a = new float[65536];
    public int n;

    void add(
        float x,
        float y,
        float z,
        float u,
        float v,
        float type,
        float nx,
        float ny,
        float rim,
        float head) {
      if (n + 10 > a.length) a = Arrays.copyOf(a, Math.max(a.length * 2, n + 10));
      a[n++] = x;
      a[n++] = y;
      a[n++] = z;
      a[n++] = u;
      a[n++] = v;
      a[n++] = type;
      a[n++] = nx;
      a[n++] = ny;
      a[n++] = rim;
      a[n++] = head;
    }
  }

  static final class Edge {
    float[] a, b;

    Edge(float[] a, float[] b) {
      this.a = a;
      this.b = b;
    }
  }

  static int key(float[] p) {
    return Math.round(p[1] * 2) * 8193 + Math.round(p[0] * 2);
  }

  static List<List<Edge>> loops(List<Edge> edges) {
    LinkedHashMap<Integer, Edge> out = new LinkedHashMap<>();
    for (Edge e : edges) out.put(key(e.a), e);
    List<List<Edge>> all = new ArrayList<>();
    while (!out.isEmpty()) {
      Edge first = out.values().iterator().next(), e = first;
      List<Edge> list = new ArrayList<>();
      do {
        list.add(e);
        out.remove(key(e.a));
        if (key(e.b) == key(first.a)) break;
        e = out.get(key(e.b));
        if (e == null) throw new IllegalStateException("Open contour");
      } while (true);
      int k = 0;
      for (int i = 1; i < list.size(); i++)
        if (list.get(i).a[1] < list.get(k).a[1]
            || (list.get(i).a[1] == list.get(k).a[1] && list.get(i).a[0] < list.get(k).a[0])) k = i;
      Collections.rotate(list, -k);
      all.add(list);
    }
    return all;
  }

  public static final class Mesh {
    public final Floats vertices;
    public final byte[] shadow;
    public final int loops;

    Mesh(Floats f, byte[] s, int l) {
      vertices = f;
      shadow = s;
      loops = l;
    }
  }

  static void vertex(
      Floats f,
      float[] p,
      float z,
      float u,
      float v,
      float type,
      float nx,
      float ny,
      float rim,
      float head) {
    f.add(p[0], p[1], z, u, v, type, nx, ny, rim, head);
  }

  static void top(Floats f, float[] a, float[] b, float[] c, int z, State s, int x, int y, int l) {
    float cx = (a[0] + b[0] + c[0]) / 3,
        cy = (a[1] + b[1] + c[1]) / 3,
        best = Float.POSITIVE_INFINITY;
    int owner = 0;
    for (int j = 0; j < 4; j++) {
      int ix = x + (int) P[j][0], iy = y + (int) P[j][1], i = s.at(ix, iy);
      if (u(s.height[i]) < l) continue;
      float d = (ix * 4 - cx) * (ix * 4 - cx) + (iy * 4 - cy) * (iy * 4 - cy);
      if (d < best) {
        best = d;
        owner = i;
      }
    }
    int type = Math.max(1, u(s.surface[owner])),
        scale = grassSurface(type) ? 512 : type == 4 ? 128 : 192;
    int renderType = type >= 26 ? 40 + type - 26 : type <= 5 ? 3 + type : 16 + type - 5;
    vertex(f, a, z, a[0] / scale, a[1] / scale, renderType, 0, 0, a[2], 0);
    vertex(f, b, z, b[0] / scale, b[1] / scale, renderType, 0, 0, b[2], 0);
    vertex(f, c, z, c[0] / scale, c[1] / scale, renderType, 0, 0, c[2], 0);
  }

  /** Workspace belongs to one GL thread; consume/upload a mesh before building the next. */
  public static final class MeshBuilder {
    final Floats vertices = new Floats();
    byte[] merge = new byte[0];
    int[] prefix = new int[0];
    float[] rim;
    final float[][] points = new float[8][3];

    public Mesh build(State s, byte[] cachedShadow) {
      return buildMesh(s, cachedShadow, this);
    }

    void prepare(State s, int level) {
      if (merge.length < s.nx * s.ny) merge = new byte[s.nx * s.ny];
      int stride = s.nx + 2;
      if (prefix.length < (s.ny + 2) * stride) prefix = new int[(s.ny + 2) * stride];
      Arrays.fill(prefix, 0, (s.ny + 2) * stride, 0);
      for (int y = 0; y <= s.ny; y++) {
        int row = 0;
        for (int x = 0; x <= s.nx; x++) {
          if (u(s.height[s.at(x, y)]) < level) row++;
          prefix[(y + 1) * stride + x + 1] = row + prefix[y * stride + x + 1];
        }
      }
      for (int y = 0; y < s.ny; y++)
        for (int x = 0; x < s.nx; x++) {
          int i = s.at(x, y), kind = Math.max(1, u(s.surface[i]));
          boolean full =
              u(s.height[i]) >= level
                  && u(s.height[i + 1]) >= level
                  && u(s.height[i + s.nx + 1]) >= level
                  && u(s.height[i + s.nx + 2]) >= level;
          boolean buried =
              full
                  && u(s.height[i]) > level
                  && u(s.height[i + 1]) > level
                  && u(s.height[i + s.nx + 1]) > level
                  && u(s.height[i + s.nx + 2]) > level;
          if (buried) {
            merge[y * s.nx + x] = (byte) 255;
            continue;
          }
          boolean same =
              kind == Math.max(1, u(s.surface[i + 1]))
                  && kind == Math.max(1, u(s.surface[i + s.nx + 1]))
                  && kind == Math.max(1, u(s.surface[i + s.nx + 2]));
          boolean deep = !grassSurface(kind);
          // Preserve the original small triangles throughout the 8-unit grass rim.
          if (!deep && x >= 2 && y >= 2 && x + 3 <= s.nx && y + 3 <= s.ny)
            deep =
                prefix[(y + 4) * stride + x + 4]
                        - prefix[(y - 2) * stride + x + 4]
                        - prefix[(y + 4) * stride + x - 2]
                        + prefix[(y - 2) * stride + x - 2]
                    == 0;
          merge[y * s.nx + x] = (byte) (full && same && deep ? kind : 0);
        }
    }

    void rectangle(State s, int x, int y, int kind, int z) {
      int right = x + 1, bottom = y + 1;
      while (right < s.nx && u(merge[y * s.nx + right]) == kind) right++;
      outer:
      while (bottom < s.ny) {
        for (int col = x; col < right; col++)
          if (u(merge[bottom * s.nx + col]) != kind) break outer;
        bottom++;
      }
      for (int row = y; row < bottom; row++)
        Arrays.fill(merge, row * s.nx + x, row * s.nx + right, (byte) 255);
      float x0 = x * 4, y0 = y * 4, x1 = right * 4, y1 = bottom * 4;
      float scale = grassSurface(kind) ? 512 : kind == 4 ? 128 : 192;
      int type = kind >= 26 ? 40 + kind - 26 : kind <= 5 ? 3 + kind : 16 + kind - 5;
      vertices.add(x0, y0, z, x0 / scale, y0 / scale, type, 0, 0, 0, 0);
      vertices.add(x1, y0, z, x1 / scale, y0 / scale, type, 0, 0, 0, 0);
      vertices.add(x1, y1, z, x1 / scale, y1 / scale, type, 0, 0, 0, 0);
      vertices.add(x0, y0, z, x0 / scale, y0 / scale, type, 0, 0, 0, 0);
      vertices.add(x1, y1, z, x1 / scale, y1 / scale, type, 0, 0, 0, 0);
      vertices.add(x0, y1, z, x0 / scale, y1 / scale, type, 0, 0, 0, 0);
    }
  }

  public static Mesh mesh(State s, byte[] cachedShadow) {
    return new MeshBuilder().build(s, cachedShadow);
  }

  private static Mesh buildMesh(State s, byte[] cachedShadow, MeshBuilder builder) {
    Floats f = builder.vertices;
    f.n = 0;
    List<Edge> feet = new ArrayList<>();
    float[] rimDistance = builder.rim;
    int total = 0, max = 0;
    for (byte h : s.height) max = Math.max(max, u(h));
    for (float[] p : new float[][] {{0, 0}, {s.w, 0}, {s.w, s.h}, {0, 0}, {s.w, s.h}, {0, s.h}})
      vertex(f, p, 0, p[0] / s.w, p[1] / s.h, 0, 0, 0, 0, 0);
    for (int l = 1; l <= max; l++) {
      List<Edge> edges = new ArrayList<>();
      int topStart = f.n;
      int z = l * 36;
      builder.prepare(s, l);
      for (int y = 0; y < s.ny; y++)
        for (int x = 0; x < s.nx; x++) {
          int merged = u(builder.merge[y * s.nx + x]);
          if (merged == 255) continue;
          if (merged != 0) {
            builder.rectangle(s, x, y, merged, z);
            continue;
          }
          int i = s.at(x, y),
              mask =
                  (u(s.height[i]) >= l ? 1 : 0)
                      | (u(s.height[i + 1]) >= l ? 2 : 0)
                      | (u(s.height[i + s.nx + 2]) >= l ? 4 : 0)
                      | (u(s.height[i + s.nx + 1]) >= l ? 8 : 0);
          for (int[] poly : POLY[mask]) {
            float[][] pp = builder.points;
            for (int k = 0; k < poly.length; k++) {
              int j = poly[k];
              pp[k][0] = (x + P[j][0]) * 4;
              pp[k][1] = (y + P[j][1]) * 4;
              pp[k][2] = j >= 4 ? 1 : 0;
            }
            for (int k = 1; k < poly.length - 1; k++)
              top(f, pp[0], pp[k], pp[k + 1], z, s, x, y, l);
            for (int k = 0; k < poly.length; k++)
              if (poly[k] >= 4 && poly[(k + 1) % poly.length] >= 4)
                edges.add(new Edge(pp[k].clone(), pp[(k + 1) % poly.length].clone()));
          }
        }
      rimDistance = grassRim(f, topStart, edges, rimDistance, s.w, s.h);
      if (l == 1) feet = edges;
      List<List<Edge>> loops = loops(edges);
      total += loops.size();
      for (List<Edge> loop : loops) {
        float length = 0, arc = 0;
        for (Edge e : loop) length += Math.hypot(e.b[0] - e.a[0], e.b[1] - e.a[1]);
        for (Edge e : loop) {
          float dx = e.b[0] - e.a[0],
              dy = e.b[1] - e.a[1],
              len = (float) Math.hypot(dx, dy),
              nx = dy / len,
              ny = -dx / len;
          int ix = Math.round(clamp(((e.a[0] + e.b[0]) * .5f - nx * 1.52f) / 4, 0, s.nx)),
              iy = Math.round(clamp(((e.a[1] + e.b[1]) * .5f - ny * 1.52f) / 4, 0, s.ny)),
              i = s.at(ix, iy),
              type = Math.max(1, u(s.material[i])),
              surface = Math.max(1, u(s.surface[i])),
              height = u(s.height[i]),
              th = type == 3 ? 72 : 144,
              tw = type == 3 ? 274 : 400;
          float repeats = Math.max(1, Math.round(length / tw)),
              u0 = arc / length * repeats,
              u1 = (arc + len) / length * repeats,
              lo = (l - 1) * 36;
          for (int k = 0; k < 6; k++) {
            float[] p = (k == 1 || k == 2 || k == 4) ? e.b : e.a;
            float vz = (k == 0 || k == 1 || k == 3) ? z : lo;
            float uv = (k == 1 || k == 2 || k == 4) ? u1 : u0;
            vertex(f, p, vz, uv, -vz / th, type, nx, ny, 0, height * 36 - vz);
          }
          if (height == l && grassSurface(surface))
            for (int k = 0; k < 6; k++) {
              boolean back = k == 1 || k == 2 || k == 4, upper = k == 0 || k == 1 || k == 3;
              float[] p = back ? e.b : e.a;
              f.add(
                  p[0] + nx * .12f,
                  p[1] + ny * .12f,
                  upper ? z + .08f : z - 12,
                  (back ? arc + len : arc) / 203,
                  upper ? 0 : 1,
                  surface >= 26 ? 50 + surface - 26 : 8 + surface,
                  nx,
                  ny,
                  back ? u1 : u0,
                  type);
            }
          arc += len;
        }
      }
    }
    builder.rim = rimDistance;
    return new Mesh(f, cachedShadow != null ? cachedShadow : shadow(feet, s.w, s.h), total);
  }

  // Only mesh rebuilds compute these distances. All marching-square vertices lie
  // on this two-world-unit lattice, including inner contours and diagonal tips.
  static boolean grassSurface(int id) {
    return (id >= 1 && id <= 3) || (id >= 26 && id <= 31);
  }

  static boolean grassType(float type) {
    return (type >= 4 && type <= 6) || (type >= 40 && type <= 45);
  }

  static float[] grassRim(Floats f, int start, List<Edge> edges, float[] distance) {
    return grassRim(f, start, edges, distance, W, H);
  }

  static float[] grassRim(
      Floats f, int start, List<Edge> edges, float[] distance, int width, int height) {
    int sw = width / 2 + 1, sh = height / 2 + 1;
    boolean grass = false;
    for (int i = start; i < f.n; i += 10)
      if (grassType(f.a[i + 5])) {
        grass = true;
        break;
      }
    if (!grass) return distance;
    if (distance == null || distance.length < sw * sh) distance = new float[sw * sh];
    // Reuse the same fixed buffer across levels. Compare squared distances so
    // each edge neighborhood does not need a square root at every lattice point.
    Arrays.fill(distance, 64);
    for (Edge e : edges) {
      float dx = e.b[0] - e.a[0], dy = e.b[1] - e.a[1], len = dx * dx + dy * dy;
      for (int y = Math.max(0, (int) Math.ceil((Math.min(e.a[1], e.b[1]) - 8) / 2));
          y <= Math.min(sh - 1, (int) Math.floor((Math.max(e.a[1], e.b[1]) + 8) / 2));
          y++)
        for (int x = Math.max(0, (int) Math.ceil((Math.min(e.a[0], e.b[0]) - 8) / 2));
            x <= Math.min(sw - 1, (int) Math.floor((Math.max(e.a[0], e.b[0]) + 8) / 2));
            x++) {
          float px = x * 2 - e.a[0], py = y * 2 - e.a[1];
          float t = clamp((px * dx + py * dy) / len, 0, 1);
          float rx = px - dx * t, ry = py - dy * t, d = rx * rx + ry * ry;
          int index = y * sw + x;
          if (d < distance[index]) distance[index] = d;
        }
    }
    for (int i = start; i < f.n; i += 10)
      if (grassType(f.a[i + 5]))
        f.a[i + 8] =
            (float) Math.sqrt(distance[Math.round(f.a[i + 1] / 2) * sw + Math.round(f.a[i] / 2)]);
    return distance;
  }

  static byte[] shadow(List<Edge> edges) {
    return shadow(edges, W, H);
  }

  static byte[] shadow(List<Edge> edges, int width, int height) {
    int sw = width / 2 + 1, sh = height / 2 + 1;
    byte[] a = new byte[sw * sh];
    for (Edge e : edges) {
      float dx = e.b[0] - e.a[0], dy = e.b[1] - e.a[1], len = dx * dx + dy * dy;
      for (int y = Math.max(0, (int) Math.ceil((Math.min(e.a[1], e.b[1]) - 12) / 2));
          y <= Math.min(sh - 1, (int) Math.floor((Math.max(e.a[1], e.b[1]) + 12) / 2));
          y++)
        for (int x = Math.max(0, (int) Math.ceil((Math.min(e.a[0], e.b[0]) - 12) / 2));
            x <= Math.min(sw - 1, (int) Math.floor((Math.max(e.a[0], e.b[0]) + 12) / 2));
            x++) {
          float px = x * 2 - e.a[0],
              py = y * 2 - e.a[1],
              t = clamp((px * dx + py * dy) / len, 0, 1),
              distance = (float) Math.hypot(px - t * dx, py - t * dy);
          if (distance < 12) {
            float fade = 1 - distance / 12;
            int i = y * sw + x;
            a[i] = (byte) Math.max(u(a[i]), Math.round(255 * .18f * fade * fade));
          }
        }
    }
    return a;
  }
}
