Shader "BattleTech Mech Standard"
{
	Properties
	{
		_Color ("Color", Color) = (1,1,1,1)
		_MainTex ("Albedo", 2D) = "white" {}
		_Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
		_Glossiness ("Smoothness", Range(0,1)) = 0.5
		_GlossMapScale ("Smoothness Scale", Range(0,1)) = 1
		[Enum(Metallic Alpha,0,Albedo Alpha,1)] _SmoothnessTextureChannel ("Smoothness texture channel", Float) = 0
		[Gamma] _Metallic ("Metallic", Range(0,1)) = 0
		_Reflectance ("Reflectance", Range(0,1)) = 0.5
		_MetallicGlossMap ("Metallic", 2D) = "white" {}
		_BumpScale ("Scale", Float) = 1
		_BumpMap ("Normal Map", 2D) = "bump" {}
		_Parallax ("Height Scale", Range(0.005,0.08)) = 0.02
		_ParallaxMap ("Height Map", 2D) = "black" {}
		_OcclusionStrength ("Strength", Range(0,1)) = 1
		_OcclusionMap ("Occlusion", 2D) = "white" {}
		_EmissionColor ("Color", Color) = (0,0,0,1)
		_EmissionMap ("Emission", 2D) = "white" {}
		_DetailMask ("Detail Mask", 2D) = "white" {}
		_DetailAlbedoMap ("Detail Albedo x2", 2D) = "grey" {}
		_DetailNormalMapScale ("Scale", Float) = 1
		_DetailNormalMap ("Normal Map", 2D) = "bump" {}
		_DamageAlbedoMap ("Damage Albedo", 2D) = "grey" {}
		_DamageNormalMap ("Damage Normal", 2D) = "bump" {}
		[Enum(UV0,0,UV1,1)] _UVSec ("UV Set for secondary textures", Float) = 0
		[Enum(UV0,0,UV1,1)] _UVSecMask ("UV Set for detail mask texture", Float) = 0
		[HideInInspector] _Mode ("__mode", Float) = 0
		[HideInInspector] _SrcBlend ("__src", Float) = 1
		[HideInInspector] _DstBlend ("__dst", Float) = 0
		[HideInInspector] _ZWrite ("__zw", Float) = 1
		[MaterialToggle(_OVERLAY_DOWNMOSS)] _Downmoss ("___moss", Float) = 0
		[MaterialToggle(_OVERLAY_UPMOSS)] _Upmoss ("___moss", Float) = 0
		_MatID ("Material Type", Float) = 1
		[PerRendererData] _Heat ("Mech Heat", Float) = 0
		[PerRendererData] _EmblemMap ("Emblem", 2D) = "black" {}
		[PerRendererData] _PaintScheme ("Paint Scheme", 2D) = "black" {}
		[PerRendererData] _PaintColor1 ("Color 1", Color) = (1,1,1,1)
		[PerRendererData] _PaintColor2 ("Color 2", Color) = (1,1,1,1)
		[PerRendererData] _PaintColor3 ("Color 3", Color) = (1,1,1,1)
		_PaintSchemeOverride ("Paint Scheme Override", 2D) = "black" {}
		[PerRendererData] _PaintSmoothness1 ("P1S", Range(0,1)) = 0.5
		[PerRendererData] _PaintSmoothness2 ("P2S", Range(0,1)) = 0.5
		[PerRendererData] _PaintSmoothness3 ("P3S", Range(0,1)) = 0.5
		[PerRendererData] _PaintMetal1 ("P1M", Range(0,1)) = 0
		[PerRendererData] _PaintMetal2 ("P2M", Range(0,1)) = 0
		[PerRendererData] _PaintMetal3 ("P3M", Range(0,1)) = 0
		[PerRendererData] _PaintWear ("Paint Wear", Range(0,1)) = 0.5
		[HideInInspector] _SelectedID ("selected", Float) = 1
		[HideInInspector] _SelectedIntensity ("highlight intensity", Float) = 0
		[HideInInspector] _StippleAlpha ("Stipple Alpha", Float) = 1
		[MaterialToggle(_WEAPON)] _IsWeapon ("In Weapon", Float) = 0
		[MaterialToggle(_SPECIAL)] _IsSpecial ("Is Special", Float) = 0
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		LOD 300

		HLSLINCLUDE
		#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

		TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
		TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
		TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
		TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
		TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
		TEXTURE2D(_PaintScheme); SAMPLER(sampler_PaintScheme);
		TEXTURE2D(_EmblemMap); SAMPLER(sampler_EmblemMap);
		TEXTURE2D(_DamageAlbedoMap); SAMPLER(sampler_DamageAlbedoMap); float4 _DamageAlbedoMap_ST;
		TEXTURE2D(_DamageNormalMap); SAMPLER(sampler_DamageNormalMap);

		float4 _Color;
		float4 _EmissionColor;
		float4 _PaintColor1, _PaintColor2, _PaintColor3;
		half _Cutoff, _Glossiness, _GlossMapScale, _SmoothnessTextureChannel;
		half _Metallic, _BumpScale, _OcclusionStrength, _UVSec;
		half _PaintSmoothness1, _PaintSmoothness2, _PaintSmoothness3;
		half _PaintMetal1, _PaintMetal2, _PaintMetal3;
		half _Heat, _StippleAlpha, _IsWeapon;

		void ApplyMechDissolveClip(float2 positionCSxy, half alpha)
		{
			#if defined(_DISSOLVE_FADE)
			float noise = frac(52.9829189 * frac(dot(positionCSxy, float2(0.06711056, 0.00583715))));
			clip(_StippleAlpha - noise);
			#else
			if (_StippleAlpha < 0.999)
			{
				float noise = frac(52.9829189 * frac(dot(positionCSxy, float2(0.06711056, 0.00583715))));
				clip(_StippleAlpha - noise);
			}
			#endif
			BTAlphaClip(alpha, _Cutoff);
		}

		// u7-classbit-2: retail's TEXCOORD10 (tools/shader-recovery/g8-bundle/script/staged/BattleTech Mech Standard.shader, DEFERRED pass). The 24 DEFERRED
		// vertex programs without _DAMAGEDFULL copy COLOR0 into it, the 24 with it write 0, and that is the only difference in each pair (e.g. vs_6afd3130 :29222
		// vs vs_36d6ccd2). MechMeshMerge.CombineInfo writes the colour: rgba 0 on "dmg" meshes, else 1, then g = the vertex's height in the mech (bottom 0, top 1).
		// .x weights the damage textures, .y feeds the heat mask and G1.w. No retail pixel program varies with _DAMAGEDFULL, so here it is a dynamic branch
		// (declared only in the G-buffer pass, so it is read only there: inside the _DAMAGED block below and in fragGBuffer).

		void SampleMechSurface(BTVaryings i, out SurfaceData s)
		{
			s = (SurfaceData)0;
			// u7-classbit-2 (Sam D-20261203-14 A): retail's damage path, from the DEFERRED programs ps_95bcf65bd7a8ffe4 (mech; _DAMAGED _METALLICGLOSSMAP
			// _NORMALMAP, :115627-115742) and ps_edafa2bbd2fecf7b (weapon, :121577), replacing UCU's keyword-less (1 - color.a) / uv0 / albedo*dmg*2 blend.
			// Retail FORWARD has no damage (0 damage samples in the pass), so only passes that declare _DAMAGED (the G-buffer pass) take it.
			// Under _DAMAGED the DEFERRED vertex programs put uv0 * _DamageAlbedoMap_ST in v1.zw (24 of 24, e.g. :29253; MechMeshMerge sets the scale to 6);
			// both damage maps sample there. Weight = damage albedo alpha * (1 - TEXCOORD10.x) (:115663-115666).
			#if defined(_DAMAGED)
			float2 uvD = TRANSFORM_TEX(i.uv0, _DamageAlbedoMap);
			half4 dmgAlbedo = SAMPLE_TEXTURE2D(_DamageAlbedoMap, sampler_DamageAlbedoMap, uvD);  // :115663 r1 = _DamageAlbedoMap.Sample(v1.zw)
			half vcR = _DAMAGEDFULL ? 0.0h : half(i.color.x);                                      // TEXCOORD10.x: COLOR0.r, 0 under _DAMAGEDFULL
			half dmgW = dmgAlbedo.a * (1.0 - vcR);                                                 // :115665-115666 r0.w = r1.w * (1 - v9.x)
			#endif
			float2 uv = TRANSFORM_TEX(i.uv0, _MainTex);
			float2 uvB = TRANSFORM_TEX(i.uv0, _BumpMap);
			float2 uvSec = lerp(i.uv0, i.uv1, step(0.5, _UVSec));

			half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
			half3 albedo = tex.rgb * _Color.rgb;
			half alpha = tex.a * _Color.a;
			half smoothness = _Glossiness;
			half metallic = _Metallic;

			#if defined(_METALLICGLOSSMAP)
			half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
			metallic = mg.r;
			smoothness = lerp(mg.a, tex.a, step(0.5, _SmoothnessTextureChannel)) * _GlossMapScale;
			#endif

			half occlusion = lerp(1.0, SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g, _OcclusionStrength);

			#if !defined(_WEAPON)
			if (_IsWeapon < 0.5)
			{
				// Retail paint block, transliterated from the recovered program (tools/shader-recovery/g8-bundle/script/staged/BattleTech Mech Standard.shader,
				// DEFERRED pass ps_929ba15c1c4df878, :31539-31585; the no-gloss-map twins ps_2898eea5fb87cdcf and ps_dcb4f8a28c1fba91 differ only in that the
				// base metallic and smoothness are _Metallic and _Glossiness). Retail -> here: r0.xyz albedo, r2 ps, r3.x/r3.w base metal/smoothness,
				// r0.y smoothness, r0.z metallic, r1.w emblem.a. Every retail line number below is in that file.
				half4 ps = SAMPLE_TEXTURE2D(_PaintScheme, sampler_PaintScheme, uv);                       // :31549 r2 = _PaintScheme.Sample(v1.xy)
				half baseSmoothness = smoothness;                                                         // :31564 r3.w (the gloss map's smoothness, else _Glossiness)
				half lum = dot(albedo, half3(0.2126, 0.7152, 0.0722));                                    // :31541 r0.w = dot(r0.xyz, float3(0.2126,0.7152,0.0722)); r0.xyz = _Color * tex (:31540)
				lum = lum * 4.0 + 1.0;                                                                    // :31542 r0.w = r0.w * 4 + 1
				half paintA = 0.2 * lum;                                                                  // :31543 r1.x = 0.2 * r0.w
				half paintB = -lum * 0.2 + 1.0;                                                           // :31544 r0.w = -r0.w * 0.2 + 1
				albedo = lerp(albedo, _PaintColor1.rgb * (_PaintColor1.a * paintB + paintA), ps.b);       // :31546,:31548,:31550 layer 1 by ps.z
				albedo = lerp(albedo, _PaintColor2.rgb * (_PaintColor2.a * paintB + paintA), ps.g);       // :31545,:31551,:31552 layer 2 by ps.y
				albedo = lerp(albedo, _PaintColor3.rgb * (_PaintColor3.a * paintB + paintA), ps.r);       // :31547,:31553,:31554 layer 3 by ps.x
				#if defined(_DAMAGED)
				albedo = dmgW * (dmgAlbedo.rgb - albedo) + albedo;                                         // :115664,:115667 r0.xyz = r0.w * (r1.xyz - r0.xyz) + r0.xyz
				#endif
				half4 emblem = SAMPLE_TEXTURE2D(_EmblemMap, sampler_EmblemMap, uv);                       // :31555 r1 = _EmblemMap.Sample(v1.xy)
				albedo = lerp(albedo, emblem.rgb, emblem.a);                                              // :31556,:31557 o0.xyz = r1.www * (r1.xyz - r0.xyz) + r0.xyz
				half paintSmooth = lerp(smoothness, _PaintSmoothness1, ps.b);                             // :31565,:31566 r0.yz = r2.zz * (P1 - base) + base
				half paintMetal = lerp(metallic, _PaintMetal1, ps.b);
				paintSmooth = lerp(paintSmooth, _PaintSmoothness2, ps.g);                                 // :31567-31569 layer 2 by ps.y
				paintMetal = lerp(paintMetal, _PaintMetal2, ps.g);
				paintSmooth = lerp(paintSmooth, _PaintSmoothness3, ps.r);                                 // :31570-31572 layer 3 by ps.x
				paintMetal = lerp(paintMetal, _PaintMetal3, ps.r);
				half paintLift = saturate(paintSmooth * (2.0 + baseSmoothness) * 0.33333334 + 0.33333334 * baseSmoothness); // :31573-31576 r0.w
				half paintAmount = saturate(ps.b + ps.g + ps.r);                                          // :31578,:31579 r1.x = saturate(r2.z + r2.y + r2.x)
				paintSmooth = lerp(paintSmooth, paintLift, paintAmount);                                  // :31577,:31580 r0.y = r1.x * (r0.w - r0.y) + r0.y
				#if defined(_DAMAGED)
				paintSmooth = dmgW * -paintSmooth + paintSmooth;                                           // :115695 r0.y = r0.w * -r0.y + r0.y
				#endif
				paintMetal = lerp(paintMetal, 0.0, emblem.a);                                             // :31581 r0.z = r1.w * -r0.z + r0.z
				smoothness = lerp(paintSmooth, 0.65, emblem.a);                                           // :31582,:31583 o1.z = r1.w * (0.65 - r0.y) + r0.y
				metallic = paintMetal;                                                                    // :31585 o1.x = r0.z
			}
			#endif

			half3 normalTS = BTUnpackNormal(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uvB), _BumpScale);

			#if defined(_DAMAGED)
			// Retail damage normal, mech and weapon alike (:115706-115723; weapon :121577 takes only this part, no albedo or smoothness term): the base normal
			// r3 = (bump.xy * 2 - 1) * _BumpScale with z = sqrt(1 - |xy|^2) (= UnpackNormalScale), the damage normal unscaled, blended
			// normalize(base.xy + dmg.xy, base.z * dmg.z), then lerped from the base by the damage weight.
			float3 nBase = normalTS;
			float3 nDmg = BTUnpackNormal(SAMPLE_TEXTURE2D(_DamageNormalMap, sampler_DamageNormalMap, uvD), 1.0);  // :115706-115708, z :115711-115714
			float3 nBlend = float3(nBase.xy + nDmg.xy, nBase.z * nDmg.z);                                          // :115709 r2.xy, :115719 r2.z
			nBlend = nBlend * rsqrt(dot(nBlend, nBlend));                                                          // :115720-115721
			normalTS = half3(dmgW * (nBlend - nBase) + nBase);                                                     // :115722-115723
			#endif

			ApplyMechDissolveClip(i.positionCS.xy, alpha);

			half3 emission = half3(0, 0, 0);
			#if defined(_EMISSION)
			emission += SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * _EmissionColor.rgb;
			#endif

			s.albedo = albedo;
			s.alpha = alpha;
			s.metallic = saturate(metallic);
			s.smoothness = saturate(smoothness);
			s.occlusion = occlusion;
			s.normalTS = normalTS;
			s.emission = emission;
		}
		ENDHLSL

		Pass
		{
			Name "UniversalGBuffer"
			Tags { "LightMode"="UniversalGBuffer" }
			ZWrite [_ZWrite]
			ZTest LEqual
			Cull Back

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVertex
			#pragma fragment fragGBuffer
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE
			#pragma multi_compile_fragment _ _METALLICGLOSSMAP
			#pragma multi_compile_fragment _ _EMISSION
			#pragma multi_compile_fragment _ _MECH _WEAPON
			// u7-classbit-2: retail's keywords (MECH DEFERRED `multi_compile _ _DAMAGED` / `_ _DAMAGEDFULL`). HBS sets them at runtime with
			// Material.EnableKeyword on material instances (_DAMAGED: MechMeshMerge.RefreshCombinedMesh(damaged) :523, from MechRepresentation :676/:819;
			// both: MechMeshMerge :264-265/:283-284 explode materials, TurretRepresentation :254-255, VehicleRepresentation :303-304), so multi_compile:
			// a shader_feature variant would be stripped from the bundle. Fragment-only: here they act only in the fragment stage. _DAMAGEDFULL is a dynamic
			// branch (orchestrator decision 2026-12-03): HBS always enables it together with _DAMAGED, so its variants would only add the never-produced
			// _DAMAGEDFULL-without-_DAMAGED state; the branch keeps the output and halves the G-buffer pass's fragment variants (1,152 -> 576).
			#pragma multi_compile_local_fragment _ _DAMAGED
			#pragma dynamic_branch_local_fragment _ _DAMAGEDFULL

			// u7-drefl-combat-2: retail's G1.y heat mask, transliterated from the DEFERRED program (tools/shader-recovery/g8-bundle/script/staged/
			// BattleTech Mech Standard.shader ps_929ba15c1c4df878 :31561-31599): occ = o0.w, metal = o1.x (after the emblem), vertexColorG = v9.y
			// (COLOR0), N = the G-buffer normal, eye = toward the surface (retail v2). Combat deferred reflections turn it into blackbody emission.
			float BTRetailMechHeat(float occ, float metal, float vertexColorG, float3 N, float3 eye)
			{
				float r0x = occ * occ;                          // :31562 r0.x = r0.x * r0.x
				r0x = r0x * -0.899999976 + 1;                   // :31563 r0.x = r0.x * -0.899999976 + 1
				float r0y = metal * 0.5 + 0.5;                  // :31584 r0.y = r0.z * 0.5 + 0.5
				r0x = r0y * r0x;                                // :31586 r0.x = r0.y * r0.x
				r0y = sqrt(vertexColorG);                       // :31587 r0.y = sqrt(v9.y)
				r0x = r0x * r0y;                                // :31588 r0.x = r0.x * r0.y
				float3 v = eye * rsqrt(dot(eye, eye));          // :31589-31591 r0.yzw = v2.xyz * rsqrt(dot(v2.xyz, v2.xyz))
				float3 n = N * rsqrt(dot(N, N));                // :31592-31594 r1.xyz = v5.xyz * rsqrt(dot(v5.xyz, v5.xyz))
				r0y = saturate(dot(n, -v));                     // :31595 r0.y = saturate(dot(r1.xyz, -r0.yzw))
				r0x = r0x * r0y;                                // :31597 r0.x = r0.x * r0.y
				r0y = _Heat * _Heat;                            // :31598 r0.y = _Heat * _Heat
				return r0y * r0x;                               // :31599 o1.y = r0.y * r0.x
			}

			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleMechSurface(input, s);
				half3 normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				// u7-classbit-1: the mech class bits (retail G2.w = 1, BTUrpCommon.hlsl BT_GBUFFER_CLASS_MECH) for Blip, the firing arc, Ice9.
				GBufferFragOutput o = BTGBufferFragmentClass(input, s, normalWS, BT_GBUFFER_CLASS_MECH);
				// After the class call, which packs G1.g = 0 (URP). G1.g carries retail G1.y (BTUrpCommon.hlsl contract): retail's RT1 is RGBA8 sRGB, URP's _GBuffer1 is UNorm, so the shader encodes.
				// u7-classbit-2 (Sam D-20261203-13 A): retail's TEXCOORD10.y (vertex colour g, 0 under _DAMAGEDFULL) feeds the heat mask (sqrt) and G1.w.
				half vertexColorG = _DAMAGEDFULL ? 0.0h : half(input.color.g);
				o.gBuffer1.g = LinearToSRGB(BTRetailMechHeat(s.occlusion, s.metallic, vertexColorG, normalWS, input.positionWS - _WorldSpaceCameraPos.xyz));
				// Retail G1.w = TEXCOORD10.y (MECH DEFERRED o1.w, 2,732 of 2,732 programs); the firing arc reads it (arc * (1 - G1.w) on id 1). Stored linear,
				// as retail's RT1 alpha is (sRGB covers RGB only), in G1.b, which on mech pixels is otherwise the zero skin mask (BTDeferredLights reads skin
				// 0 on BT_GBUFFER_CLASS_MECH).
				o.gBuffer1.b = vertexColorG;
				return o;
			}
			ENDHLSL
		}

		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			Blend [_SrcBlend] [_DstBlend]
			ZWrite [_ZWrite]
			ZTest LEqual
			Cull Back

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVertex
			#pragma fragment fragForward
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE
			#pragma multi_compile_fragment _ _METALLICGLOSSMAP
			#pragma multi_compile_fragment _ _EMISSION
			#pragma multi_compile_fragment _ _MECH _WEAPON

			half4 fragForward(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleMechSurface(input, s);
				half3 normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				return BTForwardFragment(input, s, normalWS);
			}
			ENDHLSL
		}

		Pass
		{
			Name "ShadowCaster"
			Tags { "LightMode"="ShadowCaster" }
			ZWrite On
			ZTest LEqual
			ColorMask 0
			Cull Back

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex vertShadow
			#pragma fragment fragShadow
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE

			struct ShadowVaryings
			{
				float4 positionCS : SV_POSITION;
				float2 uv : TEXCOORD0;
			};

			ShadowVaryings vertShadow(BTAttributes input)
			{
				ShadowVaryings o;
				UNITY_SETUP_INSTANCE_ID(input);
				float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
				float3 normalWS = TransformObjectToWorldNormal(input.normalOS);
				float3 lightDir = GetMainLight().direction;
				o.positionCS = TransformWorldToHClip(ApplyShadowBias(positionWS, normalWS, lightDir));
				#if UNITY_REVERSED_Z
				o.positionCS.z = min(o.positionCS.z, UNITY_NEAR_CLIP_VALUE);
				#else
				o.positionCS.z = max(o.positionCS.z, UNITY_NEAR_CLIP_VALUE);
				#endif
				o.uv = TRANSFORM_TEX(input.uv0, _MainTex);
				return o;
			}

			half4 fragShadow(ShadowVaryings input) : SV_Target
			{
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv);
				ApplyMechDissolveClip(input.positionCS.xy, tex.a * _Color.a);
				return 0;
			}
			ENDHLSL
		}

		Pass
		{
			Name "DepthOnly"
			Tags { "LightMode"="DepthOnly" }
			ZWrite On
			ColorMask 0
			Cull Back

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTVertex
			#pragma fragment fragDepth
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE

			half4 fragDepth(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				ApplyMechDissolveClip(input.positionCS.xy, tex.a * _Color.a);
				return 0;
			}
			ENDHLSL
		}

		Pass
		{
			Name "DepthNormals"
			Tags { "LightMode"="DepthNormals" }
			ZWrite On
			Cull Back

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTVertex
			#pragma fragment fragNormals
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE

			half4 fragNormals(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				ApplyMechDissolveClip(input.positionCS.xy, tex.a * _Color.a);
				half4 nm = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, TRANSFORM_TEX(input.uv0, _BumpMap));
				half3 n = BTTransformNormal(BTUnpackNormal(nm, _BumpScale), input.normalWS, input.tangentWS);
				return half4(n, 0);
			}
			ENDHLSL
		}

		Pass
		{
			Name "Meta"
			Tags { "LightMode"="Meta" }
			Cull Off

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex vertMeta
			#pragma fragment fragMeta
			#pragma multi_compile_fragment _ _ALPHATEST_ON
			#pragma multi_compile_fragment _ _EMISSION

			struct MetaVaryings
			{
				float4 positionCS : SV_POSITION;
				float2 uv : TEXCOORD0;
			};

			MetaVaryings vertMeta(BTAttributes input)
			{
				MetaVaryings o;
				o.positionCS = BTMetaVertex(input);
				o.uv = TRANSFORM_TEX(input.uv0, _MainTex);
				return o;
			}

			half4 fragMeta(MetaVaryings input) : SV_Target
			{
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv);
				BTAlphaClip(tex.a * _Color.a, _Cutoff);
				UnityMetaInput meta;
				meta.Albedo = tex.rgb * _Color.rgb;
				meta.Emission = 0;
				#if defined(_EMISSION)
				meta.Emission = SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, input.uv).rgb * _EmissionColor.rgb;
				#endif
				#ifdef EDITOR_VISUALIZATION
				meta.VizUV = 0;
				meta.LightCoord = 0;
				#endif
				return UnityMetaFragment(meta);
			}
			ENDHLSL
		}

		Pass
		{
			Name "OUTLINE"
			Tags { "LightMode"="BTOutline" }
			ZWrite On
			ZTest LEqual
			Cull Back

			HLSLPROGRAM
			#pragma target 4.0
			#pragma vertex vertOutline
			#pragma fragment fragOutline
			#pragma multi_compile_instancing

			float _SelectedID;
			float _SelectedIntensity;
			float4 _BT_EdgeSettings1;

			struct OutlineVaryings
			{
				float4 positionCS : SV_POSITION;
			};

			OutlineVaryings vertOutline(BTAttributes input)
			{
				OutlineVaryings o;
				UNITY_SETUP_INSTANCE_ID(input);
				o.positionCS = TransformObjectToHClip(input.positionOS.xyz);
				return o;
			}

			half4 fragOutline(OutlineVaryings input) : SV_Target
			{
				float denom = max(1e-5, _BT_EdgeSettings1.w - _BT_EdgeSettings1.z);
				float t = saturate((-_BT_EdgeSettings1.z) / denom);
				float s = 0.5 * (t * t * (3.0 - 2.0 * t));
				float intensity = max(_SelectedIntensity, s);
				clip(intensity - 0.1);
				float alpha = (_SelectedIntensity >= 0.0) ? 1.0 : 0.0;
				return half4(_SelectedID, intensity, 1.0, alpha);
			}
			ENDHLSL
		}
	}
}
