package com.atlas.cliffeditor;

import java.util.*;

/** Native signed-distance/contour cache, independent of Android and GL. */
public final class WaterFields {
  public static final int W = 385, H = 257, N = W * H;
  public final int w, h, n, wnx, wny, wn;
  public final byte[] field, shore, profile;
  public final float[] vertices;
  public int vertexCount, shoreBuilds;
  public final int[] starts = new int[5], counts = new int[5];
  final Layer[] layers = new Layer[5];
  final float[] dry;
  public final boolean[] changed = new boolean[5];

  static final int[][] QUAD = {{0, 0}, {1, 0}, {1, 1}, {0, 0}, {1, 1}, {0, 1}};

  static final class Layer {
    byte[] water, flow;
    boolean ready, beach, occupied;
    float[] distance, band, vertices;
    int count;

    Layer(Core.State s) {
      water = new byte[s.wn];
      flow = new byte[s.wn];
      vertices = new float[s.wnx * s.wny * 6 * 3];
    }
  }

  public WaterFields() {
    this(new Core.State());
  }

  public WaterFields(Core.State s) {
    w = s.sw;
    h = s.sh;
    n = s.sn;
    wnx = s.wnx;
    wny = s.wny;
    wn = s.wn;
    field = new byte[wnx * wny * 5 * 4];
    shore = new byte[n * 5 * 4];
    profile = new byte[n * 5 * 4];
    vertices = new float[wnx * wny * 5 * 6 * 3];
    dry = new float[n];
    Arrays.fill(dry, -32);
    for (int i = 0; i < 5; i++) layers[i] = new Layer(s);
  }

  public void layersReset() {
    for (Layer l : layers) l.ready = false;
  }

  public void update(Core.State s, boolean heightChanged, int[] atlas) {
    int offset = 0;
    for (int l = 0; l < 5; l++) {
      Layer c = layers[l];
      int f = l * wnx * wny * 4, b = l * n * 4;
      boolean change = !c.ready;
      for (int i = 0; !change && i < wn; i++)
        if (c.water[i] != s.water[l * wn + i] || c.flow[i] != s.flow[l * wn + i]) change = true;
      changed[l] = change;
      if (change) {
        System.arraycopy(s.water, l * wn, c.water, 0, wn);
        System.arraycopy(s.flow, l * wn, c.flow, 0, wn);
        Arrays.fill(field, f, f + wnx * wny * 4, (byte) 0);
        Arrays.fill(profile, b, b + n * 4, (byte) 0);
        boolean beach = false, other = false;
        int[] votes = new int[6];
        for (int y = 0; y < wny; y++)
          for (int x = 0; x < wnx; x++) {
            int mask = Core.waterMask(s, x, y, l);
            if (mask == 0) continue;
            Arrays.fill(votes, 0);
            int i = s.wi(x, y, l);
            int[] ids = {i, i + 1, i + wnx + 2, i + wnx + 1};
            for (int id : ids) votes[Core.u(s.water[id])]++;
            int kind = 1;
            for (int k = 2; k <= 5; k++) if (votes[k] > votes[kind]) kind = k;
            if (kind == 5) beach = true;
            else other = true;
            int dir = 0;
            for (int id : ids)
              if (Core.u(s.water[id]) == kind && s.flow[id] != 0) {
                dir = Core.u(s.flow[id]);
                break;
              }
            if (dir == 0) {
              boolean n = Core.waterMask(s, x, y - 1, l) != 0,
                  e = Core.waterMask(s, x + 1, y, l) != 0,
                  so = Core.waterMask(s, x, y + 1, l) != 0,
                  west = Core.waterMask(s, x - 1, y, l) != 0;
              if (n && e && !so && !west) dir = 5;
              else if (n && west && !so && !e) dir = 6;
              else if (so && e && !n && !west) dir = 7;
              else if (so && west && !n && !e) dir = 8;
              else dir = ((e ? 1 : 0) + (west ? 1 : 0)) > ((n ? 1 : 0) + (so ? 1 : 0)) ? 2 : 1;
            }
            int j = f + (y * wnx + x) * 4;
            field[j] = (byte) mask;
            field[j + 1] = (byte) kind;
            field[j + 2] = (byte) dir;
            field[j + 3] = (byte) 255;
          }
        float[] d = dry, band = d;
        if (beach) {
          shoreBuilds++;
          byte[] coverage = new byte[n], beachCoverage = new byte[n];
          for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++) {
              int wx = x * 2,
                  wy = y * 2,
                  cx = Math.min(wnx - 1, wx / 16),
                  cy = Math.min(wny - 1, wy / 16),
                  i = f + (cy * wnx + cx) * 4,
                  m = Core.u(field[i]);
              if (m == 0) continue;
              int u = Math.min(95, Math.round((wx - cx * 16) / 16f * 95)),
                  v = Math.min(95, Math.round((wy - cy * 16) / 16f * 95)),
                  red = (atlas[(384 + (m / 8) * 96 + v) * 768 + (m % 8) * 96 + u] >> 16) & 255;
              coverage[y * w + x] = (byte) red;
              if (field[i + 1] == 5) beachCoverage[y * w + x] = (byte) red;
            }
          d = distance(coverage, w, h);
          band = other ? distance(beachCoverage, w, h) : d;
          float[] soft = soften(d, w, h);
          byte[] p = profiles(d, w, h);
          System.arraycopy(p, 0, profile, b, n * 4);
          for (int i = 0; i < n; i++) {
            int j = b + i * 4;
            shore[j] = (byte) Math.round(128 + d[i] * 4);
            shore[j + 1] = (byte) (band[i] > -14 ? 255 : 0);
            shore[j + 2] = (byte) Math.round(128 + soft[i] * 4);
            shore[j + 3] = (byte) 255;
          }
        } else
          for (int i = 0; i < n; i++) {
            int j = b + i * 4;
            shore[j] = shore[j + 1] = shore[j + 2] = 0;
            shore[j + 3] = (byte) 255;
          }
        c.distance = d;
        c.band = band;
        c.beach = beach;
        c.occupied = beach || other;
        c.ready = true;
      }
      if (change || heightChanged) {
        c.count = 0;
        for (int y = 0; c.occupied && y < wny; y++)
          for (int x = 0; x < wnx; x++) {
            int i = f + (y * wnx + x) * 4;
            boolean swash = false;
            if (c.beach && field[i] == 0)
              for (int yy = y * 8; yy <= y * 8 + 8 && !swash; yy++)
                for (int xx = x * 8; xx <= x * 8 + 8; xx++)
                  if (c.distance[yy * w + xx] > -14 && c.band[yy * w + xx] > -14) {
                    swash = true;
                    break;
                  }
            if (field[i] == 0 && !swash) continue;
            boolean visible = false;
            for (int yy = 0; yy <= 4 && !visible; yy++)
              for (int xx = 0; xx <= 4; xx++)
                if (Core.u(s.height[s.at(x * 4 + xx, y * 4 + yy)]) == l) {
                  visible = true;
                  break;
                }
            if (!visible) continue;
            for (int[] p : QUAD) {
              c.vertices[c.count++] = (x + p[0]) * 16;
              c.vertices[c.count++] = (y + p[1]) * 16;
              c.vertices[c.count++] = l * 36 + .15f;
            }
          }
      }
      starts[l] = offset / 3;
      counts[l] = c.count / 3;
      System.arraycopy(c.vertices, 0, vertices, offset, c.count);
      offset += c.count;
    }
    vertexCount = offset / 3;
  }

  static final class EDT {
    double[] line, result, z;
    int[] v, ids, chosen;

    EDT(int size) {
      line = new double[size];
      result = new double[size];
      z = new double[size + 1];
      v = new int[size];
      ids = new int[size];
      chosen = new int[size];
    }

    void run(int len) {
      int k = 0;
      v[0] = 0;
      z[0] = Double.NEGATIVE_INFINITY;
      z[1] = Double.POSITIVE_INFINITY;
      for (int q = 1; q < len; q++) {
        double a;
        do {
          a = ((line[q] + q * q) - (line[v[k]] + v[k] * v[k])) / (2 * (q - v[k]));
          if (a <= z[k]) k--;
          else break;
        } while (k >= 0);
        k++;
        v[k] = q;
        z[k] = a;
        z[k + 1] = Double.POSITIVE_INFINITY;
      }
      k = 0;
      for (int q = 0; q < len; q++) {
        while (z[k + 1] < q) k++;
        result[q] = (q - v[k]) * (q - v[k]) + line[v[k]];
        chosen[q] = ids[v[k]];
      }
    }
  }

  static float[] edt(byte[] wet, int target, int w, int h) {
    float[] out = new float[w * h];
    EDT e = new EDT(Math.max(w, h));
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) e.line[x] = wet[y * w + x] == target ? 0 : 1e7;
      e.run(w);
      for (int x = 0; x < w; x++) out[y * w + x] = (float) e.result[x];
    }
    for (int x = 0; x < w; x++) {
      for (int y = 0; y < h; y++) e.line[y] = out[y * w + x];
      e.run(h);
      for (int y = 0; y < h; y++) out[y * w + x] = (float) e.result[y];
    }
    return out;
  }

  public static float[] distance(byte[] coverage, int w, int h) {
    byte[] wet = new byte[w * h];
    int total = 0;
    for (int i = 0; i < wet.length; i++) {
      wet[i] = (byte) (Core.u(coverage[i]) >= 128 ? 1 : 0);
      total += wet[i];
    }
    float[] d = new float[wet.length];
    if (total == 0 || total == wet.length) {
      Arrays.fill(d, total == 0 ? -32 : 31.75f);
      return d;
    }
    float[] land = edt(wet, 0, w, h), water = edt(wet, 1, w, h);
    for (int i = 0; i < wet.length; i++)
      d[i] =
          Core.clamp(
              (float)
                  ((wet[i] != 0 ? 1 : -1) * (Math.sqrt(wet[i] != 0 ? land[i] : water[i]) - .5) * 2),
              -32,
              31.75f);
    return d;
  }

  public static float[] soften(float[] d, int w, int h) {
    float[] pass = new float[d.length], out = d.clone();
    int[] weights = {1, 4, 6, 4, 1};
    for (int n = 0; n < 2; n++) {
      for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
          float v = 0;
          for (int k = -2; k <= 2; k++)
            v += out[y * w + Math.max(0, Math.min(w - 1, x + k))] * weights[k + 2];
          pass[y * w + x] = v / 16;
        }
      for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
          float v = 0;
          for (int k = -2; k <= 2; k++)
            v += pass[Math.max(0, Math.min(h - 1, y + k)) * w + x] * weights[k + 2];
          out[y * w + x] = v / 16;
        }
    }
    return out;
  }

  static final int[][][] PAIRS = {
    {},
    {{0, 3}},
    {{0, 1}},
    {{1, 3}},
    {{1, 2}},
    {{0, 3}, {1, 2}},
    {{0, 2}},
    {{2, 3}},
    {{2, 3}},
    {{0, 2}},
    {{0, 1}, {2, 3}},
    {{1, 2}},
    {{1, 3}},
    {{0, 1}},
    {{0, 3}},
    {}
  };

  static final class Node {
    float x, y;
    double arc;
    boolean seen;
    List<Node> links = new ArrayList<>(2);

    Node(float x, float y) {
      this.x = x;
      this.y = y;
    }
  }

  static Node node(Map<Integer, Node> nodes, float[] d, int w, int x, int y, int edge) {
    int ax = x, ay = y, bx = x, by = y;
    if (edge == 0) bx++;
    else if (edge == 1) {
      ax++;
      bx++;
      by++;
    } else if (edge == 2) {
      ay++;
      by++;
      bx++;
    } else by++;
    int key = (ay * w + ax) * 2 + (ay == by ? 0 : 1);
    Node n = nodes.get(key);
    if (n == null) {
      float a = d[ay * w + ax], b = d[by * w + bx], t = a / (a - b);
      n = new Node((ax + (bx - ax) * t) * 2, (ay + (by - ay) * t) * 2);
      nodes.put(key, n);
    }
    return n;
  }

  static float sample(float[] d, int w, int h, float x, float y) {
    return d[
        Math.max(0, Math.min(h - 1, Math.round(y / 2))) * w
            + Math.max(0, Math.min(w - 1, Math.round(x / 2)))];
  }

  static double angle(double u, double f, double length, boolean closed) {
    return closed
        ? u / length * Math.PI * 2 * Math.max(1, Math.round(length * 6 * f / (Math.PI * 2)))
        : u * 6 * f;
  }

  static void trace(Node start, float[] d, int w, int h, float[] seeds, byte[] occupied) {
    List<Node> nodes = new ArrayList<>();
    Node p = start, previous = null;
    double length = 0;
    while (p != null && !p.seen) {
      p.seen = true;
      p.arc = length;
      nodes.add(p);
      Node next = null;
      for (Node q : p.links)
        if (q != previous) {
          next = q;
          break;
        }
      if (next == null) break;
      length += Math.hypot(p.x - next.x, p.y - next.y);
      previous = p;
      p = next;
    }
    boolean closed = p == start;
    if (!closed && nodes.size() > 1) length = nodes.get(nodes.size() - 1).arc;
    if (length < .01) return;
    double offset = Math.sin(start.x * .013 + start.y * .019) * 1.7;
    for (Node q : nodes) {
      double u = q.arc,
          lobe =
              .5
                  + .5
                      * Math.sin(
                          angle(u, .023, length, closed)
                              + .9 * Math.sin(angle(u, .0061, length, closed) + offset));
      double reach =
          (28
                  + 30 * Math.pow(lobe, 1.3)
                  + 7 * Math.sin(angle(u, .0071, length, closed) + .45)
                  + 3 * Math.cos(angle(u, .0163, length, closed) - .82))
              / 6;
      double delay =
          .08 * Math.sin(angle(u, .0049, length, closed) + .2 + offset)
              + .05 * Math.cos(angle(u, .0137, length, closed) - .7)
              + (closed
                  ? .06 * Math.sin(angle(u, .002, length, closed) + offset)
                  : .10 * u / Math.max(1000. / 6, length));
      double
          foam =
              (5
                      + 7
                          * (.5
                              + .5
                                  * Math.sin(
                                      angle(u, .011, length, closed)
                                          + 1.3 * Math.sin(angle(u, .0037, length, closed) + .4))))
                  / 6,
          grain =
              .5
                  + .5
                      * Math.sin(
                          angle(u, .031, length, closed)
                              + 1.7 * Math.sin(angle(u, .0071, length, closed) + offset));
      float gx = sample(d, w, h, q.x + 2, q.y) - sample(d, w, h, q.x - 2, q.y),
          gy = sample(d, w, h, q.x, q.y + 2) - sample(d, w, h, q.x, q.y - 2);
      double norm = Math.hypot(gx, gy);
      if (norm > .01) {
        double nx = gx / norm, ny = gy / norm;
        for (int v = 2; v < 32; v += 2) {
          double x = q.x - nx * v, y = q.y - ny * v;
          if (x < 0 || y < 0 || x > (w - 1) * 2 || y > (h - 1) * 2) break;
          if (sample(d, w, h, (float) x, (float) y) > 0) {
            reach = Math.min(reach, Math.max(.5, (v - 2) * .32));
            break;
          }
        }
      }
      int i = Math.round(q.y / 2) * w + Math.round(q.x / 2);
      occupied[i] = 1;
      seeds[i * 4] = (float) Math.max(.5, Math.min(12, reach));
      seeds[i * 4 + 1] = (float) delay;
      seeds[i * 4 + 2] = (float) foam;
      seeds[i * 4 + 3] = (float) grain;
    }
  }

  public static byte[] profiles(float[] d, int w, int h) {
    Map<Integer, Node> nodes = new LinkedHashMap<>();
    for (int y = 0; y < h - 1; y++)
      for (int x = 0; x < w - 1; x++) {
        int i = y * w + x,
            m =
                (d[i] > 0 ? 1 : 0)
                    | (d[i + 1] > 0 ? 2 : 0)
                    | (d[i + w + 1] > 0 ? 4 : 0)
                    | (d[i + w] > 0 ? 8 : 0);
        for (int[] pair : PAIRS[m]) {
          Node a = node(nodes, d, w, x, y, pair[0]), b = node(nodes, d, w, x, y, pair[1]);
          a.links.add(b);
          b.links.add(a);
        }
      }
    int n = w * h;
    byte[] pixels = new byte[n * 4], occupied = new byte[n];
    if (nodes.isEmpty()) return pixels;
    float[] seeds = new float[n * 4];
    for (Node p : nodes.values())
      if (!p.seen && p.links.size() == 1) trace(p, d, w, h, seeds, occupied);
    for (Node p : nodes.values()) if (!p.seen) trace(p, d, w, h, seeds, occupied);
    float[] cost = new float[n];
    int[] owner = new int[n];
    EDT e = new EDT(Math.max(w, h));
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        int i = y * w + x;
        e.line[x] = occupied[i] != 0 ? 0 : 1e7;
        e.ids[x] = i;
      }
      e.run(w);
      for (int x = 0; x < w; x++) {
        cost[y * w + x] = (float) e.result[x];
        owner[y * w + x] = e.chosen[x];
      }
    }
    for (int x = 0; x < w; x++) {
      for (int y = 0; y < h; y++) {
        e.line[y] = cost[y * w + x];
        e.ids[y] = owner[y * w + x];
      }
      e.run(h);
      for (int y = 0; y < h; y++) owner[y * w + x] = e.chosen[y];
    }
    for (int i = 0; i < n; i++) {
      int o = owner[i] * 4, j = i * 4;
      pixels[j] = (byte) Math.round(seeds[o] / 12 * 255);
      pixels[j + 1] = (byte) Math.round(Core.clamp((seeds[o + 1] + .25f) * 510, 0, 255));
      pixels[j + 2] = (byte) Math.round(seeds[o + 2] / 3 * 255);
      pixels[j + 3] = (byte) Math.round(seeds[o + 3] * 255);
    }
    return pixels;
  }
}
