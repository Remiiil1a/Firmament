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

// Water surface
#define BASIC 0
#define NOISE 1
// The water surface model. Each option has varying quality and performance.
#define WATER_SURFACE NOISE // [BASIC NOISE]
#if WATER_SURFACE == NOISE
	#include "/environment/water/surface_noise.glsl"
	#define WATER_PARALLAX
#else /* WATER_SURFACE == BASIC */
	#include "/environment/water/surface_basic.glsl"
	// TODO: Support water parallax on the basic water surface
#endif

#ifdef WATER_PARALLAX
	#include "/environment/water/parallax.glsl"

	// Distance in blocks out to which parallax mapping is applied to the water
	// surface. Blocks are the unit of the length(cameraRelativePos) it is
	// compared against below, and of the `far` that caps it.
	#define WATER_PARALLAX_DISTANCE 48.0 // [8.0 16.0 24.0 32.0 48.0 64.0]
#endif

// Water interaction waves (batch 682). The simulation lives in
// program/water_interaction and is stepped by two compute programs; this
// include brings in its constants and the one function the water normal
// below is tilted by. It is Iris only, and it degrades to nothing on its own
// when the simulation has not run - see the guards inside.
//
// Inside the same guard as the buffers above, and not because the simulations
// are the same thing: the two samplers this file declares are handed over by
// Iris, and the Voxy patch is handed its uniforms by name instead. A sampler
// it was never given compiles and reads zero, which is exactly the kind of
// silent miss that patch exists to avoid - so it never sees this include.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
	#include "/environment/water/water_interaction.glsl"
#endif

// Whether glass and stained glass reflect, the way water and ice already do.
//
// Glass reflects about 4% of the light that lands on it head on and nearly all
// of it at a glancing angle. That is what a window looks like: mostly you see
// through it, but from the side it turns into a mirror. Without this, glass is
// drawn with no specular response at all, so a pane is a hole in the world that
// happens to be tinted.
//
// The reflections come from the same code the water and ice reflections do, so
// they include the screen-space pass and therefore reflect the world rather than
// only the sky, and they fade out with the sky light like everything else here -
// glass deep indoors and underground stays unreflective.
//
// Water and ice are not affected by this: they always reflected, and their
// reflectance is decided below.
#define GLASS_REFLECTIONS
#ifdef GLASS_REFLECTIONS
	// Referenced with an #ifdef here so that Iris registers it as an option
	// rather than a plain define; the use is in lit.fsh.
#endif

// Whether ice reflects, the same sort of switch as the glass one above and on the same page
// (batch 914). Water always has and always will; ice is the surface where the mirror can be
// unwanted, because a frozen ocean with every block reflecting the sky stops being ice and becomes
// a sheet of sky.
//
// The gate is in lit.fsh, where `reflective` is decided. Ice is still counted as waterOrIce there,
// because that variable decides how a reflection FADES with sky light, which is a different
// question from whether it exists at all.
#define ICE_REFLECTIONS
#ifdef ICE_REFLECTIONS
	// Referenced with an #ifdef so that Iris registers it as an option; the use is in lit.fsh.
#endif


// How many steps each of the two reflection tracers may take (batch 807).
//
// They are separate numbers because they are separate costs, and the difference
// is not a matter of taste. `Raytrace` marches in METRES and doubles, so its
// samples are 2, 6, 14, 30, 62, 126, 254 ... - a budget of 24 puts seven of them
// inside a 256-block world and spends the other seventeen past the end of it.
// `ScreenSpaceRaytrace` marches in the SCREEN, so every step is one depth fetch
// at a place the ladder chose, and the cost is the same whether the ray is two
// metres long or two thousand.
//
// So the water's number is really "how far out does the march reach", and the
// solid's number is really "how finely is the screen divided". Turning the
// water's down shortens its reach; turning the solid's down coarsens its ladder.
//
// ⚠️ The water's is the one batch 489 tuned against a measured defect - water
// lost its reflection in a band under the horizon when the surface is viewed
// level - so lowering it is the change most likely to bring that back. The
// solid's has no such history: it was 24 by inheritance from the shared name.
//
// ⚠️ Both are read by lib/raytrace.glsl, which falls back to the old shared
// RAYMARCH_STEPS when either is absent, so a program that sets only that one
// keeps the behaviour it had.
#define WATER_RAYMARCH_STEPS 24 // [8 12 16 20 24 32 40 48 64]
#define SOLID_RAYMARCH_STEPS 12 // [8 12 16 20 24 32 40 48 64]

// Screenspace terrain reflections
#include "/lib/raytrace.glsl"

// Batch 1043: the SSR depth source for the two main translucent traces below.
// lit.fsh defines these for its TRANSLUCENT programs: colortex12 with half-res
// true for vanilla gbuffers_water (and any program reaching here with the
// plain opaqueDepth), native opaqueDepth with half-res false for DH_TERRAIN and
// EXTERNALLY_DEFINED_UNIFORMS. lit_voxy.fsh includes this file directly with
// EXTERNALLY_DEFINED_UNIFORMS and has no colortex12 binding: its opaqueDepth is
// vxDepthTexOpaque and the fallback keeps that native, full-resolution source,
// and no c12. DH_TERRAIN has its own dhDepthTex1 in the same way. Those native
// paths pass half-res false, so the full-size argument is unused: lit.fsh
// defines it ivec2(0), and the fallback above does the same for Voxy.
#ifndef TRANSLUCENT_REFLECTION_DEPTH
	#define TRANSLUCENT_REFLECTION_DEPTH opaqueDepth
#endif
#ifndef TRANSLUCENT_REFLECTION_FULL_SIZE
	#define TRANSLUCENT_REFLECTION_FULL_SIZE ivec2(0)
#endif
#ifndef TRANSLUCENT_REFLECTION_HALF_RES
	#define TRANSLUCENT_REFLECTION_HALF_RES false
#endif

// What glass reflects when the light lands on it head on.
//
// This is a property of the material rather than a value to taste: ordinary
// glass sits at about 4%, which is also the floor Steadfast puts under a
// dielectric's reflectance in the material decoding. It is a constant of its own
// rather than a reference to that floor because the two mean different things -
// one is what glass is, the other is what to assume when a resource pack says
// nothing.
const float GLASS_F0 = 0.04;

// Screenspace terrain refraction for water
#include "/environment/water/refraction.glsl"

// Whether the refraction sample is softened before it becomes the background,
// and by how much. Upstream Steadfast 0.9.0 ships this on at 0.45; it is a
// setting because it is a look rather than a correction, and because the
// inline form here costs four colour taps and four depth reads per water
// pixel that is refracting at all.
//
// The bubble is what it is for: without it a refraction that lands on a
// sharp edge shows that edge bending, which reads as glass rather than as
// water.
#define ROUGH_REFRACTION
#define ROUGH_REFRACTION_STRENGTH 0.45 // [0.0 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]

#if WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED
	// Integration between water absorption and refraction
	#include "/environment/water/absorption_refraction.glsl"

	// Sky light buffer for aiding refractive-based water absorption
	// TODO: This will prevent water absorption from working perfectly with
	// Voxy. This is not an immediate issue at the moment since it is
	// rarely visible, but it should be fixed...
	uniform sampler2D colortex5;

#endif

// The cloud direction map the reflection samples (batch 909), and the mapping that gets from a
// world direction to a texel of it. Both sides of that mapping live in the file below, so that the
// pass which fills the map and the pass which reads it cannot spell the arithmetic out twice and
// drift. `CLOUD_PANORAMA_READ` is what asks it for the sampler as well as the mapping: the pass
// that WRITES the buffer must not declare it as a sampler, or the loader has to pick a side.
#define CLOUD_PANORAMA_READ
#include "/environment/clouds/cloud_panorama.glsl"

#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
	// Color buffer to trace SSR in
	uniform sampler2D colortex4;

	// We need to use the view matrix to convert between world-space and
	// view-space.
	//
	// Stands back if it has already been declared - the cloud layer's programs do
	// that, and a repeated uniform declaration is an error. See the note in
	// /environment/clouds/volumetric.glsl.
	#if !defined(GBUFFER_MODEL_VIEW_DECLARED)
		#define GBUFFER_MODEL_VIEW_DECLARED
		uniform mat4 gbufferModelView;
	#endif

	// BATCH 755: THE THREE PREVIOUS-FRAME UNIFORMS ARE GONE.
	//
	// `previousCameraPosition`, `gbufferPreviousModelView` and
	// `gbufferPreviousProjection` were declared here for one reader: the water
	// reflection's reprojection of its hit into the previous frame's screen. That
	// reprojection was wrong - the buffer is current for water, see the long note
	// in TranslucentLighting - so it is gone and these went with it.
	//
	// ⚠️ They are NOT declared anywhere else in this file's include graph, and
	// nothing here reads them now. The hand's reflection in lit.fsh still
	// reprojects, and it declares its own copies where it uses them.

	// The frame number, for the dither the screen-space trace needs (batch 804).
	//
	// ⚠️ Declared here rather than borrowed from reflections.glsl, which has the
	// same declaration behind the same marker: that file is included only under
	// PBR_SSR, and the trace below runs whether or not the PBR path is on. A
	// declaration that arrives from a branch the program compiles away is the
	// failure batch 577 recorded - every ordinary setting then compiles a name with
	// nothing behind it.
	#if !defined(FRAME_COUNTER_DECLARED)
		#define FRAME_COUNTER_DECLARED
		uniform int frameCounter;
	#endif
#endif

#if !defined(DH_TERRAIN)
	// A fast and visually appealing approximation of refractions.
	#define SCREENSPACE_REFRACTION

	#if defined(SCREENSPACE_REFRACTION)
		#define WATER_REFRACTION_SAMPLE
	#endif
#endif

#if WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED
	#define WATER_REFRACTION_SAMPLE
#endif

vec3 parallaxWaterNormal(
	vec3 incident,
	vec3 cameraRelativePos,
	vec2 ddxWorldPos,
	vec2 ddyWorldPos,
	bool verticalNormal,
	vec3 worldNormal,
	// The frame the face has: tangent, bitangent, normal - see face.glsl.
	mat3 worldTBN
) {
	vec2 waterWorldPos = cameraRelativePos.xz + cameraPosition.xz;

	// The same position before the parallax mapping below moves it, kept for the
	// simulated wave field only (batch 685). Parallax moves where the pack samples
	// its own wave field; a simulated ripple sampled at the moved position slides
	// with the parallax and reads as a pattern painted onto that surface instead of
	// as water standing in the world, so the simulation is indexed by the world
	// position the fragment really is at.
	vec2 waveFieldPos = waterWorldPos;

	// Whether this face is standing up rather than lying flat - the side of a
	// waterfall, or the face of water flowing down a slope.
	bool sideways = abs(worldNormal.y) < 0.99;

	// If the normal vector is facing down instead of up, we need to flip the
	// results of our non-TBN calculations.
	float facing = worldNormal.y >= 0.0 ? 1.0 : -1.0;

	// Across a face that is not horizontal, x and z do not change: they are the
	// same for every fragment of it, and the wave field is a function of exactly
	// those two coordinates. It therefore comes out constant over the whole face
	// and the water reads as flat, whatever the surface style is set to. Folding
	// the height into the coordinate as well makes the same two-dimensional field
	// vary down the face, which is what gives falling water a surface.
	//
	// Recorded: Sundial's water surface is said to do the same thing for the same
	// reason, its sample coordinate being position.xz + vec2(position.y) - a
	// comparison with another pack, which nothing here stands behind. What this
	// line is careful about is taking the absolute height, not the
	// camera-relative one, so that the pattern does not slide when the camera
	// itself moves up or down.
	if (sideways) {
		waterWorldPos += vec2(cameraRelativePos.y + cameraPosition.y);
	}

	#if defined(WATER_PARALLAX) && !defined(DH_TERRAIN)
		// Parallax mapping stops at the edge of the vanilla render distance.
		//
		// Past that boundary the terrain belongs to another renderer, and its
		// water has no parallax of its own - so a surface that was still
		// displacing right up to the boundary would step visibly where the two
		// meet. `far` is exactly that boundary, and it is the same quantity the
		// screenspace shadows hand over at.
		//
		// The cost is that a short vanilla render distance also shortens the
		// parallax, since the parallax may then no longer reach past it.
		float parallaxDistance = float(WATER_PARALLAX_DISTANCE);

		#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
			// Not on the patch's path: far is a standard uniform, but that
			// program declares its own set and this is not in it.
			parallaxDistance = min(parallaxDistance, far);
		#endif

		// Fade out parallax mapping on faraway surfaces to avoid wasting
		// performance applying parallax mapping where the effect is not visible
		//
		// Also prevent parallax effects from taking place on sideways water,
		// because that does not really make sense with our 2D-only formulation
		// of water height.
		float parallaxStrength = clamp(
			(parallaxDistance - length(cameraRelativePos))
				/ (parallaxDistance * (1.5 - 1.0)),
			0.0,
			float(verticalNormal));

		if (parallaxStrength > 0.0001) {
			vec3 viewDirTangent = facing * incident.xzy;

			// BATCH 788: THE MARCH IS NOT RUN AT A DEGENERATE ANGLE.
			//
			// `viewDirTangent.z` is the world Y of the direction to this
			// fragment, so it is zero when the camera is level with the water -
			// which is where this pack draws water to the horizon. The march
			// divides by it, and `parallax.glsl` now floors that division, but
			// the honest answer at this angle is that there is no parallax to
			// apply: the surface is being seen exactly edge-on, so a displacement
			// along it has nowhere to go. Skipping the march says that directly
			// and costs nothing, rather than asking for a very large step and
			// relying on the march's own clamp to cancel it.
			//
			// The threshold is the same one the division uses, so the two cannot
			// disagree about where the degeneracy is.
			if (abs(viewDirTangent.z) > 1.0e-4) {
				vec2 offsetPos = WaterSurfaceParallaxMapping(
					waterWorldPos,
					ddxWorldPos,
					ddyWorldPos,
					timeSeconds,
					length(cameraRelativePos),
					viewDirTangent);
				waterWorldPos = mix(waterWorldPos, offsetPos, parallaxStrength);
			}
		}
	#endif

	// BATCH 756: the wave normal is given the DISTANCE TO THE CAMERA, and that is
	// what stops distant water flickering under TAA.
	//
	// The sample footprint the wave field is read at used to be derived from
	// `ddxWorldPos` / `ddyWorldPos` below - the world-space screen derivatives,
	// which are a screen-space quantity however they are computed. TAA jitters
	// gl_FragCoord every frame, this stage rebuilds its position from
	// gl_FragCoord, so those derivatives moved every frame and the normal jumped
	// with them. `length(cameraRelativePos)` is a world distance: the jitter
	// cannot reach it, and the normal becomes a function of world position and
	// time alone - which is what both reference packs' water normals are.
	//
	// The derivatives are still computed and still passed, because the parallax
	// mapping above needs them and because surface_basic.glsl has to keep the
	// same signature. See the note in surface_noise.glsl above
	// antialiasFootprint.
	vec3 waterNormal = WaterNormal(
		waterWorldPos,
		ddxWorldPos,
		ddyWorldPos,
		timeSeconds,
		length(cameraRelativePos));

	// A wave normal that is not a direction is replaced by the flat surface,
	// which is the one value in here that cannot be wrong.
	//
	// Three things above can produce one: the derivative frame, whose
	// determinants are held off zero but which is still the one place in this
	// calculation that divides by a quantity the view can drive to nothing; the
	// noise functions, which are handed a coordinate built out of a world
	// position and a view direction and are undefined for one that is not a
	// number; and the parallax march, which is a division by the vertical part of
	// the view direction and is skipped rather than guarded where that part is
	// small. Whichever of them does it, the answer is the same, and it is the
	// surface without its waves.
	//
	// The test is written as a comparison against half a unit rather than as a
	// check for a number, because there is no check for a number to write that
	// catches one: every comparison a NaN takes part in is false, so asking
	// whether the value is too small answers yes for a NaN, for zero, and for
	// nothing else. That is the shape this pack uses wherever a factor has to be
	// validated at the point of use.
	//
	// This is in the tangent space WaterNormal returns - the in-plane components
	// and the one out of the plane - so the flat surface is the third axis, and
	// both ways out of this function below turn it into the face's own normal
	// without knowing they were handed it.
	//
	// Recorded with the guard above: this was written to fix the flat black clump
	// reported on level-of-detail water and it did not, because that was the
	// absorption path and not a normal at all. It stays as the boundary guard it
	// is; the note in absorption_refraction.glsl is where the clump was settled.
	if (!(dot(waterNormal, waterNormal) > 0.5)) {
		waterNormal = vec3(0.0, 0.0, 1.0);
	}

	// BATCH 685: the simulated surface goes into the normal here - in the same
	// tangent space the pack's own wave normals live in, before the swizzle below
	// turns it into world axes. That is where the original implementation adds it,
	// and the reason is not bookkeeping: mixing it in beforehand is what makes the
	// two surfaces one surface, instead of a simulated tilt laid over an already
	// transformed normal.
	//
	// Flat water only: the field is a top-down height map, and the caller is the
	// one that knows which faces are flat.
	#if defined(WATER_INTERACTION) && !defined(EXTERNALLY_DEFINED_UNIFORMS)
		if (!sideways) {
			waterNormal = WaterInteractionTangent(waterNormal, waveFieldPos);
		}
	#endif

	// A face that is not horizontal needs a frame of its own. WaterNormal returns
	// the normal in tangent space, where Z points out of the surface and X and Y
	// point along it - and for water lying flat on the ground those two happen to
	// be east and north, which is why the swizzle below is written the way it is.
	// On a vertical face they are instead up the face and across it. Without
	// them the waves are applied as if the surface were flat on the ground: the
	// normal comes out pointing at the sky, so the side of a waterfall is shaded
	// and reflects exactly as if it were the top of a lake.
	//
	// The frame used here is the one the geometry itself carries rather than one
	// rebuilt from the world's up axis. On a block face lined up with the world
	// the two are the same frame up to the sign of each axis, which is most of
	// what water is ever drawn on; anywhere else - a mod's slope, a face at an
	// angle - they do not agree, and what the difference looks like is which way
	// across the face the waves run and how the field is stretched over it.
	if (sideways) {
		vec3 sidewaysNormal = normalize(
			worldTBN[0] * waterNormal.x
				+ worldTBN[1] * waterNormal.y
				+ worldTBN[2] * waterNormal.z);

		// No simulated ripple here: the field is a top-down height map, and a
		// standing face is not what it describes. The normal was left untouched
		// above for the same reason.
		return sidewaysNormal;
	}

	// Water lying flat on the ground, which is the common case: the face is
	// already known to point along the world's up axis apart from the sign, and
	// the field the waves come from was laid out over world x and z (see
	// waterWorldPos above), so the swizzle into world axes is exact here and
	// needs no frame at all.
	//
	// The same reasoning covers the view direction the parallax mapping is given
	// further up - it is written in the field's axes for the same reason, not
	// because the face frame is assumed to be the world's.
	// Everything the water does with a normal - the reflection's direction, the
	// Fresnel term, the refraction's offset and the absorption along its path -
	// reads what this function returns, and the simulated ripple is already part
	// of `waterNormal` by this point, so it affects all of them at once, the way a
	// real surface would.
	return facing * waterNormal.xzy;
}

#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
	// These are the view-space vectors that represent a one-pixel offset along
	// the X and Y axis in screen-space, respectively.
	uniform vec3 viewOffsetPixelX;
	uniform vec3 viewOffsetPixelY;
#endif

// How much of the sky this place can see: one in the open, zero under a roof or in a
// cave. Built in shaders.properties from the sky light at the player's eye, which the
// pack smooths over ten ticks each way - so it carries its own transition rather than
// needing one here.
//
// Guarded, and not because it is sometimes absent (batch 597): the Voxy patch reads
// it in the branch below, and that build is handed its uniforms BY NAME from
// voxy.json, which lists this one. A declaration here would then be a second
// declaration of the same name in the same program, which the pack's own source check
// rules out. So the patch gets it from its list and every other build gets it here -
// the same arrangement as the two uniforms above, and the reason both are written the
// way they are.
//
// See where the sun and the moon are drawn into the water's reflection, and
// /environment/effects/volumetric_fog.glsl for the other consumer.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
	uniform float caveFade;
#endif

// The reciprocal of one of the two determinants the derivative trace below
// divides by, held away from zero.
//
// Those determinants are the volume of the box the ray direction and the
// surface's own two edges span between them, so they are zero exactly when the
// ray lies in the surface's plane - which is the horizon of a water surface.
// The game's own water does not reach its horizon: its horizon is past the end
// of the rendered world, and no fragment of it is ever seen edge-on. Water on
// level-of-detail terrain does reach it, and a lake seen at a glancing angle has
// that horizon on screen as a band across the picture.
//
// What a zero there produces is an infinite barycentric coordinate. The
// derivative is that coordinate times a stretch vector, and an infinite
// derivative whose components are of opposite signs is not an infinite sum but a
// NaN - an infinite minus an infinite. A NaN wave normal makes a NaN reflection,
// a NaN reflection is a NaN colour, and a NaN written to the frame is a flat
// black pixel: not a dark colour but the absence of one, uniformly black with no
// texture or noise left in it.
//
// Recorded, because this was written to fix that and did not: the flat black
// clump reported on level-of-detail water was NOT this. It was the water
// absorption path - see the note in
// environment/water/absorption_refraction.glsl and batch 447. This guard stands
// on the argument above alone, as a guard against a black pixel from a
// different cause, and the report is what showed the difference between a
// theory that fits the evidence and the thing itself.
//
// Both edges are unit length by construction - they are the face's tangent and
// bitangent - and the ray direction is close to it, so one is the magnitude a
// surface seen face on gives and the floor below is one part in a million of
// that. Holding the determinant off zero leaves the derivative finite; it then
// comes out far larger than any real surface gives, which is the honest reading
// of a surface seen edge-on, and the wave functions' own antialiasing takes the
// waves out of it. What is left there is flat water.
float SafeDeterminantReciprocal(float determinant) {
	return 1.0 / (determinant >= 0.0
		? max(determinant, 1.0e-6)
		: min(determinant, -1.0e-6));
}

// This function is a method of computing the partial derivative of the world
// space position with respect to the screen space position (screen space
// partial derivative) using triangle intersections and the finite-difference
// method, but without requiring the calculations of a neighboring fragment.
//
// This technique is strongly inspired by the following paper:
//
// Christopher A. Burns and Warren A. Hunt, The Visibility Buffer:
// A Cache-Friendly Approach to Deferred Shading, Journal of Computer Graphics
// Techniques (JCGT), vol. 2, no. 2, 55-69, 2013
// Available online http://jcgt.org/published/0002/02/04/
//
// However, this implementation is a simpler variant that excludes the logic
// required for vertex attribute interpolation and fetching vertex positions,
// in favor of constructing a "hypothetical triangle" for the purpose of the
// intersection test that simplifies the resulting derivative calculations.
void dWorldPosdxdy(
	// View position of the fragment
	vec3 viewPos,
	vec3 worldTangent,
	vec3 worldBinormal,
	// dFdx(worldPos), computed with the finite distance method
	out vec3 ddxWorldPos,
	// dFdy(worldPos), computed with the finite distance method
	out vec3 ddyWorldPos
) {
	// Form a triangle in view-space with edge lengths of 1 with a plane that is
	// parallel to and overlapping the triangle plane that this fragment came
	// from. This "hypothetical triangle" is just to make our calculations more
	// straightforward but does not change their results.
	vec3 edge1 = mat3(gbufferModelView) * worldTangent;
	vec3 edge2 = mat3(gbufferModelView) * worldBinormal;

	// This is the Möller–Trumbore intersection algorithm:
	// https://en.wikipedia.org/wiki/Möller–Trumbore_intersection_algorithm
	//
	// I am summarizing the relevant part of the paper here.
	//
	// Given a triangle with vertices v0, v1, v2, we can define the following:
	//
	// edge1 = v1 - v0
	// edge2 = v2 - v0
	//
	// Then, for a ray with origin O and direction D, the ray distance (t) and
	// barycentric coordinates u and v are given by the following system of
	// equations, with T defined as O - v0:
	//
	// [ t ]
	// [ -D, edge1, edge2 ] * [ u ] = T
	// [ v ]
	//
	// Per Cramer's Rule, the solution is given by:
	//
	// [ t ]             1              [ det( T, edge1, edge2) ]
	// [ u ] =  --------------------- * [ det(-D,     T, edge2) ]
	// [ v ]    det(-D, edge1, edge2)   [ det(-D, edge1,     T) ]
	//
	// We do not care about the value of t here, and can simplify to:
	//
	// 1
	// [ u ] =  --------------------- * [ det(-D,     T, edge2) ]
	// [ v ]    det(-D, edge1, edge2)   [ det(-D, edge1,     T) ]
	//
	// We trace from an origin of (0, 0, 0), so the vector from viewPos to the
	// origin is just -viewPos. Because the negatives cancel out below, we can
	// just treat the vector from the center vertex (v0, viewPos) to the origin
	// as viewPos. Therefore, we can set T as viewPos.
	//
	// From linear algebra:
	// det(A, B, C)
	// = dot(cross(A, B), C)
	// = -dot(cross(A, C), B)
	// = -dot(cross(C, B), A)
	//
	// Expanding these determinants as cross products:
	//
	// 1
	// [ u ] =  --------------------------- * [ dot(cross(D, edge2), viewPos) ]
	// [ v ]    dot(cross(D, edge2), edge1)   [ dot(cross(viewPos, edge1), D) ]
	//
	// To avoid repetition, we introduce two variables:
	//
	// q = cross(viewPos, edge1)
	// p = cross(D, edge2)
	vec3 q = cross(viewPos, edge1);

	// These directions set up the intersection calculation we are using to find
	// the screen-space partial derivatives. We trace towards the triangle in
	// the direction of the current fragment, but then add one pixel up and one
	// pixel to the side for each trace.
	vec3 incident = normalize(viewPos);
	vec3 offsetX = incident + viewOffsetPixelX;
	vec3 offsetY = incident + viewOffsetPixelY;

	// Intersection for the trace along the screen in the X direction, in
	// barycentric coordinates.
	vec3 pdx = cross(offsetX, edge2);
	float invdetdx = SafeDeterminantReciprocal(dot(pdx, edge1));
	float dudx = invdetdx * dot(pdx, viewPos);
	float dvdx = invdetdx * dot(offsetX, q);

	// Intersection for the trace along the screen in the Y direction, in
	// barycentric coordinates.
	vec3 pdy = cross(offsetY, edge2);
	float invdetdy = SafeDeterminantReciprocal(dot(pdy, edge1));
	float dudy = invdetdy * dot(pdy, viewPos);
	float dvdy = invdetdy * dot(offsetY, q);

	// Transform the screen-space derivative from barycentric coordinates back
	// to world-space. The first barycentric coordinate is the movement toward
	// the first vertex, and the second is the movement towards the second
	// vertex.
	ddxWorldPos = worldTangent * dudx + worldBinormal * dvdx;
	ddyWorldPos = worldTangent * dudy + worldBinormal * dvdy;
}

// How much of the water's reflection to keep.
//
// 1.0 is every bit of it, which is what the pack has always drawn and what this
// is a way out of. It is here because the reflection is the one part of the water
// that reads as a shader rather than as water: a lake in a forest shows you the
// forest twice, and a pack that gets the reflection slightly wrong makes still
// water look like a mirror laid on the ground. Turning it down keeps the water's
// own colour and its Fresnel edge, and takes away the picture in it.
//
// 0.0 is no reflection at all - water lit and fogged like any other surface.
//
// It reaches level-of-detail water as well as the water beside it. Both go through
// TranslucentLighting, which is where this is applied, so there is one place it
// could have been and one place it is - see the note at the application below.
//
// It does not go above one. A Fresnel term is a fraction of the incoming light
// and cannot exceed all of it, so a setting that asked for more would not be
// answered with a brighter reflection - the factor goes straight into mix() and
// into the alpha below, and neither of those saturates: mix() extrapolates past
// the reflected colour, and the alpha comes back above one. A list that reached
// further would be a list of broken pictures, which is worse than a shorter
// slider. See BATCH_LOG.md 148.
//
#define WATER_REFLECTION_STRENGTH 0.5 // [0.0 0.1 0.25 0.5 0.75 1.0]

vec4 TranslucentLighting(
	vec4 fragmentColor,
	vec3 worldNormal,
	// The frame the face has: tangent, bitangent, normal - see face.glsl. Only
	// the water surface below uses it, but it is passed to everything so that
	// the call has one shape.
	mat3 worldTBN,
	vec3 cameraRelativePos,
	vec3 viewPos,
	float reflectionStrength,
	float skyLight,
	uint materialID,
	// The material data of this fragment and the normal it perturbs the surface
	// with. Programs without material data pass PbrNone() and the face normal,
	// which leaves every branch below exactly as it was.
	PbrSurface pbr,
	vec3 materialNormal
) {
	bool verticalNormal = worldNormal.y > 0.9999;

	// Adjust output for the remultiplied alpha blending mode:
	// glBlendFunc(sfactor=GL_ONE, dfactor=GL_ONE_MINUS_SRC_ALPHA)
	// 
	// Used for added flexibility with reflection calculations instead of:
	// glBlendFunc(sfactor=GL_SRC_ALPHA, dfactor=GL_ONE_MINUS_SRC_ALPHA)
	float srcAlpha = 1.0 - fragmentColor.a;
	fragmentColor.rgb *= fragmentColor.a;
	vec3 normal = worldNormal;

	// The direction from the camera to this fragment: normalize() of the
	// camera-relative position, because the camera sits at the origin of that
	// space and this fragment's position in it is the vector to it.
	//
	// That is world axes, not view space. cameraRelativePos has the camera's
	// translation taken out and the rotation left in, so normalizing it gives a
	// world-space direction - and everything built on it here is world-space
	// work: reflect() against the world-space normal below, the refracted
	// direction at the bottom, the sky reflection. That is deliberate, and it is
	// said again where the reflection is taken: view space is warped by nausea
	// and these calculations give wacky results there. The two places that need
	// view space convert into it explicitly, by multiplying by
	// mat3(gbufferModelView).
	vec3 incident = normalize(cameraRelativePos);

	// The frame of this face, which the world-space derivatives below are taken
	// in.
	//
	// These two vectors have to be unit length, and orthogonal with each other
	// and with the normal, or the intersection the derivative code performs
	// stops describing the plane this fragment came from - and only a face's own
	// tangent and bitangent are that on every face. They used to be hardcoded to
	// the world's east and north, on the grounds that a water face pointing up
	// has those as its own axes; that is true of the water the pack used to
	// draw, and of nothing else, and every translucent comes through here.
	vec3 worldTangent  = worldTBN[0];
	vec3 worldBinormal = worldTBN[1];

	// Compute ddxWorldPos = dFdx(worldPos) and ddyWorldPos = dFdy(worldPos)
	// without actually requiring the screen-space partial derivative functions
	// dFdx or dFdy, which are not compatible with discarded fragments or any
	// other form of non-uniform control flow. This is primarily a limitation in
	// practice with Voxy.
	//
	// The two world-space vectors must be of length 1 to avoid needing to
	// divide later on within the function, and they must be orthogonal with
	// both each other and the normal vector for correct results, hence by
	// definition they must be the tangent and binormal vectors, but their
	// order does not matter.
	vec3 ddxWorldPos;
	vec3 ddyWorldPos;
	dWorldPosdxdy(
		// Inputs
		viewPos, worldTangent, worldBinormal,
		// Outputs
		ddxWorldPos, ddyWorldPos);

	#ifdef SCREENSPACE_REFRACTION
		if (materialID == WATER) {
			normal = parallaxWaterNormal(
				incident,
				cameraRelativePos,
				ddxWorldPos.xz,
				ddyWorldPos.xz,
				verticalNormal,
				worldNormal,
				worldTBN);
		}
	#endif

	// Seen from under the water there is no world above to reflect, and the
	// screen-space pass would only find the water itself. isEyeInWaterFog is
	// the pack's own alias (declared in /environment/fog.glsl, which every
	// program that includes this file includes first); the game's
	// isEyeInWater is not available in all of those stages, so it cannot be
	// read here.
	if (reflectionStrength > 0.0001 && isEyeInWaterFog == 0) {
		// For non-water, allow the fresnel to go to zero and use the face
		// normal instead of any normal-mapping.
		//
		// Water uses a different F0 (minimum fresnel) value as well as normal
		// mapping for moving waves.
		//
		// If we wanted to be physically-based, the F0 for water should be
		// around 0.02 per Schlick's approximation, but that makes it too
		// see-through - which is why 0.1 is still the default here and 0.02 is
		// only a value to try (batch 671, following upstream 0.9.0, which
		// ships 0.02).
		#define WATER_F0 0.1 // [0.00 0.01 0.02 0.03 0.04 0.05 0.06 0.07 0.08 0.09 0.10 0.11 0.12 0.13 0.14 0.15 0.16 0.17 0.18 0.19 0.20 0.21 0.22 0.23 0.24 0.25 0.26 0.27 0.28 0.29 0.30 0.31 0.32 0.33 0.34 0.35 0.36 0.37 0.38 0.39 0.40 0.41 0.42 0.43 0.44 0.45 0.46 0.47 0.48 0.49 0.50 0.51 0.52 0.53 0.54 0.55 0.56 0.57 0.58 0.59 0.60 0.61 0.62 0.63 0.64 0.65 0.66 0.67 0.68 0.69 0.70 0.71 0.72 0.73 0.74 0.75 0.76 0.77 0.78 0.79 0.80 0.81 0.82 0.83 0.84 0.85 0.86 0.87 0.88 0.89 0.90 0.91 0.92 0.93 0.94 0.95 0.96 0.97 0.98 0.99 1.00]
		float F0 = materialID == WATER ? WATER_F0 : 0.0;

		// Glass does not need the resource pack to say anything: its reflectance
		// is a property of the material, and the Fresnel term below needs
		// something to start from or a pane would only ever reflect at a
		// glancing angle.
		if (materialID == GLASS || materialID == STAINED_GLASS) {
			F0 = GLASS_F0;
		}

		#ifdef PBR_SURFACE
			#ifdef PBR_TRANSLUCENT
				// Ice and glass are solid surfaces that happen to be drawn in
				// the translucent pass, so unlike water they have materials of
				// their own - and taking the reflectance and the normal from the
				// resource pack is what turns their reflections into reflections
				// of the material the pack authored.
				//
				// Water keeps the value above even here. See PBR_TRANSLUCENT in
				// pbr.glsl for why the two are not treated the same way.
				if (materialID != WATER) {
					// Glass is still floored at its own reflectance: a pack that
					// ships no specular map for a pane is not describing a
					// surface that reflects nothing, it is describing nothing at
					// all. Ice is left to the pack, since a pack's ice is often
					// closer to snow than to glass.
					F0 = max(
						dot(pbr.f0, PBR_LUMINANCE),
						materialID == ICE ? 0.0 : GLASS_F0);
					normal = materialNormal;
				}
			#endif
		#endif

		// If we didn't already calculate the water normal, calculate it now.
		#ifndef SCREENSPACE_REFRACTION
			if (materialID == WATER) {
				normal = parallaxWaterNormal(
					incident,
					cameraRelativePos,
					ddxWorldPos.xz,
					ddyWorldPos.xz,
					verticalNormal,
					worldNormal,
					worldTBN);
			}
		#endif

		// First, determine the reflected normal.
		//
		// While a bit atypical, we compute this reflection with world-space
		// vectors instead of view-space vectors. This leads to no visual
		// difference in most scenes, but when under the effects of nausea,
		// view space is warped and skewed, and these sorts of calculations
		// give wacky results, while doing them in world space leads to
		// correct reflection results.
		vec3 reflected = reflect(incident, normal);

		// TODO: This is a hack. Sometimes, we hit the "back" of a wave we
		// technically should not be able to see, and the reflected direction
		// goes underwater. Checking against the face normal detects this and we
		// fall back to using the face normal. This still is not correct, but is
		// better than the seriously ugly artifacts of when that happens.
		//
		// Not sure how to fix this best.
		if (dot(worldNormal, reflected) <= 0.0) {
			reflected = reflect(incident, worldNormal);
		}
		
		// Fresnel calculation. The actual fresnel value is modulated by the sky
		// reflection strength, which is affected by material properties and the
		// sky light strength and isn't just 1.0.
		//
		// The incident vector and normal vector are always 90 degrees or more
		// apart from each other - conceptually, the incident vector is always
		// sideways or downwards if the normal vector is upwards. This means the
		// dot product is always negative so adding it is really a subtraction.
		//
		// Otherwise, this follows the physically-based Schlick's approximation
		// for the fresnel factor:
		// https://en.wikipedia.org/wiki/Schlick's_approximation
		//
		// BATCH 789: THE BASE IS CLAMPED, AND THIS IS THE SAME FIX THE PACK
		// ALREADY MADE ONCE FOR THE SAME EXPRESSION.
		//
		// `incident` and `normal` are both unit vectors, so the dot product is
		// mathematically in [-1, 0] for water seen from above and `1.0 + dot` is
		// in [0, 1] - non-negative by construction. But neither operand is exact:
		// `normal` has been through the wave field and the parallax march, and a
		// dot product that is mathematically exactly -1.0 arrives as -1.0000001.
		// The base is then a little below zero, and `pow()` with a negative base
		// is undefined in GLSL - on the drivers this pack targets it is a NaN.
		//
		// This is not a theory. `reflections.glsl:542-568` carries the identical
		// expression with the identical clamp and a note that says it is the fix
		// for a black blot (BATCH_LOG.md 139). That one was found on reflective
		// surfaces; this one is the water's own Fresnel, and it was left
		// unguarded - the only unguarded `pow(1.0 + dot(...))` left in the pack.
		//
		// What a NaN here costs is worse than a wrong highlight: `fresnel` goes
		// into `mix(fragmentColor.rgb, reflectedColor, fresnel)` below and into
		// `srcAlpha *= 1.0 - fresnel`, so it reaches the water's colour AND its
		// alpha. And water is drawn with AFTER_DEFERRED, which puts it after the
		// deferred array and BEFORE composite1 - `IrisRenderingPipeline.beginTranslucents`
		// runs the deferred passes, then draws the translucent geometry, and the
		// composite stage is after all of it. So composite1's NaN-repair guards DO see
		// this colour, and the note here used to claim the opposite (b1021 corrected the
		// timeline). A black survives to the tonemapper only because nothing in that pass
		// treats a finite zero as a number that is not one.
		//
		// The exponent is a constant, so `pow` is the only way this can happen
		// and one clamp is the whole of the fix.
		float fresnel = F0 + (1.0 - F0)
			* pow(clamp(1.0 + dot(incident, normal), 0.0, 1.0), 5.0);
		// The water's reflection strength is scaled by the option here, and by the
		// material and by nothing else: ice and glass come through the same code
		// and keep every bit of their reflection, because a window and a frozen
		// lake are read as surfaces rather than as water, and dimming them is not
		// what the option is for.
		//
		// This is the only line the option is applied on, which is what makes it
		// reach the level-of-detail water as well: Voxy's water and the water drawn
		// by the chunk renderer both arrive at this function, so neither of them
		// can be left out of it.
		fresnel *= reflectionStrength
			* (materialID == WATER ? WATER_REFLECTION_STRENGTH : 1.0);

		// Very basic reflections using the sky gradient. There is no need to
		// apply fog to the sky reflection, as we apply fog at the very end for
		// the overall fragment (reflection + refraction + its own color.)
		//
		// The stars come with the sky, in the reflection of every surface that
		// has one - water and glass alike. They are part of the sky rather than
		// a decoration on the water, and a reflected sky without them is a sky
		// that has been emptied of the one thing left in it at night.
		//
		// The sun and the moon below are the exception and are water only; the
		// note there says why.
		//
		// In the End, neither of those is added. Fixed in batch 338, and both
		// halves were wrong there:
		//
		// * SkyStars is the Overworld's starfield, and the End's sky draws its
		// own - EndSkyColor calls EndStarfield - so adding this as well put
		// two starfields in the same water;
		// * SkyBodies draws the sun and the moon from this pack's copies of
		// the game's images, placed by sunPosition and worldSunVector, and
		// neither of those is empty in the End: it is the Overworld's sun,
		// so the End's water reflected a sun the End does not have. The user
		// reported exactly that.
		//
		// The test is EndSkyDimension rather than EndDimension because what
		// matters is which sky SkyColor returns, and that is the same question.
		// Which direction the sky term is taken along, kept in a variable because the cloud term
		// below has to follow the same direction: a vertical face is reflected at the zenith a few
		// lines down, and a cloud deck at the horizon under a zenith-blue sky would be two skies.
		// A face that stands up reflects the zenith rather than the horizon
		// (batch 675, and the fix is upstream 0.9.0's, word for word).
		//
		// The reflection of a vertical face points almost level, and the level
		// direction is the brightest band the sky has: SkyColor at the horizon
		// outshines it everywhere above. So every side of every waterfall and every
		// wall of water was reflecting the brightest part of the sky merely for
		// standing up - and in a cave, or after dark, that band is the blue the
		// horizon keeps long after the zenith above it has gone dark. That is the
		// blue the author saw on the sides of water in dark places.
		//
		// Upstream's own comment is "otherwise sideways water faces are way too
		// bright", and its answer is the one below: straight up instead. The dither
		// stays, so that the flat colour does not band.
		//
		// The test is the exactly-vertical one, as upstream writes it. A face that
		// leans - water on a stair, a mod's slope - has a reflection that really is
		// part way between the two, and the waves already tilt it; this is only for
		// the case where the face normal carries no height at all.
		//
		// ⚠️ THE DIRECTION IS CHOSEN BEFORE THE SKY IS READ (batch 995). This used to
		// evaluate SkyColor + SkyNebula + SkyStars at `reflected` and then throw that
		// away and evaluate SkyColor alone at the zenith - which both wasted a nebula
		// and left a standing face reflecting a nebula-free, star-free sky while the
		// sky directly above it had both. A waterfall's side therefore never showed
		// the nebula the water in front of it showed. Reading every term at one
		// direction fixes both halves at once, and the End guard stays: the End has no
		// Overworld starfield to reflect (batch 338).
		vec3 skyDirection = abs(worldNormal.y) <= 1.0e-4
			? vec3(0.0, 1.0, 0.0)
			: reflected;

		vec3 skyReflection = SkyDither(
			gl_FragCoord.xy,
			EndSkyDimension()
				? SkyColor(skyDirection)
				: SkyColor(skyDirection)
					+ SkyNebula(skyDirection)
					+ SkyStars(skyDirection));

		// ⚠️ THE CLOUD LAYER IN THE REFLECTION (batch 909). The sky term above is atmosphere only -
		// SkyColor has no clouds in it - and the traced buffer cannot supply them either, because
		// the layer is composited after that buffer is copied. So a mirror in this pack showed a
		// cloudless sky. The clouds now come from a direction map the deferred pass fills with the
		// same VolumetricClouds the visible sky is drawn with, one frame earlier; the file is
		// /environment/clouds/cloud_panorama.glsl and the reasoning for a map rather than a march
		// is at its top.
		//
		// ⚠️ THE THREE SWITCHES ARE ONE PER SURFACE CLASS, and every class here is already told
		// apart by its material: ice, glass (stained glass included - it is a surface with the same
		// reflection and a different material number), and everything else translucent, which is
		// water and is the surface whose reflection is the screen-space trace and its miss path.
		// A fragment whose switch is off keeps the cloudless sky it had before this batch.
		//
		// The mix is the same one the visible sky uses - `mix(sky, cloud.rgb, cloud.a)` - so a
		// cloud reads the same in a reflection as it does overhead, and an empty part of the map
		// (opacity 0) leaves the sky untouched.
		// ⚠️ WATER'S CLOUDS ARE NOT AN OPTION (batch 915). b914 wired this block behind
		// `SSR_CLOUD_REFLECTION` for every class, which meant the switch also turned the clouds off
		// in water - and water is the surface this whole feature exists for, with no switch of its
		// own to turn them back on. The author caught it. So water is unconditional now and only
		// ice and glass answer to a switch, which is what the two switches were named for.
		bool cloudReflectionAllowed = materialID != ICE && materialID != GLASS
			&& materialID != STAINED_GLASS;

		#if defined(ICE_CLOUD_REFLECTION)
			cloudReflectionAllowed = cloudReflectionAllowed || materialID == ICE;
		#endif

		#if defined(GLASS_CLOUD_REFLECTION)
			cloudReflectionAllowed = cloudReflectionAllowed
				|| materialID == GLASS || materialID == STAINED_GLASS;
		#endif

		// ⚠️ HOW MUCH CLOUD IS IN FRONT OF THE REFLECTED SKY (batch 943). Kept rather than
		// discarded, because the two discs below are added AFTER the cloud has been mixed into the
		// sky - so a sun or a moon used to blaze through a solid overcast, while the same sky
		// beside it was grey. All three cloud styles reach this one number: the panorama is filled
		// by VolumetricClouds, which is the style switch's own function
		// (environment/clouds/volumetric.glsl), and it is the same tile for the game's water, for
		// Distant Horizons' water and for Voxy's - all three go through TranslucentLighting.
		float cloudCover = 0.0;

		if (cloudReflectionAllowed) {
			vec4 cloudReflection = CloudReflectionSample(skyDirection);

			skyReflection = mix(skyReflection, cloudReflection.rgb, cloudReflection.a);
			cloudCover = cloudReflection.a;
		}

		#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
			// The sun and the moon are added on top, on water only. The sky model
			// is atmosphere only, so without them the water reflected the air
			// with nothing standing in it, and a clear night had no moonlight on
			// it at all - see environment/sky/bodies.glsl.
			//
			// Glass and ice are left with the sky reflection and their own
			// Fresnel term. A disc of sunlight on a window reads as a hole in it
			// rather than as a reflection, because a window is being seen
			// through as much as reflected in, and the disc does not dim with
			// the part that is being seen through.
			//
			// Both directions are turned into view space here, where the game
			// holds the sun for the sky it draws - see SkyBodies. The third
			// argument is the world-to-view rotation, so that the quad the body
			// is drawn in is built in the same space as the two directions.
			//
			// Not in the End, as of batch 338. There is no sun and no moon
			// drawn in the End's sky, so a disc of either on the End's water is
			// a reflection of something that is not there - and it was there,
			// which is what the user saw. See the note above.
			// And NOT WHERE THE SKY CANNOT BE SEEN (batch 597): a water surface
			// under a roof was reflecting a sun that is not above it, which is the
			// same kind of mistake the End's water made in batch 338 when it
			// reflected the Overworld's sun. `caveFade` is the pack's own cave curve -
			// one out in the open, zero in a cave - so the disc fades out as the
			// player walks under cover rather than vanishing at a threshold.
			//
			// It multiplies the disc and not the whole reflection, because that is
			// what the author asked for and what is wrong: the sky colour behind the
			// disc is a separate question, and the water under a roof still has to
			// reflect something.
			if (materialID == WATER && !EndSkyDimension()) {
				skyReflection += SkyBodies(
					(gbufferModelView * vec4(reflected, 0.0)).xyz,
					normalize(sunPosition),
					mat3(gbufferModelView), WATER_BODY_BRIGHTNESS, MOON_TO_SUN,
					CelestialSunTint(worldSunVector.y))
					/ max(fresnel, 0.05) * caveFade * (1.0 - cloudCover);
			}
		#else
			// The patch's own program. It has neither the view matrix the
			// geometry here was drawn with nor the game's own sun position, so
			// both directions are taken from the world ones instead.
			//
			// They are converted by the same code, so the two of them agree with
			// each other, and that is all the comparison needs to put a disc on
			// the water. What is given up is only the agreement with the sun the
			// game draws in the sky - and that is the far terrain's water, where
			// the sky above it is small in the view and the disc does not sit
			// next to the real sun on screen.
			//
			// The End is skipped for the same reason as above. It cannot
			// normally get here at all - dimension.glsl answers "not the End"
			// for a program built this way, because the patch is handed no
			// dimension - but the test is written out rather than left implied.
			if (materialID == WATER && !EndSkyDimension()) {
				// No rotation wanted here: both directions are already in world
				// space, so the identity is what takes world to world.
				//
				// And the same cave fade as the branch above (batch 597): the sun
				// and moon should not be drawn into water that has no sky over it.
				// And the same cloud cover (batch 943): the view matrix is the only thing this
				// branch lacks, not the clouds.
				// ⚠️ DIVIDED BY THE WATER'S OWN FRESNEL (batch 966), and that is the whole
				// fix for "the sun in the water has no brightness".
				//
				// This value goes into `mix(fragmentColor.rgb, reflectedColor, fresnel)` a few
				// hundred lines down, so without the division a body worth the row's value
				// arrives on screen at that value times fresnel - well under one, looking
				// down into water - and the brightness row then has to be multiplied by a
				// factor of many to do anything at all.
				// Mellow v3.5 divides its reflected sun by Fresnel for the same reason, and
				// PLAN_bodies_real_964 section 7bis recorded it before this pack had a body
				// worth reflecting.
				//
				// The floor is 0.05 and not zero: the boost is capped at twenty, which is
				// enough to make the body the brightest thing on the water and not enough to
				// put a four-figure number into the fog the reflection is mixed through.
				skyReflection += SkyBodies(reflected, worldSunVector, mat3(1.0), WATER_BODY_BRIGHTNESS, MOON_TO_SUN,
					CelestialSunTint(worldSunVector.y))
					/ max(fresnel, 0.05) * caveFade * (1.0 - cloudCover);
			}
		#endif

		// The End's body, added to its own water the way the Overworld's sun and
		// moon are added to theirs - and this is where WATER_BODY_BRIGHTNESS
		// lives in the End.
		//
		// Batch 338 stopped SkyBodies from drawing the Overworld's sun and
		// moon in the End, which was right: the End has neither, and the user
		// could see the Overworld's sun reflected in its water. But the End's
		// body was then only ever in that reflection at the brightness it has in
		// the sky, and water is where a body is supposed to glare. There is no
		// End equivalent of SkyBodies, so the option appeared to do nothing
		// there, and the user reported both halves of that: the reflection was
		// too weak, and the brightness option did not work. See BATCH_LOG.md
		// 197.
		//
		// The multiplier is WATER_BODY_BRIGHTNESS - 1.0 rather than
		// WATER_BODY_BRIGHTNESS, because the sky reflection above already
		// contains the body once. Adding the row's value times it would make the
		// water that many times the sky plus one; adding one less gives exactly
		// the row's value, which is what the option means
		// and what the Overworld's water shows. At the option's lowest step of
		// 1.0 there is no glare at all, which is the honest reading of it.
		//
		// Only the body is scaled, never the sky around it: the lens, the
		// starfield and the nebula in the reflection stay where the option above
		// left them, exactly as only the disc of the sun is added to Overworld
		// water and not the sky it sits in.
		#ifdef END_GIANT
			if (materialID == WATER && EndSkyDimension()) {
				// The same axis the sky itself is drawn with: the FULL 4x4 inverse with
				// w = 1, which is the one form that also takes back out the translation the
				// mod's w = 1 sunPosition carries, so that the residual the 3x3 form leaves
				// behind is not in the reflection either (BATCH_LOG.md b504 and b506). It
				// costs one 4x4 transform, on End water pixels only, in a branch that
				// already evaluates the lens and the body below.
				//
				// The patch's own program has no sunPosition - see the note above - so it
				// keeps the worldSunVector form.
				#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
					vec3 endAxis = normalize((gbufferModelViewInverse
						* vec4(sunPosition, 1.0)).xyz);
				#else
					vec3 endAxis = normalize(worldSunVector);
				#endif

				// The lens is evaluated again for its ring, so that the Einstein
				// ring glints on the water too. It is about twenty ALU, on water
				// only, and the magnification it reports is not wanted here.
				float endMagnification = 1.0;
				float endRing = 0.0;
				EndLensBackground(reflected, endAxis, endMagnification, endRing);

				// ⚠️ DIVIDED BY THE WATER'S OWN FRESNEL AND CUT BY THE CLOUD COVER
				// (batch 986) - the same two factors the Overworld's bodies get above, and
				// for the same reason: this value goes into
				// `mix(fragmentColor.rgb, reflectedColor, fresnel)` a few hundred lines
				// down, so the division is what keeps the body's brightness in the water
				// the same at every viewing angle.
				//
				// ⚠️ NOT SCALED BY THE IN-WATER BRIGHTNESS ROW (batch 987). That row is
				// for the Overworld's small discs; the End's body is a huge disc that the
				// sky reflection above already carries once, so multiplying by it - the
				// row's default minus one - made the giant far too bright
				// in the End. The factor is one extra copy of the body instead, and the
				// division above cancels with the `mix(..., fresnel)` this value lands in:
				// the water shows the body at about twice the sky's brightness, at every
				// angle and at every setting of that row.
				//
				// ⚠️ NOT MULTIPLIED BY `caveFade`, AND THAT IS NOT AN OVERSIGHT.
				// `caveFade` is built from the eye's sky light (`shaders.properties`,
				// `fogInCave`), and the End has no sky light to read: it is zero everywhere
				// there for reasons that have nothing to do with caves, so the curve is zero
				// too. Multiplying this End-only branch by it would delete the body from
				// every End water surface instead of fading it. The fog solves the same
				// thing by applying `caveFade` on its Overworld branch alone; this branch
				// is the End by definition, so it takes the same answer.
				skyReflection += EndGiantBody(reflected, endAxis, endRing)
					/ max(fresnel, 0.05) * (1.0 - cloudCover);
			}
		#endif

		vec3 reflectedColor = skyReflection;

		// Allows water and ice to reflect the world in addition to the sky.
		#define SCREENSPACE_REFLECTIONS

		#ifdef SCREENSPACE_REFLECTIONS
			// Note: We don't have a separate terrain reflection strength. As it
			// turns out, in the same places that sky reflections look bad, the
			// limitations of SSR makes terrain reflections look bad too.
			// 
			// As a result, reflections are reserved for outdoors, not caves and
			// indoors.
			vec2 hitPos;
			vec3 hitViewPos;

			// Controls the base thickness and increase in thickness over
			// distance during raytracing, effectively the tolerance of
			// determining whether we are going
			// to accept a hit or not.
			//
			// X: initial thickness in meters
			// Y: additional increase in meters per raytracing step not directly
			// related to distance
			vec2 thicknessControl;

			// The mirror-like reflection of a solid surface - ice, glass, a
			// window pane - makes it harder to hide the stretching that the
			// thickness causes, so those use a low thickness. The wavy
			// reflection of water easily hides it, and a stretched reflection of
			// something still looks better than no reflection at all.
			thicknessControl = vec2(materialID == WATER ? 1.0 : 0.5, 1.0);
			
			vec3 reflectedView = mat3(gbufferModelView) * reflected;

			// BATCH 804: A SOLID SURFACE IS TRACED IN THE SCREEN, AND WATER IS
			// STILL TRACED IN THE WORLD.
			//
			// This is the split lib/raytrace.glsl already documents at the head of
			// ScreenSpaceRaytrace - "the material reflections are the only caller:
			// water keeps the march above, which is what its own thickness rule and
			// its own history were tuned against" - and until this batch the
			// material reflections were not honouring it. Glass, ice and stained
			// glass came through here and got the water tracer.
			//
			// What that costs is the whole of the author's report. Raytrace marches
			// in METRES and doubles, and its tolerance doubles with the step: for
			// the (0.5, 1.0) a pane passes, step 4 is 16 m out with an 8 m
			// tolerance, step 8 is 256 m with 128 m, and step 12 is 4096 m with
			// 2048 m. Vanilla terrain ends at the render distance, so the ray hits
			// by step 7 or 8 and the tolerance is 64 to 128 m - already wide, but
			// the thing it lands on is at least in the right part of the world.
			// Distant Horizons terrain does not end there, so the ray runs on to
			// step 10 or 12 and the tolerance is 512 to 2048 m: the hit is then
			// hundreds of blocks from the point actually being reflected, and
			// `hitPos` is what samples colortex4. That is a reflection of somewhere
			// else, drawn on the pane - which is exactly what "the reflected image
			// looks pasted onto the distant terrain" describes.
			//
			// ScreenSpaceRaytrace's tolerance is the depth ONE STEP OF ITS OWN
			// LADDER covers, not a number of metres, so it cannot run away with
			// distance: a grazing ray covers almost no depth per step and is tested
			// almost exactly, and a ray running away from the camera is allowed to
			// be wrong by the amount its own step is already wrong by. It also
			// bisects a hit onto the surface before it is sampled, so the colour
			// that comes back is the surface's own rather than the far side of the
			// step that went over it.
			//
			// ⚠️ WATER KEEPS THE MARCH ABOVE, and that is not an oversight. Its
			// thickness rule is the one batch 489 tuned against a measured defect -
			// water lost its reflection in a band under the horizon when the surface
			// is viewed level - and its reflection is a wide, soft average of a
			// large thing, so a hit a few metres off is invisible in it. A pane
			// reflects a block four metres away, and there a few metres off is the
			// whole error.
			//
			// ⚠️ The dither is the same spatial one the PBR path uses, and it is
			// needed here for the same reason: the ladder is a fixed lattice in the
			// screen and the caller takes a single point sample of the colour
			// buffer, so without a per-pixel offset neighbouring pixels land on the
			// same lattice points and the reflection shows the lattice as bands.
			// The frame term is what lets the temporal resolve average it away, and
			// it only works because the reflection is in the history - see the note
			// on the same expression in environment_reflection.glsl.
			bool hit;

			// Declared here rather than inside the branch that uses it, because
			// the distant retry below needs the same value: a name declared in a
			// block and read after it is the shape of the C1503 that shipped in
			// batch 570, and the pack's own check cannot tell a second declaration
			// in a sibling block from a leak out of the first.
			float traceDither = fract(
				Bayer8(gl_FragCoord.xy) * 1.32
				+ float(frameCounter) * 0.618034);

			// BATCH 1043: THE TWO MAIN TRANSLUCENT TRACES READ THE HALF-RESOLUTION
			// SSR DEPTH SOURCE colortex12 for vanilla programs. The ray still starts
			// at this full-resolution fragment, steps, jitter and weights are
			// unchanged, hit colour still comes from full-res colortex4, and the
			// hand fade still compares full-res depthtex0/depthtex2. Only depth
			// reads inside the tracer use c12, through RaytraceDepthRead (texelFetch
			// on the min-pooled half-res source).
			//
			// DH_TERRAIN (dh_water) and EXTERNALLY_DEFINED_UNIFORMS (lit_voxy) keep
			// their own native full-res depth via the macro fallback above: c12 is
			// built from depthtex1 and contains no Voxy/DH terrain. The DH retry
			// below stays native for the same reason; it is not moved to c12.
			// Refraction (RefractTrace) is not SSR and stays full-res opaqueDepth.
			// No translucent reflection is added by this batch.
			if (materialID == WATER) {
				hit = Raytrace(
					TRANSLUCENT_REFLECTION_HALF_RES,
					TRANSLUCENT_REFLECTION_FULL_SIZE,
					TRANSLUCENT_REFLECTION_DEPTH,
					projectionMatrix,
					inverseProjectionMatrix,
					viewPos,
					reflectedView,
					thicknessControl,
					hitPos,
					hitViewPos);
			} else {
				hit = ScreenSpaceRaytrace(
					TRANSLUCENT_REFLECTION_HALF_RES,
					TRANSLUCENT_REFLECTION_FULL_SIZE,
					TRANSLUCENT_REFLECTION_DEPTH,
					projectionMatrix,
					inverseProjectionMatrix,
					viewPos,
					reflectedView,
					windowToNdc,
					traceDither,
					hitPos,
					hitViewPos);
			}

			#if defined(DISTANT_HORIZONS) && !defined(DH_TERRAIN)
				// BATCH 806: THE DISTANT RETRY IS GONE FOR SOLID SURFACES, AND
				// THE REASON IS THAT IT CANNOT BE MADE TO WORK FROM HERE.
				//
				// What stood here retried the trace against the mod's own depth
				// (`dhDepthTex1`) with the mod's projection when the first trace
				// missed. The first trace reads the vanilla depth source (c12 in
				// vanilla gbuffers_water), and the mod writes its depth to its own
				// textures and never to depthtex1 - so past the vanilla render
				// distance the first trace has nothing to find. Every reflection of
				// distant terrain therefore came from this retry, and nothing else.
				//
				// ⚠️ WHY IT CANNOT WORK, in the order the evidence arrived. The
				// retry is a SCREEN-SPACE ladder: it places its samples at fixed
				// fractions of the screen and reads a depth at each one. That is
				// sound only if the depth texture it reads is the screen's own
				// picture. `dhDepthTex1` is not: Iris allocates it at the main
				// render target's size but fills it with a copy sized by the mod's
				// own texture (`DHCompatInternal.copyTranslucents`), and this file
				// already records the assumption as unsafe for the refraction trace
				// - "on distant-horizons terrain the depth buffer the trace uses is
				// a different texture, and it need not have the screen's
				// resolution". A ladder that reads the wrong texel accepts a
				// crossing the ray never made, and `hitPos` is then a screen
				// position the ray merely passed through - which is a coherent
				// patch of picture from a place that was not reflected. That is the
				// author's report, word for word: an image pasted onto the pane.
				//
				// ⚠️ AND THE SYMPTOM MOVES WITH THE VIEW, which is the second half
				// of the same fact. A screen-space ladder's samples are anchored to
				// the screen, so a camera that turns moves every sample across the
				// world; against a depth texture whose texels do not line up with
				// the screen, the error is not a constant offset but a function of
				// the view. That is why the wrong image shakes with the view and
				// does not sit still under view bobbing, while the water's
				// reflection - which is traced in the world, in metres - does not.
				//
				// ⚠️ SO THE HONEST ANSWER IS TO NOT TRACE THERE. A pane whose
				// reflection runs past the vanilla render distance keeps its sky
				// reflection and gets no terrain reflection. That is a missing
				// reflection, which is the trade this pack already makes elsewhere
				// and which reads as a pane rather than as a picture of somewhere
				// else. The alternative - keeping the retry and hoping the two
				// textures line up - is what shipped and what the author reported.
				//
				// ⚠️ WATER KEEPS ITS RETRY, and that is not an oversight. Its
				// reflection is a wide, soft average of a large thing, so a hit a
				// few metres off is invisible in it; a pane reflects a block four
				// metres away, and there a few metres off is the whole error. The
				// water path also marches in the WORLD rather than the screen, so
				// the resolution mismatch above does not apply to it in the same
				// way - its samples are placed by distance, not by screen fraction.
				// Batch 1043: this retry is against DH's own depth (dhDepthTex1),
				// which is not in depthtex1 and so is not in c12. It stays native,
				// full-resolution, half-res flag false.
				if (!hit && materialID == WATER) {
					hit = Raytrace(
						false,
						ivec2(0),
						opaqueDepthDistant,
						projectionMatrixDistant,
						inverseProjectionMatrixDistant, 
						viewPos,
						reflectedView,
						thicknessControl,
						hitPos,
						hitViewPos);
				}
			#endif

			if (hit) {
				vec2 hitPosAbs = abs(hitPos * 2.0 - 1.0);
				float hitPosMax = max(hitPosAbs.x, hitPosAbs.y);
				float visibility = min(1.0, (1.0 - hitPosMax) / 0.10);

				// The hand is not part of the world, so it is not part of what
				// the world reflects - the same test environment_reflection.glsl
				// makes for a material reflection (batch 663), and the same pair
				// composite1's handInFront compares. depthtex0 has the hand in
				// it, depthtex2 does not, so the hand is where the first is the
				// nearer; a hit there is no hit, and visibility falls to zero so
				// the surface keeps the sky it had before the trace. Both traces
				// arrive here, and so does the distant-horizons retry above
				// rewriting `hit` - which is why the test sits here, after it,
				// rather than on either trace: one answer for every way of
				// getting a hit, water's world march, a pane's screen ladder
				// and the retry alike.
				//
				// Voxy is handed this file with no depthtex0/depthtex2 of its
				// own: its opaque depth is a texture of the mod's own, with
				// different meaning, so the test is compiled out there - every
				// hit stands, which is the answer this test gives wherever it
				// does not fire. lit_voxy.fsh declares the constant 1.0 beside
				// the include for the macro expansion that names it.
				#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
					// The texel is clamped because a hit a hair outside the
					// buffer is not a place, and a fetch there has no defined
					// result.
					ivec2 hitTexel = clamp(
						ivec2(hitPos * 2.0 / windowToNdc),
						ivec2(0),
						ivec2(textureSize(depthtex0, 0)) - 1);
					float handFade = texelFetch(depthtex0, hitTexel, 0).r
						< texelFetch(depthtex2, hitTexel, 0).r
						? 0.0
						: 1.0;
					visibility *= handFade;
				#endif

				// The fade is wanted only when the player is looking down at the
				// water rather than level with it or up at its underside, so
				// the reflection is left alone to the edge of the screen for a
				// level or upward view and taken out there for a downward one.
				//
				// The quantity that decides it is the Z-component of the face
				// normal in view space, which is positive for an upward-facing
				// face the camera is looking down on: view space looks along -Z,
				// so a face turned back towards the camera has a positive Z.
				//
				// ⚠️ THE MATRIX HAS TO BE APPLIED TO THE NORMAL, NOT ITS THIRD
				// COLUMN DOTTED WITH IT (batch 987). The third COLUMN is the world
				// Z axis carried into view space, so dotting it with a WORLD-space
				// normal mixes the two spaces and returns
				// (transpose(gbufferModelView) * worldNormal).z - the inverse
				// rotation's answer. A level camera made both forms zero, and a
				// pitched one flipped the sign, so the fade below never opened on
				// calm water seen from above; add any yaw and the answer swung with
				// the camera instead of staying still. The line below is the
				// view-space Z of the normal, which is what the fade asks for.
				float viewNormalZ = (mat3(gbufferModelView) * worldNormal).z;
				visibility = mix(1.0, visibility, clamp(viewNormalZ, 0.0, 1.0));

				// What the ray hit, in the world axes of this frame, and where the
				// colour buffer it is read from has that point.
				//
				// ⚠️ THE HIT IS SAMPLED WHERE THIS FRAME PUT IT (batch 755). The
				// block that used to stand here reprojected the hit into the
				// PREVIOUS frame's screen position first, on the strength of the
				// claim that colortex4 holds the frame before this one. That claim
				// is false for water, and copy_and_fog.fsh says so itself: the
				// buffer is not cleared between frames because ONE reader runs
				// before that pass writes it - the hand's reflection, in lit.fsh,
				// during the gbuffers stage - and everything that reads it later in
				// the frame gets the copy that pass wrote, every frame.
				//
				// Water is drawn AFTER deferred (gbuffers_water.fsh defines
				// AFTER_DEFERRED), so it is one of the later readers: what stands
				// in front of it is this frame's picture.
				//
				// Reprojecting then reads the right picture at the wrong place: the
				// whole reflection moves by one frame of camera motion, and a thin
				// thing like a ridge or a shoreline slides off the reflection of
				// itself onto whatever this frame has behind it - usually sky. That
				// is a missing reflection that no change to the trace can fix, which
				// is what batches 489, 513, 514 and 515 all tried to do. The hand's
				// reflection is the reader that does see a frame-old buffer, and its
				// reprojection lives with it, in lit.fsh.
				//
				// ⚠️ THIS WAS TRIED ONCE BEFORE AND REVERTED (b516, commit 4ec983f,
				// reverted by c242fd3). The author reported "this build has a
				// problem", and the batch log records that the mechanism itself was
				// never disproved - b518 then found the real cause of the missing
				// reflections was the depth test in lib/raytrace.glsl treating an
				// out-of-range z as a reason to stop, which is fixed now. So the
				// change is made again on the author's instruction, with that
				// difference in place. If reflections go missing again, check
				// whether the symptom is "standing still" - that is the trace, not
				// this.
				vec3 cameraRelativePosW;
				vec2 reflectionPos;

				#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
					// The hit's position in world axes, read out against the axes of
					// the matrix the geometry was drawn with: what is wanted is a
					// position relative to the camera, so the rotation applies and the
					// translation does not. The two forms agree anyway - that inverse is
					// exact, so its 3x3 block is that matrix's transpose (BATCH_LOG.md
					// b502) - which makes this the paired way round to write it rather
					// than a correction of an error. The fog below is what reads it.
					mat3 viewAxes = mat3(gbufferModelView);
					cameraRelativePosW = vec3(
						dot(hitViewPos, viewAxes * vec3(1.0, 0.0, 0.0)),
						dot(hitViewPos, viewAxes * vec3(0.0, 1.0, 0.0)),
						dot(hitViewPos, viewAxes * vec3(0.0, 0.0, 1.0)));
				#else
					// A program with externally supplied uniforms has no previous frame
					// to read (see voxy.json), which is the only case the branch above
					// used to treat differently - so the two now agree.
					cameraRelativePosW = (gbufferModelViewInverse
						* vec4(hitViewPos, 1.0)).xyz;
				#endif

				reflectionPos = hitPos;

				// Water that stands up is rough, and a rough surface does not show
				// a mirror: it shows a wide, soft average of whatever it faces.
				// Both packs this one follows filter a water reflection by
				// roughness for exactly that reason - Mellow blurs the reflected
				// image by a radius that grows with the distance to whatever was
				// hit (blur_variable, global/water.glsl), and Sundial stores
				// water's smoothness in its gbuffer and filters the reflection
				// with it (Composite5.frag). This pack had one unfiltered fetch,
				// which is why the sides of flowing water read as a sharp picture
				// of something they are not facing.
				//
				// The radius is in pixels and grows with the distance to the hit,
				// because the same roughness covers more of the screen the further
				// away the thing being reflected is - the rule Mellow's blur uses.
				// Water lying flat keeps the single fetch: its reflection is the
				// one the pack is known for, and it is not this batch's business.
				vec3 terrainReflection;

				if (materialID == WATER && !verticalNormal) {
					// Pixel size, taken from a uniform the Voxy patch also gets
					// rather than from windowToScreen, which it does not.
					vec2 pixelSize = windowToNdc * 0.5;
					float blurRadius = clamp(0.06 * length(hitViewPos), 2.0, 24.0);

					// Two rings of four taps, at half and full radius: cheaper to
					// write than a disc and even enough that the ring itself does
					// not show in the result.
					vec3 blurred = vec3(0.0);
					for (int i = 0; i < 8; i++) {
						float angle = float(i) * 0.7853982;
						float ringScale = i < 4 ? 0.5 : 1.0;
						vec2 offset = vec2(cos(angle), sin(angle))
							* (blurRadius * ringScale);
						blurred += texture(
							colortex4,
							reflectionPos + offset * pixelSize).rgb;
					}

					terrainReflection = blurred * 0.125;
				} else {
					terrainReflection = texture(colortex4, reflectionPos).rgb;
				}

				float fragDistanceW = max(
					abs(cameraRelativePosW.y),
					length(cameraRelativePosW.xz)
				);

				// Note: Using the sky light strength here, not the one where we
				// are reflecting - this could look odd with caves reflecting, but
				// I have not noticed any issue and loading the sky light
				// texture would not be free.
				//
				// BATCH 1060 (P2c module 1, native translucent takeover). For a native dry
				// water (and every other native translucent that reaches this path) the air
				// is now owned by the raw volumetric march + analytic tail and is applied
				// once to the whole pixel in composite2. The old full Fog here would add
				// its cubic and closed-form rain haze to the reflection a second time, so
				// the native takeover state uses FogBorderOnly instead: it keeps the
				// BORDER_FOG far band, the skyReflection gradient and the blindness /
				// underwater / lava branches of the shared FogCore and nothing else.
				// DH (DH_TERRAIN) and Voxy (EXTERNALLY_DEFINED_UNIFORMS) do not compile the
				// takeover macro and keep the original Fog call below in full; so do
				// wet/lava eye, blindness, Nether/other dimensions, other absorption modes,
				// VOLUMETRIC_FOG or ATMOSPHERE_FOG off (FOG_NATIVE_TRANSLUCENT_DRY_AIR false).
				vec4 fogForWater;
				#if defined(FOG_NATIVE_TRANSLUCENT_TAKEOVER)
					fogForWater = FOG_NATIVE_TRANSLUCENT_DRY_AIR
						? FogBorderOnly(
							skyReflection,
							fragDistanceW,
							fragDistanceW,
							skyLight)
						: Fog(
							skyReflection,
							fragDistanceW,
							fragDistanceW,
							skyLight);
				#else
					fogForWater = Fog(
						skyReflection,
						fragDistanceW,
						fragDistanceW,
						skyLight);
				#endif

				// We apply fog to the terrain reflection, but critically, the
				// fog we are applying is from the standpoint of the reflected
				// direction - that is, we are fading the terrain reflection
				// into its background, even if the water the reflection will be
				// applied to is in a different situation fog-wise.
				reflectedColor = mix(
					reflectedColor,
					terrainReflection * fogForWater.a + fogForWater.rgb,
					visibility);
			}
		#endif

		// Mix in the reflection color based on the fresnel factor, and reduce
		// the intensity of the background (destination) color accordingly.
		//
		// The short version is that we need to reduce the visibility of the
		// terrain behind the water even more when incorporating reflections.
		// ⚠️ ICE AND GLASS LOSE THEIR MIRROR IN THE RAIN; WATER DOES NOT (batch 928). The author
		// named ice, glass and PBR materials, and a lake going matte mid-shower is a different
		// picture from the one that was asked for - so water keeps its fresnel and the other two
		// take the sky's own fade. Scaling the mixing weight rather than the colour keeps the
		// bookkeeping honest: less reflection means more of the colour underneath, which is what
		// `srcAlpha` does with the same factor.
		float rainFade = (materialID == WATER) ? 1.0 : (1.0 - rainReflectionFade);

		fragmentColor.rgb = mix(fragmentColor.rgb, reflectedColor, fresnel * rainFade);
		srcAlpha *= 1.0 - fresnel * rainFade;
	}

	#if defined(WATER_REFRACTION_SAMPLE)
		// Only water is refractive for now as with our refraction calculation,
		// a normal map is a requirement for refraction, as otherwise the face
		// normal and normalmap normal are the same and we have no variance to
		// refract with.
		//
		// This is actually pretty desirable underground as it makes water far
		// more noticeable than it otherwise would be.
		//
		// TODO: Permit sideways water to refract, or make it just opaque.
		// Just do something.
		//
		// Water that stands up is taken here too. Its refraction direction comes
		// out as little more than the incident vector - the difference between
		// the wave normal and the face normal is what drives the offset, and on a
		// face that stands up they are nearly the same - so it warps the
		// background by a hair and, more to the point, it reaches the background
		// and the absorption below at all. Without this the sides of flowing
		// water had neither colour nor background: their own alpha is zero in
		// daylight, since it is the absorption that gives a water surface its
		// colour, so they came out as glass and were then thrown away by the
		// alpha test.
		if (materialID == WATER) {
			// Screen-space refraction implementation. We are working within the
			// following constraints:
			//
			// - Realistic refraction is relatively unintuitive: when you
			// encounter it in real life, it is a "whoa, weird, neat"
			// situation, but when it is in a renderer, it feels like a bug.
			// It's also not gameplay-friendly: objects appear in
			// substantially different locations than they actually are.
			// That would make mining sand from above water for example an
			// odd experience.
			//
			// - Even if we wanted realism, all we have is data on the screen. 
			// Realistic refraction will hide things that are on screen, and
			// show underwater objects not visible on screen. This will
			// reveal obvious artifacts when we can't access this information.
			//
			// - Realistic refraction results in such extreme distortion that we
			// need to actually raytrace through the scene, but the artifacts
			// and cost of doing so are not acceptable in screen space.
			// 
			// These combined factors mean that actually simulating physically
			// based refraction is NOT the goal. Instead, the effect we are
			// going for is warping the background based on how deep the water
			// is, such that a given fragment moves around fairly uniformly
			// around where it would otherwise be, rather than offsetting the
			// background significantly upwards/downwards from its actual
			// location.
			//
			// Instead, we use a non-physically-based refraction direction
			// calculation. We take the incident vector, and add the difference
			// between the normal-mapped normal and the face normal. Finally, we
			// normalize the result so that we can calculate offsets along a ray
			// with it.
			//
			// When we subtract the face normal from the wave normal, what we
			// actually get is a short vector that points slightly downwards but
			// otherwise in the direction of the wave.
			//
			// In practice, this approximates a side-to-side movement of the
			// refracted direction while broadly going in the same direction as
			// the original incident vector, which means that the incident
			// vector and refracted vector are close enough to make some
			// important approximations.
			vec3 refractedDir = normalize(incident + normal - worldNormal);
			float maxRefractDistance = 32.0;

			vec3 refractedDirView = mat3(gbufferModelView) * refractedDir;

			// TODO: Simplify this or perhaps make refraction not care about
			// the depth buffer at all.
			vec3 refractedScreenPos = RefractTrace(
				opaqueDepth, projectionMatrix, inverseProjectionMatrix,
			 	viewPos, refractedDirView, maxRefractDistance
			);
			vec3 ndcPosRefracted = refractedScreenPos * 2.0 - 1.0;
			vec4 viewPosHRefracted =
				inverseProjectionMatrix * vec4(ndcPosRefracted, 1.0);

			// BATCH 789: THE DIVISION BY `w` IS GUARDED, AND IT IS THE ONE PLACE
			// IN THIS FILE THAT DIVIDES BY A QUANTITY THE TRACE CAN DRIVE TO
			// ZERO.
			//
			// `refractedScreenPos.z` is a depth in [0, 1], and when the trace
			// reports that it reached the sky it is exactly 1.0 - the far plane.
			// The inverse projection's `w` collapses there, and this division
			// runs BEFORE the two places that handle the sky case (`:1424` and
			// `:1494`), so it is asked for a position the projection cannot give.
			//
			// What it feeds is `absorption_refraction.glsl:181`,
			// `abs(viewPos.z - viewPosRefracted.z)`, which becomes the number of
			// metres of water the light travelled - and that goes into
			// `exp(meters * coefficients)`. A NaN there is a NaN attenuation, and
			// a NaN attenuation is a black pixel.
			//
			// The guard is the same shape the rest of this pack uses for a
			// quantity that may not be a number: a comparison, because a NaN
			// fails every comparison. A `w` that is not a usable number leaves
			// the position at the fragment's own, which is what the rejected-hit
			// paths above use as their fallback too.
			vec3 viewPosRefracted = viewPosHRefracted.w != 0.0
				&& abs(viewPosHRefracted.w) > 1.0e-6
				? vec3(viewPosHRefracted.xyz / viewPosHRefracted.w)
				: viewPos;

			#if defined(DISTANT_HORIZONS) && !defined(DH_TERRAIN)
				if (refractedScreenPos.z == 1.0) {
					refractedScreenPos = RefractTrace(
						opaqueDepthDistant,
						projectionMatrixDistant,
						inverseProjectionMatrixDistant,
						viewPos,
						refractedDirView,
						maxRefractDistance
					);

					ndcPosRefracted = refractedScreenPos * 2.0 - 1.0;
					viewPosHRefracted = inverseProjectionMatrixDistant
						* vec4(ndcPosRefracted, 1.0);

					// The same guard as the first division above, for the same
					// reason: this is the distant-horizons re-trace, and it is
					// reached exactly when the first trace reported the sky.
					viewPosRefracted = viewPosHRefracted.w != 0.0
						&& abs(viewPosHRefracted.w) > 1.0e-6
						? vec3(viewPosHRefracted.xyz / viewPosHRefracted.w)
						: viewPos;
				}
			#endif

			// Rough refraction (batch 672, following upstream 0.9.0): the sample is
			// softened before it becomes the background.
			//
			// Upstream blurs a half resolution copy of the frame with a thirteen tap
			// kernel and no depth rejection at all, which needs a pass and a buffer
			// this pack does not have to spare - colortex6 belongs to the light
			// bleed, and its sampling radius is tuned. This is the same idea inline:
			// the centre plus the four diagonal taps at one texel, and every tap is
			// checked against the depth buffer first. That check is not optional
			// here: the reason the sampling in this file goes through
			// RefractionSafeSample at all is that a tap in front of the water must
			// not be read, and a blur that ignores it would drag the edge it is
			// softening into the water.
			//
			// One texel is also as far as this can go without vouching for more:
			// RefractTrace's gather checked the four texels around this position,
			// and the diagonal taps sit on those.
			//
			// opaqueDepth is the program's own depth buffer - depthtex1 in the
			// normal programs, Voxy's own texture in the patch (see lit_voxy.fsh) -
			// so this compiles for both without asking which one it is.
			vec3 dstColor;
			#ifdef ROUGH_REFRACTION
				// The offsets are in the colour buffer's texels: on distant-horizons
				// terrain the depth buffer the trace uses is a different texture, and
				// it need not have the screen's resolution.
				vec2 refractionTexel = 1.0 / vec2(textureSize(colortex4, 0));
				vec3 sharp = RefractionSafeSample(
					colortex4,
					refractedScreenPos.xy).rgb;
				vec3 sum = sharp;
				float taken = 1.0;
				for (int i = 0; i < 4; i++) {
					vec2 at = refractedScreenPos.xy + vec2(
						(i == 0 || i == 3) ? -1.0 : 1.0,
						(i < 2) ? -1.0 : 1.0) * refractionTexel;
					if (any(lessThan(at, vec2(0.0)))
						|| any(greaterThan(at, vec2(1.0)))) {
						continue;
					}
					// Nearest, not bilinear: an interpolated depth across a silhouette
					// is a number that belongs to neither side, which is exactly the
					// fringe depthRange goes out of its way to avoid.
					float tapDepth = texelFetch(
						opaqueDepth,
						ivec2(at * vec2(textureSize(opaqueDepth, 0))),
						0).r;
					if (tapDepth < gl_FragCoord.z) {
						continue;
					}
					sum += RefractionSafeSample(colortex4, at).rgb;
					taken += 1.0;
				}
				dstColor = mix(sharp, sum / taken, ROUGH_REFRACTION_STRENGTH);
			#else
				dstColor = RefractionSafeSample(
					colortex4,
					refractedScreenPos.xy).rgb;
			#endif

			// When the trace reports that it reached the sky, what it hands back
			// is the position the ray *left* the water at - and on Voxy terrain that
			// position cannot be trusted. The depth marched there is Voxy's own
			// texture (`opaqueDepth` is vxDepthTexOpaque there, see
			// /program/world/lit_voxy.fsh), which holds data only where Voxy drew
			// opaque geometry. At the outer margin of its rendered region it holds
			// nothing, so the ray marches the whole 32-block budget and the "exit"
			// lands wherever the refracted direction points - far up the screen for
			// water looked at along the surface. The water is then coloured by
			// whatever is at that position, terrain included, and because that
			// position slides quickly across the picture as the view turns, what it
			// reads is dragged along with the camera; the resolve in composite1 then
			// accumulates the darker end of it until it is black.
			//
			// That this case is the reported one is not a guess: batch 450 painted
			// the water path by the trace's own answer, and the band came back in
			// the colour that meant "the trace reached the sky".
			//
			// The light arriving along a ray that left the water into the sky is the
			// sky in that direction, and this program has the direction
			// (`refractedDir`, above) rather than only the screen position. So the
			// sky is taken from the direction: the same colour the copy would hold
			// over open water, with nothing in it that can be dragged.
			//
			// It is then taken at full water depth rather than as bare sky. That is
			// the same assumption the sky branch of the absorption makes - "we went
			// through a lot of water" - and it is what keeps this from reading as a
			// hole in the water with the sky showing through it: the bare sky is
			// several times brighter than any water surface, so the far water came
			// out pale. The factor is WaterAbsorption(1.0), exp(-16, -3, -1), the
			// pack's own full-depth water colour - red gone, a deep blue-green,
			// which is what the water beside it looks like. The sky's own shape is
			// kept rather than replaced by a flat colour, so the sun, the moon and
			// the stars still come through, only muted. Batch 461.
			#if defined(EXTERNALLY_DEFINED_UNIFORMS)
				if (refractedScreenPos.z >= 1.0) {
					dstColor = SkyDither(
						gl_FragCoord.xy,
						SkyColor(refractedDir) + SkyNebula(refractedDir) + SkyStars(refractedDir))
						* vec3(0.0, 0.05, 0.37);
				}
			#endif

			#if WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED
				// The world-space upwards vector (0, 1, 0), transformed into
				// view space.
				//
				// Taking the dot product of the this vector and another view
				// space vector gives the Y-component of that vector in world
				// space, which is useful for measuring vertical distance and if
				// a vector is pointing up or down.
				//
				// This is just the simplified form of the standard matrix
				// multiplication for transforming from world space to view
				// space.
				//
				// TODO: This leads to inaccurate results during nausea
				vec3 upVector = gbufferModelView[1].xyz;

				// How far the light travelled through the water on its way to this
				// fragment, in metres - which is what the absorption below is now
				// measured in (batch 671).
				float waterDepth;

				dstColor = RefractionBasedWaterAbsorption(
					refractedScreenPos, viewPosRefracted, upVector,
					viewPos, verticalNormal,
					dstColor, colortex5,
					skyLight,
					waterDepth
				);
			#endif

			// A WATER FACE THAT STANDS UP IS THE END OF THE WATER (batch 713).
			//
			// The sides of water blocks are drawn wherever the neighbour is not water,
			// and at the edge of the loaded chunks the neighbour is nothing at all. Seen
			// from under the surface, that face is the cut edge of the water: there is no
			// world behind it, no water continuing past it, only the far plane. It still
			// goes through the refraction below - sideways water gets a refraction like
			// any other face, because otherwise it has neither colour nor background and
			// is dropped by the alpha test (see the TODO below) - so what it shows is the
			// background at a position a hair away, which there is the sky or nothing.
			// That is the boundary the author reported: a vertical pane of glass standing
			// at the end of the water with the void behind it, instead of more water.
			//
			// What it should be is water. Past a couple of metres every water colour in
			// this pack is the medium's own colour, and under the surface a standing face
			// has no reflection to show either (the reflection block above is skipped
			// there). So the face is made opaque and given the water's colour, and the
			// boundary reads as water continuing - the one answer that leaves nothing to
			// see.
			//
			// ONLY where there is nothing behind it, and that test is why this is safe:
			// a water face standing against a glass pane in an underwater base also
			// reaches here, and there the refraction is the whole point - it is how the
			// room behind the window is visible. The refracted sample's depth says which
			// case this is: the far plane is a face at the end of the loaded world, and
			// anything nearer is a surface the water is meant to show.
			//
			// Only under water. Above the surface the same faces are the water's own edge
			// against the air, seen with the sky behind them, and they belong to the look
			// of the surface as it is.
			if (isEyeInWaterFog == 1 && materialID == WATER
				&& abs(worldNormal.y) < 0.5
				&& refractedScreenPos.z >= 1.0) {
				// The water's own hue, the same one the fog uses (batch 717), so the cut
				// face reads as the same water rather than as a different, bluer one.
				fragmentColor.rgb = underwaterFogIntensity * WaterFogHue();
				srcAlpha = 0.0;
			}

			// To apply the refraction, sample the background texture at the
			// refracted position. The sampled color becomes our new background,
			// and as a result, we replicate the blending equation with it as
			// the "destination color" in terms of OpenGL blending.
			//
			// Our blend equation is:
			//
			// BlendResult = (SrcColor * 1) + (DstColor * SrcAlpha)
			//
			// In terms of our variable names, this is:
			//
			// fragmentColor = (fragmentColor * 1) + (dstColor * srcAlpha)
			//
			// Which simplifies to the following:
			fragmentColor.rgb += srcAlpha * dstColor;

			// Finally, make the fragment opaque based on the above blending
			// equation.
			//
			// You might wonder - what is the point of forward-rendered
			// translucents if refraction means we have to turn off translucency
			// anyways? The answer is that we can still get benefits if
			// translucent objects are in front of refractive objects.
			//
			// In other words, you can see water through stained glass if
			// stained glass doesn't have refraction enabled.
			srcAlpha = 0.0;
		}
	#endif

	return vec4(fragmentColor.rgb, 1.0 - srcAlpha);
}
