// Steadfast is a fast and high-quality graphical overhaul for Minecraft (JE)
// Copyright (C) 2026 coderbot
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
// 
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

// Modified 2026-09-13 by Remiiil1a for Firmament - v0.1 (edit of coderbot's Steadfast).

// With Voxy, we can assume that textureGather is available, as the shader we
// are patched into requires GLSL version 460 (OpenGL 4.6), but textureGather is
// core (not an extension) in OpenGL 4.0. This is nice, because we otherwise
// can't actually explicitly enable an extension in Voxy because it requires
// an #extension directive in the middle of the shader.
#define MC_GL_ARB_texture_gather

// Voxy hands this program only the uniforms that voxy.json lists in its
// "uniforms" array, and it hands over every one of them by name - so a uniform
// this file's includes declare but that the array does not name is not an error.
// It is declared, it compiles, and it reads zero for the whole frame.
//
// That is worth knowing before adding anything to the chain below: a missing
// name looks exactly like a feature that does not work, and only on Voxy's
// terrain. rainStrength was missing that way, which left the sun, the moon and
// the stars in the water's reflection at full strength through a thunderstorm -
// while the same water drawn by the game itself faded them out correctly, since
// an ordinary program is given every uniform it declares.
//
// So: when this chain starts reading a new uniform, add it to that array in the
// same change. See BATCH_LOG.md 124.
#define EXTERNALLY_DEFINED_UNIFORMS
#define NO_HELD_BLOCK_LIGHTING

// The lightmap, which this program gets through voxy.json rather than from the
// uniforms this pack declares for itself - see the note where the lightmap is
// declared in environment/lighting/diffuse.glsl, and "lightmap" in the samplers
// map of voxy.json. It is what lets level-of-detail terrain be lit in the same
// color as the blocks beside it, which is the whole of why it is asked for.
#define VOXY_LIGHTMAP

// Water absorption configuration, has wide-reaching impacts across the codebase
// Uniforms: none
#include "/environment/water/absorption_settings.glsl"

// Water absorption, if being done with the refraction-assisted method.
// Uniforms: none
#include "/environment/water/absorption.glsl"

// Whether to freeze animations (useful for testing).
//#define FREEZE_ANIMATION_TIMER
#ifdef FREEZE_ANIMATION_TIMER
	float timeSeconds = 500.0;
#else
	float timeSeconds = frameTimeCounter;
#endif

#include "/environment/materialIDs.glsl"

#include "/environment/lighting/diffuse.glsl"

layout(location = 0) out vec4 out0;
layout(location = 1) out vec2 out1;

// ⚠️ THE VOXY PATCH TEMPLATE CALLS `FogV2` AND `SkyColor` IN ITS OPAQUE VARIANT TOO (batch 935).
//
// Its injected block does `FogV2(voxySkyFogStrength, …)` and `SkyColor(normalize(cameraRelativePos))`
// with no idea which variant it is in, and both of those live in fog.glsl and sky.glsl - which
// used to be included only under `TRANSLUCENT` below. So the OPAQUE patch was assembled without
// them and could never compile; the duplicate-declaration error that b928 introduced merely
// failed it earlier and hid this one. `_chain/_checks/_voxy_typecheck.py` is what sees it: the
// chain never compiles this program because the mod assembles it, not Iris.
//
// The guard is `EXTERNALLY_DEFINED_UNIFORMS` (this file) plus `!TRANSLUCENT`, so the translucent
// variant still gets them from its own block and no file is included twice.
#if defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(TRANSLUCENT)
	#include "/environment/fog.glsl"
	#include "/environment/sky.glsl"
#endif

// ⚠️ ASK FOR THE CLOUD MAP (batch 936). The panorama reader's own note says a Voxy build "is
// handed no samplers at all" gets the stub - and that is exactly why this pack's LOD water showed
// a cloudless sky while the near water showed the layer: `CLOUD_PANORAMA_READ` was raised by
// lit.fsh and composite1.fsh only. colortex9 is added to voxy.json's samplers in the same batch,
// so the mod binds it; the declaration in cloud_panorama.glsl is itself guarded by
// `!defined(EXTERNALLY_DEFINED_UNIFORMS)`, so this program takes the mod's binding without a
// second declaration.
#define CLOUD_PANORAMA_READ

// The hand test TranslucentLighting makes at the end of its traces lives in
// translucent.glsl, behind !defined(EXTERNALLY_DEFINED_UNIFORMS): the pair of
// depth buffers it compares is not this program's to name - its opaque depth
// is the mod's own texture, with different meaning - so the test is compiled
// out here and every hit stands, which is the answer the test gives where it
// does not fire. The constant is declared beside the include because the
// macro expansion names it, and a name has to exist for the expansion to
// substitute.
#define handFade 1.0

#if defined(TRANSLUCENT)
	#define opaqueDepth vxDepthTexOpaque
	#define projectionMatrix vxProj
	#define inverseProjectionMatrix vxProjInv

	// Sky reflection
	#include "/environment/fog.glsl"
	#include "/environment/sky.glsl"

	// The TBN reconstruction below is the same one the per-face encoding
	// decodes from, so that a water face drawn here and the same face drawn by
	// the terrain programs get the same frame.
	#include "/lib/encoding/face.glsl"

	#include "/environment/lighting/translucent.glsl"
#elif defined(FANCY_TRANSLUCENTS)
	layout(location = 2) out vec4 out2;
#endif

// sRGB to Linear RGB
// Uniforms: none
#include "/lib/srgb.glsl"

#include "/lib/encoding/lightmap.glsl"

void voxy_emitFragment(VoxyFragmentParameters parameters) {
	vec3 worldNormal = (float(int(parameters.face) & 1) * 2.0 - 1.0) * vec3(
		uint((parameters.face >> 1) == 2),
		uint((parameters.face >> 1) == 0),
		uint((parameters.face >> 1) == 1)
	);

	vec4 surfaceColor =
		SrgbToLinear(parameters.sampledColour * parameters.tinting);
	uint materialID = DecodeMaterialID(parameters.customId);

	// Geometry selectors are not applicable on Voxy terrain right now, as the
	// only selector is for diagonal geometry, which is not possible in Voxy.
	if (materialID > 0xFu) {
		materialID = 0u;
	}

	float skyLight = LightMapToLight(parameters.lightMap.y);

	// This fragment's position, rebuilt from its own depth.
	//
	// NOTE: THIS IS NO LONGER A SENTINEL, and batch 848 is why (batch 847's
	// numbering is the DH half of the same job). The comment here used to say the
	// position was a guard against a future edit because nothing read it - and
	// that stopped being true when the cloud shadow started reading it. The shadow
	// is multiplied into the direct light inside DirectLighting, which this program
	// calls, so it asks for the fragment's world position; a sentinel of 1e6 put
	// that position a million blocks away, where the cloud layer is not, and the
	// shadow came back as 1.0 for every Voxy pixel. That is why Voxy terrain had no
	// cloud shadow while Distant Horizons terrain did.
	//
	// NOTE: The depth is Voxy's own, so the projection is vxProjInv - the same pair
	// the translucent branch below already used. The reconstruction is the one
	// batch 841 established: the ray through the 3x3, the origin from the fourth
	// column, cameraPosition on top.
	//
	// NOTE: vxProjInv BY NAME, NOT inverseProjectionMatrix (batch 849). That macro
	// is only defined inside `#if defined(TRANSLUCENT)` further up, so using it
	// here made the OPAQUE program fail to compile - and a Voxy program that fails
	// to compile is not a shader with one wrong pixel, it is Voxy falling back to
	// its own unpatched pipeline, which is the washed-out distant terrain in the
	// author's screenshot. vxProjInv is in voxy.json for both programs, so naming
	// it directly works in both.
	vec3 ndcPos = gl_FragCoord.xyz * vec3(windowToNdc, 2.0) - 1.0;
	vec4 viewPosH = vxProjInv * vec4(ndcPos, 1.0);
	vec3 viewPos = viewPosH.xyz / viewPosH.w;
	vec3 cameraRelativePos =
		(gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;

	vec4 fragmentColor = vec4(DiffuseLighting(SurfaceFragment(
		// The fragment's position relative to the camera, in world axes.
		cameraRelativePos,
		// The coloured light field's sample position. The same value, because this
		// program has no vertex-stage position to offer - Voxy's vertices do not go
		// through this pack's vertex shaders. The field is not compiled into this
		// translation unit (COLORED_LIGHTS is a #define in
		// environment/lighting/light_colors.glsl, which this chain does not
		// include), so nothing reads it today; passing the real position rather
		// than a sentinel means a future edit that does read it gets the right
		// answer instead of a value chosen to be obviously wrong.
		cameraRelativePos,
		// The linear RGB color of the surface at this position, including all
		// AO and tinting.
		surfaceColor.rgb,
		// The predefined material ID of this fragment.
		materialID,
		// The normal vector of the surface where this fragment is, in
		// world-space.
		worldNormal,
		// The geometric normal, which is the same value here: this program has
		// no material maps, so there is no normal map to differ from it. The
		// field is sampled along this one - see SurfaceFragment.geometricNormal.
		worldNormal,
		// Where this fragment sits in the lightmap, which is where the color of
		// its block light comes from.
		parameters.lightMap,
		// The sky light strength, where 1 is light level 15 and 0 is no light.
		skyLight,
		// The block light strength, where 1 is light level 15 and 0 is no
		// light.
		LightMapToLight(parameters.lightMap.x),
		// The held light strength, where 1 is light level 15 and 0 is no light.
		0.0
	)), surfaceColor.a);


	#if defined(TRANSLUCENT)
		// NOTE: The position and view position are rebuilt above, before the
		// diffuse call, because the cloud shadow needs them there (batch 848).
		// This branch used to rebuild them itself.

		if (materialID == WATER) {
			fragmentColor = vec4(0.0);
		}

		float reflectionStrength = materialID == WATER ? 1.0 : 0.0;

		// Voxy's vertices are not put through this pack's vertex shaders, so
		// there is no per-face encoding to read a frame out of. The faces it
		// does emit are all lined up with the world's axes, so a frame derived
		// from the face normal is as good as the geometry's own would be - and
		// it is derived the same way the vertex stage falls back for geometry
		// that carries no tangent (see lit.vsh), which keeps the two paths
		// agreeing on the same face.
		mat2x3 voxyBasis = OrthonormalBasisOf(
			worldNormal, worldNormal.z >= 0.0 ? 1.0 : -1.0);
		mat3 voxyTBN = mat3(voxyBasis[0], voxyBasis[1], worldNormal);

		// Voxy terrain has no material data of its own, so it passes the neutral
		// material and the face normal, which leaves water and ice here exactly
		// as they were.
		fragmentColor = TranslucentLighting(
			fragmentColor,
			worldNormal,
			voxyTBN,
			cameraRelativePos,
			viewPos,
			reflectionStrength,
			skyLight,
			materialID,
			PbrNone(),
			worldNormal
		);
	#endif

	// ⚠️ THE WET DARKENING REACHES LOD TERRAIN HERE (batch 936). `PBR_SURFACE` is never defined for
	// this program - it needs PBR_ATLAS or PBR_MATERIALS_ANY_TEXTURE and Voxy has neither - so the
	// wetting block in lit.fsh does not compile at all, and the author saw near terrain darken in
	// rain while the far terrain did not. Only the darkening is honest here: there is no roughness
	// to lower and no material for a reflection to describe, so this does not pretend to gloss.
	//
	// ⚠️ AND NOT ON WATER (batch 942). b936 wrote this once, outside the variant test, so the
	// translucent program - which draws the LOD's water, ice and glass - ran it too, on top of the
	// whole TranslucentLighting result. That is not what the sample program does: lit.fsh applies
	// the same factor to the surface's LIGHTING, inside diffuse.glsl, before TranslucentLighting
	// adds a reflection on top (`diffuse.glsl:1210` and `:1410`). Applying it afterwards darkens
	// the reflection as well, so the LOD's water went 45% darker in rain while the near water only
	// lost its diffuse - the author's question was exactly this, and it is water's REFLECTION that
	// is the visible part of a water surface. Water is not a wet surface either way.
	#if defined(PBR_RAIN_WETTING)
		float voxyWetDarkening =
			PbrRainWetAmount(skyLight) * PBR_RAIN_WET_DARKENING;
		#if defined(TRANSLUCENT)
			if (materialID != WATER) {
				fragmentColor.rgb *= 1.0 - voxyWetDarkening;
			}
		#else
			fragmentColor.rgb *= 1.0 - voxyWetDarkening;
		#endif
	#endif

	out0 = fragmentColor;

	// Batch 650: the water mask travels with the skylight, and this is what the
	// reference packs do for LOD terrain in their own way - the material channel is
	// written by the Voxy programs themselves, because nothing else can know what a
	// Voxy pixel is.
	//
	// Batch 657 took the branch that used to be here out again. It said "the
	// translucent pass is water" without asking anything, which was a reasonable
	// guess for a mask the screen-space shadow read - but that shadow was removed
	// altogether in batch 660, and the mask's one remaining consumer is the
	// volumetric fog. Guessing on the fog's behalf is not worth the risk, so the
	// decoded material id is the only test, exactly as it was before the guess.
	out1 = vec2(skyLight, materialID == WATER ? 1.0 : 0.0);

	#if defined(FANCY_TRANSLUCENTS) && !defined(TRANSLUCENT)
		out2 = fragmentColor;
	#endif
}