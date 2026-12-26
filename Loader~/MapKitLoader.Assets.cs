// UCU Map Kit: Unity 7 (serialized version >= 22, verified sver=29 on 7000.0.0b2) read-only index and binary reader
// for BattleTech_Data/globalgamemanagers.assets, sharedassets*.assets, resources.assets, level*, and their .resS streams.
// Scans only serialized file headers (skipping object payloads) once per UCU install, caches the compact index beside
// MapKitLoader keyed by globalgamemanagers SHA-256, and serves raw GPU-ready texture payloads (Texture2D, Texture2DArray,
// Cubemap) and raw Mesh object bytes on demand. No UCU core build changes or static offset tables required.
using System;
using System.Buffers.Binary;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;

namespace MapKitLoader
{
    public sealed class UnityAssetsIndex
    {
        public const int ClassTexture2D = 28;
        public const int ClassMesh = 43;
        public const int ClassCubemap = 89;
        public const int ClassTexture2DArray = 187;

        const uint CacheMagic = 0x3258414Bu; // "KAX2"
        const int CacheVersion = 2;
        const int MaxCacheEntries = 1_000_000;
        const int MaxNameBytes = 4096;

        public readonly struct AssetLocation
        {
            public readonly int FileIndex;
            public readonly long DataOffset;
            public readonly uint ByteSize;

            public AssetLocation(int fileIndex, long dataOffset, uint byteSize)
            {
                FileIndex = fileIndex;
                DataOffset = dataOffset;
                ByteSize = byteSize;
            }
        }

        public sealed class ParsedTexture2D
        {
            public string Name;
            public int Width;
            public int Height;
            public int TextureFormat;
            public int MipCount;
            public int ColorSpace; // 0 = Linear, 1 = sRGB
            public int FilterMode;
            public int Aniso;
            public float MipBias;
            public int WrapU;
            public int WrapV;
            public int WrapW;
            public byte[] RawData;
        }

        public sealed class ParsedTexture2DArray
        {
            public string Name;
            public int Width;
            public int Height;
            public int Depth;
            public int GraphicsFormat;
            public int MipCount;
            public int ColorSpace;
            public int FilterMode;
            public int Aniso;
            public float MipBias;
            public int WrapU;
            public int WrapV;
            public int WrapW;
            public byte[] RawData;
        }

        readonly string dataDir;
        readonly List<string> files = new List<string>();
        readonly Dictionary<string, List<AssetLocation>> textures2D = new Dictionary<string, List<AssetLocation>>(StringComparer.Ordinal);
        readonly Dictionary<string, List<AssetLocation>> textureArrays = new Dictionary<string, List<AssetLocation>>(StringComparer.Ordinal);
        readonly Dictionary<string, List<AssetLocation>> cubemaps = new Dictionary<string, List<AssetLocation>>(StringComparer.Ordinal);
        readonly Dictionary<string, List<AssetLocation>> meshes = new Dictionary<string, List<AssetLocation>>(StringComparer.Ordinal);

        public string DataDir => dataDir;
        public int FileCount => files.Count;
        public int Texture2DCount => textures2D.Count;
        public int Texture2DArrayCount => textureArrays.Count;
        public int CubemapCount => cubemaps.Count;
        public int MeshNameCount => meshes.Count;

        UnityAssetsIndex(string dataDir)
        {
            this.dataDir = dataDir;
        }

        public static UnityAssetsIndex LoadOrBuild(string dataDir, string cacheDir, Action<string> log = null)
        {
            var idx = new UnityAssetsIndex(dataDir);
            string cachePath = null;
            if (!string.IsNullOrEmpty(cacheDir))
            {
                var ggm = Path.Combine(dataDir, "globalgamemanagers");
                if (File.Exists(ggm))
                {
                    using var sha = SHA256.Create();
                    using var fs = File.OpenRead(ggm);
                    var hash = BitConverter.ToString(sha.ComputeHash(fs), 0, 8).Replace("-", "").ToLowerInvariant();
                    cachePath = Path.Combine(cacheDir, $"asset-index-{hash}.bin");
                    if (File.Exists(cachePath) && idx.TryLoadCache(cachePath, log))
                    {
                        log?.Invoke($"ASSET_INDEX cache hit {Path.GetFileName(cachePath)} files={idx.files.Count} tex2d={idx.textures2D.Count} arrays={idx.textureArrays.Count} cubes={idx.cubemaps.Count} meshes={idx.meshes.Count}");
                        return idx;
                    }
                }
            }

            int scanErrors = idx.ScanDataDir(log);
            log?.Invoke($"ASSET_INDEX scanned {dataDir}: files={idx.files.Count} tex2d={idx.textures2D.Count} arrays={idx.textureArrays.Count} cubes={idx.cubemaps.Count} meshes={idx.meshes.Count} errors={scanErrors}");
            if (cachePath != null && scanErrors == 0)
            {
                try
                {
                    idx.SaveCache(cachePath);
                    PruneStaleCaches(cacheDir, Path.GetFileName(cachePath), log);
                }
                catch (Exception e) { log?.Invoke("ASSET_INDEX cache write skipped: " + e.Message); }
            }
            else if (cachePath != null && scanErrors > 0)
            {
                log?.Invoke($"ASSET_INDEX cache not saved because {scanErrors} file(s) failed to scan");
            }
            return idx;
        }

        public bool TryGetTextures2D(string name, out List<AssetLocation> locs) => textures2D.TryGetValue(name, out locs);
        public bool TryGetTexture2DArrays(string name, out List<AssetLocation> locs) => textureArrays.TryGetValue(name, out locs);
        public bool TryGetCubemaps(string name, out List<AssetLocation> locs) => cubemaps.TryGetValue(name, out locs);
        public bool TryGetMeshes(string name, out List<AssetLocation> locs) => meshes.TryGetValue(name, out locs);

        public byte[] ReadRawObjectBytes(AssetLocation loc)
        {
            if (loc.FileIndex < 0 || loc.FileIndex >= files.Count || loc.DataOffset < 0 || loc.ByteSize == 0 || loc.ByteSize > 512u * 1024u * 1024u)
                return null;
            var path = Path.Combine(dataDir, files[loc.FileIndex]);
            if (!File.Exists(path)) return null;
            using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
            if (loc.DataOffset > fs.Length || (ulong)loc.ByteSize > (ulong)(fs.Length - loc.DataOffset))
                return null;
            var buf = new byte[loc.ByteSize];
            fs.Position = loc.DataOffset;
            ReadExact(fs, buf, 0, buf.Length);
            return buf;
        }

        public byte[] ReadStreamBytes(string streamPath, ulong offset, uint size)
        {
            if (size == 0 || string.IsNullOrEmpty(streamPath)) return Array.Empty<byte>();
            if (size > 512u * 1024u * 1024u) return null;
            var resolved = ResolveStreamPath(streamPath);
            if (!File.Exists(resolved)) return null;
            using var fs = new FileStream(resolved, FileMode.Open, FileAccess.Read, FileShare.Read);
            ulong fileLen = (ulong)fs.Length;
            if (offset > fileLen || size > fileLen - offset || offset > (ulong)long.MaxValue)
                return null;
            var buf = new byte[size];
            fs.Position = (long)offset;
            ReadExact(fs, buf, 0, buf.Length);
            return buf;
        }

        public ParsedTexture2D ReadTexture2D(AssetLocation loc)
        {
            var raw = ReadRawObjectBytes(loc);
            return raw != null ? ParseTexture2D(raw) : null;
        }

        public ParsedTexture2D ReadCubemap(AssetLocation loc) => ReadTexture2D(loc);

        public ParsedTexture2DArray ReadTexture2DArray(AssetLocation loc)
        {
            var raw = ReadRawObjectBytes(loc);
            return raw != null ? ParseTexture2DArray(raw) : null;
        }

        string ResolveStreamPath(string streamPath)
        {
            var clean = streamPath.Replace('\\', '/');
            int slash = clean.LastIndexOf('/');
            var fileName = slash >= 0 ? clean.Substring(slash + 1) : clean;
            var direct = Path.Combine(dataDir, fileName);
            if (File.Exists(direct)) return direct;
            return Path.Combine(dataDir, clean.Replace('/', Path.DirectorySeparatorChar));
        }

        int ScanDataDir(Action<string> log)
        {
            if (!Directory.Exists(dataDir)) return 1;
            var candidates = new List<string>();
            if (File.Exists(Path.Combine(dataDir, "globalgamemanagers.assets")))
                candidates.Add("globalgamemanagers.assets");

            var shared = new List<string>();
            foreach (var f in Directory.GetFiles(dataDir, "sharedassets*.assets"))
                shared.Add(Path.GetFileName(f));
            shared.Sort(CompareByNumberSuffix);
            candidates.AddRange(shared);

            if (File.Exists(Path.Combine(dataDir, "resources.assets")))
                candidates.Add("resources.assets");

            var levels = new List<string>();
            foreach (var f in Directory.GetFiles(dataDir, "level*"))
            {
                var fn = Path.GetFileName(f);
                if (IsLevelSerializedFile(fn))
                    levels.Add(fn);
            }
            levels.Sort(CompareByNumberSuffix);
            candidates.AddRange(levels);

            int errors = 0;
            foreach (var fileName in candidates)
            {
                int fileIdx = files.Count;
                files.Add(fileName);
                try
                {
                    ScanSerializedFile(Path.Combine(dataDir, fileName), fileIdx);
                }
                catch (Exception e)
                {
                    errors++;
                    log?.Invoke($"ASSET_INDEX scan error in {fileName}: {e.Message}");
                }
            }
            return errors;
        }

        static bool IsLevelSerializedFile(string fileName)
        {
            if (!fileName.StartsWith("level", StringComparison.OrdinalIgnoreCase) || fileName.Length <= 5)
                return false;
            for (int i = 5; i < fileName.Length; i++)
                if (fileName[i] < '0' || fileName[i] > '9') return false;
            return true;
        }

        static int CompareByNumberSuffix(string a, string b)
        {
            int na = ExtractTrailingNumber(a);
            int nb = ExtractTrailingNumber(b);
            int c = na.CompareTo(nb);
            return c != 0 ? c : StringComparer.OrdinalIgnoreCase.Compare(a, b);
        }

        static int ExtractTrailingNumber(string fileName)
        {
            int end = fileName.EndsWith(".assets", StringComparison.OrdinalIgnoreCase)
                ? fileName.Length - 7
                : fileName.Length;
            int start = end;
            while (start > 0 && fileName[start - 1] >= '0' && fileName[start - 1] <= '9')
                start--;
            return start < end && int.TryParse(fileName.Substring(start, end - start), out int n) ? n : int.MaxValue;
        }

        void ScanSerializedFile(string path, int fileIdx)
        {
            using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
            if (fs.Length < 48) return;
            var hdr = new byte[48];
            ReadExact(fs, hdr, 0, 48);

            uint version = BinaryPrimitives.ReadUInt32BigEndian(hdr.AsSpan(8, 4));
            if (version < 22) return;
            byte endian = hdr[16];
            if (endian != 0) return; // Standalone PC/Mac/Linux are little-endian

            uint metaSize = BinaryPrimitives.ReadUInt32BigEndian(hdr.AsSpan(20, 4));
            ulong dataOffset = BinaryPrimitives.ReadUInt64BigEndian(hdr.AsSpan(32, 8));
            if (metaSize == 0 || metaSize > 64u * 1024u * 1024u || 48UL + metaSize > (ulong)fs.Length) return;

            var meta = new byte[metaSize];
            ReadExact(fs, meta, 0, (int)metaSize);

            int o = Array.IndexOf(meta, (byte)0, 0);
            if (o < 0 || o + 1 + 4 + 1 + 4 > meta.Length) return;
            o += 1 + 4; // unity version NUL + targetPlatform
            byte enableTypeTree = meta[o++];
            if (enableTypeTree != 0) return; // player sharedassets have stripped TypeTrees

            int typeCount = BinaryPrimitives.ReadInt32LittleEndian(meta.AsSpan(o, 4));
            o += 4;
            if (typeCount < 0 || typeCount > 100000) return;

            var classIds = new int[typeCount];
            for (int i = 0; i < typeCount; i++)
            {
                if (o + 7 > meta.Length) return;
                int cid = BinaryPrimitives.ReadInt32LittleEndian(meta.AsSpan(o, 4));
                short scriptTypeIndex = BinaryPrimitives.ReadInt16LittleEndian(meta.AsSpan(o + 5, 2));
                int hashBytes = (cid == 114 || scriptTypeIndex >= 0) ? 32 : 16;
                if (o + 7 + hashBytes > meta.Length) return;
                o += 7 + hashBytes;
                classIds[i] = cid;
            }

            if (o + 4 > meta.Length) return;
            int objCount = BinaryPrimitives.ReadInt32LittleEndian(meta.AsSpan(o, 4));
            o += 4;
            o = Align4(o);
            if (objCount < 0 || o < 0 || (long)o + (long)objCount * 24L > meta.Length) return;

            var nameBuf = new byte[256];
            ulong fileLen = (ulong)fs.Length;
            for (int i = 0; i < objCount; i++)
            {
                ulong byteStart = BinaryPrimitives.ReadUInt64LittleEndian(meta.AsSpan(o + 8, 8));
                uint byteSize = BinaryPrimitives.ReadUInt32LittleEndian(meta.AsSpan(o + 16, 4));
                int typeIdx = BinaryPrimitives.ReadInt32LittleEndian(meta.AsSpan(o + 20, 4));
                o += 24;

                if ((uint)typeIdx >= (uint)classIds.Length) continue;
                int cid = classIds[typeIdx];
                if (cid != ClassTexture2D && cid != ClassTexture2DArray && cid != ClassCubemap && cid != ClassMesh)
                    continue;

                if (byteSize < 8 || dataOffset > fileLen || byteStart > fileLen - dataOffset) continue;
                ulong uAbsOff = dataOffset + byteStart;
                if (uAbsOff > (ulong)long.MaxValue || (ulong)byteSize > fileLen - uAbsOff) continue;
                long absOff = (long)uAbsOff;

                fs.Position = absOff;
                ReadExact(fs, nameBuf, 0, 4);
                int nameLen = BinaryPrimitives.ReadInt32LittleEndian(nameBuf.AsSpan(0, 4));
                if (nameLen <= 0 || nameLen > MaxNameBytes || (uint)nameLen > byteSize - 4u) continue;
                if (nameLen > nameBuf.Length) nameBuf = new byte[nameLen];
                ReadExact(fs, nameBuf, 0, nameLen);
                string name = Encoding.UTF8.GetString(nameBuf, 0, nameLen);

                var loc = new AssetLocation(fileIdx, absOff, byteSize);
                if (cid == ClassTexture2D) AddLocation(textures2D, name, loc);
                else if (cid == ClassTexture2DArray) AddLocation(textureArrays, name, loc);
                else if (cid == ClassCubemap) AddLocation(cubemaps, name, loc);
                else if (cid == ClassMesh) AddLocation(meshes, name, loc);
            }
        }

        static void AddLocation(Dictionary<string, List<AssetLocation>> dict, string name, AssetLocation loc)
        {
            if (!dict.TryGetValue(name, out var list))
                dict[name] = list = new List<AssetLocation>(2);
            list.Add(loc);
        }

        ParsedTexture2D ParseTexture2D(byte[] buf)
        {
            int o = 0;
            if (!TryReadString(buf, ref o, out string name)) return null;
            if (!TrySkipAlign4(buf, ref o, 1)) return null; // m_IsAlphaChannelOptional
            if (!TryReadI32(buf, ref o, out int w) || !TryReadI32(buf, ref o, out int h)) return null;
            if (!TrySkip(buf, ref o, 8)) return null; // m_CompleteImageSize, m_MipsStripped
            if (!TryReadI32(buf, ref o, out int fmt) || !TryReadI32(buf, ref o, out int mips)) return null;
            if (!TrySkipAlign4(buf, ref o, 3)) return null; // m_IsReadable, m_IsPreProcessed, m_IgnoreMipmapLimit
            if (!TryReadString(buf, ref o, out _)) return null; // m_MipmapLimitGroupName
            if (!TrySkipAlign4(buf, ref o, 1)) return null; // m_StreamingMipmaps
            if (!TrySkip(buf, ref o, 12)) return null; // m_StreamingMipmapsPriority, m_ImageCount, m_TextureDimension
            if (!TryReadI32(buf, ref o, out int filt) || !TryReadI32(buf, ref o, out int aniso) ||
                !TryReadF32(buf, ref o, out float mipBias) ||
                !TryReadI32(buf, ref o, out int wrapU) || !TryReadI32(buf, ref o, out int wrapV) || !TryReadI32(buf, ref o, out int wrapW))
                return null;
            if (!TrySkip(buf, ref o, 4)) return null; // m_LightmapFormat
            if (!TryReadI32(buf, ref o, out int cs)) return null;
            if (!TryReadI32(buf, ref o, out int pblob) || pblob < 0 || !TrySkipAlign4(buf, ref o, pblob)) return null;
            if (!TryReadI32(buf, ref o, out int idataLen) || idataLen < 0) return null;
            int idataOff = o;
            if (!TrySkipAlign4(buf, ref o, idataLen)) return null;
            if (!TryReadU64(buf, ref o, out ulong stOff) || !TryReadU32(buf, ref o, out uint stSz) || !TryReadString(buf, ref o, out string stPath))
                return null;

            var raw = ExtractRawPayload(buf, idataOff, idataLen, stOff, stSz, stPath);
            if (raw == null || raw.Length == 0) return null;
            return new ParsedTexture2D
            {
                Name = name,
                Width = w,
                Height = h,
                TextureFormat = fmt,
                MipCount = mips,
                ColorSpace = cs,
                FilterMode = filt,
                Aniso = aniso,
                MipBias = mipBias,
                WrapU = wrapU,
                WrapV = wrapV,
                WrapW = wrapW,
                RawData = raw,
            };
        }

        ParsedTexture2DArray ParseTexture2DArray(byte[] buf)
        {
            int o = 0;
            if (!TryReadString(buf, ref o, out string name)) return null;
            if (!TrySkipAlign4(buf, ref o, 1)) return null; // m_IsAlphaChannelOptional
            if (!TryReadI32(buf, ref o, out int cs) || !TryReadI32(buf, ref o, out int fmt) ||
                !TryReadI32(buf, ref o, out int w) || !TryReadI32(buf, ref o, out int h) ||
                !TryReadI32(buf, ref o, out int depth) || !TryReadI32(buf, ref o, out int mips))
                return null;
            if (!TrySkip(buf, ref o, 8)) return null; // m_MipsStripped, m_DataSize
            if (!TryReadI32(buf, ref o, out int filt) || !TryReadI32(buf, ref o, out int aniso) ||
                !TryReadF32(buf, ref o, out float mipBias) ||
                !TryReadI32(buf, ref o, out int wrapU) || !TryReadI32(buf, ref o, out int wrapV) || !TryReadI32(buf, ref o, out int wrapW))
                return null;
            if (!TrySkip(buf, ref o, 4)) return null; // m_UsageMode
            if (!TrySkipAlign4(buf, ref o, 2)) return null; // m_IsReadable, m_IgnoreMipmapLimit
            if (!TryReadString(buf, ref o, out _)) return null; // m_MipmapLimitGroupName
            if (!TryReadI32(buf, ref o, out int idataLen) || idataLen < 0) return null;
            int idataOff = o;
            if (!TrySkipAlign4(buf, ref o, idataLen)) return null;
            if (!TryReadU64(buf, ref o, out ulong stOff) || !TryReadU32(buf, ref o, out uint stSz) || !TryReadString(buf, ref o, out string stPath))
                return null;

            var raw = ExtractRawPayload(buf, idataOff, idataLen, stOff, stSz, stPath);
            if (raw == null || raw.Length == 0) return null;
            return new ParsedTexture2DArray
            {
                Name = name,
                Width = w,
                Height = h,
                Depth = depth,
                GraphicsFormat = fmt,
                MipCount = mips,
                ColorSpace = cs,
                FilterMode = filt,
                Aniso = aniso,
                MipBias = mipBias,
                WrapU = wrapU,
                WrapV = wrapV,
                WrapW = wrapW,
                RawData = raw,
            };
        }

        byte[] ExtractRawPayload(byte[] buf, int inlineOffset, int inlineLen, ulong streamOffset, uint streamSize, string streamPath)
        {
            if (inlineLen > 0)
            {
                if (inlineOffset < 0 || inlineLen > buf.Length - inlineOffset) return null;
                var raw = new byte[inlineLen];
                Buffer.BlockCopy(buf, inlineOffset, raw, 0, inlineLen);
                return raw;
            }
            if (streamSize > 0)
                return ReadStreamBytes(streamPath, streamOffset, streamSize);
            return Array.Empty<byte>();
        }

        void SaveCache(string cachePath)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(cachePath));
            var tmp = cachePath + ".tmp";
            using (var bw = new BinaryWriter(File.Create(tmp), Encoding.UTF8, false))
            {
                bw.Write(CacheMagic);
                bw.Write(CacheVersion);
                bw.Write(files.Count);
                foreach (var f in files) bw.Write(f);
                WriteMultiDict(bw, textures2D);
                WriteMultiDict(bw, textureArrays);
                WriteMultiDict(bw, cubemaps);
                WriteMultiDict(bw, meshes);
            }
            File.Move(tmp, cachePath, overwrite: true);
        }

        static void PruneStaleCaches(string cacheDir, string keepFileName, Action<string> log)
        {
            foreach (var f in Directory.GetFiles(cacheDir, "asset-index-*.bin"))
            {
                if (string.Equals(Path.GetFileName(f), keepFileName, StringComparison.OrdinalIgnoreCase)) continue;
                try { File.Delete(f); }
                catch (Exception e) { log?.Invoke("ASSET_INDEX stale cache delete skipped: " + e.Message); }
            }
        }

        bool TryLoadCache(string cachePath, Action<string> log)
        {
            try
            {
                using var br = new BinaryReader(File.OpenRead(cachePath), Encoding.UTF8, false);
                if (br.ReadUInt32() != CacheMagic || br.ReadInt32() != CacheVersion) return false;
                int fc = br.ReadInt32();
                if (fc < 0 || fc > 100000) return false;
                files.Clear();
                for (int i = 0; i < fc; i++) files.Add(br.ReadString());
                if (!ReadMultiDict(br, textures2D, fc) ||
                    !ReadMultiDict(br, textureArrays, fc) ||
                    !ReadMultiDict(br, cubemaps, fc) ||
                    !ReadMultiDict(br, meshes, fc))
                {
                    ClearIndex();
                    return false;
                }
                return true;
            }
            catch (Exception e)
            {
                log?.Invoke($"ASSET_INDEX cache invalid ({Path.GetFileName(cachePath)}): {e.Message}; rebuilding");
                ClearIndex();
                return false;
            }
        }

        void ClearIndex()
        {
            files.Clear();
            textures2D.Clear();
            textureArrays.Clear();
            cubemaps.Clear();
            meshes.Clear();
        }

        static void WriteMultiDict(BinaryWriter bw, Dictionary<string, List<AssetLocation>> dict)
        {
            bw.Write(dict.Count);
            foreach (var kv in dict)
            {
                bw.Write(kv.Key);
                bw.Write(kv.Value.Count);
                foreach (var loc in kv.Value)
                {
                    bw.Write(loc.FileIndex);
                    bw.Write(loc.DataOffset);
                    bw.Write(loc.ByteSize);
                }
            }
        }

        static bool ReadMultiDict(BinaryReader br, Dictionary<string, List<AssetLocation>> dict, int fileCount)
        {
            dict.Clear();
            int count = br.ReadInt32();
            if (count < 0 || count > MaxCacheEntries) return false;
            for (int i = 0; i < count; i++)
            {
                var key = br.ReadString();
                int n = br.ReadInt32();
                if (n < 0 || n > 100000) return false;
                var list = new List<AssetLocation>(n);
                for (int j = 0; j < n; j++)
                {
                    int fi = br.ReadInt32();
                    long off = br.ReadInt64();
                    uint sz = br.ReadUInt32();
                    if (fi < 0 || fi >= fileCount || off < 0) return false;
                    list.Add(new AssetLocation(fi, off, sz));
                }
                dict[key] = list;
            }
            return true;
        }

        internal static int Align4(int o) => (o + 3) & ~3;

        internal static bool TrySkip(byte[] b, ref int o, int count)
        {
            if (count < 0 || o < 0 || count > b.Length - o) return false;
            o += count;
            return true;
        }

        internal static bool TrySkipAlign4(byte[] b, ref int o, int count)
        {
            if (!TrySkip(b, ref o, count)) return false;
            int pad = (4 - (o & 3)) & 3;
            if (pad > b.Length - o) return false;
            o += pad;
            return true;
        }

        internal static bool TryReadI32(byte[] b, ref int o, out int value)
        {
            value = 0;
            if (o < 0 || 4 > b.Length - o) return false;
            value = BinaryPrimitives.ReadInt32LittleEndian(b.AsSpan(o, 4));
            o += 4;
            return true;
        }

        internal static bool TryReadU32(byte[] b, ref int o, out uint value)
        {
            value = 0;
            if (o < 0 || 4 > b.Length - o) return false;
            value = BinaryPrimitives.ReadUInt32LittleEndian(b.AsSpan(o, 4));
            o += 4;
            return true;
        }

        internal static bool TryReadU64(byte[] b, ref int o, out ulong value)
        {
            value = 0;
            if (o < 0 || 8 > b.Length - o) return false;
            value = BinaryPrimitives.ReadUInt64LittleEndian(b.AsSpan(o, 8));
            o += 8;
            return true;
        }

        internal static bool TryReadF32(byte[] b, ref int o, out float value)
        {
            value = 0;
            if (!TryReadI32(b, ref o, out int bits)) return false;
            value = BitConverter.Int32BitsToSingle(bits);
            return true;
        }

        internal static bool TryReadString(byte[] b, ref int o, out string value)
        {
            value = string.Empty;
            if (!TryReadI32(b, ref o, out int len) || len < 0 || len > b.Length - o) return false;
            if (len > 0)
            {
                value = Encoding.UTF8.GetString(b, o, len);
                if (!TrySkipAlign4(b, ref o, len)) return false;
            }
            return true;
        }

        static void ReadExact(Stream s, byte[] buf, int offset, int count)
        {
            int read = 0;
            while (read < count)
            {
                int n = s.Read(buf, offset + read, count - read);
                if (n <= 0) throw new EndOfStreamException();
                read += n;
            }
        }
    }
}
