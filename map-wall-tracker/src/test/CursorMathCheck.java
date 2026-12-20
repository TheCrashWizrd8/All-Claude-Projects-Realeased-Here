import dev.walltracker.CursorMath;
public class CursorMathCheck {
  static int fails = 0;
  static void eq(String what, long got, long want) { if (got != want) { fails++; System.out.println("FAIL " + what + ": got " + got + " want " + want); } }
  public static void main(String[] a) {
    // Map #29: centre X 1856, Z 576, scale 1:2 (2 blocks per pixel, 256 blocks across)
    eq("centre", CursorMath.toCursorCoord(1856.0, 1856, 2), 0);
    eq("east edge inside", CursorMath.toCursorCoord(1856 + 127.9, 1856, 2), 127);
    eq("east edge outside", CursorMath.toCursorCoord(1856 + 128.0, 1856, 2), Integer.MIN_VALUE);
    eq("west edge inside", CursorMath.toCursorCoord(1856 - 128.0, 1856, 2), -128);
    eq("west edge outside", CursorMath.toCursorCoord(1856 - 128.1, 1856, 2), Integer.MIN_VALUE);
    eq("quarter", CursorMath.toCursorCoord(1856 + 64, 1856, 2), 64);
    // Neighbouring tile (centre 1856+256) picks up exactly where this one stops
    eq("neighbour start", CursorMath.toCursorCoord(1856 + 128.0, 1856 + 256, 2), -128);
    // Every block position belongs to exactly one tile
    for (double x = 1856 - 400; x < 1856 + 400; x += 0.25) {
      int hits = 0;
      for (int c = 1856 - 512; c <= 1856 + 512; c += 256) if (CursorMath.toCursorCoord(x, c, 2) != Integer.MIN_VALUE) hits++;
      if (hits != 1) { fails++; System.out.println("FAIL coverage at " + x + " hits=" + hits); break; }
    }
    // Directions: yaw 0 = south, 90 = west, 180 = north, -90/270 = east (same as vanilla frame markers)
    eq("south", CursorMath.toDirection(0f), 0);
    eq("west", CursorMath.toDirection(90f), 4);
    eq("north", CursorMath.toDirection(180f), 8);
    eq("north neg", CursorMath.toDirection(-180f), 8);
    eq("east", CursorMath.toDirection(-90f), 12);
    eq("east 270", CursorMath.toDirection(270f), 12);
    eq("near south from neg", CursorMath.toDirection(-5f), 0);
    eq("wraps", CursorMath.toDirection(355f), 0);
    eq("big yaw", CursorMath.toDirection(720f + 90f), 4);
    for (float y = -1000; y < 1000; y += 0.7f) { int d = CursorMath.toDirection(y); if (d < 0 || d > 15) { fails++; System.out.println("FAIL range " + y); break; } }
    System.out.println(fails == 0 ? "ALL PASS" : fails + " failures");
    if (fails != 0) System.exit(1);
  }
}
