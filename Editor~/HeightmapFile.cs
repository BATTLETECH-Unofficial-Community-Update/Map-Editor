// UCU Map Kit: reads a heightmap image for Import Heightmap and New Map from Template. Plain C#, no Unity call, so it can be
// tried outside the Editor.
// - PNG: greyscale, greyscale with alpha, RGB or RGBA, 8 or 16 bits a channel, not interlaced. The first channel is the height
//   (a greyscale export writes the same value in R, G and B). Decoded here, with the framework's Deflate, because Unity's
//   Texture2D.LoadImage turns a 16-bit PNG into 8 bits on some formats, and 8 bits are 256 steps: a staircase.
// - RAW (.raw, .r16): 16-bit samples, square, no header, little-endian ("Windows" in Unity's terrain export and in World
//   Machine and Gaea) unless the author says big-endian ("Mac").
// Values are 0..1: 0 is the lowest the file can say, 1 the highest. Row 0 is the top row of the image (north, when the image
// is seen as a map from above).
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;

namespace UCU.MapKit
{
    public class HeightmapFile
    {
        public int width, height, bits;
        public float[,] values;   // [row, column], 0..1, row 0 at the top of the image
        public string format;

        float min = -1f, max = -1f;
        public float Min { get { if (min < 0f) Range(); return min; } }
        public float Max { get { if (max < 0f) Range(); return max; } }
        void Range() { min = 1f; max = 0f; foreach (var v in values) { min = Math.Min(min, v); max = Math.Max(max, v); } }

        public static HeightmapFile Read(string path, bool bigEndian = false)
        {
            if (!File.Exists(path)) throw new FileNotFoundException($"No heightmap at {path}.");
            var bytes = File.ReadAllBytes(path);
            var ext = Path.GetExtension(path).ToLowerInvariant();
            if (ext == ".png") return Png(bytes);
            if (ext == ".raw" || ext == ".r16") return Raw(bytes, bigEndian);
            throw new ArgumentException($"{Path.GetFileName(path)}: a heightmap is a .png (16-bit greyscale is best) or a 16-bit .raw/.r16 file.");
        }

        public static HeightmapFile Raw(byte[] bytes, bool bigEndian)
        {
            int n = bytes.Length / 2, side = (int)Math.Round(Math.Sqrt(n));
            if (bytes.Length % 2 != 0 || side * side != n || side < 2)
                throw new ArgumentException($"A RAW heightmap here is square and 16-bit: {bytes.Length} bytes is not 2 x a square number of samples. Export it as 16-bit, with no header.");
            var r = new HeightmapFile { width = side, height = side, bits = 16, values = new float[side, side], format = $"RAW 16-bit {(bigEndian ? "big" : "little")}-endian" };
            for (int y = 0, i = 0; y < side; y++)
                for (int x = 0; x < side; x++, i += 2)
                    r.values[y, x] = (bigEndian ? (bytes[i] << 8) | bytes[i + 1] : bytes[i] | (bytes[i + 1] << 8)) / 65535f;
            return r;
        }

        static readonly byte[] Signature = { 137, 80, 78, 71, 13, 10, 26, 10 };

        public static HeightmapFile Png(byte[] b)
        {
            for (int i = 0; i < 8; i++)
                if (b.Length < 8 || b[i] != Signature[i]) throw new ArgumentException("Not a PNG file.");
            int width = 0, height = 0, depth = 0, colour = -1, interlace = 0;
            var data = new MemoryStream();
            for (int p = 8; p + 8 <= b.Length;)
            {
                int length = (b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3];
                var type = System.Text.Encoding.ASCII.GetString(b, p + 4, 4);
                int at = p + 8;
                if (length < 0 || at + length > b.Length) throw new ArgumentException("The PNG is cut short.");
                if (type == "IHDR")
                {
                    width = (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];
                    height = (b[at + 4] << 24) | (b[at + 5] << 16) | (b[at + 6] << 8) | b[at + 7];
                    depth = b[at + 8]; colour = b[at + 9]; interlace = b[at + 12];
                }
                else if (type == "IDAT") data.Write(b, at, length);
                else if (type == "IEND") break;
                p = at + length + 4;   // the chunk's CRC is not checked: Deflate stops on damaged data
            }
            int channels = colour == 0 ? 1 : colour == 2 ? 3 : colour == 4 ? 2 : colour == 6 ? 4 : 0;
            if (channels == 0) throw new ArgumentException($"PNG colour type {colour} (a palette image) has no heights: save it as greyscale.");
            if (depth != 8 && depth != 16) throw new ArgumentException($"A {depth}-bit PNG is not read here: save it as 16-bit (or 8-bit) greyscale.");
            if (interlace != 0) throw new ArgumentException("An interlaced PNG is not read here: save it without interlacing.");
            if (width < 2 || height < 2) throw new ArgumentException($"The PNG is {width} x {height}: too small for a heightmap.");

            int bpp = channels * depth / 8, stride = width * bpp;
            var raw = new byte[(stride + 1) * height];
            data.Position = 2;   // the zlib header; the Adler checksum at the end is not read
            using (var z = new DeflateStream(data, CompressionMode.Decompress))
            {
                int got = 0, n;
                while (got < raw.Length && (n = z.Read(raw, got, raw.Length - got)) > 0) got += n;
                if (got < raw.Length) throw new ArgumentException("The PNG's image data is cut short.");
            }
            var r = new HeightmapFile { width = width, height = height, bits = depth, values = new float[height, width],
                format = $"PNG {depth}-bit {(channels == 1 ? "greyscale" : channels == 2 ? "greyscale+alpha" : channels == 3 ? "RGB" : "RGBA")}" };
            var line = new byte[stride];
            var prev = new byte[stride];
            for (int y = 0; y < height; y++)
            {
                int filter = raw[y * (stride + 1)];
                Buffer.BlockCopy(raw, y * (stride + 1) + 1, line, 0, stride);
                for (int i = 0; i < stride; i++)
                {
                    int a = i >= bpp ? line[i - bpp] : 0, up = prev[i], c = i >= bpp ? prev[i - bpp] : 0;
                    switch (filter)
                    {
                        case 0: break;
                        case 1: line[i] = (byte)(line[i] + a); break;
                        case 2: line[i] = (byte)(line[i] + up); break;
                        case 3: line[i] = (byte)(line[i] + ((a + up) >> 1)); break;
                        case 4: line[i] = (byte)(line[i] + Paeth(a, up, c)); break;
                        default: throw new ArgumentException($"The PNG has an unknown row filter ({filter}).");
                    }
                }
                for (int x = 0; x < width; x++)
                {
                    int o = x * bpp;
                    r.values[y, x] = depth == 16 ? ((line[o] << 8) | line[o + 1]) / 65535f : line[o] / 255f;
                }
                var t = prev; prev = line; line = t;
            }
            return r;
        }

        static int Paeth(int a, int b, int c)
        {
            int p = a + b - c, pa = Math.Abs(p - a), pb = Math.Abs(p - b), pc = Math.Abs(p - c);
            return pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
        }

        /// <summary>The values resampled (bilinear) to a terrain's square grid: [z, x] with z 0 at the south edge, as
        /// TerrainData.SetHeights takes them. topIsNorth: the image's top row is the terrain's north (+z) edge.</summary>
        public float[,] Resample(int resolution, bool topIsNorth = true)
        {
            var o = new float[resolution, resolution];
            for (int z = 0; z < resolution; z++)
            {
                double fy = (double)z / (resolution - 1) * (height - 1);
                if (topIsNorth) fy = (height - 1) - fy;
                int y0 = (int)Math.Floor(fy), y1 = Math.Min(y0 + 1, height - 1);
                float ty = (float)(fy - y0);
                for (int x = 0; x < resolution; x++)
                {
                    double fx = (double)x / (resolution - 1) * (width - 1);
                    int x0 = (int)Math.Floor(fx), x1 = Math.Min(x0 + 1, width - 1);
                    float tx = (float)(fx - x0);
                    float top = values[y0, x0] + (values[y0, x1] - values[y0, x0]) * tx;
                    float bottom = values[y1, x0] + (values[y1, x1] - values[y1, x0]) * tx;
                    o[z, x] = top + (bottom - top) * ty;
                }
            }
            return o;
        }
    }
}
