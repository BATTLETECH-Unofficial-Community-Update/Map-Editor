// UCU Map Kit: build-time asset stripping for runtime rehydration (Options 3, 4a, 4b).
// Replaces unmodified retail shaders (Option 3), textures / Texture2DArrays / Cubemaps / Resources textures (Option 4a),
// and unmodified non-skinned static retail meshes (Option 4b, gated by HydrateMeshes) with tiny stub assets during
// BuildPipeline.BuildAssetBundles, writing mapkit-hydration.json for MapKitLoader to rebind from the player's local
// BattleTech_Data at mission load.
//
// Safety:
// - Never modifies heavy extracted assets (.png, .asset meshes, .shader). Only tiny YAML referrers (.mat,
//   .terrainlayer, .prefab, ScriptableObject .asset, .unity) have GUID references swapped temporarily after an atomic
//   backup with manifest.tsv + READY marker; Dispose() and RestoreInterrupted() restore every backed-up file atomically.
// - Fails closed on retail asset hashes: a retail texture or mesh is stripped ONLY when Assets/MapKitLibrary/retail-hashes.tsv
//   exists and its current file (and .meta, when recorded) SHA-256 matches the extracted retail hash.
// - Rewrites only exact (guid, fileID) pairs so Sprite sub-asset references (fileID: 21300000) are never corrupted.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using UnityEditor;
using UnityEngine;
using UnityEngine.Experimental.Rendering;
using UnityEngine.Rendering;

namespace UCU.MapKit
{
    [Serializable]
    public class MapKitHydrationFile
    {
        public int version = 1;
        public HydrationShaderEntry[] shaders = Array.Empty<HydrationShaderEntry>();
        public HydrationMaterialEntry[] materials = Array.Empty<HydrationMaterialEntry>();
        public HydrationTextureEntry[] textures = Array.Empty<HydrationTextureEntry>();
        public HydrationMeshEntry[] meshes = Array.Empty<HydrationMeshEntry>();

        public bool HasEntries =>
            (shaders != null && shaders.Length > 0) ||
            (textures != null && textures.Length > 0) ||
            (meshes != null && meshes.Length > 0);
    }

    [Serializable]
    public class HydrationShaderEntry
    {
        public string stub;
        public string shader;
    }

    [Serializable]
    public class HydrationMaterialEntry
    {
        public string material;
        public string shader;
        public int renderQueue;
        public string[] keywords;
    }

    [Serializable]
    public class HydrationTextureEntry
    {
        public string stub;
        public string name;
        public string kind;         // Texture2D | Texture2DArray | Cubemap
        public string resourcePath; // non-empty for Assets/Resources/* (loaded via Resources.Load)
        public int width;
        public int height;
        public int depth;
        public int format;          // TextureFormat (Texture2D/Cubemap) or GraphicsFormat (Texture2DArray)
    }

    [Serializable]
    public class HydrationMeshEntry
    {
        public string stub;
        public string name;
        public int vertexCount;
        public int indexCount;
        public int subMeshCount;
        public float boundsCenterX;
        public float boundsCenterY;
        public float boundsCenterZ;
        public float boundsExtentsX;
        public float boundsExtentsY;
        public float boundsExtentsZ;
    }

    public static class MapHydrationBuild
    {
        public const string ManifestFile = "mapkit-hydration.json";
        public const string StubRoot = "Assets/_MapKitStubs";
        const string BackupFolderName = "_hydration-backup";
        const string RetailHashesRel = "Assets/MapKitLibrary/retail-hashes.tsv";

        /// <summary>Master switch for build-time stripping (Options 3 + 4a).</summary>
        public static bool Enabled = true;

        /// <summary>Option 4b switch: strip unmodified static retail meshes. Flip to false to walk back 4b cleanly.</summary>
        public static bool HydrateMeshes = true;

        static readonly string[] KitShaderRoots =
        {
            "Packages/com.ucu.mapkit/Shaders/Resources/hbs-shaders/",
            "Packages/com.ucu.mapkit/Shaders/Resources/urp-shaders/",
        };

        static readonly string[] RetailTextureRoots =
        {
            "Assets/Texture2D/",
            "Assets/Texture2DArray/",
            "Assets/Cubemap/",
            "Assets/Resources/textures/",
        };

        const string RetailMeshRoot = "Assets/Mesh/";

        static readonly Regex GuidRefPattern = new Regex(
            @"\{fileID:\s*(-?\d+),\s*guid:\s*([0-9a-fA-F]{32}),\s*type:\s*\d+\}",
            RegexOptions.Compiled);

        static readonly Regex SkinnedDocPattern = new Regex(
            @"--- !u!137 &\d+",
            RegexOptions.Compiled);

        static readonly Regex PrefabDocPattern = new Regex(
            @"--- !u!1001 &\d+",
            RegexOptions.Compiled);

        static readonly Regex MeshRefFieldPattern = new Regex(
            @"m_Mesh:\s*\{fileID:\s*-?\d+,\s*guid:\s*([0-9a-fA-F]{32})",
            RegexOptions.Compiled);

        static readonly Regex PrefabMeshOverridePattern = new Regex(
            @"propertyPath:\s*m_Mesh\b[\s\S]{0,240}?objectReference:\s*\{fileID:\s*-?\d+,\s*guid:\s*([0-9a-fA-F]{32})",
            RegexOptions.Compiled);

        static readonly Regex MeshCompressionPattern = new Regex(
            @"^\s*m_MeshCompression:\s*(\d+)",
            RegexOptions.Compiled | RegexOptions.Multiline);

        sealed class StubBinding
        {
            public long ExpectedFileId;
            public string ReplacementRef;
            public string StubName;
            public string StubAssetPath;
        }

        public sealed class HydrationScope : IDisposable
        {
            readonly string projectRoot;
            readonly string backupDir;
            readonly string stubDir;
            readonly Dictionary<string, string> stubPathToName;
            bool disposed;

            internal HydrationScope(string projectRoot, string backupDir, string stubDir, Dictionary<string, string> stubPathToName)
            {
                this.projectRoot = projectRoot;
                this.backupDir = backupDir;
                this.stubDir = stubDir;
                this.stubPathToName = stubPathToName;
            }

            /// <summary>Filters a combined pack hydration manifest down to the entries referenced by <paramref name="rootAssets"/>
            /// while stubbed YAML referrers are still in place.</summary>
            public MapKitHydrationFile FilterForRoots(MapKitHydrationFile full, string[] rootAssets)
            {
                if (full == null || !full.HasEntries || rootAssets == null || rootAssets.Length == 0)
                    return null;
                var deps = AssetDatabase.GetDependencies(rootAssets, true);
                var usedStubs = new HashSet<string>(StringComparer.Ordinal);
                foreach (var d in deps)
                {
                    if (stubPathToName.TryGetValue(d, out var stubName))
                        usedStubs.Add(stubName);
                }
                var filtered = FilterManifest(full, usedStubs);
                return filtered.HasEntries ? filtered : null;
            }

            public void Dispose()
            {
                if (disposed) return;
                disposed = true;
                RestoreBackupDir(projectRoot, backupDir);
                DeleteStubDir(projectRoot, stubDir);
                AssetDatabase.Refresh(ImportAssetOptions.ForceSynchronousImport);
            }
        }

        /// <summary>Updates Assets/MapKitLibrary/retail-hashes.tsv atomically for extracted retail assets (for example,
        /// after step 6 re-saves v9 Mesh files into Unity 7 format).</summary>
        public static void RecordRetailHashes(IEnumerable<string> assetPaths)
        {
            if (assetPaths == null) return;
            var projectRoot = Path.GetDirectoryName(Application.dataPath);
            var hpath = Path.Combine(projectRoot, RetailHashesRel.Replace('/', Path.DirectorySeparatorChar));
            var existing = LoadRetailHashes(projectRoot);
            int updated = 0;
            foreach (var raw in assetPaths)
            {
                if (string.IsNullOrEmpty(raw)) continue;
                var rel = raw.Replace('\\', '/');
                if (!IsRetailTexturePath(rel) && !IsRetailStaticMeshPath(rel)) continue;
                var full = Path.Combine(projectRoot, rel.Replace('/', Path.DirectorySeparatorChar));
                if (!File.Exists(full)) continue;
                existing[rel] = ComputeSha256(full);
                if (File.Exists(full + ".meta"))
                    existing[rel + ".meta"] = ComputeSha256(full + ".meta");
                updated++;
            }
            if (updated == 0) return;

            Directory.CreateDirectory(Path.GetDirectoryName(hpath));
            var tmp = hpath + ".tmp";
            var lines = existing.OrderBy(kv => kv.Key, StringComparer.Ordinal).Select(kv => $"{kv.Key}\t{kv.Value}");
            File.WriteAllLines(tmp, lines, new UTF8Encoding(false));
            if (File.Exists(hpath))
                File.Replace(tmp, hpath, null);
            else
                File.Move(tmp, hpath);
        }

        /// <summary>Restores any hydration backup left behind if the Editor died during a previous build.</summary>
        public static int RestoreInterrupted()
        {
            var projectRoot = Path.GetDirectoryName(Application.dataPath);
            var root = Path.Combine(projectRoot, "MapKitOutput", BackupFolderName);
            int restored = 0;
            if (Directory.Exists(root))
            {
                foreach (var dir in Directory.GetDirectories(root))
                {
                    if (RestoreBackupDir(projectRoot, dir) > 0)
                        restored++;
                }
                if (Directory.Exists(root) && Directory.GetFileSystemEntries(root).Length == 0)
                    Directory.Delete(root);
            }
            if (Directory.Exists(Path.Combine(projectRoot, StubRoot)))
            {
                DeleteStubDir(projectRoot, StubRoot);
                restored++;
            }
            if (restored > 0)
                AssetDatabase.Refresh(ImportAssetOptions.ForceSynchronousImport);
            return restored;
        }

        /// <summary>Replaces strippable retail shaders/textures/meshes referenced by <paramref name="rootAssets"/>
        /// with tiny stubs until the returned scope is disposed. Returns null if disabled or nothing was stripped.</summary>
        public static HydrationScope Prepare(string[] rootAssets, string buildId, out MapKitHydrationFile manifest)
        {
            manifest = new MapKitHydrationFile();
            if (!Enabled || rootAssets == null || rootAssets.Length == 0)
                return null;

            RestoreInterrupted();

            var projectRoot = Path.GetDirectoryName(Application.dataPath);
            var safeId = SanitizeBuildId(buildId);
            var deps = AssetDatabase.GetDependencies(rootAssets, true);
            var retailHashes = LoadRetailHashes(projectRoot);
            if (retailHashes.Count == 0)
                Debug.LogWarning($"UCU Map Kit: Hydration ({safeId}): {RetailHashesRel} not found; skipping retail texture/mesh stripping (failing closed) while still stripping kit shaders.");
            var skinnedMeshGuids = CollectSkinnedMeshGuids(deps, projectRoot);

            var stubDir = $"{StubRoot}/{safeId}";
            var stubDiskDir = Path.Combine(projectRoot, stubDir.Replace('/', Path.DirectorySeparatorChar));
            Directory.CreateDirectory(stubDiskDir);

            var guidRemap = new Dictionary<string, StubBinding>(StringComparer.OrdinalIgnoreCase);
            var stubPathToName = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            var shaders = new List<HydrationShaderEntry>();
            var materials = new List<HydrationMaterialEntry>();
            var textures = new List<HydrationTextureEntry>();
            var meshes = new List<HydrationMeshEntry>();
            var shaderByGuid = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

            try
            {
                // 1. Option 3: Kit/UCU shaders -> tiny 5-line stub shaders (write all first, one batched Refresh)
                var pendingShaders = new List<(string oldGuid, long oldFid, string origName, string stubName, string stubPath)>();
                int shIdx = 0;
                foreach (var path in deps.Where(IsKitShader).OrderBy(p => p, StringComparer.Ordinal))
                {
                    var shader = AssetDatabase.LoadAssetAtPath<Shader>(path);
                    if (shader == null || !AssetDatabase.TryGetGUIDAndLocalFileIdentifier(shader, out var oldGuid, out long oldFid))
                        continue;
                    if (string.IsNullOrEmpty(oldGuid) || shaderByGuid.ContainsKey(oldGuid)) continue;

                    string stubName = $"Hidden/MapKitStub/{safeId}/{shIdx}";
                    string stubPath = $"{stubDir}/sh_{shIdx}.shader";
                    File.WriteAllText(Path.Combine(projectRoot, stubPath.Replace('/', Path.DirectorySeparatorChar)),
                        BuildStubShaderSource(stubName, shader),
                        new UTF8Encoding(false));
                    pendingShaders.Add((oldGuid, oldFid, shader.name, stubName, stubPath));
                    shaderByGuid[oldGuid] = shader.name;
                    shIdx++;
                }

                if (pendingShaders.Count > 0)
                    AssetDatabase.Refresh(ImportAssetOptions.ForceSynchronousImport);

                foreach (var ps in pendingShaders)
                {
                    var stubShader = AssetDatabase.LoadAssetAtPath<Shader>(ps.stubPath);
                    if (stubShader == null || !AssetDatabase.TryGetGUIDAndLocalFileIdentifier(stubShader, out var newGuid, out long newFid))
                        continue;
                    guidRemap[ps.oldGuid] = new StubBinding
                    {
                        ExpectedFileId = ps.oldFid,
                        ReplacementRef = $"{{fileID: {newFid}, guid: {newGuid}, type: 3}}",
                        StubName = ps.stubName,
                        StubAssetPath = ps.stubPath,
                    };
                    stubPathToName[ps.stubPath] = ps.stubName;
                    shaders.Add(new HydrationShaderEntry { stub = ps.stubName, shader = ps.origName });
                }

                // Capture material keywords and render queues (standalone .mat + inline Material sub-assets in .prefab/.asset)
                // before shader swap so runtime restores them cleanly keyed by (material, shader).
                var seenMatKeys = new HashSet<string>(StringComparer.Ordinal);
                foreach (var path in deps.Where(IsMaterialContainer).OrderBy(p => p, StringComparer.Ordinal))
                {
                    IEnumerable<Material> matsInAsset = path.EndsWith(".mat", StringComparison.OrdinalIgnoreCase)
                        ? new[] { AssetDatabase.LoadAssetAtPath<Material>(path) }
                        : AssetDatabase.LoadAllAssetsAtPath(path).OfType<Material>();
                    foreach (var mat in matsInAsset)
                    {
                        if (mat == null || mat.shader == null) continue;
                        var sg = AssetDatabase.AssetPathToGUID(AssetDatabase.GetAssetPath(mat.shader));
                        if (string.IsNullOrEmpty(sg) || !shaderByGuid.TryGetValue(sg, out var origShaderName)) continue;
                        var kws = mat.shaderKeywords ?? Array.Empty<string>();
                        int rq = mat.rawRenderQueue;
                        if (kws.Length == 0 && rq == -1) continue;
                        var key = mat.name + "\0" + origShaderName;
                        if (!seenMatKeys.Add(key)) continue;
                        materials.Add(new HydrationMaterialEntry
                        {
                            material = mat.name,
                            shader = origShaderName,
                            renderQueue = rq,
                            keywords = kws,
                        });
                    }
                }

                // 2 & 3. Batch-create texture (Option 4a) and static mesh (Option 4b) stubs
                AssetDatabase.StartAssetEditing();
                try
                {
                    int texIdx = 0;
                    foreach (var path in deps.Where(IsRetailTexturePath).OrderBy(p => p, StringComparer.Ordinal))
                    {
                        if (!IsUnmodifiedRetailFile(projectRoot, path, retailHashes)) continue;
                        if (IsSpriteImportedTexture(path)) continue;

                        var entry = TryCreateTextureStub(path, stubDir, safeId, texIdx, out var origObj, out var stubObj, out var stubPath);
                        if (entry == null || origObj == null || stubObj == null) continue;
                        if (!AssetDatabase.TryGetGUIDAndLocalFileIdentifier(origObj, out var oldGuid, out long oldFid)) continue;
                        if (string.IsNullOrEmpty(oldGuid) || guidRemap.ContainsKey(oldGuid)) continue;
                        if (!AssetDatabase.TryGetGUIDAndLocalFileIdentifier(stubObj, out var newGuid, out long newFid)) continue;

                        guidRemap[oldGuid] = new StubBinding
                        {
                            ExpectedFileId = oldFid,
                            ReplacementRef = $"{{fileID: {newFid}, guid: {newGuid}, type: 2}}",
                            StubName = entry.stub,
                            StubAssetPath = stubPath,
                        };
                        stubPathToName[stubPath] = entry.stub;
                        textures.Add(entry);
                        texIdx++;
                    }

                    if (HydrateMeshes)
                    {
                        int meshIdx = 0;
                        foreach (var path in deps.Where(IsRetailStaticMeshPath).OrderBy(p => p, StringComparer.Ordinal))
                        {
                            if (!IsUnmodifiedRetailFile(projectRoot, path, retailHashes)) continue;
                            var mesh = AssetDatabase.LoadAssetAtPath<Mesh>(path);
                            if (!IsEligibleStaticMesh(mesh, projectRoot, path)) continue;
                            if (!AssetDatabase.TryGetGUIDAndLocalFileIdentifier(mesh, out var oldGuid, out long oldFid)) continue;
                            if (string.IsNullOrEmpty(oldGuid) || guidRemap.ContainsKey(oldGuid)) continue;
                            if (skinnedMeshGuids.Contains(oldGuid)) continue;

                            var stubMesh = CreateMeshStub(stubDir, safeId, meshIdx, out var stubName, out var stubPath);
                            if (stubMesh == null || !AssetDatabase.TryGetGUIDAndLocalFileIdentifier(stubMesh, out var newGuid, out long newFid))
                                continue;

                            int indexCount = 0;
                            for (int s = 0; s < mesh.subMeshCount; s++)
                                indexCount += (int)mesh.GetIndexCount(s);
                            var bounds = mesh.bounds;

                            guidRemap[oldGuid] = new StubBinding
                            {
                                ExpectedFileId = oldFid,
                                ReplacementRef = $"{{fileID: {newFid}, guid: {newGuid}, type: 2}}",
                                StubName = stubName,
                                StubAssetPath = stubPath,
                            };
                            stubPathToName[stubPath] = stubName;
                            meshes.Add(new HydrationMeshEntry
                            {
                                stub = stubName,
                                name = mesh.name,
                                vertexCount = mesh.vertexCount,
                                indexCount = indexCount,
                                subMeshCount = mesh.subMeshCount,
                                boundsCenterX = bounds.center.x,
                                boundsCenterY = bounds.center.y,
                                boundsCenterZ = bounds.center.z,
                                boundsExtentsX = bounds.extents.x,
                                boundsExtentsY = bounds.extents.y,
                                boundsExtentsZ = bounds.extents.z,
                            });
                            meshIdx++;
                        }
                    }
                }
                finally
                {
                    AssetDatabase.StopAssetEditing();
                }

                if (guidRemap.Count == 0)
                {
                    DeleteStubDir(projectRoot, stubDir);
                    return null;
                }

                // 4. Rewrite only exact (guid, expectedFileId) references in YAML referrers among dependencies + rootAssets.
                var candidates = new HashSet<string>(rootAssets.Where(IsYamlReferrerExtension), StringComparer.OrdinalIgnoreCase);
                foreach (var d in deps)
                {
                    if (d.StartsWith("Assets/", StringComparison.OrdinalIgnoreCase) &&
                        !d.StartsWith(StubRoot + "/", StringComparison.OrdinalIgnoreCase) &&
                        IsYamlReferrerExtension(d))
                        candidates.Add(d);
                }

                var toRewrite = new List<(string relPath, string fullPath, string newText)>();
                var referencedStubs = new HashSet<string>(StringComparer.Ordinal);
                foreach (var rel in candidates.OrderBy(p => p, StringComparer.Ordinal))
                {
                    var full = Path.Combine(projectRoot, rel.Replace('/', Path.DirectorySeparatorChar));
                    if (!File.Exists(full) || !StartsWithYamlHeader(full)) continue;
                    var text = File.ReadAllText(full, Encoding.UTF8);
                    bool changed = false;
                    var replaced = GuidRefPattern.Replace(text, m =>
                    {
                        var g = m.Groups[2].Value;
                        if (!guidRemap.TryGetValue(g, out var binding)) return m.Value;
                        if (!long.TryParse(m.Groups[1].Value, out long fid) || fid != binding.ExpectedFileId)
                            return m.Value;
                        changed = true;
                        referencedStubs.Add(binding.StubName);
                        return binding.ReplacementRef;
                    });
                    if (changed)
                        toRewrite.Add((rel, full, replaced));
                }

                if (toRewrite.Count == 0 || referencedStubs.Count == 0)
                {
                    DeleteStubDir(projectRoot, stubDir);
                    return null;
                }

                // 5. Atomic backup: copy every original referrer verbatim and write manifest.tsv + READY BEFORE mutating any file.
                var backupDir = Path.Combine(projectRoot, "MapKitOutput", BackupFolderName, safeId);
                if (Directory.Exists(backupDir)) Directory.Delete(backupDir, true);
                var filesDir = Path.Combine(backupDir, "files");
                Directory.CreateDirectory(filesDir);

                var manifestLines = new List<string>(toRewrite.Count);
                for (int i = 0; i < toRewrite.Count; i++)
                {
                    var bak = Path.Combine(filesDir, $"{i}.bak");
                    File.Copy(toRewrite[i].fullPath, bak, true);
                    manifestLines.Add($"{i}\t{toRewrite[i].relPath}");
                }
                File.WriteAllLines(Path.Combine(backupDir, "manifest.tsv"), manifestLines, new UTF8Encoding(false));
                File.WriteAllText(Path.Combine(backupDir, "READY"), "1\n", new UTF8Encoding(false));

                // 6. Apply GUID swaps to the YAML referrers and synchronously re-import them.
                foreach (var item in toRewrite)
                    File.WriteAllText(item.fullPath, item.newText, new UTF8Encoding(false));
                AssetDatabase.Refresh(ImportAssetOptions.ForceSynchronousImport);

                var unfiltered = new MapKitHydrationFile
                {
                    shaders = shaders.ToArray(),
                    materials = materials.ToArray(),
                    textures = textures.ToArray(),
                    meshes = meshes.ToArray(),
                };
                manifest = FilterManifest(unfiltered, referencedStubs);

                Debug.Log($"UCU Map Kit: Hydration build prep ({safeId}): stripped {manifest.shaders.Length} shader(s), {manifest.textures.Length} texture(s), {manifest.meshes.Length} mesh(es) across {toRewrite.Count} referrer(s) (HydrateMeshes={HydrateMeshes}).");
                return new HydrationScope(projectRoot, backupDir, stubDir, stubPathToName);
            }
            catch
            {
                RestoreInterrupted();
                throw;
            }
        }

        static MapKitHydrationFile FilterManifest(MapKitHydrationFile src, HashSet<string> usedStubs)
        {
            var keptShaders = (src.shaders ?? Array.Empty<HydrationShaderEntry>()).Where(s => usedStubs.Contains(s.stub)).ToArray();
            var keptShaderNames = new HashSet<string>(keptShaders.Select(s => s.shader), StringComparer.Ordinal);
            return new MapKitHydrationFile
            {
                version = src.version,
                shaders = keptShaders,
                materials = (src.materials ?? Array.Empty<HydrationMaterialEntry>()).Where(m => keptShaderNames.Contains(m.shader)).ToArray(),
                textures = (src.textures ?? Array.Empty<HydrationTextureEntry>()).Where(t => usedStubs.Contains(t.stub)).ToArray(),
                meshes = (src.meshes ?? Array.Empty<HydrationMeshEntry>()).Where(m => usedStubs.Contains(m.stub)).ToArray(),
            };
        }

        static string SanitizeBuildId(string buildId)
        {
            var s = Regex.Replace(buildId ?? "map", "[^A-Za-z0-9_-]", "_");
            return string.IsNullOrEmpty(s) ? "map" : s;
        }

        static bool IsKitShader(string path) =>
            path.EndsWith(".shader", StringComparison.OrdinalIgnoreCase) &&
            KitShaderRoots.Any(r => path.StartsWith(r, StringComparison.OrdinalIgnoreCase));

        static bool IsRetailTexturePath(string path) =>
            RetailTextureRoots.Any(r => path.StartsWith(r, StringComparison.OrdinalIgnoreCase));

        static bool IsRetailStaticMeshPath(string path) =>
            path.StartsWith(RetailMeshRoot, StringComparison.OrdinalIgnoreCase) &&
            path.EndsWith(".asset", StringComparison.OrdinalIgnoreCase);

        static bool IsMaterialContainer(string path) =>
            path.EndsWith(".mat", StringComparison.OrdinalIgnoreCase) ||
            path.EndsWith(".prefab", StringComparison.OrdinalIgnoreCase);

        static bool IsSpriteImportedTexture(string assetPath) =>
            AssetImporter.GetAtPath(assetPath) is TextureImporter ti && ti.textureType == TextureImporterType.Sprite;

        static bool IsYamlReferrerExtension(string path)
        {
            var ext = Path.GetExtension(path);
            return ext.Equals(".mat", StringComparison.OrdinalIgnoreCase) ||
                   ext.Equals(".terrainlayer", StringComparison.OrdinalIgnoreCase) ||
                   ext.Equals(".prefab", StringComparison.OrdinalIgnoreCase) ||
                   ext.Equals(".asset", StringComparison.OrdinalIgnoreCase) ||
                   ext.Equals(".unity", StringComparison.OrdinalIgnoreCase);
        }

        static bool StartsWithYamlHeader(string fullPath)
        {
            try
            {
                using (var fs = File.OpenRead(fullPath))
                {
                    var buf = new byte[5];
                    return fs.Read(buf, 0, 5) == 5 &&
                           buf[0] == (byte)'%' && buf[1] == (byte)'Y' && buf[2] == (byte)'A' &&
                           buf[3] == (byte)'M' && buf[4] == (byte)'L';
                }
            }
            catch (Exception e)
            {
                Debug.LogWarning($"UCU Map Kit: Hydration could not read header of {fullPath}: {e.Message}");
                return false;
            }
        }

        // Emit a tiny stub shader that declares every property of the original shader so BuildAssetBundles never strips
        // m_TexEnvs, m_Floats, m_Ints, or m_Colors from materials while the stub shader is temporarily assigned.
        static string BuildStubShaderSource(string stubName, Shader orig)
        {
            var sb = new StringBuilder(512);
            sb.Append("Shader \"").Append(stubName).Append("\" {\n    Properties {\n");
            int propCount = orig.GetPropertyCount();
            for (int i = 0; i < propCount; i++)
            {
                var propName = orig.GetPropertyName(i);
                if (string.IsNullOrEmpty(propName)) continue;
                var propType = orig.GetPropertyType(i);
                switch (propType)
                {
                    case UnityEngine.Rendering.ShaderPropertyType.Color:
                        sb.Append("        ").Append(propName).Append(" (\"\", Color) = (1,1,1,1)\n");
                        break;
                    case UnityEngine.Rendering.ShaderPropertyType.Vector:
                        sb.Append("        ").Append(propName).Append(" (\"\", Vector) = (0,0,0,0)\n");
                        break;
                    case UnityEngine.Rendering.ShaderPropertyType.Float:
                    case UnityEngine.Rendering.ShaderPropertyType.Range:
                        sb.Append("        ").Append(propName).Append(" (\"\", Float) = 0\n");
                        break;
                    case UnityEngine.Rendering.ShaderPropertyType.Int:
                        sb.Append("        ").Append(propName).Append(" (\"\", Integer) = 0\n");
                        break;
                    case UnityEngine.Rendering.ShaderPropertyType.Texture:
                        string dim;
                        switch (orig.GetPropertyTextureDimension(i))
                        {
                            case TextureDimension.Tex2DArray: dim = "2DArray"; break;
                            case TextureDimension.Cube: dim = "Cube"; break;
                            case TextureDimension.CubeArray: dim = "CubeArray"; break;
                            case TextureDimension.Tex3D: dim = "3D"; break;
                            default: dim = "2D"; break;
                        }
                        sb.Append("        ").Append(propName).Append(" (\"\", ").Append(dim).Append(") = \"\" {}\n");
                        break;
                }
            }
            sb.Append("    }\n    SubShader { Pass {} }\n}\n");
            return sb.ToString();
        }

        static bool IsEligibleStaticMesh(Mesh mesh, string projectRoot, string assetPath)
        {
            if (mesh == null || mesh.vertexCount == 0 || mesh.subMeshCount == 0) return false;
            if (string.IsNullOrEmpty(mesh.name) || mesh.name == "Mesh" || mesh.name == "Decal Mesh") return false;
            int totalIndices = 0;
            for (int s = 0; s < mesh.subMeshCount; s++) totalIndices += (int)mesh.GetIndexCount(s);
            if (totalIndices == 0) return false;
            if (mesh.blendShapeCount > 0) return false;
            var bp = mesh.bindposes;
            if (bp != null && bp.Length > 0) return false;
            var full = Path.Combine(projectRoot, assetPath.Replace('/', Path.DirectorySeparatorChar));
            if (!File.Exists(full)) return false;
            if (StartsWithYamlHeader(full))
            {
                // Verify m_MeshCompression == 0 in the serialized Mesh asset (runtime 4b only parses uncompressed meshes).
                var head = ReadHeadUtf8(full, 8192);
                var m = MeshCompressionPattern.Match(head);
                if (m.Success && m.Groups[1].Value != "0") return false;
            }
            return true;
        }

        static string ReadHeadUtf8(string fullPath, int maxBytes)
        {
            using (var fs = File.OpenRead(fullPath))
            {
                int n = (int)Math.Min(fs.Length, maxBytes);
                var buf = new byte[n];
                int read = 0;
                while (read < n)
                {
                    int r = fs.Read(buf, read, n - read);
                    if (r <= 0) break;
                    read += r;
                }
                return Encoding.UTF8.GetString(buf, 0, read);
            }
        }

        // Collect every mesh GUID referenced by a SkinnedMeshRenderer (YAML classID 137) or overridden on a PrefabInstance
        // m_Mesh property so Option 4b never strips skinned meshes.
        static HashSet<string> CollectSkinnedMeshGuids(string[] deps, string projectRoot)
        {
            var result = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (!HydrateMeshes) return result;
            foreach (var d in deps)
            {
                if (!d.EndsWith(".prefab", StringComparison.OrdinalIgnoreCase) &&
                    !d.EndsWith(".unity", StringComparison.OrdinalIgnoreCase)) continue;
                var full = Path.Combine(projectRoot, d.Replace('/', Path.DirectorySeparatorChar));
                if (!File.Exists(full) || !StartsWithYamlHeader(full)) continue;
                var text = File.ReadAllText(full, Encoding.UTF8);

                foreach (Match doc in SkinnedDocPattern.Matches(text))
                {
                    int start = doc.Index + doc.Length;
                    int nextDoc = text.IndexOf("--- !u!", start, StringComparison.Ordinal);
                    string block = nextDoc > start ? text.Substring(start, nextDoc - start) : text.Substring(start);
                    var m = MeshRefFieldPattern.Match(block);
                    if (m.Success) result.Add(m.Groups[1].Value);
                }

                foreach (Match doc in PrefabDocPattern.Matches(text))
                {
                    int start = doc.Index + doc.Length;
                    int nextDoc = text.IndexOf("--- !u!", start, StringComparison.Ordinal);
                    string block = nextDoc > start ? text.Substring(start, nextDoc - start) : text.Substring(start);
                    foreach (Match m in PrefabMeshOverridePattern.Matches(block))
                        result.Add(m.Groups[1].Value);
                }
            }
            return result;
        }

        static HydrationTextureEntry TryCreateTextureStub(
            string assetPath, string stubDir, string safeId, int idx,
            out UnityEngine.Object origObj, out UnityEngine.Object stubObj, out string stubPath)
        {
            origObj = null;
            stubObj = null;
            stubPath = null;

            string resourcePath = "";
            const string resPrefix = "Assets/Resources/";
            if (assetPath.StartsWith(resPrefix, StringComparison.OrdinalIgnoreCase))
            {
                var rel = assetPath.Substring(resPrefix.Length);
                int dot = rel.LastIndexOf('.');
                resourcePath = dot > 0 ? rel.Substring(0, dot) : rel;
            }

            var tex2d = AssetDatabase.LoadAssetAtPath<Texture2D>(assetPath);
            if (tex2d != null)
            {
                string stubName = $"__mk_{safeId}_t_{idx}";
                bool isLinear = !GraphicsFormatUtility.IsSRGBFormat(tex2d.graphicsFormat);
                var stubFmt = tex2d.format == TextureFormat.DXT5 ? TextureFormat.DXT5 : TextureFormat.RGBA32;
                var stub = new Texture2D(4, 4, stubFmt, false, isLinear);
                CopySampler(tex2d, stub, stubName);
                if (stubFmt == TextureFormat.DXT5)
                    stub.LoadRawTextureData(new byte[16]); // one 4x4 DXT5 block
                stub.Apply(false, false);
                stubPath = $"{stubDir}/{stubName}.asset";
                AssetDatabase.CreateAsset(stub, stubPath);
                origObj = tex2d;
                stubObj = stub;
                return MakeTextureEntry(stubName, tex2d, "Texture2D", resourcePath, tex2d.width, tex2d.height, 1, (int)tex2d.format);
            }

            var texArray = AssetDatabase.LoadAssetAtPath<Texture2DArray>(assetPath);
            if (texArray != null)
            {
                string stubName = $"__mk_{safeId}_ta_{idx}";
                bool isLinear = !GraphicsFormatUtility.IsSRGBFormat(texArray.graphicsFormat);
                var stub = new Texture2DArray(4, 4, 1, TextureFormat.RGBA32, false, isLinear);
                CopySampler(texArray, stub, stubName);
                stub.Apply(false, false);
                stubPath = $"{stubDir}/{stubName}.asset";
                AssetDatabase.CreateAsset(stub, stubPath);
                origObj = texArray;
                stubObj = stub;
                return MakeTextureEntry(stubName, texArray, "Texture2DArray", resourcePath, texArray.width, texArray.height, texArray.depth, (int)texArray.graphicsFormat);
            }

            var cube = AssetDatabase.LoadAssetAtPath<Cubemap>(assetPath);
            if (cube != null)
            {
                string stubName = $"__mk_{safeId}_c_{idx}";
                bool isLinear = !GraphicsFormatUtility.IsSRGBFormat(cube.graphicsFormat);
                var stubGf = isLinear ? GraphicsFormat.R8G8B8A8_UNorm : GraphicsFormat.R8G8B8A8_SRGB;
                var stub = new Cubemap(4, stubGf, TextureCreationFlags.None);
                CopySampler(cube, stub, stubName);
                stub.Apply(false, false);
                stubPath = $"{stubDir}/{stubName}.asset";
                AssetDatabase.CreateAsset(stub, stubPath);
                origObj = cube;
                stubObj = stub;
                return MakeTextureEntry(stubName, cube, "Cubemap", resourcePath, cube.width, cube.height, 6, (int)cube.format);
            }

            return null;
        }

        static void CopySampler(Texture src, Texture dst, string stubName)
        {
            dst.name = stubName;
            dst.filterMode = src.filterMode;
            dst.wrapModeU = src.wrapModeU;
            dst.wrapModeV = src.wrapModeV;
            dst.anisoLevel = src.anisoLevel;
            dst.mipMapBias = src.mipMapBias;
        }

        static HydrationTextureEntry MakeTextureEntry(
            string stubName, Texture src, string kind, string resourcePath,
            int width, int height, int depth, int format) =>
            new HydrationTextureEntry
            {
                stub = stubName,
                name = src.name,
                kind = kind,
                resourcePath = resourcePath,
                width = width,
                height = height,
                depth = depth,
                format = format,
            };

        static Mesh CreateMeshStub(string stubDir, string safeId, int idx, out string stubName, out string stubPath)
        {
            stubName = $"__mk_{safeId}_m_{idx}";
            var m = new Mesh { name = stubName };
            m.vertices = new[] { Vector3.zero, new Vector3(0.01f, 0, 0), new Vector3(0, 0.01f, 0) };
            m.uv = new[] { Vector2.zero, Vector2.right, Vector2.up };
            m.triangles = new[] { 0, 1, 2 };
            m.RecalculateNormals();
            m.RecalculateBounds();
            stubPath = $"{stubDir}/{stubName}.asset";
            AssetDatabase.CreateAsset(m, stubPath);
            return m;
        }

        static Dictionary<string, string> LoadRetailHashes(string projectRoot)
        {
            var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            var full = Path.Combine(projectRoot, RetailHashesRel.Replace('/', Path.DirectorySeparatorChar));
            if (!File.Exists(full)) return map;
            foreach (var line in File.ReadAllLines(full))
            {
                var cols = line.Split('\t');
                if (cols.Length >= 2 && !string.IsNullOrEmpty(cols[0]))
                    map[cols[0].Replace('\\', '/')] = cols[1].Trim();
            }
            return map;
        }

        // Fails closed: returns true ONLY when assetPath is explicitly listed in retail-hashes.tsv and its current bytes
        // (plus its .meta bytes when listed) match the extracted retail hash.
        static bool IsUnmodifiedRetailFile(string projectRoot, string assetPath, Dictionary<string, string> retailHashes)
        {
            var norm = assetPath.Replace('\\', '/');
            if (!retailHashes.TryGetValue(norm, out var expected))
                return false;
            var full = Path.Combine(projectRoot, norm.Replace('/', Path.DirectorySeparatorChar));
            if (!File.Exists(full)) return false;
            if (!string.Equals(ComputeSha256(full), expected, StringComparison.OrdinalIgnoreCase))
                return false;
            if (retailHashes.TryGetValue(norm + ".meta", out var expectedMeta))
            {
                var fullMeta = full + ".meta";
                if (!File.Exists(fullMeta) || !string.Equals(ComputeSha256(fullMeta), expectedMeta, StringComparison.OrdinalIgnoreCase))
                    return false;
            }
            return true;
        }

        static string ComputeSha256(string fullPath)
        {
            using (var sha = SHA256.Create())
            using (var fs = File.OpenRead(fullPath))
                return BitConverter.ToString(sha.ComputeHash(fs)).Replace("-", "").ToLowerInvariant();
        }

        static int RestoreBackupDir(string projectRoot, string backupDir)
        {
            if (string.IsNullOrEmpty(backupDir) || !Directory.Exists(backupDir)) return 0;
            int restored = 0;
            int failures = 0;
            var ready = Path.Combine(backupDir, "READY");
            var manifestPath = Path.Combine(backupDir, "manifest.tsv");
            if (File.Exists(ready) && File.Exists(manifestPath))
            {
                var filesDir = Path.Combine(backupDir, "files");
                foreach (var line in File.ReadAllLines(manifestPath))
                {
                    var cols = line.Split('\t');
                    if (cols.Length < 2) continue;
                    var bak = Path.Combine(filesDir, $"{cols[0]}.bak");
                    var dst = Path.Combine(projectRoot, cols[1].Replace('/', Path.DirectorySeparatorChar));
                    if (!File.Exists(bak))
                    {
                        Debug.LogError($"UCU Map Kit: Hydration restore missing backup {bak} for {cols[1]}; keeping {backupDir} on disk.");
                        failures++;
                        continue;
                    }
                    try
                    {
                        Directory.CreateDirectory(Path.GetDirectoryName(dst));
                        var tmp = dst + ".restore.tmp";
                        File.Copy(bak, tmp, true);
                        if (File.Exists(dst))
                            File.Replace(tmp, dst, null);
                        else
                            File.Move(tmp, dst);
                        restored++;
                    }
                    catch (Exception e)
                    {
                        Debug.LogError($"UCU Map Kit: Hydration restore failed for {cols[1]}: {e.Message}");
                        failures++;
                    }
                }
            }
            if (failures == 0)
            {
                Directory.Delete(backupDir, true);
                var parent = Path.GetDirectoryName(backupDir);
                if (!string.IsNullOrEmpty(parent) && Directory.Exists(parent) && Directory.GetFileSystemEntries(parent).Length == 0)
                    Directory.Delete(parent);
            }
            if (restored > 0)
                Debug.Log($"UCU Map Kit: Restored {restored} file(s) from hydration backup.");
            return restored;
        }

        static void DeleteStubDir(string projectRoot, string stubAssetDir)
        {
            if (string.IsNullOrEmpty(stubAssetDir)) return;
            var disk = Path.Combine(projectRoot, stubAssetDir.Replace('/', Path.DirectorySeparatorChar));
            if (Directory.Exists(disk)) Directory.Delete(disk, true);
            if (File.Exists(disk + ".meta")) File.Delete(disk + ".meta");
            var parent = Path.Combine(projectRoot, StubRoot.Replace('/', Path.DirectorySeparatorChar));
            if (Directory.Exists(parent) && Directory.GetFileSystemEntries(parent).Length == 0)
            {
                Directory.Delete(parent);
                if (File.Exists(parent + ".meta")) File.Delete(parent + ".meta");
            }
        }
    }
}
