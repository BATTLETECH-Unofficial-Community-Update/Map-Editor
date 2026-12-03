// UCU Map Kit: strips dead shader variants when Build Mod builds a map bundle, under Unity 7000.0.0a23 + URP 17.7 Deferred+.
// This is UCU's Project/Assets/Editor/RetailShaderVariantStripper.cs (the URP branch) pointed at the kit's shader folders and
// narrowed to the kit's own shaders: the same dead-keyword list, the per-pragma and retail-material tables, the DeferredPlus
// collapsing and the refusal to empty a pass. The rules and their per-row basis are UCU's (.hermes/reports/d3-visual-fix-38/
// stripper-rows.md, d3-visual-fix-45/stripper/stripper-rows.md); the kit ships the same URP rewrites of the retail shaders, so
// the same keywords are dead here. It needs no data file: the tables are in this file.
using System;
using System.Collections.Generic;
using UnityEditor;
using UnityEditor.Build;
using UnityEditor.Rendering;
using UnityEngine;
using UnityEngine.Rendering;

namespace UCU.MapKit
{
    public sealed class KitShaderVariantStripper : IPreprocessShaders
    {
        const string PackageRoot = "Packages/com.ucu.mapkit";
        const string RecoveredRoot = PackageRoot + "/Shaders/Resources/hbs-shaders/";
        // The synced URP rewrites of the game's own shaders (BTDeferredLights, BTFinalComposite, BTGBufferRetailView, BTCloudCookie)
        // and the BundleShims live here; Shaders/URP/ holds only the BTUrp*.hlsl includes and the two computes.
        const string UrpShadersRoot = PackageRoot + "/Shaders/Resources/urp-shaders/";
        const string LogTag = "[KitVariants]";

        const string KwAdditionalLights = "_ADDITIONAL_LIGHTS";
        const string KwAdditionalLightShadows = "_ADDITIONAL_LIGHT_SHADOWS";
        const string KwClusterLightLoop = "_CLUSTER_LIGHT_LOOP";
        const string KwMainLightShadows = "_MAIN_LIGHT_SHADOWS";
        const string KwMainLightShadowsCascade = "_MAIN_LIGHT_SHADOWS_CASCADE";
        const string KwMainLightShadowsScreen = "_MAIN_LIGHT_SHADOWS_SCREEN";
        const string KwSoftShadows = "_SHADOWS_SOFT";
        const string KwSoftShadowsLow = "_SHADOWS_SOFT_LOW";
        const string KwSoftShadowsMedium = "_SHADOWS_SOFT_MEDIUM";
        const string KwSoftShadowsHigh = "_SHADOWS_SOFT_HIGH";
        const string KwMac = "MAC";
        const string KwLightQualHigh = "_LIGHTQUAL_HIGH";
        const string KwLightQualMed = "_LIGHTQUAL_MED";
        const string KwLightQualLow = "_LIGHTQUAL_LOW";
        const string KwAlphaTestOn = "_ALPHATEST_ON";
        const string KwAlphaPremultiplyOn = "_ALPHAPREMULTIPLY_ON";
        const string KwEmission = "_EMISSION";
        const string KwMetallicGlossMap = "_METALLICGLOSSMAP";
        const string KwNormalMap = "_NORMALMAP";
        const string KwVertexBlend = "_VERTEX_BLEND";
        const string KwPortrait = "_PORTRAIT";

        const string PassUniversalGBuffer = "UniversalGBuffer";
        const string PassUniversalForward = "UniversalForward";

        // Proven dead for UCU Unity 7 Standalone Windows URP (the kit copies the same pipeline assets: UCU_URP_Asset.asset,
        // UCU_DeferredPlus_Renderer.asset, UCU_Portrait_Forward_Renderer.asset). A keyword stays here only if no live pass that
        // declares it reads it in the project's own text, no C# or material enables it. Basis per row: UCU's
        // .hermes/reports/d3-visual-fix-38/stripper-rows.md.
        static readonly HashSet<string> DeadKeywords = new HashSet<string>(StringComparer.Ordinal)
        {
            // BiRP-only lighting/shadow/pipeline keywords (never set by URP 17.7.0)
            "DIRECTIONAL", "DIRECTIONAL_COOKIE", "POINT", "POINT_COOKIE", "SPOT", "SHADOWS_CUBE", "SHADOWS_DEPTH",
            "SHADOWS_SOFT", "UNITY_HDR_ON",

            // Baked/dynamic lightmap keywords (UCU uses Surface Cache GI + ambientProbe)
            "LIGHTMAP_ON", "DIRLIGHTMAP_COMBINED", "LIGHTMAP_SHADOW_MIXING", "SHADOWS_SHADOWMASK", "_MIXED_LIGHTING_SUBTRACTIVE",

            // Unity built-in fog (m_Fog: 0 in every scene; SkyScattering sets RenderSettings.fog = false; UCU renders volumetric
            // fog via BTFogScatteringFeature)
            "FOG_LINEAR", "FOG_EXP", "FOG_EXP2",

            // Linear color space only (ProjectSettings.asset m_ActiveColorSpace: 1)
            "UNITY_COLORSPACE_GAMMA",

            // URP 17.7.0 features disabled in the pipeline and renderer assets
            "_MAIN_LIGHT_SHADOWS_SCREEN",       // No ScreenSpaceShadows RendererFeature
            "_ADDITIONAL_LIGHTS_VERTEX",        // m_AdditionalLightsRenderingMode: 1 (PerPixel)
            "_REFLECTION_PROBE_BLENDING",       // m_ReflectionProbeBlending: 0, m_GPUResidentDrawerMode: 0
            "_REFLECTION_PROBE_BOX_PROJECTION", // m_ReflectionProbeBoxProjection: 0
            "_GBUFFER_NORMALS_OCT",             // m_AccurateGbufferNormals: 0 on both renderers
            "_DBUFFER", "_DBUFFER_MRT1", "_DBUFFER_MRT2", "_DBUFFER_MRT3", // DecalRendererFeature m_Active: 0 (uses BTDecalFeature)
            "_LIGHT_LAYERS", "_WRITE_RENDERING_LAYERS", // m_SupportsLightLayers: 0
            "DEBUG_DISPLAY",                    // No runtime debug display in player builds
            "DOTS_INSTANCING_ON",               // m_GPUResidentDrawerMode: 0
            "PROBE_VOLUMES_L1", "PROBE_VOLUMES_L2", // m_LightProbeSystem: 0 (LightProbes, not APV)
            "EVALUATE_SH_MIXED", "EVALUATE_SH_VERTEX", // m_ShEvalMode: 0 (Auto/PerPixel)
            "STEREO_INSTANCING_ON", "STEREO_MULTIVIEW_ON", "STEREO_CUBEMAP_RENDER_ON", "UNITY_SINGLE_PASS_STEREO", // Standalone PC, no XR/VR
            "_SHADOWS_PCSS",                    // m_MainLightShadowsPCSS: 0, m_AdditionalLightShadowsPCSS: 0
        };

        // Declared #pragma multi_compile* keywords that no program of the pass reads AND that no C# or material enables.
        // Key is "ShaderName" (all passes) or "ShaderName|PassName" (specific pass). Basis per row: UCU's
        // .hermes/reports/d3-visual-fix-38/stripper-rows.md and d3-visual-fix-45/stripper/stripper-rows.md.
        static readonly Dictionary<string, HashSet<string>> DeadPragmaKeywordsByShaderPass =
            new Dictionary<string, HashSet<string>>(StringComparer.Ordinal)
            {
                ["Battletech Decal|BTDeferredDecal"] = new HashSet<string>(StringComparer.Ordinal) { "_EMISSIVEONLY", "_FLIPALPHA", "_NIGHTLIGHT" },
                ["BattleTech Portrait|FORWARD"] = new HashSet<string>(StringComparer.Ordinal) { "_HAIR" },
                ["HBS/Horizon Displacement|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "_WATER_OFF" },
                ["Unlit/BT-ReflectionFog"] = new HashSet<string>(StringComparer.Ordinal) { "_SUNDISK_NONE" },
                ["Unlit/BT-MechFootstep|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "_EMISSIVEONLY", "_FLIPALPHA", "_SIMGAME" },
                ["Space/Planets/PlanetNoiseNormal|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "LIGHTPROBE_SH", "VERTEXLIGHT_ON" },
                ["Space/Planets/BT-PlanetMartian|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "LIGHTPROBE_SH", "VERTEXLIGHT_ON" },
                ["Space/Planets/BT-PlanetGas|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "SHADOWS_SCREEN", "DYNAMICLIGHTMAP_ON", "LIGHTPROBE_SH", "VERTEXLIGHT_ON" },
                ["Space/Planets/BT-PlanetLunar|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "SHADOWS_SCREEN", "DYNAMICLIGHTMAP_ON", "LIGHTPROBE_SH", "VERTEXLIGHT_ON" },
                ["Unlit/BT-FakeSpace|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "SHADOWS_SCREEN", "DYNAMICLIGHTMAP_ON", "LIGHTPROBE_SH", "VERTEXLIGHT_ON" },
                ["Hidden/BT-WaterGbuffer"] = new HashSet<string>(StringComparer.Ordinal) { "SHADOWS_SCREEN" },
                ["Battletech Decal Portrait|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "_DYNAMIC", "_EMISSIVEONLY", "_FLIPALPHA", "_SIMGAME" },
                ["Battletech Decal (UI)|" + PassUniversalForward] = new HashSet<string>(StringComparer.Ordinal) { "_DYNAMIC", "_EMISSIVEONLY", "_FLIPALPHA", "_SIMGAME" },
            };

        // Lever 2A: strictly opaque world shaders rendered exclusively on UCU_DeferredPlus_Renderer (m_RenderingMode: 3,
        // UniversalGBuffer): 0 transparent .mat files in the game project, 0 transparent combos in UCU tools/shader-recovery/retail-shader-variants.tsv,
        // never rendered by UCU_Portrait_Forward_Renderer. Collapse UniversalForward to 1 minimal fallback variant.
        static readonly HashSet<string> DeferredOnlyOpaqueShaders = new HashSet<string>(StringComparer.Ordinal)
        {
            "BT_Vegetation", "BT_Vegetation_Combine", "BT_Vegetation_LOD", "BattleTech Road", "Urban/Urban Cloth",
            "NewTerrain/TerrainScatter", "BattleTech Simgame Standard", "Urban/Urban Building", "Urban/Urban Prop",
            "Urban/Urban Ground Plate", "Terrain/BT-Terrain",
        };

        // Lever 2B: DeferredPlus world shaders that DO have transparent materials and therefore execute UniversalForward on
        // UCU_DeferredPlus_Renderer (clustered, _CLUSTER_LIGHT_LOOP = true), but are never rendered by the portrait forward renderer.
        static readonly HashSet<string> DeferredClusterForwardShaders = new HashSet<string>(StringComparer.Ordinal) { "BattleTech Standard" };

        // Lever 3A: retired BiRP-only shaders with 0 URP callers (replaced by BTFinalCompositeFeature,
        // ScreenSpaceReflectionRendererFeature and BTDeferredLightsFeature). Collapse every pass to 1 fallback.
        static readonly HashSet<string> RetiredBiRpShaders = new HashSet<string>(StringComparer.Ordinal)
        {
            "Hidden/BT-ToneMapping",          // BTPostProcess.cs early-returns under URP; replaced by BTFinalComposite.shader
            "Hidden/BT-DeferredReflections",  // 0 C# references under URP; replaced by ScreenSpaceReflectionRendererFeature
            "Hidden/BT-DeferredShading",      // BTCustomRenderer.cs disables BiRP command buffers under URP
            "Hidden/BT-DrawLights",           // BTCustomRenderer.cs disables BiRP light buffers under URP
        };

        // Lever 3C: material keywords declared in U7 shaders that NEVER appear in UCU tools/shader-recovery/retail-shader-variants.tsv AND appear in 0 .mat
        // files under the game project's Assets/.
        static readonly Dictionary<string, HashSet<string>> RetailUnusedMaterialKeywords =
            new Dictionary<string, HashSet<string>>(StringComparer.Ordinal)
            {
                ["BT_Vegetation"] = new HashSet<string>(StringComparer.Ordinal) { KwEmission, "_STIPPLE_FADE", KwVertexBlend },
                ["BT_Vegetation_Combine"] = new HashSet<string>(StringComparer.Ordinal) { KwEmission, "_STIPPLE_FADE" },
                ["BT_Vegetation_LOD"] = new HashSet<string>(StringComparer.Ordinal) { KwEmission, "_STIPPLE_FADE" },
                ["BattleTech Road"] = new HashSet<string>(StringComparer.Ordinal) { KwAlphaTestOn, KwEmission, "_STIPPLE_FADE", KwVertexBlend },
                ["Urban/Urban Cloth"] = new HashSet<string>(StringComparer.Ordinal) { KwAlphaTestOn, KwEmission, KwMetallicGlossMap, KwNormalMap, KwVertexBlend },
                ["Urban/Urban Ground Plate"] = new HashSet<string>(StringComparer.Ordinal) { KwAlphaTestOn },
            };

        // Per-bundle trim of the game's VFX shaders (mapkit-urp-p3m). The kit embeds them in each map bundle, as the DLC bundles do, and
        // their 13-keyword ladder is about 115k compiles. Six of those keywords are material-only: no C# sets them, only .mat files
        // enable them (.hermes/reports/mapkit-urp-p3/shader-question.md, keyword census). Build Mod sets BundleMaterialKeywords to the
        // union of these six that the bundle's own materials enable; a variant needing one outside that union cannot be drawn by the
        // bundle and is stripped. null (any build that is not Build Mod) trims nothing.
        static readonly HashSet<string> MaterialOnlyVfxKeywords = new HashSet<string>(StringComparer.Ordinal)
        {
            "_BIOME_VFX", "_MULTEMISSIVE", "_STROBE", "_VERTCOLOR", "_VISFOW", "_COUNTEREXPOSURE",
        };
        static readonly HashSet<string> GameVfxShaders = new HashSet<string>(StringComparer.Ordinal)
        {
            "BattleTech/VFX/Alpha", "BattleTech/VFX/AlphaNoLighting",
        };
        public static HashSet<string> BundleMaterialKeywords;

        /// <summary>The material-only VFX keywords the given materials enable (Build Mod's pre-scan).</summary>
        public static HashSet<string> MaterialOnlyKeywordsIn(IEnumerable<Material> materials)
        {
            var used = new HashSet<string>(StringComparer.Ordinal);
            foreach (var m in materials)
                if (m != null)
                    foreach (var k in m.shaderKeywords)
                        if (MaterialOnlyVfxKeywords.Contains(k)) used.Add(k);
            return used;
        }

        static bool NeedsKeywordOutsideBundle(string shaderName, string[] keywords)
        {
            if (BundleMaterialKeywords == null || !GameVfxShaders.Contains(shaderName)) return false;
            foreach (var k in keywords)
                if (MaterialOnlyVfxKeywords.Contains(k) && !BundleMaterialKeywords.Contains(k)) return true;
            return false;
        }

        public int callbackOrder => 0;

        public void OnProcessShader(Shader shader, ShaderSnippetData snippet, IList<ShaderCompilerData> data)
        {
            if (data == null || data.Count == 0 || shader == null)
                return;
            string assetPath = AssetDatabase.GetAssetPath(shader);
            if (string.IsNullOrEmpty(assetPath) ||
                (!assetPath.StartsWith(RecoveredRoot, StringComparison.Ordinal) &&
                 !assetPath.StartsWith(UrpShadersRoot, StringComparison.Ordinal)))
                return;

            int total = data.Count;
            string shaderName = shader.name;
            string passName = snippet.passName ?? string.Empty;
            string passKey = PassKey(shaderName, (int)snippet.pass.SubshaderIndex, (int)snippet.pass.PassIndex);

            bool isGBufferPass = string.Equals(passName, PassUniversalGBuffer, StringComparison.Ordinal);
            bool isForwardPass = string.Equals(passName, PassUniversalForward, StringComparison.Ordinal);

            // Lever 3A (retired BiRP shaders) and Lever 2A (DeferredPlus-only opaque UniversalForward): collapse to 1 minimal
            // fallback variant so the zero-variant guard stays happy and nothing breaks.
            if (RetiredBiRpShaders.Contains(shaderName) ||
                (isForwardPass && DeferredOnlyOpaqueShaders.Contains(shaderName)))
            {
                KeepSingleFallbackVariant(data, passKey, passName, snippet.shaderType);
                return;
            }

            bool stripMac = EditorUserBuildSettings.activeBuildTarget != BuildTarget.StandaloneOSX;
            DeadPragmaKeywordsByShaderPass.TryGetValue(shaderName, out var deadPragmaShader);
            DeadPragmaKeywordsByShaderPass.TryGetValue(shaderName + "|" + passName, out var deadPragmaPass);
            RetailUnusedMaterialKeywords.TryGetValue(shaderName, out var retailUnusedMat);

            // First scan declared keywords across variants in this pass for the combination rules.
            bool passDeclaresShadowRecv = false, passDeclaresAdditionalLights = false, passDeclaresClusterLightLoop = false;
            var variantKeywords = new string[total][];
            for (int i = 0; i < total; i++)
            {
                var kws = data[i].shaderKeywordSet.GetShaderKeywords();
                var names = new string[kws.Length];
                for (int k = 0; k < kws.Length; k++)
                {
                    string name = kws[k].name;
                    names[k] = name;
                    if (!passDeclaresShadowRecv && IsShadowReceiverKeyword(name)) passDeclaresShadowRecv = true;
                    else if (!passDeclaresAdditionalLights && string.Equals(name, KwAdditionalLights, StringComparison.Ordinal)) passDeclaresAdditionalLights = true;
                    else if (!passDeclaresClusterLightLoop && string.Equals(name, KwClusterLightLoop, StringComparison.Ordinal)) passDeclaresClusterLightLoop = true;
                }
                variantKeywords[i] = names;
            }

            var keepFlags = new bool[total];
            int kept = 0;
            for (int i = 0; i < total; i++)
            {
                if (NeedsKeywordOutsideBundle(shaderName, variantKeywords[i]))
                    continue;
                if (ShouldStripVariant(shaderName, variantKeywords[i], stripMac, isGBufferPass, isForwardPass,
                        passDeclaresShadowRecv, passDeclaresAdditionalLights, passDeclaresClusterLightLoop,
                        deadPragmaShader, deadPragmaPass, retailUnusedMat))
                    continue;
                keepFlags[i] = true;
                kept++;
            }

            if (kept == total)
                return;
            if (kept == 0)
            {
                // Never strip a pass down to 0 variants: leave data untouched and log an error.
                Debug.LogError($"{LogTag} {passKey} ({passName}) {snippet.shaderType}: all {total} variants would be stripped; keeping all {total}");
                return;
            }

            int writeIdx = 0;
            for (int i = 0; i < total; i++)
            {
                if (!keepFlags[i]) continue;
                if (writeIdx != i) data[writeIdx] = data[i];
                writeIdx++;
            }
            for (int i = total - 1; i >= kept; i--) data.RemoveAt(i);
            Debug.Log($"{LogTag} {passKey} ({passName}) {snippet.shaderType}: kept {kept} of {total}");
        }

        static void KeepSingleFallbackVariant(IList<ShaderCompilerData> data, string passKey, string passName, ShaderType shaderType)
        {
            int total = data.Count;
            if (total <= 1) return;
            // Prefer the all-off variant (0 keywords), otherwise the variant with fewest keywords.
            int bestIdx = 0, bestLen = int.MaxValue;
            for (int i = 0; i < total; i++)
            {
                int len = data[i].shaderKeywordSet.GetShaderKeywords().Length;
                if (len < bestLen)
                {
                    bestLen = len;
                    bestIdx = i;
                    if (len == 0) break;
                }
            }
            if (bestIdx != 0) data[0] = data[bestIdx];
            for (int i = total - 1; i >= 1; i--) data.RemoveAt(i);
            Debug.Log($"{LogTag} {passKey} ({passName}) {shaderType}: collapsed to 1 fallback of {total}");
        }

        static bool ShouldStripVariant(string shaderName, string[] keywords, bool stripMac, bool isGBufferPass, bool isForwardPass,
            bool passDeclaresShadowRecv, bool passDeclaresAdditionalLights, bool passDeclaresClusterLightLoop,
            HashSet<string> deadPragmaShader, HashSet<string> deadPragmaPass, HashSet<string> retailUnusedMat)
        {
            bool hasAdditionalLights = false, hasAdditionalLightShadows = false, hasClusterLightLoop = false;
            bool hasShadowRecv = false, hasSoftShadows = false;
            int lightQualCount = 0;
            bool hasAlphaTest = false, hasAlphaPremultiply = false, hasEmission = false;
            bool hasMetallicGlossMap = false, hasNormalMap = false, hasVertexBlend = false, hasPortrait = false;

            for (int k = 0; k < keywords.Length; k++)
            {
                string kw = keywords[k];
                if (DeadKeywords.Contains(kw)) return true;
                if (stripMac && string.Equals(kw, KwMac, StringComparison.Ordinal)) return true;
                if (deadPragmaShader != null && deadPragmaShader.Contains(kw)) return true;
                if (deadPragmaPass != null && deadPragmaPass.Contains(kw)) return true;
                if (retailUnusedMat != null && retailUnusedMat.Contains(kw)) return true;

                if (string.Equals(kw, KwAdditionalLights, StringComparison.Ordinal)) hasAdditionalLights = true;
                else if (string.Equals(kw, KwAdditionalLightShadows, StringComparison.Ordinal)) { hasAdditionalLightShadows = true; hasShadowRecv = true; }
                else if (string.Equals(kw, KwClusterLightLoop, StringComparison.Ordinal)) hasClusterLightLoop = true;
                else if (IsMainShadowReceiverKeyword(kw)) hasShadowRecv = true;
                else if (IsSoftShadowKeyword(kw)) hasSoftShadows = true;
                else if (IsLightQualKeyword(kw)) lightQualCount++;
                else if (string.Equals(kw, KwAlphaTestOn, StringComparison.Ordinal)) hasAlphaTest = true;
                else if (string.Equals(kw, KwAlphaPremultiplyOn, StringComparison.Ordinal)) hasAlphaPremultiply = true;
                else if (string.Equals(kw, KwEmission, StringComparison.Ordinal)) hasEmission = true;
                else if (string.Equals(kw, KwMetallicGlossMap, StringComparison.Ordinal)) hasMetallicGlossMap = true;
                else if (string.Equals(kw, KwNormalMap, StringComparison.Ordinal)) hasNormalMap = true;
                else if (string.Equals(kw, KwVertexBlend, StringComparison.Ordinal)) hasVertexBlend = true;
                else if (string.Equals(kw, KwPortrait, StringComparison.Ordinal)) hasPortrait = true;
            }

            // Lever 3B: _LIGHTQUAL_HIGH/_MED/_LOW are mutually exclusive (BTCustomRenderer.cs, PortraitManager.cs).
            if (lightQualCount > 1) return true;
            // ForwardLights.cs: AdditionalLightsPixel requires !m_UseClustering, ClusterLightLoop requires m_UseClustering.
            if (hasAdditionalLights && hasClusterLightLoop) return true;
            // ShaderScriptableStripper.cs: soft shadows do nothing when no shadow receiver keyword is enabled.
            if (passDeclaresShadowRecv && hasSoftShadows && !hasShadowRecv) return true;
            // Only the DeferredPlus renderer (m_UseClustering = true) runs UniversalGBuffer.
            if (isGBufferPass && passDeclaresClusterLightLoop && !hasClusterLightLoop) return true;
            // Lever 2B: DeferredPlus world shaders with transparent materials only run UniversalForward on the DeferredPlus
            // renderer (clustered), never on the portrait forward renderer.
            if (isForwardPass && passDeclaresClusterLightLoop && !hasClusterLightLoop && DeferredClusterForwardShaders.Contains(shaderName)) return true;
            // Additional-light shadows require either per-pixel additional lights or the cluster light loop.
            if (passDeclaresAdditionalLights && hasAdditionalLightShadows && !hasAdditionalLights && !hasClusterLightLoop) return true;

            // Lever 3C: retail-verified structural material rules (0 exceptions across UCU tools/shader-recovery/retail-shader-variants.tsv and the game
            // project's .mat files).
            if (string.Equals(shaderName, "BattleTech Standard", StringComparison.Ordinal))
            {
                if (hasAlphaTest && hasEmission) return true;
                if (hasVertexBlend && (hasAlphaTest || !hasMetallicGlossMap || !hasNormalMap)) return true;
            }
            else if (string.Equals(shaderName, "BattleTech Character Standard", StringComparison.Ordinal))
            {
                if (hasAlphaTest && hasAlphaPremultiply) return true;
                if (hasAlphaPremultiply && (hasEmission || hasMetallicGlossMap || hasNormalMap)) return true;
                if (hasEmission && (!hasMetallicGlossMap || hasAlphaTest)) return true;
                if (hasNormalMap && !hasMetallicGlossMap) return true;
                // _PORTRAIT meshes are opaque/cutout rendered on the non-clustered portrait renderer.
                if (isForwardPass && hasPortrait && hasClusterLightLoop) return true;
            }
            else if (string.Equals(shaderName, "BT_Vegetation", StringComparison.Ordinal) ||
                     string.Equals(shaderName, "BT_Vegetation_LOD", StringComparison.Ordinal))
            {
                if (hasMetallicGlossMap != hasNormalMap) return true;
                if (hasMetallicGlossMap && !hasAlphaTest) return true;
            }
            else if (string.Equals(shaderName, "BT_Vegetation_Combine", StringComparison.Ordinal))
            {
                if (hasMetallicGlossMap != hasNormalMap) return true;
            }
            return false;
        }

        static bool IsMainShadowReceiverKeyword(string kw) =>
            string.Equals(kw, KwMainLightShadows, StringComparison.Ordinal) ||
            string.Equals(kw, KwMainLightShadowsCascade, StringComparison.Ordinal) ||
            string.Equals(kw, KwMainLightShadowsScreen, StringComparison.Ordinal);

        static bool IsShadowReceiverKeyword(string kw) =>
            IsMainShadowReceiverKeyword(kw) || string.Equals(kw, KwAdditionalLightShadows, StringComparison.Ordinal);

        static bool IsSoftShadowKeyword(string kw) =>
            string.Equals(kw, KwSoftShadows, StringComparison.Ordinal) ||
            string.Equals(kw, KwSoftShadowsLow, StringComparison.Ordinal) ||
            string.Equals(kw, KwSoftShadowsMedium, StringComparison.Ordinal) ||
            string.Equals(kw, KwSoftShadowsHigh, StringComparison.Ordinal);

        static bool IsLightQualKeyword(string kw) =>
            string.Equals(kw, KwLightQualHigh, StringComparison.Ordinal) ||
            string.Equals(kw, KwLightQualMed, StringComparison.Ordinal) ||
            string.Equals(kw, KwLightQualLow, StringComparison.Ordinal);

        static string PassKey(string shaderName, int subshader, int pass) => $"{shaderName}|{subshader}|{pass}";
    }
}
