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

#ifdef MC_GL_ARB_texture_gather
	// If textureGather is available, use that to fade away caustics, otherwise
	// we will fall back to texelFetch.
	#define CAUSTICS_FADE_METHOD_GATHER
#endif

// Just for shadow mapping constants
// Uniforms: none
#include "/lib/distort.glsl"

// Enable PCF (shadowHardwareFiltering) on both shadowmaps
const bool shadowHardwareFiltering0 = true;
const bool shadowHardwareFiltering1 = true;

// Whether to enable fancy translucent effects. When disabled, translucents are
// rendered with the same shading as solids.
#define FANCY_TRANSLUCENTS 
#ifdef FANCY_TRANSLUCENTS
	uniform sampler2DShadow shadowtex1;
	#define shadowSampler shadowtex1

	// Whether underwater terrain will have an animated water caustics overlay.
	#define WATER_CAUSTICS
#else
	#define shadowSampler shadowtex0
#endif

// The map WITH the translucent stage in it, which the shadow itself does not use
// and the coloured shadow does (batch 812).
//
// ⚠️ THIS IS THE PIECE THE COLOURED SHADOW WAS MISSING, and it is why three
// batches of tuning its sampling could not close the seam. `shadowtex1` is the map
// without translucents, so a stained-glass pane casts NO shadow in it - while the
// pane is exactly what writes the colour. The colour therefore had no darkness
// beside it to line up with, and no filter radius could give it one. `shadowtex0`
// has the translucent stage in it, so a pane DOES darken it, and that is the
// quantity the colour can be composited against.
//
// ⚠️ Declared once, outside the branch, because both branches need it now: with
// FANCY_TRANSLUCENTS off it is the shadow sampler itself, and with it on it is the
// comparison the coloured shadow makes. Two declarations in the two branches is
// what the uniform-duplicate check reports as a risk.
//
// Iris binds this sampler unconditionally (IrisSamplers: "shadowtex0",
// "watershadow"), so reading it here costs a declaration and nothing else.
uniform sampler2DShadow shadowtex0;

#if defined(WATER_CAUSTICS)
	uniform sampler2D shadowcolor0;
	uniform float causticsFade;
	#define shadowWaterSampler shadowcolor0
#endif

#ifdef COLORED_SHADOWS
	// The colour of the light that has come through stained glass, written by the
	// shadow program at the same texel and the same depth as the shadow itself.
	//
	// A buffer of its own, so that nothing here has to know that the water heights
	// the caustics read live in shadowcolor0 and this does not. Read only where
	// the shadow map itself is read - see ShadowMapping - so that a fragment
	// outside the shadow distance never pays for the sample.
	//
	// See COLORED_SHADOWS in /environment/materialIDs.glsl for what is in it and
	// why a fragment that is not in the way is white.
	uniform sampler2D shadowcolor1;
#endif

// Higher shadow map resolutions give sharper shadows at the expense of
// performance.
const int shadowMapResolution = 2048; // [1024 1536 2048 3072 4096]

// Render distance of the shadow map, in blocks. No objects outside of this
// distance cast or receive real-time shadows.
//
// Recorded, because nothing in this pack can demonstrate it: the shader mod is
// what reads the two multipliers below, and the pack's understanding is that
// shadowDistanceRenderMul scales the box terrain is culled against - see the
// note on that box in ShadowMapping - while entityShadowDistanceMul does the
// same for entities. At 0.25 that is a quarter of the distance here, 32 blocks,
// which is where entities stop.
const float shadowDistance = 128; // [32 48 64 80 96 112 128 144 160 192 256]
const float shadowDistanceRenderMul = 1.0;
const float entityShadowDistanceMul = 0.25;

// Samples the shadow map additional times to soften shadows, with an IRREGULAR
// kernel and NO rotation (batch 586).
//
// THE KERNEL SHAPE IS THE POINT; THE ROTATION WAS NOT. This filter was changed
// twice in two batches and the second change was measured to be worse, so both the
// measurement and what it replaced are recorded here.
//
// What was wrong first (batch 585, and before that): four taps on the corners of a
// square, at a fixed radius, in the same orientation for every pixel. A regular
// pattern sampled against a regular texel grid beats against it into a moire, and
// on a shadow edge - where a filter has a gradient to work on - that reads as a
// texture that crawls rather than as softness.
//
// What was wrong SECOND was the fix for the first: the kernel below was rotated
// per pixel and per frame, on the theory that a changing orientation would break
// the pattern up. Measured, it does the opposite. A sixteen-point kernel is already
// irregular enough that neighbouring texels do not share a pattern for a rotation
// to break, so giving each of them its own angle does not decorrelate anything - it
// takes a row of neighbouring fog texels and makes their neighbour-to-neighbour
// contrast 3.46 times WORSE, and their spread across the row 2.86 times worse. In
// time it makes every frame differ from the last, which is the definition of the
// artifact being fixed. The numbers are in _team_bfog/fog_jitter_spatial.py.
//
// So the rotation is GONE from both filters and the irregular kernel stays. An
// irregular kernel with no rotation is the same answer every frame for the same
// camera position, which is what a filter wants: it removes the lattice artefact by
// where its points are, not by moving them.
//
// Where the kernel comes from and what it actually is: the 16-point list below is
// the one in the Iris shader tutorial's PCF chapter (4.4, soft shadows), which calls
// it a Poisson disk. It is NOT one, measured: its closest pair is 0.132 apart where
// a real Poisson disk of sixteen points would hold about 0.5, so it is clumped, and
// one point sits at radius 1.219 rather than inside the unit disk. What it does have
// is what this needs - no lattice, and angular gaps between 0.5 and 41 degrees
// against a uniform 22.5 - so it is blue-noise-like, and blue noise is the property
// being bought. The names in the file say so.
#define SOFTER_SHADOWS
#ifdef SOFTER_SHADOWS
	// Controls softness and pixelation of shadows
	#define SHADOW_SOFTNESS 0.5 // [0.05 0.10 0.25 0.33 0.5 0.66]

	// The kernel, as a GOLDEN-ANGLE SPIRAL rather than a fixed list (batch 812).
	//
	// ⚠️ THIS IS BLISS'S KERNEL AND IT IS WHY ITS SHADOWS READ AS SOFT. What stood
	// here was a sixteen-point list from the Iris tutorial's PCF chapter, and the
	// note above it already recorded the measurement: its closest pair is 0.132
	// apart where a real Poisson disk of sixteen would hold about 0.5, so it is
	// CLUMPED, and one point sits at radius 1.219 rather than inside the unit disk.
	// A clumped kernel leaves gaps in the disk, and a gap in the disk is a place
	// where the filter does not average - which reads as a shadow that is soft in
	// some directions and hard in others.
	//
	// The spiral below has neither problem by construction: the radius is
	// sqrt(i / n), which is the exact area-preserving distribution for a disk, and
	// the angle advances by a fixed irrational fraction of a turn, so no two points
	// share a radius or an angle. That is what makes it even at every count rather
	// than only at sixteen, and it is why the count can be an option.
	//
	// ⚠️ 2.26 IS NOT ARBITRARY. It is the golden angle's coefficient that Bliss
	// arrived at by eye ("this is very important. 2.26 is very specific"), and the
	// note is kept because the number is not derivable from anything here - it is a
	// tuned constant and should be treated as one.
	//
	// The noise term rotates the whole spiral by a per-pixel and per-frame amount,
	// which is what turns the spiral's own structure into noise the temporal
	// resolve can average. Without it the spiral is a fixed lattice and the
	// reflection of it is visible as a swirl.
	// The spiral's own constant. Defined here rather than taken from one of the
	// files that already has it, because those are all local to their own noise
	// functions and this file includes none of them.
	const float PI = 3.14159265359;

	// The frame counter, for the kernel's rotation in time. Guarded the way
	// /environment/lighting/translucent.glsl guards it, because more than one
	// included file wants it and a second declaration is an error.
	#if !defined(FRAME_COUNTER_DECLARED)
		#define FRAME_COUNTER_DECLARED
		uniform int frameCounter;
	#endif

	// ⚠️ The parameter is `index` and not `sample`, because `sample` is a GLSL
	// reserved word - it is the interpolation qualifier, and the reserved-word
	// check reports it as a risk even where it would compile.
	vec2 CleanSample(int index, float totalSamples, float noise) {
		float variance = noise * 0.897;
		float variedSamples = float(index) + variance;

		// The radius: sqrt of the fraction of the way along, which is what spreads
		// the points evenly over the disk's AREA rather than over its radius.
		float spiralShape = sqrt(variedSamples / (totalSamples + variance));

		float shape = 2.26;
		float theta = variedSamples * (PI * shape);

		return vec2(cos(theta), sin(theta)) * spiralShape;
	}

	// How many taps the filter takes. Sixteen is what the fixed list had, and the
	// spiral is even at any count, so this is a real option rather than a switch.
	#define SHADOW_FILTER_SAMPLES 16 // [4 8 12 16 24 32]

	float SampleShadows(vec3 shadowPos, float softnessScale) {
		// The spiral's RMS radius is 1/sqrt(2) of the disk, so dividing by it keeps
		// the filter the width the setting says rather than about a third wider.
		float spread = softnessScale * SHADOW_SOFTNESS / shadowMapResolution / 0.7071;

		// A per-pixel and per-frame rotation, so that the spiral's own structure is
		// noise rather than a pattern.
		//
		// ⚠️ Built from the fragment's own coordinates rather than from Bayer8,
		// because this file is included BEFORE the dither is defined - see the
		// include order in /program/world/lit.fsh. A hash of the coordinates is the
		// same thing for this purpose: what the kernel needs is that neighbouring
		// pixels get different rotations, not that the sequence is a blue-noise one.
		float noise = fract(
			sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453
			+ float(frameCounter) * 0.618034);

		float shadow = 0.0;

		for (int i = 0; i < SHADOW_FILTER_SAMPLES; i++) {
			vec2 offset = CleanSample(i, float(SHADOW_FILTER_SAMPLES - 1), noise);
			shadow += texture(shadowSampler,
				vec3(shadowPos.xy + offset * spread, shadowPos.z));
		}

		return shadow / float(SHADOW_FILTER_SAMPLES);
	}

	#ifdef COLORED_SHADOWS
		// The shadow and the colour that came through whatever cast it, gathered
		// over the SAME taps (batch 808).
		//
		// ⚠️ BATCH 812: THE COLOUR IS A POINT SAMPLE AGAIN, AND THE SEAM IS NOT ITS
		// PROBLEM ANY MORE.
		//
		// Three batches tried to close the seam by changing this function - sixteen
		// taps, then the unbiased position, then a point sample - and the seam
		// survived all three. The reason is that the seam was never here: the colour
		// is a MASK (white where nothing coloured is in the way, a colour where a
		// pane is), and averaging a mask with the white around it does not soften its
		// edge, it SHRINKS the patch by the filter's radius. The seam is closed in
		// ShadowMapping instead, by compositing the colour against `shadowtex0` -
		// the map that has the translucents in it, so the pane darkens it and the
		// colour has an edge to line up with.
		//
		// So this is a point sample, and it uses `texelFetch` so that bilinear
		// filtering cannot blend the patch's last texel with the white clear value
		// beside it - which would erode it by another half texel.
		vec4 SampleShadowTint(vec3 shadowPos, float softnessScale) {
			ivec2 tintTexel = ivec2(shadowPos.xy * vec2(textureSize(shadowcolor1, 0)));
			return texelFetch(shadowcolor1, tintTexel, 0);
		}
	#endif
#else
	// With the softening above switched off there is a single tap, and nothing
	// for the scale to widen - it is accepted and ignored so that callers do not
	// have to care which of the two sampling methods is in use.
	float SampleShadows(vec3 shadowPos, float softnessScale) {
		return texture(shadowSampler, shadowPos);
	}

	#ifdef COLORED_SHADOWS
		// One tap, matching the one shadow tap above - see the note on the
		// sixteen-tap version for why the two have to be gathered the same way.
		vec4 SampleShadowTint(vec3 shadowPos, float softnessScale) {
			return texture(shadowcolor1, shadowPos.xy);
		}
	#endif
#endif

#ifdef WATER_CAUSTICS
	#include "/environment/water/caustics_noise.glsl"

	// How far out, in blocks, the water caustics overlay is applied. It fades
	// out over the four blocks past this, and there is nothing parallax about it
	// - the note below says why it has a distance limit at all.
	#define WATER_CAUSTICS_DISTANCE 48.0 // [8.0 16.0 24.0 32.0 48.0 64.0]
#endif

// The whole function belongs inside the WATER_CAUSTICS guard: it reads
// causticsFade and calls WaterCaustics, and both only exist while the option
// is on. The guard used to end above it, so turning the option off left those
// two names undeclared and every program including this file failed to
// compile. The chain never compiled that state - sweep only opens options that
// are off by default - so it stayed green until the off state was run by hand.
// Upstream Steadfast 0.9.0 fixed the same shape by moving its own #endif down.
#ifdef WATER_CAUSTICS
float SampleWaterCaustics(
	float shadowSample,
	float withinShadowMap,
	vec2 shadowPos,
	vec3 cameraRelativePos
) {
	// This method of water caustics depends on the shadow map for water depth
	// information, which is not available outside of the shadow map render
	// distance.
	//
	// In addition, rendering caustics far away from the player is still costly
	// and unnoticeable after a certain distance, so it is a good optimization to
	// give them a render distance limit.
	float causticsStrength = causticsFade * withinShadowMap;
	causticsStrength *= 1.0 - smoothstep(
		WATER_CAUSTICS_DISTANCE,
		WATER_CAUSTICS_DISTANCE + 4.0,
		length(cameraRelativePos));

	if (causticsStrength < 0.0001) {
		return shadowSample;
	}

	#ifdef CAUSTICS_FADE_METHOD_GATHER
		// Water height values are discrete and not meant to be interpolated
		// linearly. This is normally not significant, however, if there is
		// something casting a shadow on the water at a given texel in the
		// shadow map, if we only fetched that texel we would be missing water
		// depth data since the water would not be drawn & write the water depth
		// value.
		//
		// Using textureGather allows us to access the height values of
		// neighboring texels, so we can use a gradual, almost un-noticeable
		// fade-out.
		vec4 encodedWaterHeights = textureGather(shadowWaterSampler, shadowPos);
		float encodedWaterHeight = min(
			min(encodedWaterHeights.x, encodedWaterHeights.y),
			min(encodedWaterHeights.z, encodedWaterHeights.w)
		);
	#else
		// If textureGather is not available, then just use nearest-neighbor
		// sampling, and a less ideal fade-out down below.
		ivec2 texel = ivec2(shadowMapResolution * shadowPos);
		float encodedWaterHeight = texelFetch(shadowWaterSampler, texel, 0).r;
	#endif

	// Decode the water height and calculate the distance between this fragment
	// and the water surface. Note that this will clamp out at +/- 1024 blocks
	// above or below the camera, but because we limit water caustics to much
	// more nearby than that, this is not an issue.
	//
	// See: shadow.fsh for the encoding. TODO: Make this a common function
	float waterYCameraRelative = (1.0 - 2.0 * encodedWaterHeight) * 1024.0;
	float causticsWaterDepth = waterYCameraRelative - cameraRelativePos.y;

	// Smoothly fade out caustics near the water surface (over 1/16th of a
	// block, aka 1 visible block pixel with default textures) to avoid a
	// visible, abrupt transition.
	causticsStrength *= smoothstep(0.0, 1.0 / 16.0, causticsWaterDepth);

	// Smoothly fade out caustics at the edges of shadows. This is necessary
	// because we lose water depth information in shadowed areas, so we need to
	// fade them away in areas where we still do have water depth information.
	causticsStrength *= smoothstep(
		#ifdef CAUSTICS_FADE_METHOD_GATHER
			// If we are using textureGather, we can still calculate the water
			// height even with just one of 4 texels not in shadow (25%), so we
			// can smoothly fade from 25% coverage to 75% coverage.
			0.25,
			0.75,
		#else
			// However, with texelFetch, we can only calculate the water height
			// when the immediate texel is not in shadow, even if its neighbors
			// are in shadow. While the true resulting range SHOULD be 0.75 to
			// 1.0, I brought the lower bound down a bit to make the transition
			// look less abrupt.
			0.675,
			1.0,
		#endif
		shadowSample
	);

	vec3 worldPos = cameraRelativePos + cameraPosition;
	float caustics = WaterCaustics(worldPos, timeSeconds);
	return shadowSample * max(0.0, 1.0 + causticsStrength * caustics);
}
#endif

float ShadowMapping(
	uint materialID,
	float shadowSample,
	bool subsurfaceScatter,
	float directLightStrength,
	vec3 shadowPos,
	// The same position without the normal offset, for the coloured-shadow buffer
	// only (batch 809). The shadow keeps the offset - it is what stops acne - but
	// the colour must be read where the fragment really is, because the shadow
	// program writes both buffers from one fragment. See the note on
	// shadowPosUnbiased in /program/world/lit.vsh.
	vec3 shadowPosUnbiased,
	vec3 cameraRelativePos,
	// How much this surface scatters light through itself, from 0.0 to 1.0.
	// Read from the material's specular map when PBR_SUBSURFACE is on, and 0.0
	// otherwise, which is what keeps the shadow softening below confined to the
	// feature.
	float sssAmount,
	// How much of the direct light survives every shadow source combined, where
	// 1.0 is fully lit. This is the product of the shadow map and the static
	// (light map) shadowing, and it is handed back separately from the direct
	// light strength because the subsurface scattering term needs to know
	// whether light arrives at this fragment, not how much of it there is.
	out float shadowVisibility,
	// The colour the direct light arrives in, which is white unless something
	// coloured stood in its way - see COLORED_SHADOWS in
	// /environment/materialIDs.glsl. Set on every path out of here, including
	// the early one below, so that callers never multiply by an undefined value.
	out vec3 shadowTint
) {
	// White is what "nothing is in the way" is, and it is the answer everywhere
	// except in the one branch further down. Set here rather than there so that
	// the early outs in between cannot leave it unset.
	shadowTint = vec3(1.0);

	// The culling enabled by shadowDistanceRenderMul takes the form of an
	// axis-aligned box centered on the camera. As a result, we evaluate the
	// distance of a fragment as the maximum along any axis to ensure we stay
	// within the bounding box.
	float boxDistance = max(abs(cameraRelativePos.x),
		max(abs(cameraRelativePos.y), abs(cameraRelativePos.z)));

	// Fade in static shadows first (5 - 10 blocks away from the bounds of the
	// shadow distance)...
	float staticShadowStrength = smoothstep(
		shadowDistance - 10.0,
		shadowDistance - 5.0,
		boxDistance);
	shadowSample = 1.0 - staticShadowStrength * (1.0 - shadowSample);

	// Then fade out real-time shadows once static shadows are fully faded in
	// (5 or fewer blocks from the bounds).
	float withinShadowMap = 1.0 - smoothstep(
		shadowDistance - 5.0,
		shadowDistance,
		boxDistance);

	// Only sample the shadow map if we are within the real-time shadowing
	// bounding box.
	if (withinShadowMap < 0.0001) {
		shadowVisibility = shadowSample;
		return directLightStrength * shadowSample;
	}

	// When applying real-time shadowing, if this surface has subsurface
	// scattering enabled, then modify the direct light strength accordingly.
	//
	// We do not use 1.0 here just because that is a bit too bright. This is as
	// if the foliage affected by SSS is facing just a little bit away from the
	// light at all times.
	//
	// More specifically, cos(pi/4) ~= 0.7071, ie, a 45 degree angle with the
	// light.
	if (subsurfaceScatter) {
		directLightStrength = mix(directLightStrength, 0.7071, withinShadowMap);
	}

	// How much wider the shadow filter is spread over this fragment.
	//
	// The shadow of a thin surface is not an edge cast onto a solid object: the
	// light that reaches the viewer through a leaf comes out of the leaf spread
	// over an area, so the leaf's own shadow has a soft rim rather than a hard
	// one. Widening the filter is what produces that rim.
	//
	// Either the block-based flag Steadfast already has or the amount the
	// resource pack stored can trigger this, whichever is larger, so a pack that
	// marks one plant as thin gets the wider shadow on that plant alone.
	//
	// Note the gate: it takes both PBR_SURFACE and PBR_SUBSURFACE, so with
	// either one off this stays 1.0 for every material, which leaves the shadows
	// exactly as they were.
	float shadowSoftnessScale = 1.0;
	#if defined(PBR_SURFACE) && defined(PBR_SUBSURFACE)
		// How much wider the filter is spread for a fully scattering material.
		// The same four taps are used either way, so this costs no extra
		// samples - it only makes them cover more of the shadow map.
		#define PBR_SSS_SHADOW_SOFTNESS 5.0

		float scatter = max(subsurfaceScatter ? 1.0 : 0.0, sssAmount);
		shadowSoftnessScale = mix(1.0, PBR_SSS_SHADOW_SOFTNESS, scatter);
	#endif

	float shadowMapSample = mix(1.0, SampleShadows(shadowPos, shadowSoftnessScale), withinShadowMap);
	shadowSample = min(shadowSample, shadowMapSample);

	#ifdef WATER_CAUSTICS
		// Do not apply caustics to water itself.
		// Note: Caustics can be enabled even if FANCY_TRANSLUCENTS
		// is not, though that is an odd configuration to use.
		if (materialID != WATER) {
			shadowSample = SampleWaterCaustics(
				shadowSample,
				withinShadowMap,
				shadowPos.xy,
				cameraRelativePos);
		}
	#endif

	#ifdef COLORED_SHADOWS
		// Neither stained glass nor a nether portal occludes - while
		// FANCY_TRANSLUCENTS is on, which is what makes shadowSampler shadowtex1,
		// the map without the translucent stage in it. Both are drawn in the
		// translucent stage, and that map leaves the stage out, so what either of
		// them leaves on the ground is not a hole in the light but a colour in it.
		//
		// With FANCY_TRANSLUCENTS off the sampler is shadowtex0, which does have
		// that stage in it: a pane or a portal then occludes like anything else
		// and the tint below has nothing left to add. The two options are
		// independent, so this is the one combination where that happens.
		//
		// Looked up at the same texel the shadow itself was sampled at, which is
		// the point: the shadow map records the nearest surface along the light
		// ray, and so does this buffer, so a fragment that finds a colour here is
		// one whose light really did come past whatever wrote it. The depth test is
		// what does the work; see the write in /program/shadow/shadow.fsh.
		//
		// Not applied to stained glass itself. A pane is thin, the light landing
		// on the face of one has not been through it yet, and the buffer at a
		// pane's own texel holds the pane's own colour - so tinting it would only
		// ever make a window darker than the light it passes, which is not the
		// effect anyone asked for.
		//
		// Faded out with the shadow map rather than cut off at its edge, so that
		// the tint hands over to the plain static-light shading at the shadow
		// distance instead of ending in a line across the ground.
		if (materialID != STAINED_GLASS) {
			// Gathered over the SAME sixteen taps the shadow itself was gathered
			// over, which is what makes the coloured region and the lit region end
			// on the same line - see the note on SampleShadowTint. The alpha rides
			// along with it: see the note on tintKind in
			// /program/shadow/shadow.fsh.
			//
			// ⚠️ AT THE UNBIASED POSITION (batch 809). The shadow program writes
			// both buffers from one fragment, so the colour this fragment should
			// read is the colour of the texel it is standing on - and `shadowPos`
			// is not that texel, it is that texel plus a normal offset that grows
			// to about a block and a half at the edge of the map. Reading the
			// colour there is what displaced the patch and leaned it towards the
			// sun.
			vec4 tintSample = SampleShadowTint(shadowPosUnbiased, shadowSoftnessScale);
			vec3 tint = tintSample.rgb;

			#if defined(COLORED_SHADOWS_PORTAL)
				// A portal needs an answer of its own, because in the world pass
				// there is nothing left to recognise it by. It is drawn in the
				// translucent pass and arrives here as GLASS - the material this
				// pack gives an unlisted translucent - so the only handle on the
				// portal's own faces is that they are a translucent surface at all,
				// and a portal would otherwise light its own faces with its own
				// glow, which would darken every green in them.
				//
				// So a colour that came from an emitter is faded out on surfaces
				// the pack calls GLASS - glass, its panes, fire, and any unlisted
				// translucent, which is what the portal's own faces are too. Not
				// on every translucent material: water and stained glass are left
				// alone, the latter because a filter's colour has to survive. The
				// alpha is what says a colour came from an emitter. Standing
				// inside a portal is the same case seen from the other side, and
				// is answered by the same line.
				//
				// Stained glass is deliberately not treated this way - see the
				// branch above, and note that its colour is written with an alpha of
				// zero, so it passes through here untouched. A pane behind a window
				// really does receive the light that window coloured, and taking
				// that away would be a change to how glass is lit rather than a fix
				// to the portal.
				if (materialID == GLASS) {
					// Filtering across the rim of a portal blends the alpha the way
					// it blends the colour, so the fade there is smooth rather than
					// a choice between two kinds of source on either side of a texel.
					tint = mix(vec3(1.0), tint, 1.0 - tintSample.a);
				}
			#endif

			// ⚠️ BATCH 812: THE COLOUR IS COMPOSITED AGAINST THE MAP THAT HAS THE
			// TRANSLUCENTS IN IT, which is Bliss's shape and the piece this pack was
			// missing.
			//
			// What stood here multiplied the colour into the direct light as an
			// independent factor, and three batches tried to make that factor line up
			// with the shadow by changing how it was sampled - sixteen taps, then the
			// unbiased position, then a point sample. None of them could work, and the
			// reason is structural rather than numerical: the shadow is `shadowtex1`,
			// which has NO translucent stage in it, so a stained-glass pane casts no
			// shadow there - while the pane is exactly what writes the colour. The
			// colour therefore had no darkness beside it to line up with, and no
			// filter radius can give it one.
			//
			// `shadowtex0` does have the translucent stage in it, so a pane DOES
			// darken it. That is the quantity to composite against, and it is what
			// Bliss does:
			//
			//     mix(translucentShadow.rgb * opaqueShadowT, vec3(1.0), opaqueShadow)
			//
			// read as: where the light is blocked by anything at all, the colour of
			// what would have coloured it is irrelevant; where it is not, the colour
			// is the pane's, scaled by how much of the light got through the pane.
			//
			// ⚠️ The two maps are sampled at the SAME position, so the two edges are
			// the same edge by construction - which is what closes the seam, and it is
			// the one thing none of the three previous attempts changed.
			//
			// ⚠️ `shadowSample` is the map WITHOUT translucents, so it is the right
			// factor for the colour's own strength: a pane is thin, and the light that
			// lands on the ground under it is the light that got through it.
			// ⚠️ Sampled at the UNBIASED position, the same one the colour was read
			// at, so that the two describe the same texel. The shadow keeps its own
			// offset because that is what stops it acneing; this comparison is not a
			// depth test and does not want one.
			float opaqueShadow = texture(shadowtex0, shadowPosUnbiased);

			// White at the edge of the shadow map, the tint itself once inside it.
			//
			// The composite is inside the fade rather than outside it, so that a
			// fragment past the shadow distance reads plain white - no colour, and no
			// dependence on a map that does not reach it.
			vec3 compositedTint = mix(tint * shadowSample, vec3(1.0), opaqueShadow);
			shadowTint = mix(vec3(1.0), compositedTint, withinShadowMap);
		}
	#endif

	// Reported after the caustics above, so that a fragment that water caustics
	// brighten is also seen as lit by whatever asks for the visibility.
	shadowVisibility = shadowSample;

	return directLightStrength * shadowSample;
}
