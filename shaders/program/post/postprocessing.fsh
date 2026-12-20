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

// Final fragment shader that implements tonemapping, debugging visualization,
// and all other postprocessing shader effects. As this shader pack follows a
// forward-rendering architecture with most effects implemented directly
// rather in a deferred pass, this program is very minimal.

// This is a very compact floating-point color format using 32 bits just as
// RGBA8 does, while permitting HDR colors.
//
// Note that even though this format lacks an alpha channel, translucency is
// still supported, as translucent alpha blending does not actually require
// writing to the alpha channel as in all cases we are drawing against an opaque
// background.
const int R11F_G11F_B10F = 0;
const int colortex0Format = R11F_G11F_B10F;

#include "/lib/tonemap_uncharted2.glsl"
#include "/lib/tonemap_uchimura.glsl"
#include "/lib/srgb.glsl"

// CAS strength, declared here as well as in /lib/taa.glsl:175 - the two must
// carry the same value and range. Only this line is duplicated; taa.glsl itself
// is not included here. The viewport size is declared once at the top of this
// file, unconditionally, for every configuration (b1044).
#define TAA_CAS 0.0 // [0.0 0.1 0.25 0.4 0.6 0.8 1.0]

// The dither the final write applies: see lib/dither.glsl for why it is here, why
// it is not Bayer8, and why it has no frame term.
#include "/lib/dither.glsl"

// The bloom's options, and its weights for the two levels the blur produces.
//
// Included here as well as in the four passes that build the blur, for two
// reasons: this is the pass that adds the result to the frame, and this is the
// one program that always runs, so the options are registered even when the
// bloom is off and its passes are skipped.
#include "/lib/bloom.glsl"

// The viewport size, read by the bloom samples below whether or not the medium
// is on. Since b1042 CasTap and the main BLOOM block pass viewWidth/viewHeight
// to BloomSampleTight, so final depends on them whenever BLOOM is on, whatever
// the fog setting. They used to be declared only under VOLUMETRIC_FOG or the
// GODRAYS debug views, which left the fog-off, DEBUG_NONE build without a
// declaration (b1044). Declared once here, before every branch;
// VIEW_SIZE_DECLARED makes the guarded blocks in motion_blur.glsl and the
// GODRAYS debug view no-ops instead of repeating a uniform.
#if !defined(VIEW_SIZE_DECLARED)
	#define VIEW_SIZE_DECLARED
	uniform float viewWidth;
	uniform float viewHeight;
#endif

// The medium's settings, for the DEBUG_PLUME_DENSITY and DEBUG_PLUME_LUT views
// below.
//
// Included HERE, unconditionally, rather than only inside the branch that
// reaches for it - and the difference cost a build (batch 577):
//
// final.fsh: 0(174) : error C1503: undefined variable "BLOOMY_FOG"
//
// That batch put a multiplier in the bloom block whose #define lived in this
// file, while this program included it only under the debug view, so every
// ordinary setting compiled a name with nothing behind it. The multiplier is gone
// now, but the arrangement is kept: a program may not depend on a name arriving
// from a branch it compiles away, and the debug view below is such a branch.
//
// And the file is NOT included again where the view is. Two includes of a
// file with no guard of its own would be two copies of every declaration in it.
#include "/environment/effects/volumetric_fog.glsl"

// The material IDs, for the DEBUG_MATERIAL view below (batch 803).
//
// The view names WATER, ICE, GLASS and STAINED_GLASS rather than their numbers,
// because the numbers are the one thing about this that must not be written twice:
// /environment/materialIDs.glsl owns them, and a view that hard-coded 4 would go on
// drawing the right colour for the wrong material the first time one of them moved.
//
// Included unconditionally rather than inside the view's branch, for the reason the
// fog's include above records: a program may not depend on a name arriving from a
// branch it compiles away, and this file is the one program that always runs.
#include "/environment/materialIDs.glsl"

// The two levels of the bloom: the tight level, as composite7 left it in the
// bottom-left tile of colortex7, and the wide level, as composite10 left it in
// colortex13. Both are read through /lib/bloom.glsl's tight helper (tight) and
// directly (wide).
// colortex7 is also where the materials write until composite1 consumes them;
// by this pass the tight tile is the only region of it this program reads.
// b1042a prep: bloom no longer uses colortex12 at all. Since b1043 that buffer
// is the half-resolution SSR depth source (deferred3), not a bloom target.
//
// Declared unconditionally rather than behind the option, because a uniform
// that the preprocessor removes is a uniform nothing reads, and a buffer
// nothing reads is a buffer the loader has no reason to allocate.
uniform sampler2D colortex7;
uniform sampler2D colortex13;

// VOLUMETRIC FOG BEGIN

// The shafts, as the volumetric fog pass left them: the light the medium
// scattered towards the eye, at half resolution.
//
// This used to be a mask that the final pass blurred towards the sun's position
// on screen, and it is now built by a march through the air instead - see
// /program/post/volumetric_fog.fsh, and BATCH_LOG.md 169 for why. What it
// carries changed with it: a colour rather than a single channel, because a
// blur towards a point on the screen can only ever produce a brightness, while
// light actually scattered inside a volume has the colour of the light that
// scattered.
//
// The screen-space fades went with the technique that needed them, and that is
// the one thing worth knowing when reading shaders.properties: godraysColor is
// still built there, and godraysViewAngleFade and godraysOffscreenFade are
// still computed there, but the value the pass reads is the un-faded
// fogSunColor. A shaft whose sun has left the screen is the case the volumetric
// version exists for and the one the old version could not draw.
uniform sampler2D colortex1;

// Read by the three views below (batch 680, and batch 803 added the third).
// colortex2's red channel is the sky light every shaded fragment wrote, its green
// channel is the water flag and its blue channel is the material ID (see
// gl_FragData[1] in lit.fsh); colortex4 is the deferred pass's copy of the frame,
// the buffer the water surface's refraction samples.
#if DEBUG == DEBUG_WATERFLAG || DEBUG == DEBUG_WATERSOURCE || DEBUG == DEBUG_MATERIAL
	uniform sampler2D colortex2;
	uniform sampler2D colortex4;
#endif

// The two images the water interaction simulation publishes (batch 683). They
// are bound by name from shaders.properties, so a program only has to declare
// the sampler it wants to read - and it reads whatever the last frame left there.
//
// One block for both views that read them (batch 688 added the second): two
// blocks would be two declarations of one sampler whenever the debug option is
// off, because then every DEBUG_* macro is zero and both conditions are true.
#if DEBUG == DEBUG_WAVEINFO || DEBUG == DEBUG_WAVEFIELD
	uniform sampler2D wave_sim_b_sampler;
	uniform sampler2D wave_sim_info_sampler;
#endif

// Whether to draw the medium the light travels through, and the shafts it
// scatters towards the eye.
//
// One switch for both, because the pass it turns on is one march through the
// fog: the shafts are that march's scattering, so there is nothing to draw
// them from with the medium off. The name follows the medium the pass is about.
#define VOLUMETRIC_FOG

// How bright the shafts are.
//
// Applied in shaders.properties, where the light's colour and the exposure are
// built: GODRAYS_STRENGTH multiplies into godraysColor there, and the pass
// reads that with the screen-space fades taken back out. One place applies it,
// which is what makes 1.0 harmless - at 1.0 the extra term multiplies by one.
//
// 0.0 zeroes the exposure, and therefore godraysColor and fogSunColor, so the
// pass adds nothing. It does not skip the march: the pass that builds the
// buffer still runs and writes zeros into it. One half-resolution full-screen
// pass is the price of being able to take the shafts down to nothing without
// turning the medium off with them.
// Declared here as well as in the medium's own settings file, and the two must
// carry the same value and the same range or the option means two things at once.
// The long note on it - including why its default is 5.0 - is at the declaration in
// /environment/effects/volumetric_fog.glsl.
#define GODRAYS_STRENGTH 5.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 5.0 6.0 8.0 10.0]

// The fog is marched at a quarter of the frame's resolution by default, and the
// depth-gated filter that puts it back on the frame lives in composite1.fsh - see
// it there, and see the note below for why this pass no longer has a copy.
#ifdef VOLUMETRIC_FOG

// The view size used to be declared here, only when the fog was on. It is now
// declared once at the top of the file, unconditionally, because the bloom
// reads need it with the fog off too (b1044). The first of the fog debug views
// below still asks the buffer for its own grid with it. colortex1 itself needs
// no declaration here: it is declared unconditionally with the other buffers,
// and the block this replaces used to declare the depth texture and the
// projection inverse as well, which nothing below the line needs any more.

// The depth texture, the projection inverse and the two functions that used to
// sit here are gone with the upscale (batch 581). This block used to be where the
// filter was declared and defined, and it is worth recording what replacing it
// with one buffer declaration means: the only thing left in this pass that touches
// the fog at all is the three DEBUG_GODRAYS_* views, and all three of them do a
// plain texture() of the buffer. Nothing here needs to know what is behind a
// silhouette any more, because nothing here draws the fog.

// The fog upscale used to be defined between this line and the #endif below -
// three constants and two functions, some four hundred lines of it. It is in
// composite1.fsh now, and the reason is the whole of batch 581: the fog is
// composited in front of the temporal resolve, so that is the pass where the filter
// is needed for the picture.
//
// It is NOT kept here as a second copy, and it is NOT in a file of its own. The
// second copy is refused because two copies of a filter are two places for the next
// fix to land in one of, which this work has already paid for twice; the file is
// refused because the pack holds one invariant above tidiness - no new file goes
// into `shaders/`.

#endif

// VOLUMETRIC FOG END

// Note: if we do not define all values used in GLSL expressions, we get the
// following error:
//
// > error: Bad token in expression: ==
//
// Code reference:
//
// https://github.com/IrisShaders/glsl-preprocessor
// Commit: 595a0b379256f68408f68d83285683243cab3187
// /src/main/java/io/github/douira/glsl_preprocessor/Preprocessor.java#L1454
#define DEBUG_NONE 0
#define DEBUG_GODRAYS_NOISY 1
#define DEBUG_GODRAYS_SMOOTH 2
#define DEBUG_GODRAYS_UPSAMPLED 3
#define DEBUG_SKYLIGHT 4
#define DEBUG_DEPTH 5
#define DEBUG_PLUME_DENSITY 6

// Two views for the water question of batch 680: what the buffers hold where a
// hand, a held item or the player's own model looks see-through under water.
//
// They exist because the pack cannot answer it by reading the code: the
// candidates put the same symptom on screen - a fragment shaded with the water
// material, a fragment drawn after the deferred pass, a pixel nothing drew -
// and only one of them can be true of a given pixel. The buffers say which.
#define DEBUG_WATERFLAG 7
#define DEBUG_WATERSOURCE 8

// The water interaction simulation's own state (batch 683).
//
// Water that does not react has two possible reasons and they look the same on
// screen: the two compute passes never ran (then no amount of work on the water
// program will help), or they ran and the field never reached the normal. This
// view reads the buffers the passes hand over, so the reading is direct.
#define DEBUG_WAVEINFO 9

// The wave field drawn in its own space (batch 688).
//
// DEBUG_WAVEINFO reads the image at the screen's own coordinates, which says
// whether the field carries energy but not where: the field is indexed by world
// position, so a screenshot of it can only be read if the same world-to-texel
// mapping the water uses is applied here. This view rebuilds the world position of
// each pixel from the depth buffer and does exactly that, so what it draws is the
// field as the water sees it - which is what a report of "the waves advance more
// slowly in some places" needs in order to be judged.
#define DEBUG_WAVEFIELD 10

// What material the fragment at this pixel was shaded with (batch 803).
//
// The question it answers is the one the code cannot: whether a surface that looks
// like water IS water, or is a solid surface reflecting one. Every gate on the water
// path in /environment/lighting/translucent.glsl tests `materialID == WATER`, so if
// a pane is being shaded as water the ID is 4 and this view says so; if the ID is 6
// the pane is glass and what looks like water is what it is reflecting.
//
// Appended at the end rather than inserted, because the numbers are baked into save
// files - see the note on the duplicated godrays view below.
#define DEBUG_MATERIAL 11

// The baked plume field drawn as an atlas of its own slices (batch 1049), after
// the LUT view Bliss Shader draws for its volume. The DEBUG_PLUME_DENSITY view
// below reads the field where the camera looks; this view shows the field
// itself, directly, coloured with the same warm orange/red ramp the emission
// uses.
//
// The frame is a full-screen 2x2 atlas. screenCoord runs 0..1 with y = 0 at
// the bottom, so floor(screenCoord * 2.0) gives the cell and fract() the local
// position inside it:
//
//   top-left      vertical   X-Y slice at Z texel 16: Z = 33.0 blocks
//   top-right     vertical   X-Y slice at Z texel 48: Z = 97.0 blocks
//   bottom-left   horizontal X-Z slice at Y texel 32: Y = 66.53125 blocks
//   bottom-right  horizontal X-Z slice at Y texel 48: Y = 83.53125 blocks
//
// TILE_XZ is NETHER_PLUME_TILE_XZ (128 blocks) and LAYER is NETHER_PLUME_TOP -
// NETHER_PLUME_BASE (68 blocks), with 64 texels along each axis of the baked
// volume. X and Z span one horizontal repeat, and Y spans the full baked height
// range, so each cell shows the whole tile in one slice and the four cells show
// it vertically at two depths (texels 16 and 48) and horizontally at two
// heights (texels 32 and 48 of the 68-block layer).
//
// The fixed axis of each slice sits on a texel CENTRE, not on a texel boundary:
// Z = (k + 0.5) * TILE_XZ / 64 gives 16.5 * 2 = 33.0 and 48.5 * 2 = 97.0, and
// Y = BASE + (k + 0.5) * LAYER / 64 gives 32 + 32.5 * 68 / 64 = 66.53125 and
// 32 + 48.5 * 68 / 64 = 83.53125. A boundary value such as Z = 0.25 * TILE_XZ =
// 32 or Y = 66 maps to uvw 0.25 or 0.5 exactly and the sampler would blend the
// two layers on either side of it; the centres make every pixel of the cell
// read the one slice it names.
//
// Every sample goes through NetherPlumeDensity(worldPos, 1.0): the same runtime
// phase blend as the raw march, from frameTimeCounter and NETHER_PLUME_CHURN
// over NETHER_PLUME_LOOP_SECONDS, with the same fixed per-column stagger from
// NETHER_PLUME_CHURN_OFFSET, so the atlas evolves like the plumes in the frame.
// clearArea is 1.0, which takes the camera bubble out: this view is not placed
// in the world and should show the whole baked field, not what is near the eye.
//
// The colour is the emission's own ramp. coreness = smoothstep(0.0,
// NETHER_PLUME_CORE_DENSITY, density); the colour mixes from the warm orange
// base NETHER_PLUME_COLOR towards the mix of the deep red edge
// NETHER_PLUME_EDGE_COLOR and the bright orange core NETHER_PLUME_CORE_COLOR,
// and the brightness weight from 1.0 towards NETHER_PLUME_EDGE_GAIN..1.0, both
// by NETHER_PLUME_CORE_GRADIENT; the product is multiplied by the clamped
// density. That is the layering the warm palette gets: thin smoke leans to the
// deep red edge, dense cores to the bright orange core. Black is no smoke.
// There is no tonemap, as in every other debug view of this pass.
//
// Appended rather than inserted, as with DEBUG_MATERIAL above: the numbers are
// baked into saved settings.
#define DEBUG_PLUME_LUT 12
#define DEBUG DEBUG_NONE // Debugging [DEBUG_NONE DEBUG_GODRAYS_NOISY DEBUG_GODRAYS_SMOOTH DEBUG_GODRAYS_UPSAMPLED DEBUG_SKYLIGHT DEBUG_DEPTH DEBUG_PLUME_DENSITY DEBUG_WATERFLAG DEBUG_WATERSOURCE DEBUG_WAVEINFO DEBUG_WAVEFIELD DEBUG_MATERIAL DEBUG_PLUME_LUT]

#if DEBUG == DEBUG_GODRAYS_NOISY || DEBUG == DEBUG_GODRAYS_SMOOTH || DEBUG == DEBUG_GODRAYS_UPSAMPLED
	// The three views that read the fog buffer. Until batch 581 this was two
	// branches, because the third of them showed the depth-gated upscale's output
	// and that was the only thing in this pass that needed the depth texture, the
	// projection inverse and the frame's size. The upscale is in composite1.fsh now,
	// so all three do the same plain read of the same buffer and need the same one
	// declaration.
	//
	// colortex1 needs no declaration here: it is declared above, unconditionally.
	//
	// The frame's own size, which batch 534 made the first of these views ask the
	// buffer for its own grid with. Since b1044 it is declared unconditionally at
	// the top of the file, so VIEW_SIZE_DECLARED is already set by the time this
	// branch is reached and the guarded block below adds nothing. The guard stays
	// so the block remains safe if the top declaration ever moves.
	#if !defined(VIEW_SIZE_DECLARED)
		#define VIEW_SIZE_DECLARED
		uniform float viewWidth;
		uniform float viewHeight;
	#endif
#elif DEBUG == DEBUG_SKYLIGHT
	uniform sampler2D colortex5;
#elif DEBUG == DEBUG_PLUME_DENSITY
	// The density view below asks the Nether's own field for itself, and the file
	// that owns that field - /environment/effects/volumetric_fog.glsl - is now
	// included unconditionally at the top of this program, for the BLOOMY_FOG
	// multiplier the bloom needs. It is therefore already in scope here. The
	// DEBUG_PLUME_LUT view beside it in the chain takes the #else arm and needs
	// no buffer of its own; it reads the same field.
	//
	// It used to be included at this point instead, and that is what broke a
	// build: everything defined in it was visible to this view and to nothing else,
	// so every ordinary setting compiled with BLOOMY_FOG as an undefined name. See
	// the note on the include at the top.
	//
	// And it is NOT included again here. Two includes of one file would be two
	// copies of every declaration in it, which is a redefinition rather than a
	// waste - the file has no include guard of its own, and giving it one would be
	// a change to a file four other programs take.
#else
	#define SCENE_TEXTURE_DECLARED
	uniform sampler2D colortex0;
#endif

#include "/environment/tonemap_settings.glsl"

uniform vec2 windowToScreen;

// The opaque depth of the world, for the depth view below. Declared here rather
// than pulled in with one of the includes because that view is the only thing in
// this pass that wants the opaque depth: the motion blur next door uses the one
// with translucents in it.
uniform sampler2D depthtex1;

// MotionBlur(...), the blur the camera's own movement draws across the frame.
// See that file for what it is and why the hand is left out of it.
//
// Included after the declarations above because the scene texture it samples is
// one of them: a shader has to see a uniform's declaration before the code that
// uses it, even when the two end up in the same file once the includes are done.
#include "/environment/effects/motion_blur.glsl"


	// cameraPosition and gbufferModelViewInverse are declared by motion_blur.glsl,
	// which this pass includes above, but only under that file's own MOTION_BLUR
	// option - and two declarations of one uniform in one program is an error on
	// the driver, which is what the note in lib/taa.glsl and BATCH_LOG.md 176 are
	// about. So they are declared here when the option is off and left to that file
	// when it is on: the same shape as the duplicate guards on the scene texture
	// and the depth texture above, with the option standing in for the guard macro.
	#ifdef MOTION_BLUR
		// Declared by motion_blur.glsl, above.
	#else
		uniform vec3 cameraPosition;
		uniform mat4 gbufferModelViewInverse;
	#endif
layout(location = 0) out vec3 finalColor;

uniform vec3 godraysColor;

// The vignette: the corners of the frame darkened, the way a lens does it.
//
// Applied to the linear light, before the tonemap, rather than to the finished
// image. A vignette put on after the curve would darken the corners twice over
// - once by the falloff, and again by the tonemap's own shoulder, which is
// already compressing everything up there - and what that produces is corners
// that go flat rather than corners that go dark.
#define VIGNETTE

// How much of its light a corner loses. The centre of the screen is never
// touched; this is the falloff at its very edge.
#define VIGNETTE_STRENGTH 0.35 // [0.05 0.1 0.15 0.2 0.25 0.3 0.35 0.4 0.5 0.6 0.75 1.0]

// Where the falloff starts and where it reaches full strength, measured as a
// squared distance from the centre of the screen: 0 at the centre, 1 at the
// midpoint of each edge, 2 in the corners.
#define VIGNETTE_START 0.35 // [0.0 0.1 0.2 0.3 0.35 0.4 0.5 0.6 0.75 0.9 1.0]
#define VIGNETTE_END 1.6 // [0.8 1.0 1.2 1.4 1.6 1.8 2.0]

// b1033: contrast-adaptive sharpening (CAS, AMD/Mellow form) on the final
// image, applied to the tonemapped value before LinearToSrgb - the same
// relative position as Mellow final.fsh:475. Neighbours replicate the
// pre-tonemap chain (bloom, vignette) per tap; the centre tap reuses the
// `tonemapped` main already computed. Motion-blurred neighbours are not
// replicated: with MOTION_BLUR on, only the centre is sharpened against
// unblurred neighbours, by design (see plan).
vec3 CasTonemap(vec3 c) {
	#if TONEMAP == TONEMAP_UNCHARTED2
		return Uncharted2Tonemap(c);
	#else
		return UchimuraTonemap(c);
	#endif
}

vec3 CasTap(ivec2 px, vec2 coord) {
	vec3 c = texelFetch(colortex0, px, 0).rgb;
	#ifdef BLOOM
		// coord is the neighbour's full-screen UV from CasApply. BloomSampleTight
		// maps it into colortex7's bottom-left tight tile and clamps inside it,
		// exactly as the main tight read does (b1042a prep).
		c += (BloomSampleTight(colortex7, coord, vec2(viewWidth, viewHeight)) * BLOOM_TIGHT_WEIGHT
			+ textureLod(colortex13, coord, 0.0).rgb * BLOOM_WIDE_WEIGHT) * BLOOM_STRENGTH;
	#endif
	#ifdef VIGNETTE
		vec2 vo = coord * 2.0 - 1.0;
		c *= 1.0 - VIGNETTE_STRENGTH * smoothstep(VIGNETTE_START, VIGNETTE_END, dot(vo, vo));
	#endif
	return clamp(CasTonemap(c), 0.0, 1.0);
}

vec3 CasApply(vec3 centre, ivec2 px) {
	vec3 a = CasTap(px + ivec2(-1, -1), (vec2(px + ivec2(-1, -1))) * windowToScreen);
	vec3 b = CasTap(px + ivec2( 0, -1), (vec2(px + ivec2( 0, -1))) * windowToScreen);
	vec3 c9 = CasTap(px + ivec2( 1, -1), (vec2(px + ivec2( 1, -1))) * windowToScreen);
	vec3 d = CasTap(px + ivec2(-1,  0), (vec2(px + ivec2(-1,  0))) * windowToScreen);
	vec3 f = CasTap(px + ivec2( 1,  0), (vec2(px + ivec2( 1,  0))) * windowToScreen);
	vec3 g = CasTap(px + ivec2(-1,  1), (vec2(px + ivec2(-1,  1))) * windowToScreen);
	vec3 h = CasTap(px + ivec2( 0,  1), (vec2(px + ivec2( 0,  1))) * windowToScreen);
	vec3 i9 = CasTap(px + ivec2( 1,  1), (vec2(px + ivec2( 1,  1))) * windowToScreen);
	vec3 e = clamp(centre, 0.0, 1.0);
	vec3 mn = min(min(min(d, e), min(f, b)), h);
	vec3 mn2 = min(min(min(mn, a), min(g, c9)), i9);
	vec3 mnS = mn + mn2;
	vec3 mx = max(max(max(d, e), max(f, b)), h);
	vec3 mx2 = max(max(max(mx, a), max(g, c9)), i9);
	vec3 mxS = mx + mx2;
	vec3 amp = clamp(min(mnS, 2.0 - mxS) / mxS, 0.0, 1.0);
	amp = inversesqrt(amp);
	float peak = 8.0 - 3.0 * TAA_CAS;
	vec3 w = -vec3(1.0) / (amp * peak);
	vec3 rcpW = vec3(1.0) / (1.0 + 4.0 * w);
	vec3 window = (b + d) + (f + h);
	return clamp((window * w + e) * rcpW, 0.0, 1.0);
}

void main() {
	// Determine the position of this fragment on the screen in screen
	// coordinates (0.0 to 1.0).
	vec2 screenCoord = gl_FragCoord.xy * windowToScreen;

	#if DEBUG == DEBUG_WAVEFIELD
		// The whole field, scaled into the top left quarter of the frame, and drawn
		// there rather than in place: it is a world-indexed image, so this pass cannot
		// put it where the water is without rebuilding a world position per pixel - and
		// what a report of "the waves advance more slowly in some places" needs is to
		// see the field's own structure, which the whole image shows directly.
		//
		// Red is the pressure, green its gradient (scaled so ordinary ripples are
		// visible), and outside the quarter the frame is the ready flag - so a black
		// frame means the simulation never published.
		float ready = texelFetch(wave_sim_info_sampler, ivec2(1, 0), 0).z;
		ivec2 resolution = textureSize(wave_sim_b_sampler, 0);
		vec2 fieldUv = gl_FragCoord.xy * windowToScreen * 2.0;
		if (all(lessThan(fieldUv, vec2(1.0)))) {
			vec4 wave = texelFetch(
				wave_sim_b_sampler,
				min(ivec2(fieldUv * vec2(resolution)), resolution - ivec2(1)),
				0);
			finalColor = vec3(
				clamp(abs(wave.r) * 2.0, 0.0, 1.0),
				clamp(length(wave.ba) * 8.0, 0.0, 1.0),
				0.0);
		} else {
			finalColor = vec3(ready * 0.25, ready * 0.25, ready * 0.5);
		}
		return;
	#endif

	#if DEBUG == DEBUG_WAVEINFO
		// Red: whether the simulation published anything at all this frame - the
		// ready flag the second sub-step writes. Zero means the two compute passes
		// did not run, or ran and failed, and the water programs then leave the
		// surface alone; that is the first thing to settle.
		//
		// Green: the size of the pressure field at this screen position, and blue:
		// the size of its gradient. They are sampled by screen position rather than
		// by world position, so they are not a picture of where the waves are - what
		// they say is whether the field carries energy at all.
		vec4 waveInfo = texelFetch(wave_sim_info_sampler, ivec2(1, 0), 0);
		vec4 waveField = texture(wave_sim_b_sampler, screenCoord);

		finalColor = vec3(
			waveInfo.z,
			clamp(abs(waveField.r), 0.0, 1.0),
			clamp(length(waveField.ba) * 8.0, 0.0, 1.0));
		return;
	#endif

	#if DEBUG == DEBUG_WATERFLAG
		// What the three interesting channels hold at this pixel.
		//
		// Red:   1.0 where the fragment that wrote this pixel was shaded as WATER
		//        (colortex2.g). A hand, a held item or a player model lit as water
		//        is the black-silhouette, refracting look of the reported bug.
		// Green: the sky light that fragment wrote (colortex2.r). Zero means no
		//        program that shades a surface has written this pixel at all -
		//        which is what a pixel looks like before the passes that run
		//        after the deferred pass fill it.
		// Blue:  1.0 where the opaque depth buffer has nothing here, i.e. the sky
		//        and everything drawn after that snapshot.
		//
		// So: red is a water-shaded fragment, yellow is ordinary world geometry,
		// green is something drawn after the deferred pass, blue is sky, black is
		// a pixel nothing has drawn in.
		vec4 waterFlag = texelFetch(colortex2, ivec2(gl_FragCoord.xy), 0);
		float depthHere = texelFetch(depthtex1, ivec2(gl_FragCoord.xy), 0).r;

		finalColor = vec3(
			waterFlag.g,
			waterFlag.r,
			depthHere >= 1.0 ? 1.0 : 0.0);
		return;
	#endif

	#if DEBUG == DEBUG_WATERSOURCE
		// The copy the water surface refracts, as the deferred pass left it. A
		// see-through region whose pixels are not the world here is being
		// covered by something else; one whose pixels ARE the world here is the
		// water surface reading them.
		finalColor = texture(colortex4, screenCoord).rgb;
		return;
	#endif

	#if DEBUG == DEBUG_MATERIAL
		// The material ID the fragment at this pixel was shaded with, as a grey
		// level, with the two IDs that matter called out in colour.
		//
		// The reading, in the pack's own numbers (/environment/materialIDs.glsl):
		//
		//   black        nothing wrote this pixel - the sky, or something drawn
		//                after the deferred pass
		//   dark grey    GENERIC (0), the material an unlisted block gets
		//   cyan         WATER (4)
		//   blue         ICE (5)
		//   green        GLASS (6)
		//   magenta      STAINED_GLASS (15)
		//   grey         anything else, at its own brightness
		//
		// The two that decide this batch are cyan and green. A pane that reads cyan
		// is being shaded as water and the material decode is the fault; one that
		// reads green is glass, and whatever looks like water on it is what it is
		// reflecting.
		//
		// The ID is stored divided by 255 in the buffer, so it is multiplied back
		// here. Rounding rather than truncating, because 4/255 written to eight bits
		// and read back is not exactly 4/255.
		vec4 materialFlag = texelFetch(colortex2, ivec2(gl_FragCoord.xy), 0);
		uint shadedMaterial = uint(materialFlag.b * 255.0 + 0.5);

		if (shadedMaterial == WATER) {
			finalColor = vec3(0.0, 1.0, 1.0);
		} else if (shadedMaterial == ICE) {
			finalColor = vec3(0.0, 0.25, 1.0);
		} else if (shadedMaterial == GLASS) {
			finalColor = vec3(0.0, 1.0, 0.0);
		} else if (shadedMaterial == STAINED_GLASS) {
			finalColor = vec3(1.0, 0.0, 1.0);
		} else {
			finalColor = vec3(float(shadedMaterial) / 64.0);
		}
		return;
	#endif

	#if DEBUG == DEBUG_DEPTH
		// What the scene actually has in the opaque depth buffer here.
		//
		// This exists to answer one question that decides whether a screen-space
		// effect can reach terrain this pack does not draw itself - the level of
		// detail terrain of a mod like Voxy. Such an effect works from the depth
		// buffer; if that terrain never writes into this one, it is invisible to
		// the effect and no amount of tuning will reach it.
		//
		// White is a depth of exactly 1.0: nothing was drawn here at all, which is
		// the sky and also what terrain looks like if its depth goes somewhere
		// this pass cannot see. Green is anything that did write depth. The red
		// channel climbs as the value approaches 1.0, so terrain sitting right at
		// the end of the range - which is where distant terrain lives - shows as
		// yellow-green rather than as a green too dark to judge.
		float depthHere = texelFetch(depthtex1, ivec2(gl_FragCoord.xy), 0).r;

		finalColor = depthHere >= 1.0
			? vec3(1.0)
			: vec3(clamp((depthHere - 0.99) * 100.0, 0.0, 1.0), 1.0, 0.0);

		return;
	#endif

	#if DEBUG == DEBUG_GODRAYS_NOISY
		// The scattered light as the pass wrote it, at the buffer's own
		// resolution: what the march left between its steps shows up here as
		// banding, which is what the dither and the step count are for.
		// The buffer's place on the frame is asked of the buffer, exactly as the
		// helper above asks it (batch 534), and no longer decided by an #ifdef on
		// VOLUMETRIC_FOG_FULL_RES with a hand-written 0.25 in the other branch: those
		// were two statements of one fact, and in the configuration where they
		// disagreed - the properties side sizing this buffer to the frame while the
		// macro did not take - this view read the wrong grid and smeared the
		// quarter-resolution fog over a full-resolution frame. Whatever size the
		// buffer is, this is its own texel grid and it cannot disagree with it.
		//
		// The mapping is written as integer division rather than as a scale factor,
		// and that is its one difference from the helper: every pixel of one texel's
		// footprint has to land on the SAME texel, and (pixel * fogTexels) / view is
		// exact in integers where a float quotient can come out a hair under the
		// integer it should be. The clamp is the helper's, for the helper's reason: a
		// fetch outside a texture is undefined rather than clamped, and the last column
		// of the frame is one pixel from the buffer's own edge.
		ivec2 fogTexels = textureSize(colortex1, 0);

		finalColor = texelFetch(colortex1, clamp(
			ivec2(gl_FragCoord.xy) * fogTexels / ivec2(viewWidth, viewHeight),
			ivec2(0), fogTexels - 1), 0).rgb;
	#elif DEBUG == DEBUG_GODRAYS_SMOOTH
		// And the same buffer sampled the way the picture samples it, which is
		// what the frame actually receives.
		finalColor = texture(colortex1, screenCoord).rgb;
	#elif DEBUG == DEBUG_GODRAYS_UPSAMPLED
		// This view used to show the depth-gated upscale’s own output. That
		// filter moved to composite1.fsh with the fog it exists for (batch 581), and
		// it is deliberately NOT kept here as a second copy — a second copy of a
		// filter is two places for the next fix to land in one of. So this view now
		// does the read its neighbour above does, and the two are identical.
		//
		// Kept rather than deleted because the debug view numbers are baked
		// into save files: removing one renumbers every view after it, and a player
		// who had 7 selected would silently be shown something else. The cost is one
		// duplicated view; the cost of deleting it would be a renumbering.
		//
		// What the upscale does is visible in the frame now, which is a better place
		// to judge it: turn the medium on and look at a silhouette.
		finalColor = texture(colortex1, screenCoord).rgb;
	#elif DEBUG == DEBUG_SKYLIGHT
		finalColor = vec3(texture(colortex5, screenCoord).r);
	#elif DEBUG == DEBUG_PLUME_DENSITY
		// The Nether's plume density itself: the field the columns are made of,
		// with no light on it and nothing else in the frame. It is the one question
		// the picture cannot answer - whether the columns are not there at all, or
		// are there and not visible - and it is what batch 527 was diagnosed with.
		//
		// Read at the world position this pixel shows, so the field is seen where
		// the picture sees it and nowhere else, and through the same bubble around
		// the eye that the march holds the smoke off with - which is why the first
		// blocks in front of the camera come out black in the Nether. A pixel with
		// nothing drawn in it (a depth of exactly 1.0) is left black as well, which
		// reads the same as no smoke; in the Nether the roof is bedrock and there
		// is no such pixel, but a camera looking into the void would have one.
		//
		// Black is no smoke and the plume's own colour is a density of one, the
		// top of the range NetherPlumeDensity can return (RGBA8 phase densities in
		// [0,1], times clearArea clamped to [0,1]). The ramp is linear, and it
		// is written without the tonemap like every other view in this pass, so it
		// is a measurement of the density rather than a picture of the plumes: a
		// column that is visible here and not in the frame is a shading problem,
		// and a column that is not here at all is a density problem.
		//
		// The field it reads is the baked B1 four-phase volume, sampled through
		// the same NetherPlumeDensity the raw march calls: the same loop position
		// from frameTimeCounter and NETHER_PLUME_CHURN, the same fixed per-column
		// stagger from NETHER_PLUME_CHURN_OFFSET, and the same clearArea bubble
		// around the eye.
		//
		// The colour it draws that measurement in is the plume's own warm orange
		// base colour NETHER_PLUME_COLOR, and NETHER_PLUME_CORE_GRADIENT does not
		// move it: that option scales the emission after the field is read, between
		// the deep red edge and the bright orange core. A column that is bright here
		// and dim in the frame can therefore be the gradient as easily as the
		// brightness - set the gradient to 0.0 to take the ramp out of the question
		// before blaming anything else. For the field's own colours, layered by that
		// gradient, see DEBUG_PLUME_LUT below.
		//
		// The whole of what this reads is conditional on the plumes being on, and
		// the option that switches them off is the one that removes the function
		// below from the same file this view includes - so the branch is not
		// decoration. With the plumes off there is no field to look at, and black is
		// the honest answer; a view that fails to compile because the effect it is
		// there to diagnose has been switched off would be worse than useless, and
		// it is the first thing a reader would try.
		#ifdef NETHER_PLUMES
			float plumeDepth = texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r;

			vec4 plumeViewH = gbufferProjectionInverse
				* vec4(screenCoord * 2.0 - 1.0, plumeDepth * 2.0 - 1.0, 1.0);
			vec3 plumeViewPos = plumeViewH.xyz / plumeViewH.w;

			// The bubble, worked out the way the march works it out: what this reads
			// is then what the march reads at this surface rather than the raw field.
			float plumeClear = clamp(
				length(plumeViewPos) / NETHER_PLUME_CLEAR, 0.0, 1.0);

			// The 3x3 needs the inverse's fourth column beside it (batch 598):
			// `plumeViewPos` is measured from the eye the world was DRAWN from, and
			// view bobbing puts that eye away from `cameraPosition`, so without this
			// term this view reads the field at a point displaced by the bob - it
			// would jump with the player's step while the plume it is debugging does
			// not. The march places its samples the same way; see the note there.
			vec3 plumeWorldPos = cameraPosition + gbufferModelViewInverse[3].xyz
				+ mat3(gbufferModelViewInverse) * plumeViewPos;

			finalColor = plumeDepth >= 1.0
				? vec3(0.0)
				: NETHER_PLUME_COLOR * clamp(
					NetherPlumeDensity(plumeWorldPos, plumeClear), 0.0, 1.0);
		#else
			finalColor = vec3(0.0);
		#endif
	#elif DEBUG == DEBUG_PLUME_LUT
		// The baked plume field as a 2x2 atlas of slices: top-left the vertical
		// X-Y slice at Z texel 16 (33.0 blocks), top-right the same at Z texel 48
		// (97.0 blocks), bottom-left the horizontal X-Z slice at Y texel 32
		// (66.53125 blocks), bottom-right the same at Y texel 48 (83.53125 blocks).
		// Those are texel centres of the 64-texel baked volume: the fixed axis is
		// mapped to (k + 0.5) * extent / 64 so the sampler returns one slice rather
		// than blending two adjacent layers. cell.y tells top from bottom:
		// screenCoord has y = 0 at the bottom, so the upper row is cell.y = 1 and
		// the lower row is cell.y = 0. local runs 0..1 inside the cell: X on
		// local.x and Y or Z on local.y.
		//
		// Read from the baked volume directly, not from the screen: this view is
		// a LUT of the field, so it reads the same NetherPlumeDensity the raw
		// march calls, at the same runtime phase from frameTimeCounter,
		// NETHER_PLUME_CHURN and NETHER_PLUME_LOOP_SECONDS with the same fixed
		// per-column NETHER_PLUME_CHURN_OFFSET stagger. clearArea is 1.0 here, not
		// the camera bubble, so the whole baked tile is shown without the eye
		// clearing a hole in it.
		//
		// The ramp below is the emission's own, with no 0.25 normalisation and no
		// absorption curve: the warm orange base NETHER_PLUME_COLOR, the bright
		// orange core and the deep red edge mixed by coreness, and the brightness
		// weight between NETHER_PLUME_EDGE_GAIN and 1.0, both layered by
		// NETHER_PLUME_CORE_GRADIENT, then multiplied by the clamped density. It is
		// written without the tonemap like every other view in this pass; black is
		// no smoke. One thin black seam separates the four cells.
		#ifdef NETHER_PLUMES
			vec2 lutCell = floor(screenCoord * 2.0);
			vec2 lutLocal = fract(screenCoord * 2.0);
			float lutSpan = NETHER_PLUME_TOP - NETHER_PLUME_BASE;
			bool lutLeft = lutCell.x < 0.5;

			vec3 lutWorldPos;
			if (lutCell.y > 0.5) {
				// Upper row: vertical X-Y slices at two depths through the tile.
				// Z texel 16 (left) or 48 (right), on the texel centre: world Z =
				// (k + 0.5) * NETHER_PLUME_TILE_XZ / 64.
				lutWorldPos = vec3(
					lutLocal.x * NETHER_PLUME_TILE_XZ,
					NETHER_PLUME_BASE + lutLocal.y * lutSpan,
					(lutLeft ? 16.5 : 48.5) * NETHER_PLUME_TILE_XZ / 64.0);
			} else {
				// Lower row: horizontal X-Z slices at two heights in the layer.
				// Y texel 32 (left) or 48 (right) of the 68-block layer, on the
				// texel centre: world Y = BASE + (k + 0.5) * lattice span / 64.
				lutWorldPos = vec3(
					lutLocal.x * NETHER_PLUME_TILE_XZ,
					NETHER_PLUME_BASE
						+ (lutLeft ? 32.5 : 48.5) * lutSpan / 64.0,
					lutLocal.y * NETHER_PLUME_TILE_XZ);
			}

			float lutDensity = NetherPlumeDensity(lutWorldPos, 1.0);
			float lutCoreness = smoothstep(
				0.0, NETHER_PLUME_CORE_DENSITY, lutDensity);
			vec3 lutRampColor = mix(NETHER_PLUME_COLOR,
				mix(NETHER_PLUME_EDGE_COLOR, NETHER_PLUME_CORE_COLOR, lutCoreness),
				NETHER_PLUME_CORE_GRADIENT);
			float lutRampWeight = mix(1.0,
				mix(NETHER_PLUME_EDGE_GAIN, 1.0, lutCoreness),
				NETHER_PLUME_CORE_GRADIENT);

			finalColor = lutRampColor * lutRampWeight
				* clamp(lutDensity, 0.0, 1.0);

			// Thin black seam along each cell border: the distance to the nearest
			// edge of this cell, in local coordinates. Only the outer 0.001 of each
			// cell, on either side of the border, is drawn black.
			vec2 lutEdge = abs(fract(screenCoord * 2.0) - 0.5);
			if (lutEdge.x > 0.499 || lutEdge.y > 0.499) {
				finalColor = vec3(0.0);
			}
		#else
			finalColor = vec3(0.0);
		#endif
	#else
		vec3 color = texture(colortex0, screenCoord).rgb;

		// Blurred before the godrays are added and before the tonemap, so the
		// blur mixes linear light rather than the tonemapped image, and so the
		// shafts of light stay crisp while the world they shine through does not.
		#ifdef MOTION_BLUR
			color = MotionBlur(screenCoord);
		#endif

		#ifdef VOLUMETRIC_FOG
			// THE FOG IS NOT ADDED HERE ANY MORE (batch 581). It is composited in
			// composite1, in front of the temporal resolve, which is the pass whose
			// history and motion vectors can average it - this pass has neither, so
			// adding it here meant the fog had never been resolved by anything but
			// its own quarter-resolution denoise.
			//
			// What arrives in colortex0 is therefore the frame WITH the fog already
			// in it, and the multiplication by the medium's transmittance happened
			// there too. Nothing below needs to know: the bloom, the vignette and the
			// tonemap all read one picture, which is the point of the move. See the
			// note in composite1.fsh for the placement, and its UpsampleVolumetrics
			// for the filter, which this pass no longer has a copy of.
			//
			// What this pass still does with the fog is SHOW it: the
			// DEBUG_GODRAYS_* views above read the buffer directly, and that is why
			// the medium's settings file is still included.
		#endif

		#ifdef BLOOM
			// Both levels of the blur, at their own weights: the
			// half-resolution one is the tight core of the halo, and the
			// quarter-resolution one, which is blurred twice, is the part that
			// spreads. See lib/bloom.glsl for why there are two.
			//
			// Added before the vignette rather than after it, so that the
			// corners darken the glow along with everything else. That is what
			// a lens does: the light that scattered inside the glass on its way
			// to a corner is dimmed by the same falloff as the light that went
			// straight there.
			// The tight read goes through the shared helper: screenCoord is the
			// full-screen UV the old half-resolution buffer was sampled at, and
			// the helper maps it into colortex7's bottom-left tight tile and
			// clamps to that tile's texel centres (b1042a prep). The wide read
			// stays a direct sample of colortex13 at the same full-screen UV.
			vec3 bloom = BloomSampleTight(colortex7, screenCoord, vec2(viewWidth, viewHeight)) * BLOOM_TIGHT_WEIGHT
				+ textureLod(colortex13, screenCoord, 0.0).rgb * BLOOM_WIDE_WEIGHT;

			color += bloom * BLOOM_STRENGTH;
		#endif

		#ifdef VIGNETTE
			// Squared distance from the centre of the screen, in the -1..1 space
			// the screen's edges are 1 away in: 0 at the centre, 1 at the middle
			// of an edge, 2 in a corner.
			vec2 vignetteOffset = screenCoord * 2.0 - 1.0;

			color *= 1.0 - VIGNETTE_STRENGTH * smoothstep(
				VIGNETTE_START,
				VIGNETTE_END,
				dot(vignetteOffset, vignetteOffset));
		#endif

		#if TONEMAP == TONEMAP_UNCHARTED2
			vec3 tonemapped = Uncharted2Tonemap(color);
		#else
			vec3 tonemapped = UchimuraTonemap(color);
		#endif

		if (TAA_CAS > 0.0) {
			tonemapped = CasApply(tonemapped, ivec2(gl_FragCoord.xy));
		}

		finalColor = DitherSrgb8(LinearToSrgb(tonemapped));
	#endif
}
