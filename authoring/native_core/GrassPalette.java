package com.atlas.cliffeditor;

/** Stable saved palette IDs; display order runs from light to dark, then dry. */
public final class GrassPalette {
  public static final int[] ORDER = {4, 5, 6, 1, 7, 8, 2, 9, 3};
  public static final String[] NAMES = {
    "Cỏ xanh gốc",
    "Cỏ đậm",
    "Cỏ khô",
    "Cỏ chanh sáng",
    "Cỏ xanh sáng",
    "Cỏ xanh non",
    "Cỏ xanh rêu",
    "Cỏ xanh rừng",
    "Cỏ xanh tối"
  };

  public static int surface(int palette) {
    return palette <= 3 ? palette : palette + 22;
  }

  public static int topChoice(int index) {
    return index < 9 ? surface(ORDER[index]) : index == 9 ? 4 : index == 10 ? 5 : index - 5;
  }

  public static String name(int palette) {
    return NAMES[palette - 1];
  }

  // Same affine RGB transforms as terrain.frag, including the original two variants.
  public static float[] matrix(int palette) {
    if (palette == 2)
      return new float[] {
        .380146f, .031698f, .006156f, 0, 0, .034086f, .556918f, .012996f, 0, 0, .015249f, .029937f,
        .467814f, 0, 0, 0, 0, 0, 1, 0
      };
    if (palette == 3)
      return new float[] {
        .14651f, .28763f, .05586f, 0, 98.175f, .110929f, .217777f, .042294f, 0, 74.3325f, .050232f,
        .098616f, .019152f, 0, 33.66f, 0, 0, 0, 1, 0
      };
    float[] scale = {1, 1, 1}, offset = {0, 0, 0};
    switch (palette) {
      case 4:
        scale = new float[] {.85f, .85f, .85f};
        offset = new float[] {70, 65, 35};
        break;
      case 5:
        scale = new float[] {.96f, .96f, .96f};
        offset = new float[] {35, 40, 15};
        break;
      case 6:
        scale = new float[] {1, 1.05f, 1};
        offset = new float[] {8, 18, 5};
        break;
      case 7:
        scale = new float[] {.82f, .82f, .82f};
        offset = new float[] {5, 5, 3};
        break;
      case 8:
        scale = new float[] {.62f, .70f, .62f};
        offset = new float[] {0, 0, 4};
        break;
      case 9:
        scale = new float[] {.32f, .43f, .40f};
        offset = new float[] {2, 4, 5};
        break;
    }
    return new float[] {
      scale[0], 0, 0, 0, offset[0], 0, scale[1], 0, 0, offset[1], 0, 0, scale[2], 0, offset[2], 0,
      0, 0, 1, 0
    };
  }

  private GrassPalette() {}
}
