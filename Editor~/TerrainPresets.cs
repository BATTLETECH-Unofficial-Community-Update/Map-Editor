// UCU Map Kit: seeded ground shapes for New Map from Template. Plain C#, no Unity call: the same seed gives the same ground on
// every machine and Unity version (Unity's Mathf.PerlinNoise has no seed). Nothing here comes from a game map.
// Each preset gives metres above or below the template's ground (190 m, TemplateGenerator.GroundHeight), sized for a
// Skirmish map: the slopes stay walkable over most of the map and the middle, where the lances meet, is the gentlest.
//   Hills   rolling hills, 25 to 30 m from the lowest trough to the highest top
//   Valley  a winding river valley across the map, 25 m deep, with low hills on both banks
//   Ridges  sharp ridges up to about 48 m between flat lowlands: cover and lines of sight (about 5% of the ground is
//           steeper than 30 degrees, on the ridges)
//   Basin   a wide bowl about 25 m deep with a rim up to about 20 m, low hills inside
using System;

namespace UCU.MapKit
{
    public enum TerrainPreset { Hills, Valley, Ridges, Basin }

    public static class TerrainPresets
    {
        public static readonly string[] Descriptions =
        {
            "Rolling hills, 25 to 30 m from the lowest trough to the highest top.",
            "A winding river valley across the map, about 25 m deep, with low hills on both banks.",
            "Sharp ridges up to about 48 m between flat lowlands.",
            "A wide bowl about 25 m deep with a rim up to about 20 m and low hills inside.",
        };

        /// <summary>Heights in metres relative to the template's ground, [z, x] with z 0 at the south edge, for a square
        /// terrain of sizeMetres with resolution samples a side.</summary>
        public static float[,] Heights(TerrainPreset preset, int seed, int resolution, float sizeMetres)
        {
            var noise = new Noise(seed);
            var h = new float[resolution, resolution];
            var rng = new Random(seed ^ 0x5bd1e995);
            double angle = rng.NextDouble() * Math.PI, phase = rng.NextDouble() * Math.PI * 2;
            for (int z = 0; z < resolution; z++)
                for (int x = 0; x < resolution; x++)
                {
                    // world metres, and 0..1 across the map
                    double wx = (double)x / (resolution - 1) * sizeMetres, wz = (double)z / (resolution - 1) * sizeMetres;
                    double u = wx / sizeMetres - 0.5, v = wz / sizeMetres - 0.5;
                    double centre = Math.Sqrt(u * u + v * v);           // 0 in the middle, about 0.7 in a corner
                    double calm = 0.55 + 0.45 * Smooth(0.12, 0.42, centre); // gentler in the middle
                    double m;
                    switch (preset)
                    {
                        case TerrainPreset.Hills:
                            m = 21.0 * Fbm(noise, wx / 420.0, wz / 420.0, 4) * calm;
                            break;
                        case TerrainPreset.Valley:
                        {
                            // the river's line: across the map at a seeded angle, winding with a seeded sine and noise
                            double ca = Math.Cos(angle), sa = Math.Sin(angle);
                            double along = u * ca + v * sa, across = -u * sa + v * ca;
                            double wind = 0.09 * Math.Sin(along * Math.PI * 2.2 + phase) + 0.05 * noise.At(along * 3.0, 7.3);
                            double d = Math.Abs(across - wind) * sizeMetres;   // metres from the river's line
                            double valley = -25.0 * (1.0 - Smooth(60.0, 320.0, d));
                            m = valley + 8.0 * Fbm(noise, wx / 380.0, wz / 380.0, 3) * Smooth(80.0, 260.0, d);
                            break;
                        }
                        case TerrainPreset.Ridges:
                        {
                            double r = Ridged(noise, wx / 650.0, wz / 650.0, 3);   // 0..1, 1 on a ridge line
                            m = 45.0 * Math.Pow(Smooth(0.55, 0.95, r), 1.6) * calm + 3.0 * noise.At(wx / 150.0, wz / 150.0);
                            break;
                        }
                        default: // Basin
                        {
                            double bowl = -25.0 * (1.0 - Smooth(0.18, 0.36, centre));
                            double rim = 18.0 * Math.Exp(-Math.Pow((centre - 0.38) / 0.06, 2));
                            m = bowl + rim * (0.7 + 0.3 * noise.At(wx / 300.0, wz / 300.0)) + 5.0 * Fbm(noise, wx / 350.0, wz / 350.0, 3);
                            break;
                        }
                    }
                    h[z, x] = (float)m;
                }
            return h;
        }

        static double Smooth(double a, double b, double t) { t = Math.Max(0, Math.Min(1, (t - a) / (b - a))); return t * t * (3 - 2 * t); }

        // fractal noise, about -1..1
        static double Fbm(Noise n, double x, double z, int octaves)
        {
            double sum = 0, amp = 1, norm = 0, f = 1;
            for (int i = 0; i < octaves; i++) { sum += amp * n.At(x * f + i * 17.1, z * f - i * 9.7); norm += amp; amp *= 0.5; f *= 2; }
            return sum / norm;
        }

        // ridged noise, 0..1, 1 along the ridge lines
        static double Ridged(Noise n, double x, double z, int octaves)
        {
            double sum = 0, amp = 1, norm = 0, f = 1;
            for (int i = 0; i < octaves; i++) { sum += amp * (1 - Math.Abs(n.At(x * f + i * 31.7, z * f + i * 11.3))); norm += amp; amp *= 0.45; f *= 2.1; }
            return sum / norm;
        }

        /// <summary>Seeded 2D gradient noise, about -1..1 (Perlin's improved noise in two dimensions).</summary>
        public class Noise
        {
            readonly int[] p = new int[512];

            public Noise(int seed)
            {
                var r = new Random(seed);
                var a = new int[256];
                for (int i = 0; i < 256; i++) a[i] = i;
                for (int i = 255; i > 0; i--) { int j = r.Next(i + 1); var t = a[i]; a[i] = a[j]; a[j] = t; }
                for (int i = 0; i < 512; i++) p[i] = a[i & 255];
            }

            public double At(double x, double z)
            {
                int xi = (int)Math.Floor(x), zi = (int)Math.Floor(z);
                double xf = x - xi, zf = z - zi;
                xi &= 255; zi &= 255;
                double fu = Fade(xf), fv = Fade(zf);
                int aa = p[p[xi] + zi], ab = p[p[xi] + zi + 1], ba = p[p[xi + 1] + zi], bb = p[p[xi + 1] + zi + 1];
                double x1 = Lerp(Grad(aa, xf, zf), Grad(ba, xf - 1, zf), fu);
                double x2 = Lerp(Grad(ab, xf, zf - 1), Grad(bb, xf - 1, zf - 1), fu);
                return Lerp(x1, x2, fv) * 1.41;
            }

            static double Fade(double t) => t * t * t * (t * (t * 6 - 15) + 10);
            static double Lerp(double a, double b, double t) => a + (b - a) * t;
            static double Grad(int h, double x, double z)
            {
                switch (h & 7)
                {
                    case 0: return x + z; case 1: return -x + z; case 2: return x - z; case 3: return -x - z;
                    case 4: return x; case 5: return -x; case 6: return z; default: return -z;
                }
            }
        }
    }
}
