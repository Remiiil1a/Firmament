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

// Added 2026-09-25 by Remiiil1a for Firmament - the medium the light shafts are
// drawn in, and the options for it. See BATCH_LOG.md 169.

// Which of the game's three media the camera is standing in, for the density
// below.
//
// isEyeInWaterFog rather than isEyeInWater: that alias is the pack's own, built
// in shaders.properties, and it is the one every stage is given. isEyeInWater
// itself is the mod's, and the composite stage does not have it - which is what
// left the underwater medium reading as air and the fog painted the grey
// underwater light. BATCH_LOG.md 174 is where that was found.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
#if !defined(IS_EYE_IN_WATER_FOG_DECLARED)
#define IS_EYE_IN_WATER_FOG_DECLARED
uniform int isEyeInWaterFog;
#endif
#endif

// The wind, for the medium to drift on: windTheta.w is its clock. The same
// custom uniform /environment/wind.glsl displaces the leaves with, so that the
// fog and the foliage move together. Uniforms: none
uniform vec4 windTheta;

// The game's real-time clock in seconds, shared by the baked Nether plume loop
// and the baked rain-mist loop. Declared once at file scope so both users see
// it whether NETHER_PLUMES is on or off; Voxy's external-uniform build receives
// neither usage and never declares it here. This is frameTimeCounter, not the
// integer frameCounter the raw march uses for its dither.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(FRAME_TIME_COUNTER_DECLARED)
	#define FRAME_TIME_COUNTER_DECLARED
	uniform float frameTimeCounter;
#endif

// The light the medium is lit by where the SUN DOES NOT REACH IT, with the
// time-of-day exposure already folded in like the sun half.
//
// This is the difference between a medium and a hole (batch 580). Until it
// existed the march multiplied one colour by the shadow map's answer and nothing
// else, so a step in shadow contributed EXACTLY nothing: the fog was not dimmed in
// shadow, it was DELETED, and the shape of the deletion was the shadow map's own
// silhouette. That is the largest single reason a volume of air read as a glow laid
// over the screen - real air is lit by the sky from every direction, so shade
// changes its colour and barely changes its brightness at all.
//
// It is built in shaders.properties from skyAmbient, the same quantity the
// pack's own clouds are lit by - see cloudLightAmbient, whose note says it is
// skyAmbient reused. Sharing it rather than inventing a second ambient is what
// keeps the fog and the clouds the same colour at the same hour.
//
// It has no option of its own and shares GODRAYS_STRENGTH with the sun half, so
// the player's master dial still turns the whole medium down to nothing instead of
// leaving an ambient glow behind. A separate slider for how much of the fog's light
// is ambient would be a dial for a physical constant.
uniform vec3 fogAmbientColor;

// Which way the sun is pointing, for the scattering phase below.
//
// A PACK-DECLARED UNIFORM, NOT ONE OF THE MOD'S, and that is why it is written
// out here (batch 582). `shaders.properties` builds it as
// `uniform.vec3.worldSunVector`, and the two files that declare it are
// /environment/sky/gradient.glsl and /environment/sky/minishita.glsl - neither of
// which this pass reaches, because the fog pass's include list is the noise, this
// file, the distortion and the reprojection. Using it without this line would have
// been `C1503: undefined variable`, and no checker in the pack would have said so:
// they are line-oriented and build no include graph. `_check_shader_sources.ps1`
// found it, and it is the second time this batch that a name was used whose
// declaration was somewhere else.
//
// Under the same guard the sky files use, so that a program taking both does not
// declare it twice. Nothing does today - the only reader of this file is the final
// pass, which is also the one stage that deliberately does not include the sky -
// but the guard is what makes that a property rather than a coincidence.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
	uniform vec3 worldSunVector;
#endif

// The scattered-light filter's sampling kernel, for the shadow test in the march.
//
// The same 16-point list the world's shadow filter uses, and this is a second
// copy of it on purpose (batch 585). It lives in the pass's settings file because
// the world's copy lives in /environment/lighting/shadowmap.glsl, and that file
// declares `shadowtex1` and `shadowDistance` for the world's own purposes - this
// pass declares both itself, and two declarations in one program do not compile.
// The alternative was a third file holding only this array, and the pack holds one
// invariant above tidiness: no new file goes into `shaders/`.
//
// Its provenance and its measured properties are written down in full at the
// world's copy; the short of it is that the Iris shader tutorial's PCF chapter
// calls it a Poisson disk, that it is not one (closest pair 0.132 where a real
// sixteen-point disk holds about 0.5, and one point outside the unit circle), and
// that what it actually has is the property being bought - no lattice, and
// blue-noise-like angular coverage.
//
// Its RMS radius is 0.783 and both filters divide by that, so the filter comes
// out as wide as the radius it is asked for rather than about a quarter wider.
const vec2 pcfDisk[16] = vec2[16](
	vec2(-0.9420, 0.3993), vec2( 0.9456, -0.7689),
	vec2(-0.0942, -0.9294), vec2( 0.3450, 0.2939),
	vec2(-0.7155, 0.1693), vec2(-0.2640, -0.2159),
	vec2( 0.4160, 0.1829), vec2(-0.6320, -0.5269),
	vec2( 0.1280, 0.5884), vec2(-0.3870, 0.7314),
	vec2( 0.8600, -0.0890), vec2(-0.7710, -0.4020),
	vec2(-0.0880, -0.5470), vec2( 0.5880, 0.6960),
	vec2(-0.4630, 0.0860), vec2( 0.2230, -0.8290));

// The rain-only weight both Overworld rain media read. Its properties derivation is
// smooth(3, rainStrength * rainBiomeIsRain, 10.0, 20.0): rain alone, faster to clear
// than the wet-surface weight, and zero in snow's steady state. The smooth weights
// make a rain-to-snow or snow-to-rain transition a fade rather than an instant cut.
//
// Under EXTERNALLY_DEFINED_UNIFORMS the name is not handed over, so it is a constant
// rather than a uniform that reads zero for reasons nobody can see.
#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define FOG_MIST_WEIGHT 0.0
#else
	#if !defined(RAIN_FOG_STRENGTH_DECLARED)
		#define RAIN_FOG_STRENGTH_DECLARED
		uniform float rainMistStrength;
	#endif
	#define FOG_MIST_WEIGHT rainMistStrength
#endif

// How much of the Overworld's medium there is, by whether the sky reaches it at all:
// one out in the open, zero in a cave (batch 596).
//
// The volumetric fog used to march everywhere its density layer exists, and that
// layer has no idea what is above it - so a cave under a hill got a full-strength
// medium lit by a sun it never sees, while the pack's own per-fragment fog had already
// decided there was no sky there and had turned to its cave colour. The two
// disagreed, and the shafts inside caves are the visible half of that.
//
// Its shape is the pack's EXISTING cave curve and not a second one: eyeSkylight
// smoothed over ten ticks each way, then smoothstepped over 0 to 0.25, which is
// exactly what the atmosphere fog uses. So the medium fades out over the same band,
// and because the input is already smoothed in time the fade is a fade rather than a
// pop when a player walks through a doorway.
//
// Applied ONLY to the Overworld, where there is a sky to be blocked. See the branch
// in VolumetricFogDensity below.
uniform float caveFade;

// The gate the RAIN uses, and why it is computed here rather than in shaders.properties
// (batch 929).
//
// ⚠️ b928 ASKED FOR IT AS A PROPERTIES EXPRESSION AND THAT SILENTLY DELETED EVERY RAIN MEDIUM
// IN THE PACK. `uniform.float.rainSkyReach=smoothstep(0.80, 0.95, eyeSkylight)` - and IRIS'S
// PROPERTIES LANGUAGE HAS NO `smoothstep`. IrisFunctions.java carries a literal
// `// TODO: smooth step`; an unresolvable expression is not a compile error, the uniform is
// dropped and every reader gets 0. This pack had written the rule down years earlier ("Smoothstep
// written out in closed form ... one fewer thing that can surprise us", shaders.properties), and
// _check_props_exprs.ps1 counts brackets rather than calling it, so no stage could see it.
//
// ⚠️ AND THE SIGNAL IS TWO VALUES, NOT ONE. Sky light 15 means "exposed to the sky from above";
// it spreads sideways losing one level per block, so the eye inside a windowed room reads 8 to 14,
// which is also what a doorway reads. Eye brightness alone cannot tell a window from the outdoors,
// and both reference packs live with that. Taking the minimum with what the pixel is LOOKING AT
// separates them: outdoors the ground is 15, a room's wall is 6 to 12.
#if !defined(EYE_SKYLIGHT_DECLARED)
	#define EYE_SKYLIGHT_DECLARED
	uniform float eyeSkylight;
#endif

// 0 indoors, 1 under open sky, smooth across the last three light levels (12 -> 15).
// Behind a marker because fog.glsl defines the same function and a program may include both.
// Two questions: whether what this pixel looks at is under the sky, and how much of the viewer is
// indoors. See the long note on the copy in fog.glsl - the two are the same curve and have to stay
// in step, and they are no longer shared through a marker: the harness reads `#if !defined(...)` as
// false, drops the definition, and then reports every call as C1503 undefined. fog.glsl inlines its
// copy at the use site for the same reason.
float RainSkyReach(float eyeSky, float surfaceSky) {
	// ⚠️ THE SURFACE IS NOT THE ONLY WITNESS (batch 960). `surfaceSky` is the sky light the
	// pixel's surface wrote into colortex2.r, and the two level-of-detail renderers do not always
	// have a meaningful value to put there: Voxy's LOD water writes 0, which batch 960's
	// DEBUG_WATERFLAG screenshot shows directly - the whole far lake reads sky light 0 and water
	// mask 0, so the rain medium was deleted over every metre of it. That is the author's report:
	// the terrain under the Voxy water reading as if it stood in front of the ground mist.
	//
	// The eye is asked as well, and its vote is strictly ADDITIVE: a camera standing under open
	// sky (level 15, exactly 1.0) is in the rain whatever it happens to be looking at. Written as
	// a max and not as a replacement, so this can only OPEN the gate - every case batches
	// 928/929 fixed still behaves the same, because indoors the eye reads 8 to 14 (0.53 to 0.93)
	// and the second term is under one per cent there.
	float open = max(
		smoothstep(0.80, 1.00, surfaceSky),
		smoothstep(0.95, 1.00, eyeSky));
	float inside = mix(0.30, 1.0, smoothstep(0.67, 0.93, eyeSky));

	return open * inside;
}

// Then the sun's angle, which is what FogTimeDensity below walks the day with.
//
// Zero to ONE, not radians, and getting that wrong is batch 591. The Iris
// documentation says it plainly: "the angle of the sun within the complete
// day-night cycle. The value ranges from 0 to 1, where 0 is sunrise, 0.25 is noon,
// 0.5 is sunset, 0.75 is midnight". Batch 590 divided it by 2*pi anyway - the name
// says angle and the pack's own habit is radians - so the phase it computed never
// left 0 to 0.16: the WHOLE day sat inside the first segment of the blend, between
// the morning and noon values, and the evening and night settings were dead. A
// player who set the noon density to zero at noon still saw 84 per cent of the
// morning density, which is how this was found.
//
// Asked of the mod rather than derived from worldSunVector, and the reason is
// the whole point of the four densities: the sun is at the horizon TWICE a day, so
// a height cannot tell dawn from dusk. sunAngle can - it is the day split into
// quarters, one per density.
//
// Not named in BATCH_LOG.md 171's list of quantities a stage cannot rely on:
// that trap was shadowDistance, which is a pack option some stages are not given.
// sunAngle is an engine uniform, present in every stage, and the same one Bliss
// Shader reads for its own day tracking.
uniform float sunAngle;

// The pack's value noise, which the patches are built from. Uniforms: noisetex
#include "/lib/valueNoise.glsl"

// Which dimension this air is in, for the tint below.
#include "/environment/dimension.glsl"

// The End's palette: the colour its body is, and the colour its air takes.
#include "/environment/sky/end_palette.glsl"

// The colour the End's air is tinted with, and 1.0 everywhere else.
//
// Added in batch 340 at the user's request: the End has no sun, so what lights
// its air is the End's own body, and the air should therefore be the colour of
// that body rather than of the direct light. Which colour that is comes from
// environment/sky/end_palette.glsl, the same file the body itself reads, so the
// two cannot drift apart - the requirement was that they "stay consistent", and
// a second copy of the colour is not a way of staying consistent.
//
// It does NOT check whether the camera is under water, and that is on
// purpose. It is multiplied into the shafts' atmospheric colour only, never
// into their underwater one: the program that reads both already chooses
// between them with isEyeInWaterFog, so the water is excluded by where this is
// applied rather than by a second test here. Putting the test in both places
// would mean either one of them could be removed without anything looking
// wrong - which is how the two would drift apart. See BATCH_LOG.md 197.
vec3 VolumetricFogTint() {
	if (EndDimension()) {
		return EndPaletteColor();
	}

	return vec3(1.0);
}

// One cycle's blend between four baked phase densities. The inputs are the RGBA
// channels p0..p3; cycle is a loop position in turns (fract(cycle) * 4 selects
// the integer phase and its fractional part blends to the next), p3 closing back
// to p0. Pure ALU: it reads no texture, uniform, clock or option, and no dynamic
// indexing. Shared by the Nether plumes and the baked rain volume so their four
// phase loops cannot drift apart.
float FourPhaseDensity(vec4 phases, float cycle) {
	float phase = fract(cycle) * 4.0;
	int i0 = int(phase);
	float blend = phase - float(i0);
	if (i0 == 0) {
		return mix(phases.r, phases.g, blend);
	} else if (i0 == 1) {
		return mix(phases.g, phases.b, blend);
	} else if (i0 == 2) {
		return mix(phases.b, phases.a, blend);
	} else {
		return mix(phases.a, phases.r, blend);
	}
}

// Volumetric fog: the air itself, and what the sun does inside it.
//
// Until b312 the shafts this pack drew were a screen-space trick - a blur that
// walked from each pixel towards the sun's position on screen, which is why
// they needed the sun to be on screen at all. This replaces that with what the
// effect actually is: a march through the air, asking the shadow map at each
// step whether the sun reaches that point of it. The consequences are worth
// stating, because they are what the change buys:
//
// * The sun no longer has to be in view. Shafts come from light entering the
// volume, and that light is there whether or not the thing giving it off is
// on the screen - so the two fades the old version needed (one for looking
// away from the sun, one for it going off the edge of the screen) are gone.
// * The shafts stop at the same edges the world's shadows do, because they
// are read from the same shadow map, with the same resolution.
// * The medium has a height. Fog pools in valleys and thins with altitude,
// which a blur along a screen-space ray cannot express at all.
//
// What it does NOW (batch 930; the original b312 note above is history): the
// march accumulates the scattered light AND the absorbance the medium removes
// from what is behind it, in the same Beer-Lambert step. The pack's per-fragment
// fog model still runs in the surface programs for the longer distance, so both
// are present; composite2.fsh applies this buffer as shown * absorbance +
// scatter. farTaper closes the scatter and the extinction of the far steps
// together (see the farWindow in program/post/volumetric_fog.fsh).
//
// Cost: VOLUMETRIC_FOG_STEPS shadow fetches per half-resolution pixel, plus a
// few instructions each.
//
// Current defaults (see the options below): VOLUMETRIC_FOG_STEPS is 24 and the
// target is a quarter of the frame on each axis (0.25 x 0.25 in
// shaders.properties, unless VOLUMETRIC_FOG_FULL_RES is set): 16 fog texels per
// full-resolution pixel, so 24 steps per fog texel is 24 / 16 = 1.5
// full-resolution-equivalent shadow fetches per pixel of the frame at most.
// The buffer it writes is RGBA: vec4(scatter.rgb, absorbance), the scattered
// light in three channels and the medium's transmittance in the fourth.

// Whether to draw the shafts and the medium that carries them.
//
// One switch rather than two, because the pass behind it is a single march:
// the shafts are what that march scatters towards the eye, so with the medium
// switched off there is nothing to scatter them out of. The name follows the
// medium the march is about, which is what this file draws.
//
// NOTE: #define VOLUMETRIC_FOG is NOT written here any more. It is defined
// exactly once, in the shared header /environment/effects/fog_options.glsl,
// which this file includes (see the include below); do not add a second active
// define.

// How bright the scattered light is.
//
// Applied once, where the pass that draws the result reads the buffer, so that
// 1.0 is the value this pack has always drawn and the whole feature can be
// turned down to nothing without touching anything else. This is also the one
// option that is stored in the quality profiles, so changing what it means
// changes every profile at once - which is why it still means "how bright".
//
// The default is 5.0 and not 1.0 (batch 602, the author's own setting adopted as
// the shipped one), so the shafts this pack draws by default are five times the
// exposure built in shaders.properties. 1.0 is the reference the rest of that
// arithmetic was tuned against and is what the note above describes; 2.0 is what this
// option shipped at before v1.0.3. Both are still on the slider, so either look can be
// had back. The shipped profile sets this value too, so the two agree. The range now
// runs to 10.0, because 5.0 is a working default rather than a ceiling.
#define GODRAYS_STRENGTH 5.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0 5.0 6.0 8.0 10.0]

// Whether the shafts are drawn with the camera under water.
//
// The colour and the brightness under water are already handled where every
// godrays colour is built - see godraysColor in shaders.properties, which
// switches to the underwater light and multiplies UNDERWATER_GODRAYS_STRENGTH
// in. What this switches is the medium itself, which is much denser down there.
#define UNDERWATER_GODRAYS
// The test that makes this an option rather than a bare #define.
//
// The loader only treats a macro as a user option if some shader file tests it with
// `#ifdef` or `#ifndef` - the rule is written out under "Boolean Options" in the
// shaders.properties reference, and it is the rule the block entity shadow switch
// was missing until batch 721. Until this batch the only tests of this name were
// `#ifdef UNDERWATER_GODRAYS` blocks in shaders.properties, which are not shader
// code and therefore do not count, so the option was declared, listed on a page,
// given two lang strings and never shown.
#ifdef UNDERWATER_GODRAYS
	// Nothing to do: recognition is the whole of this block's job. The option is
	// read where the underwater medium is built, further down this file.
#endif

// How bright the shafts are under water, as a fraction of the same shafts above
// it. The medium is thicker under water, so this is usually set below 1.0 to
// keep the two comparable.
#define UNDERWATER_GODRAYS_STRENGTH 1.5 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0]

// How thick the air is, per block, at each of the four parts of the day.
//
// These are ABSOLUTE densities and not multipliers (batch 590). They are four
// settings where there used to be one, and that one - VOLUMETRIC_FOG_DENSITY - is
// gone: a single master dial times a hard-coded time curve could only scale the
// whole cycle, so a player who wanted thick dawn mist and a thin noon had no way
// to ask for it. Each value here is the density at its own part of the day, in the
// same units the old master dial was in.
//
// The day is walked as an ARC rather than by the sun's height, and the
// difference matters: the sun is at the horizon twice a day, so its height cannot
// tell dawn from dusk. The arc comes from `sunAngle`, which the mod hands over as
// the day already split into quarters - 0 at sunrise, 0.25 at noon, 0.5 at sunset,
// 0.75 at midnight - so these four values sit at the four corners of the day and
// blend linearly between the neighbours. See FogTimeDensity below.
//
// THE DEFAULTS ARE A CURVE AND NO LONGER A CONSTANT (batch 602, where the author's
// own settings became the shipped ones). All four used to be 0.004 - the old master
// dial's value, chosen so that a fresh install reproduced exactly what this pack had
// always drawn - and they are now thick at dawn, CLEAR AT NOON, moderate at dusk and
// present at night. That is a deliberate look and not an accident of tuning: the
// shafts belong to a low sun, and the middle of the day is left with none of this
// medium at all. Setting all four to the same number still reproduces the flat
// default this pack shipped before batch 602.
//
// Nothing else needs changing to get the flat look back, and nothing in the pack
// assumes the four are equal: FogTimeDensity is a partition of unity whatever the
// four values are, which is what day_arc_check.py holds it to.
//
// The candidate defaults below are 0.006 / 0.001 / 0.003 / 0.004 (morning / noon /
// evening / night). Noon moves from 0.0 to the allowed 0.001 step so the unified
// Overworld air tail is never driven by an identically empty midday medium; the other
// three keep their previous defaults, and all four are in the existing allowed list.
// These are offline candidates until the author signs off in game; the three Medium
// profiles do not pin them, so every preset shares them.
#define FOG_DENSITY_MORNING 0.006 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]
#define FOG_DENSITY_NOON 0.001 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]
#define FOG_DENSITY_EVENING 0.003 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]
#define FOG_DENSITY_NIGHT 0.004 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]

// The baked rain weather. Six options live here, once: two density amplitudes
// (the whole-field base density plus layered rain walls inside the Y 62..94 band,
// and the uniform rain atmosphere that enters both the near field and the analytic
// tail), the volume's loop multiplier, and the mist's own brightness and extinction.
// The old closed-form rain haze has been retired, so none of these feed
// environment/fog.glsl. All five numeric values are offline candidates; the three
// Medium profiles do not pin them.
//
// How dense the baked rain field (whole-field base plus layered walls) is, per
// block. This is the peak of RAIN_FOG_MIST_DENSITY * field before the rain-only
// weight squared and the cave/rain gate. It is not a byte-equivalent continuation
// of the old procedural ground-mist option: the 0.04 default and tier list are kept
// as the candidate amplitude for the new pre-baked 64^3 RGBA8 four-phase volume.
#define RAIN_FOG_MIST_DENSITY 0.04 // [0.0 0.02 0.04 0.06 0.08 0.10 0.14 0.18 0.25]

// How dense the uniform rain atmosphere is, per block. In rain it is added to
// (not substituted for) the time-of-day air in the Overworld, gated by rainGate
// and by the existing near-field / tail air switches. It uses the rain-only
// weight once; snow's steady state is zero, and wind direction is irrelevant.
#define RAIN_FOG_ATMOSPHERE_DENSITY 0.010 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]

// Multiplier of the baked four-phase rain loop's iteration speed. One full
// p0->p1->p2->p3->p0 cycle takes RAIN_FOG_LOOP_SECONDS / RAIN_FOG_CHURN seconds
// (4 s at 1.0). 0.0 freezes the phases while the whole field still drifts with
// the world wind on X/Z. This is a loop multiplier, not the old churn warp.
#define RAIN_FOG_CHURN 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0]

// How brightly the baked rain mist scatters, as a multiple of stepLight. It
// scales only the mist's scatter, both in the marched steps and in the frozen
// tail; the air and every other weather are untouched. It stands in for the
// multiple scattering the march does not integrate. 1.0 is the neutral value.
#define RAIN_FOG_BRIGHTNESS 2.0 // [0.0 0.5 1.0 1.5 2.0 3.0 4.0]

// How much of what is behind the baked rain mist it removes, per block of its
// own density. It scales only the mist's extinction (marched steps and the
// tail), not the air's. 0.0 removes the mist's occlusion together with its own
// scattered contribution (mistTransmittance stays 1.0, so both its scatter and
// mist absorption terms are zero); the air is unchanged. 1.0 is the physical
// optical depth; 0.35 is the shipped candidate.
#define RAIN_FOG_EXTINCTION 0.35 // [0.0 0.1 0.2 0.35 0.5 0.75 1.0 1.5 2.0]

// The debug view: replace the fetched baked density's field by 1.0 inside the
// already-passed range and rain gates, so the whole Y 62..94 band is solid. Off
// by default. This is a comparison for whether the pass draws the mist at all,
// not a slider.
//#define RAIN_FOG_DEBUG

// How thick the medium is under water, per block.
//
// Its own density and NOT a multiple of the air's (batch 590). Water is not air:
// the same medium in it is several times as thick, and before this batch that was
// done by multiplying the Overworld's density by a hard-coded six - which meant the
// water thickened and thinned with the time of day and with the rain, neither of
// which reaches under the surface.
//
// 0.024 is exactly the old behaviour written out: the old master dial of 0.004
// times that six. A player who never touches this sees no change.
#define FOG_DENSITY_UNDERWATER 0.024 // [0.0 0.005 0.01 0.015 0.02 0.03 0.05]

// How thick the medium is in the End, per block.
//
// The End does NOT reuse the Overworld's densities (batch 590). It is a
// different place with a different air, and its air was previously governed by the
// Overworld's clock - which is meaningless there, because the End has no sun and
// therefore no dawn, noon, dusk or night for the four values above to mean.
//
// That is why this is ONE value and not four. A slider that cannot do anything
// in the dimension it governs is worse than no slider, and this pack has already
// paid for an option whose description promised what its code did not do.
#define FOG_DENSITY_END 0.004 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]

// How thick the layer of air in the Nether is, per block.
//
// This is the AIR and not the smoke columns. The columns have their own
// NETHER_PLUME_* settings further down and this does not touch them: they are a
// separate medium drawn by a separate branch of the march. What this governs is the
// thin haze the shafts are drawn in, which previously reused the Overworld's
// density and so followed the Overworld's clock in a dimension with no day.
#define FOG_DENSITY_NETHER 0.004 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]

// The light Nether air is lit by in the shared march, when the Nether's own
// plume branch has not taken the step. An internal constant, not an option:
// no menu entry, no lang key. It is fixed in time and space and takes nothing
// from the Overworld's sun, ambient or shadow map; the warm, dim neutral
// vec3(0.30, 0.14, 0.10) is the starting value for that light (b1050).
const vec3 NETHER_FOG_LIGHT = vec3(0.30, 0.14, 0.10);

// How far up, in blocks, the fog has thinned to about a third of its density at
// the bottom. Larger values make a deeper layer that reaches higher.
//
// The default is 32.0 and not 24.0 (batch 602, the author's setting adopted as the
// shipped one), so the shipped layer reaches a third again as high.
#define VOLUMETRIC_FOG_HEIGHT 32.0 // [8.0 12.0 16.0 24.0 32.0 48.0 64.0]

// The height the fog is measured from, in world blocks. 62 is Minecraft's sea
// level and where this was tuned, so the layer sits in valleys and along the
// water and thins out on hills. Raising it lifts the whole layer; lowering it
// puts the thick air below the surface, where only caves see it.
#define VOLUMETRIC_FOG_BASE 62.0 // [0.0 20.0 40.0 62.0 80.0 100.0 140.0]

// b1065: the analytic tail's own height model. The near-field air keeps the two
// old layers above; the tail air no longer reads either of them. Its e-folding
// height is separate, so closing the near field or lifting the near layer does
// not delete the far tail high in the sky. 128 reaches the upper hills (the old
// 32 leaves y=318 at 0.0335% of its bottom density); these defaults are a
// starting point for the author and are not a claim about the rendered picture.
#define FOG_TAIL_HEIGHT 128.0 // [32.0 64.0 96.0 128.0 192.0 256.0 384.0 512.0]

// The height the tail air is measured from, independent of VOLUMETRIC_FOG_BASE.
// 62 is sea level, the same reference the old layer used at the start.
#define FOG_TAIL_BASE 62.0 // [0.0 20.0 40.0 62.0 80.0 100.0 140.0]

// How far the march reaches, in blocks.
//
// Past this the medium is not sampled at all, which matters for cost as much as
// for looks: the steps are spread so that the last one covers the most ground,
// so the distance is nearly free to change. Beyond it the pack's own fog still
// fades the world out - that one is applied per fragment and has no distance
// limit, so shortening this does not leave a hole in the distance.
#define VOLUMETRIC_FOG_DISTANCE 48.0 // [32.0 48.0 64.0 96.0 128.0 192.0 256.0]

// The fraction of that distance over which the medium's far end is faded out,
// counted back from the far end (batch 601).
//
// It is NOT a fade of the density. Read by the march in
// program/post/volumetric_fog.fsh as farTaper, it windows what each far step
// contributes: the scattered light is weighted by farTaper, and the step's
// transmittance factors (airTransmittance, mistTransmittance) are mixed with it
// into one farWindow = mix(1.0, airTransmittance * mistTransmittance, farTaper)
// that multiplies BOTH absorbance and mediumTransmittance. Scatter weight and
// extinction are therefore closed together at the far end: at farTaper = 1
// farWindow equals the original airTransmittance * mistTransmittance, and at
// farTaper = 0 farWindow is 1, so the scattered light and the extinction of
// that step are both switched off at once. The density itself is never faded
// here.
//
// Why it exists: the march adds light in proportion to how far it got, with nothing
// attenuating it in air - so the accumulated medium was a straight ramp that was then
// CUT at VOLUMETRIC_FOG_DISTANCE. A gradient that stops moving in the middle of a steep
// ramp is visible, and the author saw exactly that: a bright band with a fixed edge
// near the horizon, at the distance the march ends.
//
// A FRACTION OF THE DISTANCE AND NOT A DISTANCE, so that the two cannot come apart:
// the player can set the march to anything from 32 to 256 blocks, and a fixed taper
// length would be a small dent at one setting and most of the march at another. This
// way the far end of the medium is always the same shape, whatever it is set to.
//
// Read where the medium is accumulated. It is a smoothstep, so the density's slope
// is zero at BOTH ends of the taper - which is what makes the accumulated light arrive
// at its final value flat rather than at a corner. A linear taper would leave a kink at
// its own start instead, which is the same defect moved rather than removed.
//
// Its cost is brightness and it is paid only at the far end: the near and middle of
// the march are untouched, and the quarter of the distance it covers gave up about a
// tenth of the scattered light in batch 601's measurement. That is the price of not
// being able to see where the medium stops.
//
// The scatter and the extinction share this window. Before that they did not:
// only the scattered light took the taper while absorbance and
// mediumTransmittance faded nothing at the far end, so the last quarter could
// only darken and not light. Both are windowed now (see farWindow where the
// march accumulates), and farTaper = 0 switches both off together.
const float VOLUMETRIC_FOG_FAR_TAPER = 0.25;

// How many steps the march takes. This is the cost.
//
// The steps are spread quadratically rather than evenly - see the pass - so
// most of them are spent in the first few dozen blocks, where the medium has
// its edges, and the far ones are allowed to be far apart.
//
// The shipped default below is 24 steps, together with the 48-block march
// (VOLUMETRIC_FOG_DISTANCE above). The paragraphs that follow are the dated
// record of batch 572, which made 48 steps the default for that batch's
// 96-block march: their "96-block march" and "48 steps" numbers describe that
// measurement, not the shipped defaults. 24 is the author's default again
// since batch 908; 48, 64 and 96 remain on the slider.
//
// BATCH 572 HISTORY: 48 as of batch 572, up from 24, and the reason is a
// measured one rather than a taste. What decides whether a march shimmers is
// not how many samples it takes but how many it takes per e-fold of the thing
// it is integrating, and this pack's medium is a steep one: the density falls
// off with a 24-block e-folding height, so the 96-block march crossed four of
// them. At 24 steps that was SIX samples per e-fold.
//
// The comparison that makes that a number rather than a worry is Bliss Shader,
// whose fog looks smooth at eight samples - and the eight is not the
// achievement it looks like. Its air haze has an e-folding height of about 924
// blocks (lib/overworld_fog.glsl: exp2(-max(y-62,0)/8000*6), and 8000/6*ln2 is
// 924), so its 256-block march crosses a QUARTER of one e-fold and its eight
// samples land at 28.9 per e-fold. It is not sampling well; it is sampling
// something that barely varies. Copying its step count here would be a
// four-fold regression, and the author's own measurement agrees: at 24 steps the
// shimmer is visible at high density, and 64 makes it go away.
//
// 48 was the compromise that number supported: 12 samples per e-fold, twice
// what 24 gave, for twice the march cost. 64 and 96 are on the slider for
// anyone who wants what the author measured, and VOLUMETRIC_FOG_DENOISE is
// there to take what is left.
#define VOLUMETRIC_FOG_STEPS 24 // [8 12 16 24 32 48 64 96]

// How much structure the medium has.
//
// At 0 this is a smooth haze, which is what it was until the jumping was run
// down: a medium with no structure of its own leaves the shadow test as the
// only thing on screen that varies, so every discontinuity in it reads as the
// fog itself moving - and the shadow map is realigned in whole texels as the
// player walks. Giving the medium patches of its own, fixed to the world and
// drifting with the pack's wind, is what makes it read as fog instead. It is
// what Sundial does, and BATCH_LOG.md 172 is where that was worked out.
//
// At 0.6 the patches show; at 1.0 the medium is all holes and blobs.
#define VOLUMETRIC_FOG_NOISE 0.6 // [0.0 0.2 0.4 0.6 0.8 1.0]

// How large the patches are, in blocks. Larger is a softer, wider fog; smaller
// is a broken-up one.
#define VOLUMETRIC_FOG_SCALE 90.0 // [30.0 45.0 60.0 90.0 128.0 192.0 256.0]


// How many layers of noise are summed. More is finer detail, and each layer
// costs two noise fetches per step of the march.
#define VOLUMETRIC_FOG_OCTAVES 2 // [1 2 3]

// How much smaller each layer is than the one before, and how much weaker.
#define VOLUMETRIC_FOG_OCTAVE_SCALE 2.8 // [2.0 2.4 2.8 3.2]
#define VOLUMETRIC_FOG_OCTAVE_FADE 0.45 // [0.2 0.3 0.45 0.6]

// Whether to march and store the fog at the full resolution of the frame.
//
// Off is a quarter of the frame, which is what this has always been and what
// the default step count is tuned for, and the size of the buffer is switched
// to match in shaders.properties.
//
// This is not a quality setting to reach for casually. The march is the most
// expensive thing this pack does, and at full resolution it costs sixteen times
// what it costs at a quarter - it stops being a pass's worth of work and
// becomes a second frame's. It is here because it is the only way to see what
// the upscale's blur was hiding: the shafts and the edges of the fog patches
// are what it sharpens.
//
// The #ifdef, and not #if defined, is what makes it a switch in the menu at all
// - see BATCH_LOG.md 169.1, where that cost a round trip.
//#define VOLUMETRIC_FOG_FULL_RES
#ifdef VOLUMETRIC_FOG_FULL_RES
// (nothing - see below)
#endif
// The block above is empty on purpose, and empty is the whole of its work:
// the #ifdef registration above is the same "not decoration" case as the
// UNDERWATER_GODRAYS block higher up in this file, and it is the only thing
// keeping this switch in the menu. Batch 533 took the last shader-side test of
// this macro away: the
// pass used to branch on it to know which buffer it was reading, and it now
// asks the buffer for its own size instead (textureSize, in
// /program/post/volumetric_fog.fsh), which is resolution-adaptive on its own
// and must stay that way. What is left to consume the macro is shaders.properties
// - the #ifdef that picks colortex1's size, and the profile entries - and none of
// that keeps the option registered, because only the shaders' own sources count
// for that. With no #ifdef left anywhere in GLSL, the switch quietly left the
// menu and the profile's entry for it stopped doing anything, which is what the
// author reported. This block exists to keep it registered and for nothing else:
// it does not change what any pass computes, and nothing in the fog pass may
// depend on this macro again - the buffer's queried size decides that.

// And this is the whole of why the temporal denoise (since b1046 the separate
// composite1.fsh pass over the persistent fog_history images) is
// on by default: the quarter-resolution target and the dither are what make the
// noise, and until that batch the note above ended "this pack has no temporal
// filter left to do it" - which was true, and which meant the dither was the
// last word on what a fog texel held. It is not any more; see the note on
// VOLUMETRIC_FOG_DENOISE below for what does it now.

// The two temporal options moved into a shared header in batch 1046 so the raw
// march and the separate temporal resolve pass (composite1.fsh) discover ONE
// definition each, with one default and one allowed-value list. Option discovery
// merges duplicate options by name: a differing copy would be dropped as ambiguous.
// That header is now environment/effects/fog_options.glsl and is the single
// definition of VOLUMETRIC_FOG as well, plus both temporal options; this file,
// composite1.fsh and composite2.fsh include it. Do not redefine them here.
//
// The same header now also carries the ONE definition of ATMOSPHERE_FOG, the distance
// air haze switch (it used to live in environment/fog.glsl). This include reaches the
// raw march in program/post/volumetric_fog.fsh, so its analytic tail and the old
// FogV2 cubic in fog.glsl read the same option. It is not a profile token.
#include "/environment/effects/fog_options.glsl"

// The Nether's smoke columns.
//
// Requested in batch 344, after the user's verdict on batch 342's attempt at the
// same thing: that batch put a distance haze in environment/fog.glsl, and what
// they wanted was Bliss Shader's Nether plumes - a field of vertical columns of
// smoke, not a uniform reddening of everything with distance. Since batch 1048
// the columns are a pre-baked B1 volume (Firmament-Programs/nether_plume): a
// 64^3 RGBA8 density field whose four channels are the four loop phases of one
// genuinely evolving field. The shader samples that volume and blends adjacent
// phases; it no longer evaluates analytic fBm at runtime.
//
// Why it lives in this pass and not in fog.glsl, which is the obvious home
// for a dimension's fog. Two reasons, and the second is what decided it:
//
// * this pass is a march through the air, which is what columns of smoke need
// and what a per-fragment distance term cannot express at all;
// * this pass runs over the finished frame. Batch 342's haze was applied in
// the geometry programs, where "is this the Nether" is answered by the
// dimension uniform - and Distant Horizons and Voxy compile their terrain
// with EXTERNALLY_DEFINED_UNIFORMS, which makes that uniform a constant
// zero. Their terrain was therefore told it was not in the Nether and got no
// haze, while the game's own chunks did, and the seam between the two was
// visible. A pass over the frame cannot have that problem: whatever it draws
// is on top of every program's output, whoever drew it.
//
// This pass writes the light the medium scatters towards the eye, and the
// plumes carry their own transmittance in the fourth channel of this pass's
// buffer - see where absorbance is worked out in program/post/volumetric_fog.fsh.
// The plume glow is layered smoke: warm at the bottom and cooling towards the
// top through NetherPlumeHeight01, with a warm orange base, a bright orange core
// and a deep red edge layered by coreness through NETHER_PLUME_CORE_GRADIENT
// inside that warm range. The ceiling layer and the biome-tinted haze keep their
// own colours.
//
// One switch covers all three of the Nether's media, and this key names only
// the first of them: the ceiling smoke and the thin haze sit inside the same
// #ifdef, because they are one picture - columns standing in a bed at the bottom,
// a layer under the roof, and a tint over the air between them - and there is no
// reading of the dimension that wants one of the three without the others. A
// reader looking for a switch for the haze on its own will not find one, and
// batch 534 left it that way on purpose: this key is referenced by every quality
// profile in shaders.properties, by the menu and by both lang files, so renaming
// it would reset a player's saved setting to change nothing about what it does.
// NETHER_HAZE_DENSITY at 0.0 is how to take the haze away and leave the columns
// standing.
#define NETHER_PLUMES

// How much smoke the plumes carry.
//
// It multiplies both halves of a column's effect in
// program/post/volumetric_fog.fsh: the emission and the absorbance charged per
// block. It is never read by NetherPlumeDensity, so it does not change the
// baked field or the DEBUG_PLUME_LUT view.
#define NETHER_PLUME_DENSITY 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0 4.0 6.0]

// How much the plumes hide what is behind them, per block of column crossed.
//
// A sight line's optical depth is the plume along it, times
// NETHER_PLUME_ABSORPTION, times NETHER_PLUME_DENSITY, times the distance,
// times this, and its transmittance is exp() of the negative of that. 0.0 is
// the null case: the columns still glow and take nothing out of what is behind
// them. The ceiling layer and the haze carry no extinction of their own.
#define NETHER_PLUME_EXTINCTION 0.03 // [0.0 0.01 0.02 0.03 0.06 0.08 0.12]

// How much of a column's light sits in its core rather than being spread evenly
// across its width: the core-to-edge gradient.
//
// It is light only. coreness = smoothstep(0.0, NETHER_PLUME_CORE_DENSITY, plume)
// is 0 at the thin edge of a column and 1 from the core density upwards; the
// option weights the colour mix between the deep red edge and the bright orange
// core, and the brightness weight between NETHER_PLUME_EDGE_GAIN and 1.0; the
// density it is read from is whatever NetherPlumeDensity returned. With the
// gradient above zero this is how the warm palette is layered: thin smoke leans
// to the deep red edge and dense cores to the bright orange core. That coreness
// only shapes the warm colours and the weight; the cool top is a separate
// height ramp shared with the LUT (NetherPlumeHeight01 / NetherPlumeColor /
// NetherPlumeWeight below) and NETHER_PLUME_CORE_GRADIENT does not mix it.
//
// 0.0 is the null case and exact: the colour is the warm orange base
// NETHER_PLUME_COLOR and the weight is 1.0. 0.6 is what ships; 1.0 is the whole
// ramp, where the edge keeps NETHER_PLUME_EDGE_GAIN of its light and a core is
// the bright orange core colour and full weight. It never puts more light
// anywhere: the weight is one at coreness one and falls from there. What a
// viewer asking for more overall brightness wants is NETHER_PLUME_OPTICAL.
#define NETHER_PLUME_CORE_GRADIENT 0.6 // [0.0 0.2 0.4 0.6 0.8 1.0]

// How much smoke gathers under the ceiling: the amount of the flat layer, against
// that layer's own emission coefficient, NETHER_CEILING_SMOKE_OPTICAL below.
// Unchanged in batch 1048: even, thicker upwards, and what gives the Nether a
// roof. 0.0 leaves it out.
#define NETHER_CEILING_SMOKE_DENSITY 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0]

// How thick the thin haze that fills the Nether's air is. It is the same
// everywhere in the dimension - no noise and no clock - and its colour is the
// game's own per-biome fog colour rather than anything of this pack's. See
// NetherHazeDensity below for both. 0.0 leaves the air clear.
#define NETHER_HAZE_DENSITY 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0]

// The height range of the baked plume volume in world blocks. The volume is a
// raw 64-cube holding the normalized density field in its four phase channels;
// its texel centres are (i+0.5)/64. World (X,Z) in [0,128) maps to one
// horizontal repeat, and Y maps to the field's own normalized height by
// (Y - start) / height. The first and last height layers are zero, but the
// texture repeats on all three axes (clamp:false), so NetherPlumeDensity
// explicitly returns 0 outside the range instead of letting wrapped layers
// show. NETHER_PLUME_LOOP_SECONDS is the length of one p0->p1->p2->p3->p0 loop
// at CHURN 1.0, and NETHER_PLUME_STAGGER_RATE scales the per-column phase
// offset. TILE_XZ, LOOP_SECONDS and STAGGER_RATE are fixed mapping constants,
// not menu options; the start and height below are integer options.
//
// NETHER_PLUME_START_HEIGHT, default 31, allowed integers [0..41]; and
// NETHER_PLUME_HEIGHT, default 70, allowed integers [50..120]. Both are integer
// #define options rather than uniforms. The derived span is height, so top is
// start + height: default 31..101 (70 layers), and the extremes span 50..161
// blocks (tops above 128 exceed the vanilla Nether build height; that is a known
// boundary of the author's range, not an extra clamp here). Both are real
// options and carry their lang keys and menu entries in shaders.properties.
// NETHER_PLUME_BASE and NETHER_PLUME_TOP are derived from them and are not
// options of their own.
#define NETHER_PLUME_START_HEIGHT 31 // [0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41]
#define NETHER_PLUME_HEIGHT 70 // [50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 116 117 118 119 120]
#define NETHER_PLUME_BASE (float(NETHER_PLUME_START_HEIGHT))
#define NETHER_PLUME_TOP (NETHER_PLUME_BASE + float(NETHER_PLUME_HEIGHT))
#define NETHER_PLUME_TILE_XZ 128.0
#define NETHER_PLUME_LOOP_SECONDS 4.0
#define NETHER_PLUME_STAGGER_RATE 0.07

// How fast the columns loop through their four baked phases: a multiplier of
// the loop's iteration speed.
//
// The clock is the game's frameTimeCounter in seconds, not the pack's wind. At
// 1.0 the phase position advances through p0->p1->p2->p3->p0 once every
// NETHER_PLUME_LOOP_SECONDS = 4 seconds. The default 0.5 is half that speed:
// one full loop in 8 seconds; 1.5 and 2.0 are faster, 3.0 is three times the
// 1.0 speed. 0.0 stops the clock: each column holds still at its own fixed
// phase offset from NETHER_PLUME_CHURN_OFFSET below, which is phase 0 for every
// column when that offset is 0. The baked field itself evolves between its
// phases; nothing is panned and no erosion is recomputed here, so this is not a
// wind or erosion speed.
#define NETHER_PLUME_CHURN 0.5 // [0.0 0.5 1.0 1.5 2.0 3.0]

// How far neighbouring columns are staggered around the same loop: a fixed
// per-column phase offset.
//
// Each sample takes a time-independent hint from the fetched column's four
// phase densities (their mean, clamped to [0,1]) and reads the loop at
// fract(loopPosition + fract(hint * this * NETHER_PLUME_STAGGER_RATE)) before
// the adjacent-phase blend. So every column sits at its own point of the loop
// and neighbours are out of step, while the speed stays CHURN's. 0.0 puts every
// column in step; larger values spread them further, with 12.0 the default. It
// only shifts the phase readout: it does not reshape any phase or move the time.
#define NETHER_PLUME_CHURN_OFFSET 12.0 // [0.0 4.0 8.0 12.0 20.0 32.0]

// How far around the eye the smoke is held off, in blocks.
//
// NetherPlumeDensity multiplies the whole plume term by this factor, and the
// march passes clamp(length(samplePos) / NETHER_PLUME_CLEAR, 0.0, 1.0), so the
// smoke is zero at the eye, half at half the radius, and at full weight from the
// radius out. Emission and extinction alike follow it, because both read the
// returned density. The default is 8 blocks; 4 is close to no bubble at all.
#define NETHER_PLUME_CLEAR 8.0 // [4.0 6.0 8.0 12.0 16.0 24.0]

// What the smoke glows with, and how its brightness falls off.
//
// Nothing lights this medium: the Nether has no sun, so the shadow-map march
// below has no light to trace and the glow is the smoke's own.
//
// The brightness is the density times (1 - exp(-NETHER_PLUME_ABSORPTION *
// density)) * 0.25 * density, as program/post/volumetric_fog.fsh writes it:
// the curve climbs with density, so a core is brighter than the thin edge. The
// plume colours are a layered palette in linear RGB - a warm orange base
// (NETHER_PLUME_COLOR), a bright orange core (NETHER_PLUME_CORE_COLOR) and a
// deep red edge (NETHER_PLUME_EDGE_COLOR) - layered by coreness through
// NETHER_PLUME_CORE_GRADIENT below. On top of that warm palette the whole
// column is keyed by height: a red-orange base at the bottom ramps to the
// blue-grey NETHER_PLUME_TOP_COLOR at the top (batch 1051). All are constants
// rather than options: this pack has no colour picker, and what is exposed is
// how far the warm ramp is pulled (NETHER_PLUME_CORE_GRADIENT).
//
// The three are: NETHER_PLUME_COLOR, the warm orange base colour of the whole
// column at gradient 0.0 and 40% of a core's mix at the shipped 0.6;
// NETHER_PLUME_CORE_COLOR, the bright orange end for a column's middle; and
// NETHER_PLUME_EDGE_COLOR, the deep red end for its rim. NETHER_PLUME_ABSORPTION
// and NETHER_PLUME_EXPONENT beside them are fixed curve constants, not options.
const vec3 NETHER_PLUME_COLOR = vec3(0.58, 0.32, 0.18);
const float NETHER_PLUME_ABSORPTION = 2.0;

// The fixed exponent that weights the plume's own glow by the absorbance the
// ray already holds: pow(absorbance, NETHER_PLUME_EXPONENT) in the raw pass.
// The scatter there is multiplied by absorbance once more (batch 524's
// front-to-back term), so a column's light arrives as absorbance raised to
// NETHER_PLUME_EXPONENT + 1.0, 3.0 at this fixed 2.0. It puts the light on a
// column's near face and leaves the far side dark. Not an option since batch
// 1048; the value is the former default and the ceiling smoke and haze carry
// no such weighting.
const float NETHER_PLUME_EXPONENT = 2.0;

// The bright orange core and the deep red edge the core-to-edge gradient
// ramps between, and the share of its light the thinnest edge keeps at full
// strength. NETHER_PLUME_CORE_DENSITY = 0.5 is the density from which coreness
// reaches one; NETHER_PLUME_EDGE_GAIN = 0.35 is the edge's weight at gradient
// 1.0. All four are internal constants, not options.
const vec3 NETHER_PLUME_CORE_COLOR = vec3(0.92, 0.48, 0.18);
const vec3 NETHER_PLUME_EDGE_COLOR = vec3(0.26, 0.12, 0.10);
const float NETHER_PLUME_CORE_DENSITY = 0.5;
const float NETHER_PLUME_EDGE_GAIN = 0.35;

// The cool top of the height ramp (batch 1051), the warm colours above are its
// bottom. NETHER_PLUME_TOP_COLOR is the linear RGB blue-grey upper end that the
// red-orange plume warms towards at the top, after Bliss's warm-to-cool volume.
// A fixed internal const vec3 like the palette beside it: not an option, not a
// menu row and no lang key.
const vec3 NETHER_PLUME_TOP_COLOR = vec3(0.16, 0.20, 0.30);

// The height-keyed ramp helpers below are shared by both callers, the raw
// emission in program/post/volumetric_fog.fsh and the DEBUG_PLUME_LUT atlas
// in program/post/postprocessing.fsh, so the two cannot drift apart.
//
// NetherPlumeHeight01 maps a world Y into the baked field's normalized height:
// 0 at NETHER_PLUME_BASE (default 31) and 1 at NETHER_PLUME_TOP (default 101,
// range 50..161), clamped outside and guarded by max(span, 1.0). The raw pass
// asks it once with worldPos.y.
float NetherPlumeHeight01(float worldY) {
	return clamp(
		(worldY - NETHER_PLUME_BASE)
			/ max(NETHER_PLUME_TOP - NETHER_PLUME_BASE, 1.0),
		0.0, 1.0);
}

// NetherPlumeColor: density still shapes the warm colours through coreness =
// smoothstep(0.0, NETHER_PLUME_CORE_DENSITY, density), exactly as before, and
// NETHER_PLUME_CORE_GRADIENT still weights how far the warm base
// NETHER_PLUME_COLOR leans towards the mix of the deep red edge and the bright
// orange core. On top of that, heightT = smoothstep(0.55, 0.95, height01) ramps
// the whole warm colour to the blue-grey NETHER_PLUME_TOP_COLOR: the lower
// 55% of the column stays warm, and only the top of the height ramp turns
// cool, with no separate blue cap below it. The gradient does not control the
// warm-to-cool height mix. Light only, not the density the field returned.
vec3 NetherPlumeColor(float density, float height01) {
	float coreness = smoothstep(0.0, NETHER_PLUME_CORE_DENSITY, density);
	vec3 warmColor = mix(NETHER_PLUME_COLOR,
		mix(NETHER_PLUME_EDGE_COLOR, NETHER_PLUME_CORE_COLOR, coreness),
		NETHER_PLUME_CORE_GRADIENT);
	float heightT = smoothstep(0.55, 0.95, clamp(height01, 0.0, 1.0));
	return mix(warmColor, NETHER_PLUME_TOP_COLOR, heightT);
}

// NetherPlumeWeight: the brightness weight of the core-to-edge layering,
// unchanged in shape from batch 1049 - coreness again, from the same density,
// mixing between NETHER_PLUME_EDGE_GAIN and 1.0 by NETHER_PLUME_CORE_GRADIENT.
// At gradient 0.0 the weight is exactly 1.0; it is one at coreness one and
// falls towards the edge gain. The height ramp changes colour only, not this
// weight.
float NetherPlumeWeight(float density) {
	float coreness = smoothstep(0.0, NETHER_PLUME_CORE_DENSITY, density);
	return mix(1.0,
		mix(NETHER_PLUME_EDGE_GAIN, 1.0, coreness),
		NETHER_PLUME_CORE_GRADIENT);
}

// How bright the smoke is: the emission's overall multiplier, and nothing else.
//
// Not how much smoke there is - that is NETHER_PLUME_DENSITY above - and not
// how much of what is behind it the smoke takes away either, which is
// NETHER_PLUME_EXTINCTION. This is the one number that scales the light the
// medium adds to the frame, and it leaves the baked shape and its coverage
// alone.
//
// The emission per block is (1 - exp(-NETHER_PLUME_ABSORPTION * plume)) * 0.25
// * plume * NETHER_PLUME_OPTICAL * NETHER_PLUME_DENSITY, times the colour from
// NetherPlumeColor and the weight from NetherPlumeWeight, and
// pow(absorbance, NETHER_PLUME_EXPONENT), then absorbance again on the scatter.
// The default 0.32 is unchanged. The colours are the palette above warmed at
// the bottom and cooled to NETHER_PLUME_TOP_COLOR at the top by height, with
// the warm core/edge layering by NETHER_PLUME_CORE_GRADIENT - and only this
// default scales their light.
#define NETHER_PLUME_OPTICAL 0.32 // [0.04 0.08 0.12 0.16 0.24 0.32 0.40 0.48 0.64 0.80]

// And the same for the smoke under the ceiling. It is a flat layer rather than
// columns, so it is charged separately and has a colour of its own - a dark
// neutral, which is what Bliss gives it and what smoke under a roof looks like.
const vec3 NETHER_CEILING_SMOKE_COLOR = vec3(0.10, 0.075, 0.070);

// How bright that flat layer glows; unchanged by batch 1048. 0.001 makes the
// roof all but disappear into the fog, 0.004 is the shipped value, and 0.010
// fills the ceiling with smoke.
#define NETHER_CEILING_SMOKE_OPTICAL 0.004 // [0.001 0.002 0.004 0.006 0.010]

// And the haze's own emission coefficient, the smallest of the three because the
// haze is the thinnest thing here. It is an optical depth of one over a thousand
// blocks at the shipped haze density: a tint rather than a veil. Internal
// constant, unchanged.
const float NETHER_HAZE_OPTICAL = 0.001;

// The noise the patches are made of, in three dimensions.
//
// The pack's noise texture is two-dimensional, so the third is faked by reading
// two slices of it and mixing between them - the standard trick, and two
// fetches where a real three-dimensional lookup would take eight. The slices
// are pushed apart by a number sharing no factor with the texture's width, so
// consecutive slices are not the same noise shifted sideways.
float VolumetricFogNoise(vec3 at) {
	float slice = floor(at.z);
	float blend = at.z - slice;

	float below = smoothNoise2D(at.xy + vec2(0.0, slice * 17.0));
	float above = smoothNoise2D(at.xy + vec2(0.0, (slice + 1.0) * 17.0));

	return mix(below, above, blend);
}

// How thick the air is at this moment of the day, per block.
//
// Walks the day as an ARC from `sunAngle` rather than interpolating on the sun's
// height, and that is the one thing this function exists for (batch 590). The sun
// is at the horizon twice a day, so height alone maps dawn and dusk to the same
// number and any curve built on it has to give them the same density. An angle does
// not: it goes round the day once, so the four settings sit at four distinct points
// and each is reachable on its own.
//
// The phase is normalised to 0..1 with sunrise at 0, noon at a quarter, sunset at a
// half and midnight at three quarters. Between them the two neighbouring settings
// blend linearly, so the day is a closed loop with no step anywhere - including at
// dawn, where midnight hands over to morning.
//
// `sunAngle` arrives in exactly that 0..1 form, so the phase is the value itself
// and nothing is scaled. Batch 591 is the round where that was got wrong in the
// other direction - see the note on the uniform above for the arithmetic and for
// what a player saw because of it.
float FogTimeDensity() {
	float phase = fract(sunAngle);

	// One `t` for the whole chain rather than one per branch. Four locals with
	// the same name in four scopes is legal GLSL, but it reads as if they were the
	// same variable and one of the pack's own gates cannot tell the difference - so
	// the naming is doing the work of making the intent obvious.
	float t;

	if (phase < 0.25) {
		// Sunrise to noon: morning hands over to noon.
		t = phase * 4.0;
		return mix(FOG_DENSITY_MORNING, FOG_DENSITY_NOON, t);
	} else if (phase < 0.5) {
		// Noon to sunset: noon hands over to evening.
		t = (phase - 0.25) * 4.0;
		return mix(FOG_DENSITY_NOON, FOG_DENSITY_EVENING, t);
	} else if (phase < 0.75) {
		// Sunset to midnight: evening hands over to night.
		t = (phase - 0.5) * 4.0;
		return mix(FOG_DENSITY_EVENING, FOG_DENSITY_NIGHT, t);
	}

	// Midnight to sunrise: night hands over to morning, which is what closes the
	// loop - the last segment is the only one that has to end where the first
	// begins.
	t = (phase - 0.75) * 4.0;
	return mix(FOG_DENSITY_NIGHT, FOG_DENSITY_MORNING, t);
}

// The baked rain-wall volume and its fixed mapping. The one pre-baked texture is
// a 64^3 RGBA8 volume whose four channels are the four phases p0..p3 of one
// evolving field: a whole-field base density plus layered rain walls. Its texel
// centres are (i+0.5)/64; world X and Z wrap
// every 128 blocks, and world Y maps to the normalized volume height over the
// strict Y 62..94 band. The volume repeats on all three axes (clamp:false), so
// the fixed range tests below are the only thing that keeps wrapped layers from
// showing outside the band. The first and last height layers are zero, and the
// texture's interpolated edges feather the top and bottom within the band.
//
// The drift follows the pack's wind in world blocks: the same [1, 0, 0.6] * clock
// * 0.05 * VOLUMETRIC_FOG_SCALE direction, X/Z only. It is added per axis to the
// normalized X and Z coordinates; w takes only the position's Y and the fixed span,
// never an already-normalized w divided again.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && defined(FOG_VOLUME_MIST)
	#if !defined(RAIN_FOG_SAMPLER_DECLARED)
		#define RAIN_FOG_SAMPLER_DECLARED
		uniform sampler3D rainFogVolume;
	#endif
#endif

// Iris discovers a boolean option only from an #ifdef/#ifndef reference to its
// bare name. The baked mist's runtime tests use defined() inside the sampler
// guard and RainFogVolumeDensity, so this empty block keeps FOG_VOLUME_MIST a
// menu option and profile token without changing any compiled code.
#ifdef FOG_VOLUME_MIST
	// Recognition only (see the note above).
#endif

const float RAIN_FOG_TILE_XZ = 128.0;
const float RAIN_FOG_BASE = 62.0;
const float RAIN_FOG_TOP = 94.0;
const float RAIN_FOG_LOOP_SECONDS = 4.0;
const vec3 RAIN_FOG_DRIFT_DIRECTION = vec3(1.0, 0.0, 0.6);

// How much baked rain field there is at a world position. One fetch, explicit LOD 0
// (the texture has no mip chain), one shared four-phase ALU blend, and the same
// rain-only weight squared used before. The hard range, zero density, zero weight,
// zero cave fade and zero min(caveFade, rainGate) all return before any fetch.
// The pre-baked field supplies the whole-field base density and layered rain walls;
// this function adds no runtime noise, no analytic height window, no density
// replacement and no column hint or stagger. Its only
// clock is the global frameTimeCounter times RAIN_FOG_CHURN / RAIN_FOG_LOOP_SECONDS,
// so the whole field shares one phase; its wind drift is in u and v only.
float RainFogVolumeDensity(vec3 worldPosition, in float rainGate) {
	#if defined(EXTERNALLY_DEFINED_UNIFORMS) || !defined(FOG_VOLUME_MIST)
		// Voxy cannot bind a custom texture, and the mist switch compiles the
		// whole medium out without a sampler or a fetch.
		return 0.0;
	#else
		if (worldPosition.y <= RAIN_FOG_BASE || worldPosition.y >= RAIN_FOG_TOP) {
			return 0.0;
		}
		if (RAIN_FOG_MIST_DENSITY <= 0.0 || FOG_MIST_WEIGHT <= 0.0
			|| caveFade <= 0.0 || min(caveFade, rainGate) <= 0.0) {
			return 0.0;
		}

		vec3 drift = RAIN_FOG_DRIFT_DIRECTION * windTheta.w * 0.05
			* VOLUMETRIC_FOG_SCALE;
		vec3 uvw = vec3(
			worldPosition.x / RAIN_FOG_TILE_XZ + drift.x / RAIN_FOG_TILE_XZ,
			worldPosition.z / RAIN_FOG_TILE_XZ + drift.z / RAIN_FOG_TILE_XZ,
			(worldPosition.y - RAIN_FOG_BASE) / (RAIN_FOG_TOP - RAIN_FOG_BASE));
		vec4 phases = textureLod(rainFogVolume, uvw, 0.0);
		float field = FourPhaseDensity(phases,
			frameTimeCounter * (RAIN_FOG_CHURN / RAIN_FOG_LOOP_SECONDS));
		#ifdef RAIN_FOG_DEBUG
			field = 1.0;
		#endif
		return RAIN_FOG_MIST_DENSITY * FOG_MIST_WEIGHT * FOG_MIST_WEIGHT
			* field * min(caveFade, rainGate);
	#endif
}

// How much medium there is at a world position.
//
// Three things multiply into it: how high the point is, which is the layer's shape;
// how much noise is there, which is its structure; and the base density, which is
// its amount. The amount is now picked per dimension and per time of day rather
// than being one dial times one curve - see the four FOG_DENSITY_* settings at the
// top of this file for why.
//
// The height falloff is exponential rather than a hard layer, because that is what
// fog does - it thins out gradually - and the max() is what keeps the layer above
// its base rather than below it: at and under VOLUMETRIC_FOG_BASE the density is the
// full value and it falls off upwards from there, so the caves under the base do not
// end up with the thickest fog in the world.
float VolumetricFogDensity(vec3 worldPosition, out float mistDensity, out float tailSourceAirDensity, in float rainGate) {
	// ONE BRANCH PER DIMENSION, and each of the three has a reason to be its own
	// because the three places are not the same medium (batch 590):
	//
	// * under water the density is its own setting and follows NOTHING else - not
	// the clock, because the same amount of light reaches this depth all day,
	// and not the rain, because rain lands on the surface and does not reach
	// under it;
	// * the End has no sun, so there is no dawn, noon, dusk or night there for the
	// four Overworld values to mean, and its air is simply its own density;
	// * the Nether has no weather and no day either. This is its AIR - the smoke
	// columns are a separate medium with their own settings and are not touched
	// here;
	// * and what is left is the Overworld, which is the one place the four values
	// and the rain multiplier were built for.
	//
	// The tests are ordered so that water wins over everything: a camera under
	// water in a dimension other than the Overworld still gets the water density,
	// which is what "the medium I am standing in" means.
	float baseDensity;

	// The mist comes back through an out parameter because the march needs it on its own: the
	// density above is what ADDS light, the mist density is what TAKES it away. See
	// RAIN_FOG_EXTINCTION.
	mistDensity = 0.0;

	// b1064: the analytic tail's source air, before the near-field switches are
	// applied. It is the density the tail would freeze if the near field were on:
	// time-of-day/End air is always inside it, and the rain source is inside it
	// only when FOG_VOLUME_RAIN is on. tailSourceAirDensity = sourceTailAir * layer
	// * mix(1.0, patches, VOLUMETRIC_FOG_NOISE), the same shaping as the near air,
	// without the mist. With every switch at its default this is exactly
	// `density - mistDensity`.
	float sourceTailAir = 0.0;

	if (isEyeInWaterFog == 1) {
		baseDensity = FOG_DENSITY_UNDERWATER;
	} else if (EndDimension()) {
		baseDensity = FOG_DENSITY_END;
		sourceTailAir = baseDensity;
	} else if (NetherDimension()) {
		baseDensity = FOG_DENSITY_NETHER;
	} else {
		// The cave fade belongs HERE and not on the whole function (batch 596).
		// `caveFade` is built from the sky light at the player's eye, and
		// the Nether and the End have no sky, so there it is zero for reasons that
		// have nothing to do with caves - multiplying every branch by it would delete
		// both dimensions' fog. The Overworld is the one place the number means "the
		// sky cannot see this spot".
		//
		// The rain air is uniform and independent of the baked mist below. It is
		// added to the time-of-day air as a second medium and weighted
		// once by the rain-only weight. Its rainGate keeps the existing stricter
		// sky-overhead test. VOLUMETRIC_FOG owns whether it enters the near field,
		// ATMOSPHERE_FOG whether it enters the tail's source air; FOG_VOLUME_RAIN
		// compiles the whole term away when off. Snow's steady state has
		// FOG_MIST_WEIGHT zero, while the smooth weight fades a transition.
		#ifdef FOG_VOLUME_RAIN
			float rainTerm = RAIN_FOG_ATMOSPHERE_DENSITY * FOG_MIST_WEIGHT;
		#else
			float rainTerm = 0.0;
		#endif

		// b1064: the time-of-day air, the rain source and the ground mist are
		// independent switches. `timeAir` and `rainTerm` stay the same
		// expressions as before; only which of them enters the near field, and
		// which enters the tail, depends on the switch.
		float timeAir = FogTimeDensity() * caveFade;

		#ifdef VOLUMETRIC_FOG
			baseDensity = timeAir + rainTerm * rainGate;
		#else
			baseDensity = 0.0;
		#endif

		#ifdef ATMOSPHERE_FOG
			sourceTailAir = timeAir + rainTerm * rainGate;
		#else
			sourceTailAir = 0.0;
		#endif

		mistDensity = RainFogVolumeDensity(worldPosition, rainGate);
	}

	float layer = exp(-max(worldPosition.y - VOLUMETRIC_FOG_BASE, 0.0)
		/ max(VOLUMETRIC_FOG_HEIGHT, 1.0));
	// b1065: the analytic tail has its own height layer. It is ALU only and
	// reads neither near-field height option; sourceTailAir is already gated by
	// ATMOSPHERE_FOG and the old layer still shapes the returned near field.
	float tailLayer = exp(-max(worldPosition.y - FOG_TAIL_BASE, 0.0)
		/ max(FOG_TAIL_HEIGHT, 1.0));

	// The medium drifts on the pack's own wind. windTheta.w is that wind's
	// clock - the same one the leaves and the clouds move on - so the fog and
	// the world it sits in do not run on two different clocks. The 0.05 is
	// what turns a phase in radians into a distance in cells, and it is small
	// because this offset grows with time rather than cycling.
	vec3 wind = vec3(1.0, 0.0, 0.6) * windTheta.w * 0.05;

	vec3 at = worldPosition / VOLUMETRIC_FOG_SCALE + wind;

	float noise = 0.0;
	float weight = 1.0;
	float total = 0.0;

	for (int i = 0; i < VOLUMETRIC_FOG_OCTAVES; i++) {
		noise += VolumetricFogNoise(at) * weight;
		total += weight;

		at = at * VOLUMETRIC_FOG_OCTAVE_SCALE + wind;
		weight *= VOLUMETRIC_FOG_OCTAVE_FADE;
	}

	noise /= total;

	// Carved into patches rather than used as it comes: value noise is mostly
	// mid-range, and taking a band out of the middle of it is what turns a
	// uniform dimming into holes and blobs.
	float patches = smoothstep(0.35, 0.75, noise);

	// The height layer, the patch structure and the base density, and nothing else:
	// the time of day and the rain are already inside baseDensity, which is where
	// the per-dimension choice is made.
	//
	// The mist is ADDED to that and not shaped by it (batch 892): it carries its own height
	// and its own noise, so the fog's layer and patches would be a second, unrelated shaping
	// on top of them. It is zero in every branch that is not the Overworld's, and it carries
	// `caveFade` inside itself, which is what keeps a cave dry.
	float airAndMist = baseDensity * layer
		* mix(1.0, patches, VOLUMETRIC_FOG_NOISE)
		+ mistDensity;
	tailSourceAirDensity = sourceTailAir * tailLayer
		* mix(1.0, patches, VOLUMETRIC_FOG_NOISE);
	return airAndMist;
}

#ifdef NETHER_PLUMES
	// The pre-baked B1 plume volume: 64 x 64 x 64 RGBA8, generated by
	// Firmament-Programs/nether_plume. R,G,B,A are the four phases p0..p3 of one
	// looping density field. The sampler is declared only for ordinary programs:
	// Voxy cannot bind a customTexture, so EXTERNALLY_DEFINED_UNIFORMS removes
	// this declaration and the arm below returns 0.0 without touching it.
	#if !defined(NETHER_PLUME_SAMPLER_DECLARED) && !defined(EXTERNALLY_DEFINED_UNIFORMS)
		#define NETHER_PLUME_SAMPLER_DECLARED
		uniform sampler3D netherPlume;
	#endif

	// The Nether's smoke columns, as a density at a world position.
	//
	// B1 baked field, sampled once per call since batch 1048. The old analytic
	// fBm body is gone: columns, lean, erosion, bed, floor/roof/rise envelope and
	// the details that used to be shaped here are all frozen into the volume by
	// the bake. This function only maps the world position into that volume,
	// reads its four phase densities, blends the two adjacent phases at the
	// current loop position, and returns the density scaled by clearArea. It
	// reads no wind and no noise texture; its only clock is frameTimeCounter.
	//
	// The height axis is normalized, not a fixed layer range: Y is mapped by
	// (Y - NETHER_PLUME_BASE) / (NETHER_PLUME_TOP - NETHER_PLUME_BASE), which is
	// (Y - start) / height from the two integer options above. Its default is
	// start 31, height 70 (top 101, 70 layers); the extremes are start 0 or 41
	// and height 50 or 120, so the top spans 50..161. NetherPlumeHeight01 uses
	// the same base and top for the colour ramp.
	//
	// clearArea is passed in rather than worked out here. It is the bubble
	// around the eye, and it is a parameter because this file does not declare
	// cameraPosition - the pass that includes it does. It is the only runtime
	// multiplier on the field at this stage; the march's emission and extinction
	// dials are applied by the caller. The plumes are drawn by both the raw march
	// and the final pass's DEBUG_PLUME_LUT view through
	// this one function.
	float NetherPlumeDensity(vec3 worldPosition, float clearArea) {
		#if defined(EXTERNALLY_DEFINED_UNIFORMS)
		// Voxy cannot bind a custom texture. Its build returns no plume here and
		// does not name the sampler at all.
		return 0.0;
		#else
		// Explicit height range first. The raw 3D texture is clamped off and
		// repeats on all three axes, so the zero first/last layers do not stop
		// Y above the top or below the base from wrapping into interior nonzero
		// layers. There is no analytic floor, roof or rise fade here; the baked
		// field already carries its own fixed envelope inside the normalized
		// height, default Y 31..101 and at most 50..161.
		if (clearArea <= 0.0
			|| worldPosition.y <= NETHER_PLUME_BASE
			|| worldPosition.y >= NETHER_PLUME_TOP) {
			return 0.0;
		}

		// Axis mapping of the volume (array order [k_worldY, j_worldZ, i_worldX]):
		// texture x = world X within one 128-block horizontal repeat, texture y =
		// world Z likewise, texture z = normalized world Y over the height from
		// NETHER_PLUME_BASE to NETHER_PLUME_TOP: (Y - start) / height, default
		// 70 layers from 31 to 101. Texel centres are (i+0.5)/64.
		vec3 uvw = vec3(
			worldPosition.x / NETHER_PLUME_TILE_XZ,
			worldPosition.z / NETHER_PLUME_TILE_XZ,
			(worldPosition.y - NETHER_PLUME_BASE)
				/ (NETHER_PLUME_TOP - NETHER_PLUME_BASE));

		// One fetch, explicit LOD 0: the raw texture has no mip chain. RGBA are
		// the four phases p0..p3, each a density in [0,1].
		vec4 phases = textureLod(netherPlume, uvw, 0.0);

		// The loop position: frameTimeCounter in seconds times the CHURN speed
		// multiplier over the loop length. CHURN 1.0 advances one phase per
		// second, a full p0->p1->p2->p3->p0 loop in NETHER_PLUME_LOOP_SECONDS
		// (4 s); the shipped 0.5 takes 8 s per loop, and CHURN 0.0 holds the
		// clock still.
		float loopPosition = frameTimeCounter
			* (NETHER_PLUME_CHURN / NETHER_PLUME_LOOP_SECONDS);

		// A fixed, time-independent per-column hint from the fetched column's
		// own four phases: their mean. It seeds the phase stagger below and adds
		// no fetch and no clock of its own.
		float offsetHint = clamp(
			(phases.r + phases.g + phases.b + phases.a) * 0.25, 0.0, 1.0);
		float stagger = fract(
			offsetHint * NETHER_PLUME_CHURN_OFFSET * NETHER_PLUME_STAGGER_RATE);

		// The original per-column staggered loop position is passed unchanged to
		// the shared four-phase ALU blend. FourPhaseDensity applies fract again,
		// which is idempotent on this already-fractional value, and closes p3 to p0.
		float cycle = fract(loopPosition + stagger);
		float density = FourPhaseDensity(phases, cycle);

		return max(density * clearArea, 0.0);
		#endif
	}

	// The ceiling smoke and the thin haze are no longer inside this #ifdef
	// (b1064): FOG_NETHER_CEILING and FOG_NETHER_HAZE above own them, and this
	// block now owns only the baked plume columns (NETHER_PLUMES).
#endif // NETHER_PLUMES

#ifdef FOG_NETHER_CEILING
	// The smoke that gathers under the ceiling (b1064: its own switch, split out
	// of NETHER_PLUMES). It is emitted by the raw march's Nether branch.
	float NetherCeilingSmokeDensity(vec3 worldPosition) {
		float layer = pow(
			clamp((worldPosition.y - 40.0) / 50.0, 0.0, 1.0), 3.0);

		return layer * NETHER_CEILING_SMOKE_DENSITY;
	}
#endif // FOG_NETHER_CEILING

#ifdef FOG_NETHER_HAZE
	// A very thin haze that fills the Nether's air (b1064: its own switch).
	float NetherHazeDensity(vec3 worldPosition) {
		return NETHER_HAZE_DENSITY;
	}
#endif // FOG_NETHER_HAZE
