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

// The environment reflection of a PBR material, as applied by the pass that
// adds it to the picture.
//
// It samples colortex4: the deferred pass's copy of this frame, written by
// /program/post/copy_and_fog.fsh. That is a raw single frame rather than a
// resolved one.
//
// BATCH 758 PUT THE REFLECTION AFTER THE TEMPORAL RESOLVE, AND THE HISTORY OF THE
// OTHER ARRANGEMENT IS WORTH KEEPING BECAUSE IT EXPLAINS THE TRAILING.
//
// Batch 664 moved the reflection ahead of the resolve, on the argument that a
// reflection added after it is a fresh noisy sample every frame with nothing
// downstream to average it. That argument was right about the noise and wrong
// about the price: a reflection inside the history lives as long as the history,
// which was about 1/(1-0.85) = 6.7 frames at the TAA_STRENGTH of the day, and
// it trails. Batch 674 then widened the neighbourhood clamp so the reflection
// would not be cut back out, which lengthened the trail to the full weight. The
// author reports the result as trailing and lagging water reflections.
//
// BATCH 778: the default is 0.125 now, a 1.1-frame history, so that trail is
// short. The arrangement below is unchanged.
//
// Neither reference pack does it that way. Sundial composites its reflection in
// Composite0 through Composite3 and resolves in Composite7 and Composite9; Bliss
// composites in composite1.fsh and resolves in composite5.fsh. In both, the
// reflection is an input to the resolve rather than part of its history.
//
// So the reflection is applied after the resolve now, and the noise the move was
// avoiding is answered where it comes from instead: `traceDither` below is a
// spatial dither, so a single frame is already smooth and nothing needs to average
// it across frames.
//
// Sampling colortex4 rather than colortex3 is still what makes the trace legal.
// composite1 writes colortex3, and a buffer a pass writes is not one it may trace
// over: the read side is the previous frame's resolved image, reflection and all,
// so a trace over it would sample a picture that already contains a reflection -
// the feedback loop whose symptom was a black blot that grew (BATCH_LOG.md 210).
// colortex4 carries no reflection, and it is this frame's world, which is also
// the frame the reflection is being added to.
//
// The uniforms are declared here rather than in the pass, because the pass
// includes this file. colortex3 is declared here too although this file no
// longer samples it: the pass that includes it does - that buffer is its
// anti-aliasing history, written with colortex3Clear=false, see the note in
// shaders.properties and lib/taa.glsl - and a uniform may only be declared once
// per program.

uniform sampler2D colortex3;
uniform sampler2D colortex4;
uniform sampler2D colortex7;
uniform sampler2D colortex8;
uniform sampler2D colortex12;
uniform sampler2D depthtex1;

// Batch 1043: colortex12 is the half-resolution SSR depth source written by
// deferred3 (deferred3.fsh -> program/post/ssr_depth_source.fsh), which runs
// before this pass in the same frame. This trace reads it through
// RaytraceDepthRead: min-pooled native depth at half size via texelFetch, not
// bilinear filtering. The ray still starts from this full-resolution fragment
// and colour still comes from the full-resolution colortex4; only depth reads
// inside the trace come from c12. The pass hands the reader
// textureSize(depthtex1, 0) as the full-res grid: the reader floors the UV
// against it to the nearest full-res texel, then maps that texel to its
// BlockStart owner in c12 (not floor(uv * halfSize), which differs on odd
// axes). depthtex1 stays declared because composite1 still starts the
// reflection from it and builds seenThrough from it.

// The cloud direction map (b910), for the sky a PBR surface reflects.
//
// ⚠️ THIS IS A SECOND READER, AND IT IS WHY THE THIRD SWITCH EXISTED BUT DID NOTHING. The
// translucent reflections are computed in the gbuffer (environment/lighting/translucent.glsl); a
// LAB-PBR surface's reflection is computed HERE, in composite1, from colortex7/colortex8 and
// colortex4. b909 wired the clouds into the first path only, so with PBR materials on - which is
// the configuration the author plays - nothing appeared to change. Same map, same switch, second
// consumer.
//
// composite1 is the only program that includes this file and it does not write colortex9, so the
// sampler may be declared here.
#define CLOUD_PANORAMA_READ
#include "/environment/clouds/cloud_panorama.glsl"

// The depth of the surface each pixel shows with the translucents in it, and
// the one with neither the translucents nor the hand.
//
// Batch 663 reads the pair at the far end of the trace: the hand and the held
// item are in depthtex1 - the source the old march walked through and the
// source c12 is written from - but not in depthtex2, so a hit that lands where
// the first is nearer has found the viewmodel rather than a place in the world.
//
// depthtex2 is declared here because this is where it is read. depthtex0 is not:
// the pass that includes this file (composite1) reads it in its fog upscale,
// which sits above this include in its source, so THAT pass declares it and this
// file uses that declaration - a uniform may only be declared once per program,
// and a shader has to see one before the code that uses it.
uniform sampler2D depthtex2;

uniform mat4 gbufferProjection;
uniform mat4 gbufferModelView;

uniform vec2 windowToNdc;

// Removed in batch 622: PBR_EDGE_SKY_MARGIN, PBR_MIN_REFLECTION_DISTANCE and
// ViewDistanceFromDepth. Both constants guarded a refusal that turned out to be
// aimed at the wrong cause - see the two removal notes in the body.

// The environment this fragment reflects, in linear RGB.
//
// Zero wherever there is nothing to reflect anything - see
// PbrReflectionPossible - which is most of the screen: only surfaces with a
// reflectance and a roughness to speak of, under an open sky, are covered.
//
// This is the only place the environment reflection exists. It used to be added
// where each surface was drawn, which meant the reflection could not include the
// world: a surface is drawn while the frame it belongs to is still being filled,
// so the depth buffer it would have to trace against is not finished. Here, in
// the composite stage, it is.
// seenThrough: whether this pixel is being looked at through something
// translucent - water, ice, glass. The caller answers it because it is a
// question about the two depth buffers, and only the caller has both; see
// the note on it below for what it is for.
// reflectionWeightOut: how much of the environment this pixel ends up taking, as
// a colour. The caller uses it to take that fraction *out* of the picture
// under PBR_ENERGY_CONSERVATION, so that the reflection replaces the light it
// stands for instead of being added on top of it. See the note on it where it
// is filled in.
// reflectionHitOut: whether the trace found the world at all. Written on every
// path through this function, because two readers depend on it: the body's own
// presence test below (batch 725 - a hit is a real sample however dark, and the
// weight may not be built from the sample's brightness) and the reflection debug
// view, which paints the pixels that fell back to the sky: that is how a
// boundary in the reflection is told apart from a boundary in the material
// without guessing, which took several rounds to learn.
// reflectionHitDistanceOut: how far from the fragment the hit was, in blocks, and
// zero where there was no hit. Used by the same debug view to mark the hits
// that are near enough to be this block's own geometry.
vec3 EnvironmentReflection(
	vec3 viewPos,
	float skyLight,
	bool seenThrough,
	// Whether the rain's wet share may touch this pixel at all, read from colortex2.a (batch 943).
	// Entities write 0: a sprite is not a wet surface, and the share is blind to material.
	float wetShareAllowed,
	out vec3 reflectionWeightOut,
	out bool reflectionHitOut,
	out float reflectionHitDistanceOut,
	// Why the last tap missed, for the debug readout (batch 939). 0 when it hit.
	out float reflectionMissReasonOut
) {
	reflectionMissReasonOut = 0.0;
	float traceExit = 0.0;
	#if defined(PBR_SSR)
		// A fragment that is being seen through something translucent is given
		// no reflection at all, and the reason for that is not about the
		// surface - it is about where the reflection would be put.
		//
		// Water is drawn after the pass that copies the world into colortex4,
		// and it refracts what is behind it, so the picture of a block under
		// the surface is not where the block is. The depth and the material of
		// that block still are: depthtex1 is the opaque depth, and the block is
		// the opaque surface at those pixels, so neither of them has ever heard
		// of the water. The reflection is therefore worked out for the block,
		// at the block's own pixels, sampled out of a buffer that holds the
		// block at the block's own position - and then added on top of a
		// picture in which the waves have moved the block somewhere else.
		//
		// The result is the same block twice: once distorted by the water, and
		// once sharp, unreflected and in the wrong place, because what the
		// reflection sampled was the pre-water picture of the block itself. It
		// reads exactly like a second copy of whatever is under the surface.
		//
		// The two depth buffers answer the question between them. Only one of
		// them has the translucent pass in it, so they differ at a pixel
		// exactly when something translucent is in front of what is drawn
		// there - which is exactly when this happens, and exactly when a
		// reflection drawn here would be drawn in the wrong place.
		if (seenThrough) {
			reflectionWeightOut = vec3(0.0);

			reflectionHitOut = false;
			reflectionHitDistanceOut = 0.0;
			return vec3(0.0);
		}

		// Read the material the surface programs left for this pixel. Both
		// fetches are of this same pixel, which is why they can be exact.
		vec4 material = texelFetch(colortex7, ivec2(gl_FragCoord), 0);
		vec3 worldNormal = material.xyz;
		float roughness = material.w;

		vec4 reflectance = texelFetch(colortex8, ivec2(gl_FragCoord), 0);
		vec3 f0 = reflectance.rgb;

		// Which metal this is, or 0 for anything that is not one, and whether it
		// is one at all. The ID is carried as the byte the specular map held,
		// divided by 255 - see the write at the bottom of lit.fsh.
		//
		// Both are needed here and neither can be recovered from the reflectance:
		// the ID is what chooses the colour a metal reflects at a grazing angle,
		// and being a metal is what lets a much rougher surface reflect at all.
		float metalID = reflectance.a * 255.0;
		float metalness = step(0.5, metalID);

		// ⚠️ BATCH 941: HOW MUCH OF THIS REFLECTION SURVIVES THE TRACE'S OWN HONESTY.
		//
		// Declared here rather than where it is computed, because the weight it multiplies is
		// set far below the trace loop - and a name declared in a sibling block and read after
		// it is the shape of the C1503 this project's harness exists to catch.
		//
		// 1.0 unless the pixel's cone came back with surfaces the ray never crossed;
		// see PBR_SSR_FILL_CONFIDENCE in reflections.glsl. BATCH 1041: this mixes the
		// traced COLOUR towards the sky, it no longer scales the weight (which is the
		// surface's own energy accounting and must not depend on the trace's honesty).
		float traceConfidence = 1.0;

		if (!PbrReflectionPossible(worldNormal, roughness, f0)) {
			reflectionWeightOut = vec3(0.0);

			reflectionHitOut = false;
			reflectionHitDistanceOut = 0.0;
			return vec3(0.0);
		}

		// How much of the environment this surface may reflect at all, worked
		// out here rather than at the end so that a surface that reflects
		// nothing pays for nothing. Most of the screen is rough enough that this
		// is zero, and the sky model and the trace are both expensive enough
		// that evaluating them to multiply the answer by zero is the largest
		// waste this pass had.
		// ⚠️ batch 927: `PbrReflectionWeight`, NOT the dry gate. Wet ground has to be allowed a
		// share of the environment without pretending to be polished - the dry gate is exactly
		// zero for it (see the note on PbrReflectionSmoothness). This is the same function the
		// crude ambient term steps back by, which is what stops a wet pixel taking the same
		// environment twice.
		float reflectionWeight = PbrReflectionWeight(roughness, metalness, skyLight, wetShareAllowed);

		if (reflectionWeight <= 1.0e-4) {
			reflectionWeightOut = vec3(0.0);

			reflectionHitOut = false;
			reflectionHitDistanceOut = 0.0;
			return vec3(0.0);
		}

		// The camera sits at the origin of view space, so the view direction is
		// simply the direction back towards the origin.
		//
		// Taken from the view-space position, which is exact, rather than from the
		// camera-relative one, which is that same position built through the
		// inverse of the camera's matrix: that inverse carries a small error while
		// the view is bobbing, and a mirror turns a small error in the view
		// direction into a reflection that shivers as you walk. See the note in
		// /environment/clouds/volumetric.glsl.
		//
		// The reflection itself is worked out in the world, beside the surface
		// normal, so the direction is turned back into world axes by dotting it
		// against them - the transpose of the matrix the geometry was drawn with,
		// which for a rotation is that matrix's inverse.
		mat3 view = mat3(gbufferModelView);
		vec3 viewDirection = normalize(vec3(
			dot(-viewPos, view * vec3(1.0, 0.0, 0.0)),
			dot(-viewPos, view * vec3(0.0, 1.0, 0.0)),
			dot(-viewPos, view * vec3(0.0, 0.0, 1.0))));
		float NdotV = max(dot(worldNormal, viewDirection), 1.0e-4);

		vec3 worldReflected =
			PbrReflectionDirection(worldNormal, viewDirection);

		// ⚠️ RAIN MAKES THE REFLECTION A MIRROR (batch 961). The author's instruction:
		// while it rains, a wet surface should neither blur its reflection nor open a cone over one.
		//
		// Every wet surface reflects, and every wet surface is the same medium - a film of water.
		// A film is smooth; the block under it is what is rough. So the roughness below is still the
		// right number for the highlight the block's own specular gets, and the wrong number for the
		// mirror the rain has put on top of it.
		//
		// `PbrRainWetAmount` is the same expression that decides the wet share of the weight (b927),
		// so this sharpening follows exactly the surfaces that gained the reflection - not a second
		// rain test that could disagree with the first. `wetShareAllowed` is the entities' zero from
		// colortex2.a (b943).
		//
		// Written as a scale and not as a switch: at 0.0 every existing pixel is exactly what it was,
		// and the cone closes as the rain builds instead of snapping shut on the first tick.
		float rainWet = clamp(wetShareAllowed * PbrRainWetAmount(skyLight), 0.0, 1.0);
		float reflectionRoughness = roughness * (1.0 - rainWet);

		// How wide the cone of directions this surface reflects over is, and how
		// many pixels that comes to on screen.
		//
		// The angle is the roughness itself, in radians. It is not the alpha
		// PbrSpecular builds its highlight from: that is the roughness squared
		// (see PbrSpecular in pbr.glsl), so the blur opens with the roughness
		// while the highlight opens with its square. Both widen as the surface
		// gets rougher, which is the point - a rough surface should not keep a
		// mirror-sharp highlight beside a wide reflection - but they are not the
		// same number, which is why the angle is written out here rather than
		// read back from there.
		//
		// This used to be a radius in pixels proportional to roughness, which is
		// the same idea with the two conversions left out, and it came to about
		// a thirtieth of the right answer on a brushed metal: roughness in this
		// pack is (1 - smoothness)^2, so a surface whose authors were describing
		// a brushed finish arrives at 0.16, and 0.16 radians is not 0.16 pixels.
		//
		// The pixel scale is the one that turns an angle at the centre of the
		// screen into pixels: half the screen height, divided by the tangent of
		// half the field of view, which is what the projection's second row
		// carries - gbufferProjection[1][1] is 1 / tan(fovY / 2). windowToNdc is
		// two divided by the viewport size, so half the height is its reciprocal.
		//
		// BATCH 763: THE CONE HAS A FLOOR NOW, AND THAT IS WHAT MAKES A POLISHED
		// METAL'S SKY REFLECTION SOFT.
		//
		// The angle is the roughness, which is right for a dielectric - a stone
		// floor arrives at 0.44 rad and its sky reflection is properly wide. A
		// polished metal does not: iron_block's specular map is smoothness 222/255,
		// so its roughness is (1 - 0.871)^2 = 0.0167 rad, which is 13 pixels at a
		// 70 degree field of view. That is a mirror, and it is what the author was
		// looking at: a metal block reflects the sky, the trace finds nothing above
		// it, and the only blur it ever got was those 13 pixels.
		//
		// The floor is not a fudge to make metals look soft. It is the observation
		// that a reflection is never sharper than the buffer it is read from, and
		// the buffer is one sample per pixel: a cone narrower than a pixel is a
		// cone that cannot be resolved, so widening it to a pixel costs nothing and
		// is the honest answer. PBR_SSR_BLUR_MIN_CONE_PIXELS is that pixel, and it
		// is in pixels rather than radians so that it means the same thing at every
		// field of view.
		float coneAngle = clamp(reflectionRoughness, 0.0, 1.0);
		float pixelsPerRadian = gbufferProjection[1][1]
			/ max(windowToNdc.y, 1.0e-6);
		// The floor fades with the wetness as well (batch 961). It exists because a cone narrower
		// than a pixel cannot be resolved; a wet surface is a mirror, which is the case where one
		// direction IS the whole answer, so a pixel of blur there would be inventing a spread the
		// surface does not have.
		coneAngle = max(coneAngle,
			PBR_SSR_BLUR_MIN_CONE_PIXELS / pixelsPerRadian * (1.0 - rainWet));
		float blurPixels = coneAngle * pixelsPerRadian;

		// The sky, which is what an environment reflection is made of on its own,
		// and which is also where a trace that finds nothing ends up.
		//
		// It is averaged over the same cone the trace result is, and that is not
		// a detail: a rough surface outdoors mostly reflects sky, the trace
		// usually finds nothing above it, and a single sharp sample of the sky
		// gradient was the whole of what the surface showed. Whatever the blur
		// below did to the traced half, this half stayed a mirror.
		//
		// Four taps around the cone rather than a proper integral, because a sky
		// model evaluation is one of the more expensive things here and only
		// surfaces the reflection gate lets through run any of this. Below the
		// threshold the taps would land on top of each other and cost four
		// evaluations to say the same thing.
		// ⚠️ EVERY TAP IS THE SKY *AND* THE CLOUDS (batch 912). SkyReflectionColor is the sky with the
		// cloud map composited in, so the average below blurs the clouds by exactly as much as it
		// blurs the sky - which is what a rough surface should do and what b910 failed to do, because
		// it mixed the clouds in after the average had already been taken.
		vec3 skyReflection = SkyReflectionColor(worldReflected);

		if (blurPixels >= 0.75) {
			// Any vector that is not parallel to the reflected one will do to
			// build the frame the taps are placed in.
			vec3 coneAxis = abs(worldReflected.y) < 0.99
				? vec3(0.0, 1.0, 0.0)
				: vec3(1.0, 0.0, 0.0);
			vec3 coneTangent = normalize(cross(coneAxis, worldReflected));
			vec3 coneBitangent = cross(worldReflected, coneTangent);

			skyReflection = (
				skyReflection
				+ SkyReflectionColor(normalize(worldReflected + coneTangent * coneAngle))
				+ SkyReflectionColor(normalize(worldReflected - coneTangent * coneAngle))
				+ SkyReflectionColor(normalize(worldReflected + coneBitangent * coneAngle))
				+ SkyReflectionColor(normalize(worldReflected - coneBitangent * coneAngle))
			) * 0.2;
		}

		// Faded out by how much of the sky this fragment can actually see, so
		// that a cave floor or an interior does not reflect a sky that is not
		// visible from it.
		//
		// The quantity that answers that is the sky light level, and it answers
		// it in the Overworld: a cave has none, an open field has all of it.
		//
		// It does not answer it in the End, and that is batch 726. The End has
		// no sky light level at all - it is lit by its own ambient, see
		// EndAmbientLighting in end_lighting.glsl, and the pack says the same
		// thing about the fog in environment/fog.glsl - so skyLight is zero
		// everywhere there and this factor was zero everywhere too. The End's
		// sky is not an atmosphere: it is a star field and a nebula, and it is
		// there in every direction whatever the light level says. Multiplying it
		// away left a polished block in the End reflecting nothing but its own
		// colour, which is the same "the reflection is not there" the author
		// reported after batch 725.
		//
		// EndSkyDimension() is the pack's own answer to "is the sky this
		// dimension's own", and it is the same predicate SkyColor above used to
		// choose the sky in the first place - so the gate and the sky agree by
		// construction, including the END_SKY option that can force the End's
		// sky on in every dimension. It is false in the Overworld and in the
		// Nether, which is what keeps the cave and interior protection exactly
		// as it was; the Nether is deliberately left alone, because this pack
		// has no Nether sky of its own for a reflection to show.
		bool skyIsAlwaysThere = EndSkyDimension();

		vec3 environment = SkyDither(
			gl_FragCoord.xy,
			skyReflection) * (skyIsAlwaysThere ? 1.0 : PbrSkyExposure(skyLight));

		#if defined(PBR_SSR)
			// Everything that got this far reflects something, so everything
			// that got this far is traced.
			//
			// This used to be gated on a roughness of its own, which the
			// reflection gate above now covers and covers better: for a
			// dielectric the two rules allow the same surfaces, and for a metal
			// the old limit cut off exactly the brushed metals the reflection
			// exists for. Those reflected the sky with no world in it, which is
			// the one thing a metal never does - and the reason a metal could
			// look reflective and still not look like a metal.
			{
				vec2 hitPos;
				vec3 hitViewPos;

				// Written before the trace rather than by the branch that finds
				// something, and that is not tidiness: an out parameter is
				// undefined until it is written, and the miss path returns without
				// writing it. The guard further down reads this flag, so a value
				// that only one branch produced would be a flag from a branch that
				// did not run - the same class of mistake the guard itself had.
				reflectionHitOut = false;
				reflectionHitDistanceOut = 0.0;

				// The trace itself is ScreenSpaceRaytrace, in lib/raytrace.glsl,
				// and the note at its head is where the reason it is not the
				// world-space Raytrace lives. In one line: what has to be found
				// here is a block four metres away, and a ladder that doubles
				// puts its second sample at six and its third at fourteen.
				//
				// windowToNdc is handed over because the trace needs to know
				// where one pixel ends and the next begins: the fragment's own
				// surface is in the depth buffer too, and a sample that has not
				// left the pixel the ray started from is still standing on it.
				// Where in the first cell of the ladder this pixel starts. It moves
				// from frame to frame as well as from pixel to pixel, and after two
				// batches of getting that backwards it is worth writing down why.
				//
				// 1038 removed the frame term, on the argument that nothing averaged
				// the reflection and a per-frame phase was therefore pure flicker.
				// The measurement that followed says the argument was half right: with
				// the anti-aliasing off the flicker stops and with the camera standing
				// still it does not, so the picture is being moved by the SCENE's
				// jitter, not by this phase - freezing the phase removed one sample of
				// noise and left the symptom.
				//
				// 1039 puts the reflection back into the temporal history (composite1
				// composites it into `current`, before its resolve). With an
				// accumulator behind it, a phase that moves every frame is exactly
				// what that accumulator needs: eight jittered samples averaged instead
				// of one repeated. So the frame term is back, on the same eight-frame
				// period as the Halton table the whole frame is jittered with.
				float traceDither = fract(
					Bayer8(gl_FragCoord.xy) * 1.32
					+ float(frameCounter & 7) * 0.125);

				// BATCH 764: THE RAY DIRECTION IS JITTERED OVER THE CONE, WHICH IS
				// WHAT MAKES THE REFLECTION SPREAD RATHER THAN MERELY BLUR.
				//
				// The author's report, after 763 finally made the blur visible: the
				// texture in the reflection is soft now, but the SHAPE of the block
				// is still pinned where it was, where Bliss's reflection looks
				// smeared out. That is exactly right, and it is a difference in what
				// is being blurred.
				//
				// 763 blurred the COLOUR the ray came back with. A mip level is a
				// wider average of the picture, so the picture's detail softens while
				// its outline stays where the single ray put it - and one ray has one
				// outline.
				//
				// Bliss blurs the DIRECTION instead (lib/specular.glsl:355-362):
				//
				//     vec3 samplePoints = SampleVNDFGGX(viewDir, roughness, noise.xy);
				//     vec3 reflectedVector_L = basis * reflect(-normalize(viewDir), samplePoints);
				//
				// and that jittered vector is what its march walks along (:411). So
				// every pixel's ray leaves at a slightly different angle, lands on a
				// slightly different place, and the reflection's outline is spread
				// over the cone - which is what "smeared out" looks like, and what a
				// rough surface actually does: it reflects a range of directions, not
				// one direction with a soft colour.
				//
				// The two uniform numbers are the spatial dither this pass already
				// computes, so the cost is zero and the reflection stays correlated
				// with the highlight rather than reading as noise on top of it.
				//
				// ⚠️ The cone is the roughness in radians - the same angle the sky
				// half is averaged over - so both halves of the reflection now agree
				// about width. A mirror (roughness 0) draws a zero-width cone and
				// keeps its exact direction, which is why a mirror still reads as a
				// mirror.
				// BATCH 783: THE CONE IS DRAWN PBR_SSR_SAMPLES TIMES AND THE
				// TRACES ARE AVERAGED.
				//
				// One draw per pixel is one sample of a range, and a rough surface
				// reflects a range. The temporal resolve cannot fix that: it
				// averages across FRAMES, and one draw per frame is one draw per
				// frame however long the history is. Averaging the draws is what a
				// rough surface physically does.
				//
				// A sample that MISSES is not a sample of the reflection - it is
				// the sky, which the miss path below already falls back to. So the
				// average is over the hits only, and a pixel where nothing hit
				// keeps the sky it would have had. Counting a miss as black would
				// darken every reflection by the miss rate, which is the opposite
				// of what a wider cone should do.
				//
				// The distance is averaged the same way, because it is what picks
				// the mip level the colour is sampled at: a reflection that landed
				// at two different distances has to be blurred for the average of
				// them, not for whichever sample happened to be first.
				// BATCH 786: THE DRAW IS BEHIND PBR_ROUGH_REFLECTION, AND WITH IT
				// OFF THIS IS THE PLAIN MIRROR REFLECTION AGAIN.
				//
				// The loop below is written for the cone, so with the switch off it
				// runs exactly once over the exact direction - which is the same
				// arithmetic the pack had before batch 764, not an approximation of
				// it. That is deliberate: two code paths would be two things to
				// keep in step, and the one-sample case is already the shape the
				// loop has.
				//
				// The sample count is not read when the switch is off. There is one
				// exact direction and nothing to average, so PBR_SSR_SAMPLES is a
				// cone setting and says so in its own note.
				#ifdef PBR_ROUGH_REFLECTION
					const int reflectionSamples = PBR_SSR_SAMPLES;
				#else
					const int reflectionSamples = 1;
				#endif

				vec3 tracedSum = vec3(0.0);
				float tracedDistanceSum = 0.0;
				float tracedHits = 0.0;
				float tracedFillHits = 0.0;

				for (int sampleIndex = 0; sampleIndex < reflectionSamples; sampleIndex++) {
					// A mirror has one direction, so the extra draws of a fully wet cone would all walk
					// the same ray (batch 961). Breaking is cheaper than drawing it PBR_SSR_SAMPLES times
					// and averaging identical answers, and the loop bound stays the #define it was.
					if (sampleIndex > 0 && reflectionRoughness <= 0.0) {
						break;
					}

					#ifdef PBR_ROUGH_REFLECTION
						vec3 rayDirection = reflectionRoughness > 0.0
							? PbrReflectionDirectionJittered(
								worldNormal,
								viewDirection,
								reflectionRoughness,
								PbrReflectionNoisePair(float(sampleIndex)))
							: worldReflected;
					#else
						vec3 rayDirection = worldReflected;
					#endif

					// The dither is offset per sample as well, or every draw walks
					// the same ladder and the samples differ only in where they
					// start - which is a much weaker spread than the cone.
					float sampleDither = fract(
						traceDither + float(sampleIndex) * 0.125);

					bool sampled = ScreenSpaceRaytrace(
						true,
						textureSize(depthtex1, 0),
						colortex12,
						gbufferProjection,
						gbufferProjectionInverse,
						viewPos,
						mat3(gbufferModelView) * rayDirection,
						windowToNdc,
						TaaJitter() * 0.5,
						sampleDither,
						hitPos,
						hitViewPos,
						traceExit
					);

					reflectionMissReasonOut = traceExit;

					if (sampled) {
						// A hit the ray only went BESIDE rather than through - the silhouette fill,
						// exit 6 (batch 941). Counted rather than weighed per sample, because the
						// weight the reflection is composited with is one number for the whole cone.
						if (traceExit > 5.5) {
							tracedFillHits += 1.0;
						}
						tracedSum += textureLod(
							colortex4,
							hitPos,
							PbrReflectionLod(
								reflectionRoughness, length(hitViewPos - viewPos))).rgb;
						tracedDistanceSum += length(hitViewPos - viewPos);
						tracedHits += 1.0;
					}
				}

				if (tracedHits > 0.0) {
					reflectionHitOut = true;
					reflectionHitDistanceOut = tracedDistanceSum / tracedHits;

					// The share of this pixel's cone that came back with something the ray never
					// crossed, as a colour weight: 1.0 for a fully crossed cone, 0.15 for a
					// fully filled one (PBR_SSR_FILL_CONFIDENCE). Since batch 1041 it is used in
					// the `environment = mix(environment, hitColor, ...)` below, NOT in the weight.
					traceConfidence = mix(
						1.0,
						PBR_SSR_FILL_CONFIDENCE,
						tracedFillHits / tracedHits);

					// The edge and hand fades are per HIT, not per pixel, so they
					// are applied to each sample before it is summed. They are
					// recomputed here from the averaged distance, which is the one
					// approximation this loop makes: a sample that landed at the
					// screen edge and one that landed in the middle are faded by
					// the same amount. Splitting the sum per sample would need the
					// hit position kept for each, and the fade is a tenth of the
					// screen wide - the error is confined to that band.
					vec3 hitColor = tracedSum / tracedHits;

					// Fade the result out near the edge of the screen, where the
					// ray is about to leave the buffer and there is nothing more
					// to find. Without this the reflection would stop at a hard
					// line.
					vec2 hitPosAbs = abs(hitPos * 2.0 - 1.0);
					float edgeFade = min(
						1.0,
						(1.0 - max(hitPosAbs.x, hitPosAbs.y)) / 0.10);

					// Batch 663: the hand and the held item are not part of the
					// world, so they are not part of what the world reflects.
					//
					// They are drawn in front of the camera at their own depth,
					// which means the march - reading native depthtex1 through
					// half-res colortex12 since b1043 - can land on them like
					// any other geometry, and what it then samples out
					// of the previous frame is the player's own arm where a
					// floor or a wall should be. The two depth buffers separate
					// the case exactly: depthtex0 has the hand in it, depthtex2
					// does not, so the hand is where the first is the nearer.
					// A hit there is treated as a miss, which is the same answer
					// the surface would have given before the trace ran: the sky.
					//
					// The texel is clamped because a hit two thousandths of a
					// pixel outside the buffer is not a place, and a fetch there
					// has no defined result.
					ivec2 hitTexel = clamp(
						ivec2(hitPos * 2.0 / windowToNdc),
						ivec2(0),
						ivec2(textureSize(depthtex0, 0)) - 1);
					float handFade = texelFetch(depthtex0, hitTexel, 0).r
						< texelFetch(depthtex2, hitTexel, 0).r
						? 0.0
						: 1.0;

					// BATCH 1041: THE FILL-CONFIDENCE IS APPLIED TO THE COLOUR, NOT THE WEIGHT.
					// What batch 941 did was multiply the whole reflection weight by 0.15 at a
					// fill hit, and under PBR_ENERGY_CONSERVATION that hands 85% of the
					// pixel back to the surface's OWN colour. Where the reflection was the
					// bright thing (sky, a lit wall) and the surface's own colour is dark,
					// that is a black patch - the author's hand-shaped blob, which arrived
					// exactly between b940 and b941. The confidence says the traced colour
					// is less trustworthy, not that the surface reflects less: so it mixes
					// the traced colour towards the sky it already had, in colour, and the
					// weight stays the material's own Fresnel and smoothness.
					environment = mix(environment, hitColor,
						edgeFade * handFade * traceConfidence);
				}

			}
		#endif

		// The smoothness gate is the one that decides whether this surface
		// reflects anything at all - see PbrReflectionSmoothness. It scales the
		// traced result as well as the sky, because both are answering the same
		// question: what does a surface this rough reflect? A rough surface
		// should be shown neither the sky nor a mirror image of the world.
		//
		// A metal is not held back by the global reflection strength. That
		// strength is there because a flat wash of environment over every
		// dielectric is what this looked like before it existed, and a metal is
		// the one case where the reflection is the material rather than a sheen
		// on top of it: Sundial gives it no such factor at all, and this dial is
		// how much of one to keep.
		float strength = mix(
			PBR_REFLECTIONS_STRENGTH,
			PBR_METAL_REFLECTION_STRENGTH,
			metalness);

		// Nothing to reflect is not the same as reflecting black.
		//
		// The weight below is what the caller takes OUT of the picture when it
		// replaces instead of adding, so it may only be as large as what the
		// reflection actually brings back. Indoors, underground and wherever the
		// sky is out of sight, the environment here is nothing at all - and a
		// weight of nearly one against an environment of zero is a surface
		// multiplied towards black and given nothing in its place. That is what
		// happened to metals: their Fresnel is high at every angle, so they lost
		// most of their own light to a reflection that had no light in it.
		// (Batch 621 section 20, which is where the floor comes from.)
		//
		// The floor is a luminance of a fiftieth, which is the point where a
		// reflection stops being able to stand in for a surface's own colour.
		//
		// Batch 725: it is a test of PRESENCE, and only the miss case needs it.
		// The trace already answers whether anything was sampled at all, and a
		// hit is a sample of the world however dark it is - the reflection of a
		// black block is black. Growing the floor out of the sampled colour
		// instead made the weight smaller exactly where the hit was darker, so a
		// hit below the floor kept the reflective surface's own colour instead of
		// replacing it: on a pale polished block the darkest content came out the
		// brightest, with the shape and the hue intact and at every viewing
		// angle. `_chain/_team_bfog/reflection_value_chain_725.py` sweeps the chain:
		// d(out)/d(hit luminance) was negative, down to -20.8 at a hit luminance
		// of 0.01, and is +0.73 everywhere once the flag below is used.
		//
		// The miss case keeps the floor exactly as it was: there the environment
		// really is the sky term, and "no sky in sight" is the case it was
		// written for.
		//
		// Batch 726: a dimension whose sky is not an atmosphere is the second
		// case where the floor is the wrong question. The End's sky is a star
		// field with a floor of about 0.0035, which is below this floor by
		// construction - so even with the exposure gate above opened, the floor
		// would scale the weight down to a fortieth and the reflection would
		// still be missing. Where the sky is always there, it is there however
		// dark it is, and the same predicate that opened the exposure gate
		// answers it.
		float environmentLuminance = dot(
			environment,
			vec3(0.2126, 0.7152, 0.0722));
		float environmentPresent = (reflectionHitOut || skyIsAlwaysThere)
			? 1.0
			: smoothstep(0.0, 0.02, environmentLuminance);

		// How much of the environment this surface takes, as a colour, before the
		// environment itself is multiplied in.
		//
		// Reported separately as well as used below, because the caller needs it:
		// with PBR_ENERGY_CONSERVATION on, the reflection REPLACES that fraction
		// of the picture instead of being added to it, which is the difference
		// between a metal and a metal with a white film over it. Bliss composites
		// the same way - mix(DarkenedDiffuseLighting, reflection, F0) - and it is
		// why its metals stay the colour of their metal.
		// The clamp is applied once and the clamped value is what is returned, and
		// that is not tidiness - it is the difference between a metal and a blown-out
		// white mirror (batch 626).
		//
		// With PBR_SPECULAR_STRENGTH at 2.0 a metal's weight is routinely above one:
		// iron's reflectance is 0.78, so 2.0 * 0.78 is 1.56. The composite below
		// subtracts `weight` from the picture and adds the reflection back in its
		// place, so an unclamped weight subtracts one at most - the clamp on the
		// weight the caller reads - and adds one and a half. The surface then reflects
		// half again more than the light that reached it, its own colour is replaced by
		// more than all of it, and what is left on screen is a pale wash where the
		// metal's reflectance should have been visible. It went unnoticed until the
		// strength was raised from 1.0, which is the only value at which every weight
		// was already below one.
		//
		// A surface cannot reflect more than all of the environment it stands in, which
		// is what the clamp says; the strength then only decides how quickly a surface
		// gets there, not how far past it goes.
		vec3 weight = strength
			* PbrReflectionFresnel(f0, PbrMetalF82(metalID), NdotV, roughness)
			* reflectionWeight
			* environmentPresent;
		// NOTE (batch 1041): traceConfidence is NOT here any more. It is the colour
		// mix at `environment = mix(environment, hitColor, ...)` inside the trace
		// block above. Multiplying the weight by it was batch 941's mask, and under
		// energy conservation it took the surface's own light away - the hand blob.
		reflectionWeightOut = clamp(weight, vec3(0.0), vec3(1.0));

		return reflectionWeightOut * environment;
	#else
		// Nothing here reflects anything, so nothing may be taken out of the
		// picture in its name either.
		reflectionWeightOut = vec3(0.0);

		reflectionHitOut = false;
		reflectionHitDistanceOut = 0.0;
		return vec3(0.0);
	#endif
}
