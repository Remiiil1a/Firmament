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

// The weather, 0 to 1, smoothed in shaders.properties: the medium's density in rain is a
// FIXED value rather than a multiple of the time of day, and this is the weight that
// crossfades to it. See RAIN_FOG_DENSITY below for why the multiplier had to go.
//
// NOTE: IT IS BUILT IN shaders.properties RATHER THAN READ AS `rainStrength` HERE, because
// `rainStrength` cannot tell rain from snow and the property file is where the biome test
// lives. Same reasoning as the uniform this replaced - and the same trap, `shadowDistance`
// set in BATCH_LOG.md 171, for why a quantity the properties file can read is built there.
//
// NOTE: THE MARKER IS SHARED WITH environment/clouds/cloud_density.glsl, which declares the
// same uniform for the cloud deck's thickening. Both files can reach one program, and two
// unguarded declarations of one uniform is a compile error the duplicate gate counts.
#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define FOG_WEATHER 0.0
#else
	#if !defined(WEATHER_STRENGTH_DECLARED)
		#define WEATHER_STRENGTH_DECLARED
		uniform float weatherStrength;
	#endif
	#define FOG_WEATHER weatherStrength
#endif

// The rain-only weight the ground mist reads, built beside the two weather uniforms in
// shaders.properties: rain and nothing else, so a blizzard does not raise a mist (batch 892).
//
// NOTE: THE GUARD BELOW IS DEAD CODE TODAY, AND IT IS KEPT ON PURPOSE. The only compilers of
// this file are the two post passes and composite1 - nothing a Voxy program pulls in reaches
// it, since lighting/translucent.glsl and sky/end_palette.glsl only name it in prose - so the
// `EXTERNALLY_DEFINED_UNIFORMS` half is never taken. It stays because the weather weight above
// is written the same way, and because the failure it prevents is a silent one: a Voxy build is
// handed its uniforms by name from voxy.json and reads an unlisted one as a constant zero for
// the whole frame, which looks exactly like a mist that does not work (BATCH_LOG.md 124).
#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define FOG_RAIN_ONLY 0.0
#else
	#if !defined(RAIN_ONLY_DECLARED)
		#define RAIN_ONLY_DECLARED
		uniform float rainOnlyStrength;
	#endif
	#define FOG_RAIN_ONLY rainOnlyStrength
#endif

// The mist's own weight, and the second weather weight this file reads (batch 896). It is
// separate from the rain-only weight above because the two answer different questions: the rain
// weight is "is water landing" and it lags, which is what a wet surface should do; this one is
// "is the air misty" and it clears with the weather. See its note in shaders.properties.
//
// The guard is the same shape as the two above and for the same reason - under Voxy the name is
// not handed over, so it is a constant rather than a uniform that reads zero for reasons nobody
// can see.
#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define FOG_MIST_WEIGHT 0.0
#else
	#if !defined(RAIN_MIST_STRENGTH_DECLARED)
		#define RAIN_MIST_STRENGTH_DECLARED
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

// The fractal noise the Nether's plumes are built from (batch 823). It is the
// same file the nebula uses, so the two effects share one noise rather than
// carrying a copy each - see the note on NetherPlumeDensity for why the plumes
// needed it at all.
#include "/environment/sky/noise.glsl"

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
// What it does not do, and this is deliberate rather than unfinished: it adds
// light and does not take any away. The extinction along the ray - the part
// that fades the far distance into the fog's colour - is the pack's existing
// fog model, which runs per fragment in the surface programs. Doing it here as
// well would count it twice. The split is therefore: the existing fog owns the
// colour and the fading, and this owns the light the medium scatters towards
// the eye. What a viewer sees is the two together, which is what fog looks
// like.
//
// Cost: VOLUMETRIC_FOG_STEPS shadow fetches per half-resolution pixel, plus a
// few instructions each. At the default of 16 that is about four full-resolution
// shadow fetches per pixel of the frame, which is roughly one full-screen pass.
// The buffer it writes is half resolution and three channels wide.

// Whether to draw the shafts and the medium that carries them.
//
// One switch rather than two, because the pass behind it is a single march:
// the shafts are what that march scatters towards the eye, so with the medium
// switched off there is nothing to scatter them out of. The name follows the
// medium the march is about, which is what this file draws.
#define VOLUMETRIC_FOG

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
#define FOG_DENSITY_MORNING 0.006 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]
#define FOG_DENSITY_NOON 0.0 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]
#define FOG_DENSITY_EVENING 0.003 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]
#define FOG_DENSITY_NIGHT 0.004 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]

// What the medium's density is IN RAIN, per block, replacing the day's value rather than
// multiplying it (2026-11-28, the author's decision).
//
// ⚠️ IT USED TO BE A MULTIPLIER ON WHICHEVER OF THE FOUR ABOVE WAS CURRENT, and that had a
// hole nobody had looked through: `FOG_DENSITY_NOON` is 0.0, so at midday rain multiplied
// zero and the medium did not exist - in the one hour a thunderstorm most wants to be seen,
// and exactly when the author was looking at it. A fixed density is also the honest shape
// for the question: the rain does not make the morning thicker, it makes the air its own
// thickness, whatever time it is.
//
// NOTE: THE CROSSFADE IS `weatherStrength`, WHICH IS SMOOTHED IN shaders.properties (20 ticks
// up, 60 down). That is what makes the change between clear and raining gradual: the medium
// slides from the day's density to this one over a couple of seconds and back over three,
// instead of snapping at the frame the weather flips.
//
// NOTE: THE DEFAULT 0.010 IS 1.7x THE MORNING DENSITY and well under the 0.04 maximum, so a
// storm reads as thick air rather than as a wall at the default. The value list is the same
// family as the four above on purpose - this is one of them now, not a multiplier on them.
//
// On the Overworld only. Neither the Nether nor the End has weather, and underwater has a
// density of its own that deliberately follows neither.
// ⚠️ SHIPS AT ZERO SINCE BATCH 931, BY THE AUTHORS DECISION.
// The rain medium was the one place the three defects of b928-b930 all lived: it could not be
// kept from whitening terrain, it drew over the player, and a lightning strike sent a
// non-finite value through it. The medium below (time of day, cave-faded) is the volumetric fog
// that stays. The plumbing is intact, so a non-zero slider brings the rain fog back.
#define RAIN_FOG_DENSITY 0.0 // [0.0 0.001 0.002 0.003 0.004 0.006 0.008 0.010 0.015 0.025 0.04]

// The mist that lies on the ground while it rains: the second medium inside this one
// (batch 892).
//
// ⚠️ IT IS NOT A THICKER FOG. The fog's layer starts at VOLUMETRIC_FOG_BASE and falls off
// over VOLUMETRIC_FOG_HEIGHT, which makes it a broad haze a player walks through; mist is
// some twenty blocks of air lying ON the ground, filling valleys and lapping at the foot of
// a hill. Those want different heights, different feature sizes and different gates, and one
// height curve cannot be both - so this is a density of its own, added at the END of
// VolumetricFogDensity rather than scaled into the fog's.
//
// ⚠️ THE RAIN HANDS OVER TO IT RATHER THAN ADDING TO IT, and this is the one piece of
// arithmetic here worth reading twice. `RAIN_FOG_DENSITY` and this answer to the same
// weather, and stacked the near-ground layer would carry the fog's 0.010 AND up to 0.100
// inside a wisp - an e-folding of nine blocks, which is a white-out rather than a mist. So the
// fog's rain term carries `1 - rainOnlyStrength` over the mist's own height (see
// VolumetricFogDensity) and the two trade places instead of stacking: the mist in rain, the
// fog in snow and above the band, and the sum never exceeds the larger of the two.
//
// ⚠️ AND IT IS SPARSE RATHER THAN STRONG, which is the whole of what batch 893 changed and is
// worth keeping in front of a reader. 892 shipped a smooth veil: 0.016 per block times a field
// that never fell below a third of it, so the thinnest part of the screen was still 18% of the
// thickest. The fog pass does not attenuate the scene in air - it ADDS `density * stepLength`
// of light per step - and a view ray integrates 96 blocks of that, so the field's own structure
// averaged itself out along the ray and what reached the screen was a flat lift. The author's
// report was exactly right: "no rolling mist, only heavier rain fog".
//
// The answer is not more density but a field that is mostly EMPTY: a window that puts most of
// the volume at zero and the density it does have into patches small enough to be resolved.
// `Firmament-Programs/mist_preview.py` renders both fields from one camera and prints the
// numbers. The veil: p10 0.18, contrast (std/mean of the integrated density) 0.49. The sparse
// field: p10 0.002 - clear air - median 0.22, p90 1.36, contrast 1.17, and 7x the
// frame-to-frame change when the wind moves it.
//
// 0.0 switches the mist off and leaves the fog exactly as b891 shipped it.
// Also zero since b931, for the same reasons (see RAIN_FOG_DENSITY above). The mists own
// height band, noise and brightness stand-ins are all still here.
#define RAIN_MIST 0.04 // [0.0 0.02 0.04 0.06 0.08 0.10 0.14 0.18 0.25]

// How much the mist churns rather than slides, 0 to 1 (batch 892).
//
// ⚠️ WHAT IT DOES IS WRITTEN OUT IN RainMistDensity AND IT IS NOT THE PLUMES' MECHANISM: a
// static warp carried by the drift, not a per-column rotation. The note there is the honest
// one; what is left for this note is why it exists at all. A half-speed octave produces no
// motion - octaves read at fixed coordinates stay isotropic, so the field gets busier without
// getting more turbulent - which this pack learned on its Nether plumes in batches 823-824.
//
// 0.0 locks the two reads together so that the comparison can be made in game instead of
// argued about here.
#define RAIN_MIST_CHURN 1.0 // [0.0 0.25 0.5 0.75 1.0]

// The debug view: ignore the noise and fill the layer solid (batch 893).
//
// ⚠️ IT EXISTS BECAUSE OF THE REPORT THAT PRODUCED IT. Nothing in the chain can see a missed
// effect - the shader compiles, the density integrates, the table is right - so "the mist is
// there but you cannot see it" and "the mist is not drawn at all" look identical from the
// outside, and the previous batch was shipped on the wrong one of those two answers. With this
// on, the layer is a solid RAIN_MIST band: if the picture does not change, the fault is in the
// pass and not in the field, and no amount of retuning the noise would have found it.
//
// OFF by default. Turning it on is a comparison, not a setting.
//#define RAIN_MIST_DEBUG

// The mist's own shape, and constants rather than options on purpose: these are what the
// effect IS. The base is the fog's own 62 so the mist ends where the fog begins instead of
// crossing it, and the TOP is that base plus the thirty-two blocks the author asked it to
// spread over (batch 897); the EDGE is how far above the base the bottom feathers, so the
// sea-level plane is not a razor. 12 wide against 5 tall is what makes a wisp wider than it is
// high, which is what ground mist does and a cloud does not.
//
// ⚠️ THE TWO NUMBERS THAT MATTER MOST ARE THE WISP WINDOW, and they are the ones batch 893
// moved: a window near the top of the field's range is what turns a veil into wisps. Value
// noise sits around the middle almost everywhere, so 0.62 to 0.72 leaves about a fifth of the
// volume carrying mist and puts the rest at EXACTLY zero - which is what makes the gaps in
// `mist_preview.py` read as air rather than as thinner mist.
const float RAIN_MIST_BASE = 62.0;
const float RAIN_MIST_TOP = 94.0;
const float RAIN_MIST_EDGE = 4.0;
const float RAIN_MIST_WISP_IN = 0.62;
const float RAIN_MIST_WISP_OUT = 0.72;
const vec3 RAIN_MIST_SCALE = vec3(12.0, 5.0, 12.0);

// How much of the light the mist takes out of what is behind it, per block of its own density
// (batch 902).
//
// ⚠️ IT SHIPPED AT 1.0 AND THE REPORT WAS "IT LOOKS LIKE DUST, NOT MIST". 1.0 is the honest
// number - the density is already an optical depth per block - but honesty is not the whole
// story, because this medium's own scattering is dim: `stepLight` is `fogAmbientColor * 0.5`
// plus whatever the sun gets through, and on an overcast day that is a dark grey. A wisp
// therefore took 60-85% of a BRIGHTER background out and put back a darker grey, and the net
// picture was dirty air rather than wet air. Two dials fix that, and this is the first: how much
// it hides. 0.35 keeps a visible occlusion (a wisp at 0.1 per block takes about a third of what
// is behind it over ten blocks) without turning the medium into a shadow.
//
// 0.0 restores b900 exactly, 1.0 is the physical value, and 2.0 is smoke.
#define RAIN_MIST_EXTINCTION 0.35 // [0.0 0.1 0.2 0.35 0.5 0.75 1.0 1.5 2.0]

// How brightly the mist SCATTERS, as a multiple of what the medium's `stepLight` would give it
// (batch 902).
//
// ⚠️ THIS IS NOT A PHYSICAL QUANTITY AND IT SHOULD NOT PRETEND TO BE ONE. It stands in for the
// multiple scattering this march does not integrate: light that has bounced inside a dense wisp
// several times before leaving it, which is why real mist reads as glowing vapour even when the
// sky behind it is darker than it. Without it the mist could only ever be as bright as one
// scattering event from an overcast ambient, and the extinction above would darken it further.
//
// It is applied to the mist's own contribution and to nothing else, so the air, the snow and
// every other weather are untouched. 1.0 is "no help"; 0.0 makes the mist invisible while it
// still occludes, which is the comparison that shows what this dial does.
#define RAIN_MIST_BRIGHTNESS 2.0 // [0.0 0.5 1.0 1.5 2.0 3.0 4.0]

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

// How far the march reaches, in blocks.
//
// Past this the medium is not sampled at all, which matters for cost as much as
// for looks: the steps are spread so that the last one covers the most ground,
// so the distance is nearly free to change. Beyond it the pack's own fog still
// fades the world out - that one is applied per fragment and has no distance
// limit, so shortening this does not leave a hole in the distance.
#define VOLUMETRIC_FOG_DISTANCE 48.0 // [32.0 48.0 64.0 96.0 128.0 192.0 256.0]

// The fraction of that distance over which the medium's density is faded to zero,
// counted back from the far end (batch 601).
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
// the march are untouched, and the quarter of the distance it covers gives up about a
// tenth of the total. That is the price of not being able to see where the medium
// stops.
const float VOLUMETRIC_FOG_FAR_TAPER = 0.25;

// How many steps the march takes. This is the cost.
//
// The steps are spread quadratically rather than evenly - see the pass - so
// most of them are spent in the first few dozen blocks, where the medium has
// its edges, and the far ones are allowed to be far apart.
//
// 48 as of batch 572, up from 24, and the reason is a measured one rather
// than a taste. What decides whether a march shimmers is not how many samples it
// takes but how many it takes per e-fold of the thing it is integrating, and this
// pack's medium is a steep one: the density falls off with a 24-block e-folding
// height, so the 96-block march crosses four of them. At 24 steps that is SIX
// samples per e-fold.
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
// 48 is the compromise that number supports: 12 samples per e-fold, twice what
// 24 gave, for twice the march cost. 64 and 96 are on the slider for anyone who
// wants what the author measured, and VOLUMETRIC_FOG_DENOISE is there to take
// what is left.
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

// And this is the whole of why the temporal denoise added in batch 569 is
// on by default: the quarter-resolution target and the dither are what make the
// noise, and until that batch the note above ended "this pack has no temporal
// filter left to do it" - which was true, and which meant the dither was the
// last word on what a fog texel held. It is not any more; see the note on
// VOLUMETRIC_FOG_DENOISE below for what does it now.

// Whether the fog is denoised over time.
//
// The march through the medium is a MONTE CARLO estimator: one ray per texel,
// with the step boundaries offset by a per-frame dither, so a single frame of it
// is a single noisy sample of what the medium actually sends towards the eye.
// What that looks like on screen is the step boundaries and the patch noise of
// the medium, moving as the dither moves - and the quarter-resolution target
// smooths some of it, but smoothing is not averaging, and the noise that is left
// is the noise a player sees.
//
// This option turns on the stage that averages it: the previous frame's result is
// reprojected onto this one with the camera's own movement, checked against the
// frame being drawn, and mixed in. Two things decide how much of it is kept - a
// history that has moved is kept less, and a history whose brightness does not
// match what is here now is dropped outright - and the noise comes down by about
// three times with neither of them firing.
//
// That factor is MEASURED and not guessed. Batch 569 modelled the arithmetic
// on this machine - the estimator, the mix and the check, over hundreds of frames
// - because there is no way to read a number like this off a screen here; see
// BATCH_LOG.md b569. A plain ten-frame average with neither check divides the
// noise by four and a half, so about a third of what is available is what the
// two checks cost together, and they are what keeps the medium from smearing
// instead.
//
// Off is not "the same picture with more noise": it is the picture this pack
// drew before the stage existed. With the option off the whole stage is not
// compiled, so the buffer holds what the march wrote and nothing else - one
// guard at the very end excepted, which the off path needs as much as the on
// path does and which no finite value can trip. See /program/post/volumetric_fog.fsh.
#define VOLUMETRIC_FOG_DENOISE

// How much of the average each new frame keeps.
//
// 0.9 is the shipped value: a texel that has not moved carries a weighted
// average of about the last ten frames. Raising it lengthens the history and
// smooths further, and the cost is the obvious one - a longer history is slower
// to forget, so anything the stage's checks do not catch stays on screen for
// longer. Lowering it shortens the average and gives the noise back.
//
// The top of the range is 0.95 and not 1.0, and that is a bound rather than a
// taste: at 1.0 the history is never replaced by anything the current frame
// says, so a texel that has been covered by a hill and uncovered again would
// still be showing the fog it had before, and the stage stops being a filter and
// becomes a lag of unbounded length. 0.95 is about twenty frames - still a long
// average, and still something a moving camera can shed.
//
// It is the weight for a texel that did NOT move. A moving one keeps less
// than this - see the note in /program/post/volumetric_fog.fsh, where the
// exp(-|v|^2) that decides how much less lives.
#define VOLUMETRIC_FOG_DENOISE_STRENGTH 0.9 // [0.0 0.5 0.65 0.75 0.85 0.9 0.95]

// The Nether's smoke columns.
//
// Requested in batch 344, after the user's verdict on batch 342's attempt at the
// same thing: that batch put a distance haze in environment/fog.glsl, and what
// they wanted was Bliss Shader's Nether plumes - a field of vertical columns of
// smoke, not a uniform reddening of everything with distance. The technique here
// is that shader's, ported onto this file's own noise and clock.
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
// What this pass cannot do is darken. It writes the light the medium scatters
// towards the eye, and that buffer is added to the frame - there is no
// transmittance term and no channel to carry one. So these columns are smoke
// that GLOWS rather than smoke that blots light out, which is the half of
// Bliss's effect that fits. The other half - a column darkening what is behind
// it - would need this pass to write a multiplier as well, and that is a change
// to the buffer and to the pass that reads it rather than something to add here.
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

// How much of it there is.
//
// The shipped default is 2.0 as of batch 534, tuned in game by the author
// along with the rest of this page. The history is worth keeping, because each
// value answered a report: 1.0 is what this first shipped at, 1.5 was the v0.7
// release value, 3.0 came in with batch 529, and 2.0 is what batch 534 settles
// on - paired, now, with the emission NETHER_PLUME_OPTICAL carries. That 1.5 was
// the v0.7 release's value, and the v0.7 retune is what CHANGELOG.md lists under
// that version rather than these.
//
// What it multiplies is both halves of what smoke does, and both of them are
// in the pass: the emission (the line that builds `emission` in
// program/post/volumetric_fog.fsh) and the absorbance charged per block (the
// `absorbance *=` line under it). Not the field itself: NetherPlumeDensity
// below never reads this option, so what moves is the light the field carries
// and the optical depth of a sight line through it, not where a column is or how
// wide it is.
//
// And that is why no value of it moves DEBUG_PLUME_DENSITY, the view batch 527
// was diagnosed with: that view calls NetherPlumeDensity and nothing else, and
// that function never reads this option, so this dial cannot put one more pixel
// of density on it. The dials that DO move it are the ones inside that function:
// NETHER_PLUME_CLEAR, which multiplies the whole field at its source and is drawn
// into the view along with it, and NETHER_PLUME_HEIGHT_SCALE, whose default batch
// 534 took from 25 to 20 - at the roof fade's own start, thirty-eight blocks
// above the base, the rise falloff is 15.0% where the old 25 gave 21.9%, so that
// view comes out thinner at the top than it did and no brighter anywhere.
//
// The trade this option carries is the extinction with it, and it is priced
// here rather than discovered in game. A sight line's optical depth is the plume
// along it, times NETHER_PLUME_ABSORPTION, times this, times the distance, times
// NETHER_PLUME_EXTINCTION, and a transmittance is exp() of the negative of that.
// At the pair batch 534 ships - this 2.0, the extinction 0.03 - a column's core
// of 0.5 keeps 30.1% of what is behind it over twenty blocks and 0.31% over the
// whole 96-block march, and the field at its own mean plume of 0.353 keeps 42.9%
// and 1.71%.
//
// Every other figure that has stood in this note is an earlier pair's and is
// kept here as such: 2.7%, 7.9% and five parts in a million are batch 529's, this
// option at 3.0 with the extinction at 0.06; 16.5% and 28% are batch 528's at the
// 1.5 it shipped; and the 1.9%, 53.0%, 1.3%, 88%, 4.2% and 0.2% that collected here
// were several different pairs read as one. The extinction option's note names the
// pair behind each of those it can account for, and the 88% is the one it cannot,
// for a reason worth having in front of you: at the mean plume of 0.353 with this
// option at 3.0 and the extinction at 0.03, the twenty-, fifty- and 96-block rows
// are 28%, 4.2% and 0.2%, so the 88% is not that pair at any distance this note
// uses either.
//
// What it does not do is change the light a given amount of smoke puts out:
// that is NETHER_PLUME_OPTICAL, and the two are separate dials on purpose - this
// one thickens the medium and brightens it together, that one brightens it alone.
#define NETHER_PLUME_DENSITY 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0 4.0 6.0]

// How much the plumes fade what is behind them, per block of column that the
// ray crosses.
//
// 0.0 is the null case: the columns still glow, and they take nothing out of
// what is behind them at all, which is exactly how this pass behaved before
// batch 521.
//
// The shipped value is 0.03 as of batch 534, and it has been 0.03, 0.06 and
// 0.03 again: batch 528 raised it because a column that leaves what is behind it
// alone has no edge to read against the lava, and the report was that the plumes
// read as a wash of haze with no outline to them; batch 534 brings it back down,
// where the author's tuning pairs it with a density of 2.0 - and the product of
// those two numbers is what every figure in this note is made of.
//
// What it does, exactly: a sight line's optical depth is the plume along it,
// times NETHER_PLUME_ABSORPTION, times NETHER_PLUME_DENSITY, times the distance,
// times this, and the transmittance is exp() of the negative of that. At the pair
// batch 534 ships - density 2.0, this 0.03, a product of 0.06 - a column's core
// of plume about 0.5 keeps 30.1% of the light behind it through twenty blocks and
// 5.0% through fifty, and 0.31% over the whole 96-block march; the field at its
// own mean plume of 0.353 keeps 42.9% and 1.71%. Batch 529's pair - density
// 3.0 with this at 0.06, a product of 0.18 - is three times that, and a
// transmittance is exp() of a negative depth, so every figure above is that
// pair's own raised to the power one third: the core's twenty blocks were 2.7%
// and its whole march was nothing measurable, and the mean's twenty blocks were
// 7.9% and its whole march five parts in a million.
//
// The rest of the figures this note has carried belong to the pairs that
// produced them, and keeping them apart is the point - reading them as one is
// what this note keeps getting wrong. Batch 528 measured 41% and 17% for a core's
// twenty blocks at density 1.5 with this at 0.03 and then 0.06, and 74% and 55%
// for the mean plume of 0.168 it had then, with 23% and 5.5% for the whole
// 96-block march at that same mean. Its 0.10 row - 5.0%, 36% and 0.8% - was the
// top of the range that batch was given, and it is the reason 0.10 is not the
// shipped value: a vista that transmits eight parts in a thousand is a wall
// rather than a place. The 1.9% it records for the whole march is the mean the
// contrast raise had just taken the field to, about 0.22, with this at 0.06 and
// the density at 1.5 - not the mean of 0.353 batch 529 measured afterwards. And
// the 28%, 4.2%, 53.0% and 0.2% that stood beside it in this note are pairs that
// never shipped at all: at the mean of 0.353 the twenty-, fifty- and 96-block rows
// are 28%, 4.2% and 0.2% with the density at 3.0 and this back at 0.03 - the
// density batch 529 raised and the extinction batch 528 had already left - and 53.0%
// is that same mean's twenty-block row at the density of 1.5 that this 0.03 was
// paired with before batch 528 raised it.
//
// NETHER_PLUME_SHADING below is the other dial on how much of a column's own
// glow survives to the eye at distance; this one is the dial for what is BEHIND
// the column.
#define NETHER_PLUME_EXTINCTION 0.03 // [0.0 0.01 0.02 0.03 0.06 0.08 0.12]

// How much of a column's own glow survives the smoke in front of it, as a power
// on the absorbance the march is holding.
//
// This is what gives a column a near face and a far face. Every term of the
// emission is a function of the local density and of nothing else, so on its own
// it cannot say where a sample sits inside the volume: a sample in the middle of
// a column and one at its near face come out identical, and what the eye is
// given is a soft blob with no form in it. Weighting the glow by the absorbance
// the ray has already paid puts the light on the outside of the column, where
// the smoke between it and the eye is thinnest - near face lit, far face dark -
// and the outline then comes out of the march rather than out of a blur.
//
// It weights the plume's emission only. The ceiling smoke and the haze go in
// at full weight, neither of them having an inside to have a near face - see the
// pass.
//
// The exponent the plume's light actually arrives with is this PLUS ONE,
// because batch 524 already multiplies the whole in-scatter by the absorbance
// once, in the front-to-back order the integral is written in. At the shipped
// 2.0 the combined exponent is 3.0: a column that has already taken half of what
// is behind it dims the glow behind it to an eighth, where one absorbance would
// leave it at a half.
//
// 0.0 is the null case and restores exactly what the pass did before this
// option existed - the two multiplies fall back to batch 524's one. 1.0 is one
// more factor of absorbance, and 3.0 is the far end, where only the skin of a
// column is lit and a thick one is dark inside. It shapes the glow and nothing
// else: it adds no extinction of its own, and it cannot brighten anything, since
// its weight is one at the eye and falls from there.
#define NETHER_PLUME_SHADING 2.0 // [0.0 0.5 1.0 1.5 2.0 3.0]

// How much of a column's light sits in its core rather than being spread evenly
// across its width: the core-to-edge gradient.
//
// What it is for, in the author's words: the plumes should be paler towards a
// column's edge and richer and deeper towards its middle. Until this option the
// emission was a function of the local density and of nothing else, and although
// that does make a core brighter than a gap it gives a column no shape of its own
// across its width: two points at the same density came out at the same colour
// whether one was at the middle of a column and the other at its rim, so a column
// read as a stripe of light with soft sides rather than as a mass with a middle.
//
// Where the shape comes from, and why it costs nothing. The density
// NetherPlumeDensity returns already peaks at a column's core: the pillar field
// is read in the horizontal plane only, lifted and clamped at one and then carved
// by the erosion, so a sample in the middle of a column comes back at the top of
// that range while a sample at the same column's thin outer edge comes back near
// zero. That number is in hand at every step of the march, so the gradient is one
// smoothstep of it and four mixes - no fetch, no extra step, and nothing added to
// the density function or to its signature, which the debug views call.
//
// The core is NETHER_PLUME_CORE_DENSITY, 0.5, and that is not an arbitrary
// number: it is the "column's own half density" every figure in the options above
// is quoted at, and the field's own measurements put a typical surviving pillar
// at a median of 0.51 while the layer as a whole averages 0.353. So coreness
// reaches one at a typical pillar's middle, is about 0.79 at the layer's mean and
// falls to zero in the gaps - which is the gradient that was asked for, with the
// thin parts of the field taken down and the cores left where they are.
//
// 0.0 is the null case, and exact rather than approximate: the four mixes are
// written around the constants the pass already had, so at 0.0 the colour is
// exactly NETHER_PLUME_COLOR, the weight is exactly one, bit for bit, and the
// pass draws what it drew before this option existed. 0.6 is what ships, and it
// is a weight of 0.61 at the thin edge of a column, 0.65 on the bed at the foot
// of the layer - whose ceiling density is 0.10, so it is thin by construction -
// 0.92 at the layer's mean plume, and 1.00 from a column's half density upwards.
// 1.0 is the whole ramp, where the edge keeps NETHER_PLUME_EDGE_GAIN of its light
// and a core is the core colour.
//
// What it cannot do is put more light anywhere: the weight is one at coreness
// one and falls from there, so this only ever takes light away from the thin
// parts of the field, and it cannot raise the brightness of a core above what the
// options above set. That is the same rule NETHER_PLUME_SHADING and
// NETHER_PLUME_CONTRAST keep, and it is why the figures quoted in those options
// need no adjustment for this one: they are quoted at a plume of 0.5, where this
// option's weight is exactly one. What a viewer asking for more brightness wants
// is NETHER_PLUME_OPTICAL.
//
// It is not NETHER_PLUME_SHADING's job and the two do not overlap: shading
// weights the glow by what the ray has already crossed, which puts the light on a
// column's near face, and this weights it by where the sample sits across the
// column, which puts it in the middle. One is depth and the other is width. The
// pass says the same thing where the two are applied, and it is the reason the
// absorbance is deliberately not reused as a second ingredient here.
#define NETHER_PLUME_CORE_GRADIENT 0.6 // [0.0 0.2 0.4 0.6 0.8 1.0]

// How much smoke gathers under the ceiling: the amount of the flat layer, against
// that layer's own emission coefficient, NETHER_CEILING_SMOKE_OPTICAL below.
//
// Its key lost the bare "smoke" and gained "_DENSITY" in batch 534, and the
// reason is the name rather than the behaviour: this is a slider with an amount in
// it, and the old key read like the switch for the layer instead of like the
// quantity the slider sets. The three media on this page are now named the same
// way - a *_DENSITY for how much of it there is beside a *_OPTICAL for how much
// light a unit of it puts out - and this was the one of the three whose amount was
// not called one. The label in the menu moved with the key.
#define NETHER_CEILING_SMOKE_DENSITY 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0]

// How thick the thin haze that fills the Nether's air is, as against the
// columns above it. It is the same everywhere in the dimension - no noise and
// no clock - and its colour is the game's own per-biome fog colour rather than
// anything of this pack's. See NetherHazeDensity below for both.
#define NETHER_HAZE_DENSITY 1.0 // [0.0 0.5 1.0 1.5 2.0 3.0]

// The height the columns stand on, and the height they thin out below, in world
// blocks.
//
// 32 is the Nether's lava sea level and where the smoke should start; 100 is
// under the bedrock roof.
//
// These are Bliss's numbers, 31 and 100, and they are first guesses for this
// pack rather than anything measured. If the smoke starts in the wrong place in
// game, this is the pair to move.
#define NETHER_PLUME_BASE 32.0
#define NETHER_PLUME_TOP 100.0

// How wide a column is, in blocks: the cell size of the field the columns are
// read from, and nothing else reads it.
//
// Its own number as of batch 527, and not the Overworld's VOLUMETRIC_FOG_SCALE
// that it was read at until then. That option is a scale for a fog bank: at its
// 90 blocks a cell, a 200-block vista of the Nether spans 2.2 cells, so the field
// the columns are made of had nothing in it to see at any distance a player
// stands at - one smooth gradient across the whole dimension, with the density
// varying by 1.4 to 1 over that vista and the light by 1.8 to 1. A test of the
// field that opened the batch came out at 0.00 to 0.02 of density along a
// 96-block sight line. The reference pack's own column field is about two orders
// of magnitude finer than 90, which is the other half of why this was never
// going to stand in columns.
//
// 26 is the default, and it is the middle of the list on purpose. It puts 7.7
// cells across a 200-block vista; with the contrast below, the pillar cores that
// come out of it measure a median of 27.6 blocks across with 10 of them in that
// vista and the widest at 49 - the 15-to-35-block columns this is for. Lower is a
// finer, more broken field of thin plumes, 8 being the finest here; higher is
// fewer and broader towers, and at the top of the list the cores merge into
// masses tens of blocks across, which is the flat wash this batch exists to take
// away. The Overworld's patches still move with VOLUMETRIC_FOG_SCALE and are not
// affected by this one.
#define NETHER_PLUME_SCALE 18.0 // [8.0 12.0 18.0 26.0 40.0 64.0]

// How many octaves of fractal noise the columns are built from (batch 823).
//
// ⚠️ THIS IS THE OPTION THAT DECIDES HOW MUCH DETAIL A COLUMN HAS INSIDE IT.
// The field used to be a single-scale value noise, so a column was one smooth
// shape with nothing in it; each octave adds a finer layer on top of the last, so
// the column gets structure at every scale rather than only at its own.
//
// The cost is linear and it is the most expensive thing on this page: the columns
// and the erosion are each an ITERATED domain warp, which is three fBm
// evaluations, so this multiplies by three. Four is the shipped value because
// past that the finer octaves are smaller than a march step and are never seen.
#define NETHER_PLUME_OCTAVES 3 // [2 3 4 5]

// How far the columns' coordinates are displaced before they are sampled
// (batch 823).
//
// ⚠️ THIS IS WHAT MAKES A COLUMN ROLL RATHER THAN STAND. At 0.0 the field is
// plain fBm - smooth, isotropic, and visibly a texture. As it rises the field is
// bent into curves and then those curves into swirls, which is the turbulent look
// a plume of smoke has. Past about 3.0 the structure tears and the columns stop
// reading as columns.
#define NETHER_PLUME_WARP 2.8 // [0.0 0.5 0.9 1.4 2.0 2.8 3.8]

// How far the columns are lifted before they are squared and carved, as a
// multiplier on the noise.
//
// The other half of batch 527, and the arithmetic is the argument. The plume
// is max(columns * columns - (1.0 - erosion), 0.0), with columns a value noise
// between zero and one whose square has a mean of about 0.27, while
// (1.0 - erosion) has a mean of 0.35. Subtracting the larger from the smaller
// takes most of the field below zero: 26.1% of the layer came out with any pillar
// density at all, and the median of what survived was 0.095. Against the haze,
// which is a flat 0.00025 of light per block, a median pillar's own light is
// 0.00010 - so the thin haze was two and a half times the columns at their
// median and nineteen times them averaged over the layer, which is exactly the
// report this batch answers: fog visible, no pillars. Those two light figures
// are batch 527's own and are quoted at batch 527's pair, optical 0.016 and
// density 1.5, with no absorbance weighting on either side - the haze carries
// none by construction and the column's figure here is emitted light, as the
// emission figures in this file are unless they say otherwise. At the pair batch
// 534 ships that same median pillar of 0.095 is several times the haze rather
// than a fraction of it, before the march has weighted either; the core
// gradient's weight takes it down a little and it stays well above. Lifting the
// noise before the square moves the subtraction's bite down the distribution, so
// the erosion still carves and there is more field for it to carve: at the
// shipped 1.4, 64.6% of the layer carries pillar density instead of 26.1%, the
// mean plume goes from 0.034 to 0.168, and the columns' own light comes out
// above the haze instead of below it.
//
// Held at one after the lift, and that is what keeps this a shaping term
// rather than a second brightness option. Both NETHER_PLUME_OPTICAL and
// NETHER_PLUME_EXTINCTION are tuned against a density that tops out at 1.0 - the
// emission curve and the optical depth per block both read that number directly
// - and an unclamped lift puts the cores at 1.96 and drags both of them up with
// it. It is also what the plateau on a column's core is: a dense column seen
// from outside is a solid core with soft edges, not a spike.
//
// Batch 534 moved NETHER_PLUME_DENSITY again - from the 3.0 batch 529 raised
// it to, down to 2.0 - and did not touch this, so the measured figures above are
// still the shape's own, and so is the mean plume below, which no value of the
// density can move: it is batch 528's own measurement of the shape, 0.353 at the
// 1.7 that shipped with it against the 0.260 the same measurement gives at 1.4.
// NetherPlumeDensity never reads the density option, so what that option
// multiplies is the light the field carries - the emission and the optical depth
// in the pass - and not the field: a mean of two times 0.353 is not a state the
// clamp can produce, since the field stops at one. What the clamp guarantees is
// unchanged, and that is the reason the density could be moved either way without
// the contrast having to follow it.
//
// 1.0 is the null case, and it is the value to compare against when asking
// what this term did: the field is then exactly what it was before the option
// existed. 1.2 is a lighter touch - 4.6% of the layer in cores rather than 18.6%
// - and 2.0 and up is a wall of smoke rather than a field of columns.
//
// Raised from 1.4 to 1.7 in batch 528, and a measurement is what sets it,
// because what this term does is widen the cores rather than brighten them: the
// clamp holds a lifted core at one, so no value of this can put a column above
// the density the emission curve and the optical depth are tuned against, and
// what a higher value buys is that more of the layer sits at that ceiling.
// Measured on the noise itself, the fraction pinned at the clamped one goes from
// 20.0% at 1.4 to 36.8% at 1.7, the fraction carrying any pillar density from
// 62.5% to 72.7%, and the mean plume from 0.260 to 0.353 - that mean is the
// figure the paragraph above records as 0.168 at 1.4, so what 1.7 adds is about
// a third more smoke, spread over wider cores.
//
// And 1.7 is where it stops, which is the check batch 528 was asked to make
// before raising this. The ceiling takes 41.6% of the layer at 1.8, 49.9% at 2.0
// and 56.7% at 2.2: past that the columns' own noise is no longer shaping the
// field over most of the area, what is left is the erosion field, and the flat
// maximum the clamp exists to keep at a column's core has become the layer. 1.7
// is the highest value on the slider that still leaves more than a quarter of the
// layer empty - 27.3%, so the gaps between columns are still gaps - and it is the
// value that answers the report without taking the field apart.
#define NETHER_PLUME_CONTRAST 1.7 // [1.0 1.2 1.4 1.7 2.0 2.5]

// How much of the layer carries a column at all (batch 825).
//
// ⚠️ THIS IS NOT A SECOND NAME FOR NETHER_PLUME_CONTRAST, and the difference is
// what each one does to the distribution. Contrast LIFTS the field before the
// square, which widens the cores and pushes more of the layer up towards the
// ceiling - it changes the SHAPE of the distribution. This CUTS the field at a
// density, which decides how much of the layer survives - it changes how much of
// the distribution is there. A player who wants fewer, more separate columns
// wants this; one who wants fatter columns wants contrast.
//
// The cut is a smoothstep rather than a step, so that a column's edge is a fade
// rather than a contour line: a hard threshold on a field this soft draws the
// iso-surface of the noise, which reads as a topographic map.
//
// 0.0 is the null case and removes nothing.
#define NETHER_PLUME_COVERAGE 0.67 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.67 0.75 0.85 0.95 1.0]

// How saturated a column's colour is (batch 825).
//
// ⚠️ SATURATION, NOT BRIGHTNESS. The three colours the ramp is built from are all
// authored with a red of exactly 1.00, so the field's hue lives entirely in how
// far green and blue sit below it - pulling both towards the red desaturates the
// column without dimming it. A pale column and a white-hot one are the same
// brightness, and that is the distinction this option is for.
//
// It is applied to the colour and not to the emission, so it cannot be used as a
// second brightness dial: the red channel carries the luminance and the red
// channel is not touched.
//
// 1.0 is the null case and gives back the authored colours exactly.
#define NETHER_PLUME_TONE 1.0 // [0.0 0.2 0.4 0.6 0.8 1.0]

// How far a column thins out as it rises, in blocks: its density falls to about
// a third of the base value over this height. It is exp() of the height above
// NETHER_PLUME_BASE divided by this, so one of these leaves exp(-1) = 36.8% of
// the density, which is the "about a third" - and half of one leaves 60.7%.
//
// Without it the columns are as thick between the lava and the roof fade as
// they are at the lava, because the only height term above that was the roof
// fade at seventy. A plume that does not thin as it rises reads as a bar rather
// than as smoke.
//
// The shipped value is 20.0 as of batch 534, down from the 25.0 that shipped
// from batch 525, and it moves the whole column above the lava: at 25 the smoke
// ten blocks up kept 67.0% of what it is at the lava and twenty blocks up 44.9%,
// and at 20 those are 60.7% and 36.8%. Where it shows most is the top of the
// layer, at the roof fade's own start thirty-eight blocks above the base - 21.9%
// at 25 against 15.0% at 20 - so the columns now thin out well before they meet
// the fade instead of arriving at it still half thick.
//
// It moves DEBUG_PLUME_DENSITY as well, and that is not true of every option
// on this page: the view calls NetherPlumeDensity, and this term is inside it -
// the density option's own note has the list of which dials reach that view and
// which do not. Every figure above is a figure of that field, before any light is
// put on it.
//
// A slider as of batch 525, and its two ends are the two failure modes. Low is
// a short plume - at 10 the smoke is down to 36.8% after ten blocks, so the
// columns are stubs standing on the bed - and high is a tall one: at 50 they keep
// 46.8% of their density all the way up to where the roof fade begins, which is
// the full-height bar this term was added to take away, so the top of the range
// is where batch 523 stops being visible.
#define NETHER_PLUME_HEIGHT_SCALE 15.0 // [10.0 15.0 20.0 25.0 35.0 50.0]

// The bed the columns stand in: how far up it reaches, in blocks, and how dense
// it is against the columns above it.
//
// The columns need it because the layer's floor fade is a ramp rather than a
// surface: without a bed they simply start part way up that ramp, which reads as
// columns standing in mid-air with the gaps between them empty all the way down
// to the lava. The bed fills those gaps at the bottom, so the columns rise out
// of something instead of starting in nothing.
//
// It is shaped by the erosion the columns are already eroded by, read from
// the same fetch - see NetherPlumeDensity - so the bed churns on the same clock
// as the smoke standing in it, at no cost of its own. And it is inside the same
// gates as the columns: the floor fade, the roof fade, the bubble around the eye
// and the rise fade all multiply it, so it cannot appear where they cannot.
//
// Both are sliders as of batch 525. The scale is how far up the bed reaches, in
// blocks: low is a skin of smoke lying on the lava, high is a bed that climbs far
// enough to meet the bottom of the columns. The amount is how dense the bed is
// against the columns: 0.0 takes the bed away and leaves the columns standing in
// mid-air again, exactly as they did before batch 524, and 1.0 makes the foot of
// the layer as thick as the columns standing in it.
//
// And the amount's default has come down twice: 0.55 to 0.25 in batch 527,
// and 0.25 to 0.10 in batch 528, because the masking it was doing was measured
// both times and both times it was the larger half of the report. The bed is
// this amount times the erosion, which is value noise brought into 0.3 to 1.0 -
// so at 0.55 it sits at a median of 0.36 before the height falloff, against a
// median surviving pillar of 0.095 at the same point; the bed was the thicker of
// the two over 88.9% of the layer, and what a player standing on the lava sea
// saw was the bed's own smooth mottling with the columns buried inside it: fog,
// and no pillars. At 0.25 it is 0.16 at its median against a median surviving
// pillar of 0.43, and it is the thicker of the two over 43% of the layer. At
// 0.10 it is 0.065 at its median, against a median surviving pillar of 0.51 at
// the contrast above - about eight times thinner.
//
// What settles the value is the light rather than the density, and that is
// why 0.10 is enough where 0.25 was not. The emission curve is quadratic this
// far down it, so at the pair batch 534 ships the bed at its 0.10 ceiling emits
// 0.0029 of a white frame per block where a typical pillar at 0.51 emits 0.0522
// - eighteen times as much, and about twenty-eight times once the core
// gradient's weight is on the bed, which at a density of 0.10 keeps 0.65 of its
// light because a thin sheet is exactly what that option fades. Read at the foot
// of the layer, where the height falloff is one and the bed is at its thickest,
// the bed is the thicker of the two over 31.8% of it against 38.1% at 0.25. (The
// 43% above is a figure through the layer; this one is at its foot.) Those 31.8%
// are the gaps between the columns low down, which is the whole job this was
// added for; everywhere else the columns are what is seen, and the bed is felt
// as the smoke they rise out of rather than as a sheet they stand in.
//
// The 0.000109 and 0.00196 this paragraph used to carry are one pair's, and
// both are EMITTED: the bed at its 0.10 ceiling and a typical pillar at 0.51,
// with optical 0.016 and density 1.5. (0.00196 was pinned on 0.032 with 3.0
// here, and that is wrong twice over: the pillar at 0.51 under that pair is
// 0.0078 emitted, and 0.00196 is that 0.0078's quarter - the round-quarter
// basis the optical note below calls out as its own recurring error.) The
// eighteen comes out right for either pair, because the ratio depends on the
// shape of the emission curve alone: every pair gives eighteen before the
// gradient, and the two densities it is made of are the same in all of them.
#define NETHER_PLUME_FLOOR_SCALE 8.0 // [4.0 6.0 8.0 12.0 16.0]
#define NETHER_PLUME_FLOOR_AMOUNT 0.10 // [0.0 0.10 0.25 0.4 0.55 0.75 1.0]

// How fast the plumes churn, and how much a column's own density offsets its churn.
//
// The clock both of these scale is the pack's wind - windTheta - which is the one the
// leaves and the clouds move on. The reference pack drives its erosion from
// frameTimeCounter at a flat rate instead, so what differs here is not how much motion
// there is but where it comes from: this smoke moves on the world's wind, and it does not
// move as a single sheet - see the third term of erosionAt below.
//
// 0.0 on BOTH is the null case: the erosion then lands exactly where it landed before
// batch 520, which is how to tell the new terms apart from everything else on screen.
//
// Both are sliders as of batch 525. Churn is how fast the noise drifts past, and its
// shipped value is 1.5 as of batch 534: 0.0 is the flat pre-520 rate, which does move and
// moves too slowly to see; 1.0 is the rate this shipped at from batch 520 to batch 533,
// about half a slice a second; 1.5 is a third again that coefficient - the coefficient is
// 0.05 plus 0.2 per unit, so 0.35 against 0.25 - which is about 0.77 of a slice a second;
// and 3.0 is nearly twice that again, where the drift is plainly visible. (0.55 of a
// slice a second is a slice in under two seconds, so the "works through a slice in about
// half a minute" an earlier version of this note put beside it was never this arithmetic
// and is gone.)
//
// Churn offset is the per-column offset, and an offset in the erosion's own slice
// coordinate rather than in blocks: at 0.0 every column churns in step, which is the
// reference pack's rigid scroll, and 12.0 is the value that separates them. What 12.0
// comes to is worth having in front of you, because it is the figure that shows what this
// option is: the offset is this times the column's own density, and one slice of that
// coordinate is about twenty blocks of world height - see the 2.4 and the 48 where
// erosionAt is built - so a fully dense column reads the erosion about eighty-four blocks
// higher up its own axis than a gap between columns does. That is what makes neighbouring
// columns roll out of step instead of the whole layer sliding past as one sheet, and the
// top of the range pushes them further apart still.
//
// Its key ended in "_RISE" until batch 534 and its label read "plume rise", and
// both are renamed here: "rise" promised a height this option controls none of.
// Nothing about it lifts a column, and what a reader moving it is moving is the
// spread of the churn between columns. The note the pass keeps on that term says
// the same thing in the same words.
#define NETHER_PLUME_CHURN 0.5 // [0.0 0.5 1.0 1.5 2.0 3.0]
#define NETHER_PLUME_CHURN_OFFSET 12.0 // [0.0 4.0 8.0 12.0 20.0 32.0]

// How far around the eye the smoke is held off, in blocks.
//
// Not a detail. Without it the player stands inside a column and the screen
// is a wall of orange; the effect has to be something seen from outside. Bliss
// clears a bubble for exactly this reason.
//
// And 24 was twice what this needs, which is what batch 529 found. The
// bubble is a linear ramp with two ends and they cost different things: what it
// guarantees at 24 is that nothing is drawn within 24 blocks of the eye, but
// what it also does is scale the whole term - emission and extinction alike -
// by the distance out to 24, and the distance a player actually stands from the
// lava sea is inside that. It was the one suspect batch 527 did not touch, and
// the report it left standing is the report this batch opened with: one thin
// stripe on the horizon and nothing around the player.
//
// 8 is the default because it is the range at which that guarantee is still
// kept and its cost is not. It does not put the eye outside a column - a core
// at the shipped twenty-six-block cell measures about twenty-eight blocks
// across, so the eye can be well inside one - but it does mean the smoke within
// eight blocks is faded rather than removed, and the surface of a core is then
// fifteen blocks away through air that is back at full strength.
//
// And the ramp is the clamp itself rather than a curve: the factor is
// length(samplePos) / this, held between zero and one, so with 8 it is 0% at the
// eye, 50% at four blocks and back to full weight from eight blocks out, where
// 24 gave 33% at eight blocks and did not reach full weight until twenty-four.
// What that means in the hand is that "full strength" now starts eight blocks
// from the eye rather than twenty-four, and everything nearer than that is faded
// in a straight line down to nothing at the eye.
//
// The cost it does not keep is the one the reference pack's own bubble is
// for, and it is why this is a slider rather than a new constant: a player who
// walks into a column has three blocks of it between the eye and the near face,
// and at the pair batch 534 ships those three blocks EMIT 0.152 of a white frame
// between them - six and a half times the 0.023 the batch-533 pair put there.
// The ramp itself is untouched by any of the retuned values, and the figures
// above are still its own: 0%, 50% and full weight at nought, four and eight
// blocks, and 33% at eight blocks under the old 24. What moved is the light the
// ramp is scaling, so a screen turning orange is more true of the new defaults
// than it was of the old, not less. The range is wide on purpose - 16 and 24 are
// the old behaviour, and 4 is close to no bubble at all.
#define NETHER_PLUME_CLEAR 8.0 // [4.0 6.0 8.0 12.0 16.0 24.0]

// What the smoke glows with, and how its brightness falls off.
//
// Nothing lights this medium, because there is nothing here to light it: the
// Nether has no sun, so the shadow-map march below has no light to trace and the
// glow is the smoke's own.
//
// The brightness is the density times an exp() of the density - the
// (1.0 - exp(-NETHER_PLUME_ABSORPTION * density)) * 0.25 * density that
// program/post/volumetric_fog.fsh writes - and that is the shape of the effect
// rather than a detail of it: the curve climbs with the density, so the core of
// a column is the brightest part of it and its edges fall away. What that buys
// is legibility of the churn: what rolls past is a lit mass rather than a moving
// outline.
//
// It said the opposite until batch 527, and the code it described had already
// changed: the comment still claimed the curve "makes the smoke brightest where
// it is THINNEST", which is what exp(-density) did before batch 520 inverted it
// to exp() of the negative density inside the same expression. The inversion is
// written down where the curve is, in program/post/volumetric_fog.fsh, under
// "Inverted in batch 520" - which is the file to read beside this one, since
// that is where the emission is actually built.
//
// Bliss darkens its emission the other way, so that its plumes read as ropes
// with light behind them, and that is what this pack drew until batch 520. Its
// 15.0 is this same curve over a much smaller range, because its density is not
// normalised to one and this one is - which is the invariant the clamp in
// NETHER_PLUME_CONTRAST keeps.
//
// And as of batch 528 the whole of the difference is one line: Bliss's plume
// is a dark core with a bright thin edge and nothing else, while this one is lit
// in the core - which is what batch 520 inverted the curve to get, and what
// makes the churn legible - and lit again on its near face, because the emission
// is weighted by the absorbance in front of it. See NETHER_PLUME_SHADING. Ours
// keeps the bright core and gains the outline back, and it gets the outline out
// of the march rather than by inverting the curve a second time.
//
// Recoloured in batch 525, from vec3(1.00, 0.40, 0.16) to something nearer the
// lava's own orange. The author's report was that the plumes read as "not very
// visible" and suspected the colour was too pale, and part of it was this: the old
// green and blue were high enough that a column came out a pale grey-orange
// against the Nether's own fog, which is not what a hot medium looks like. The red
// is unchanged; the other two are pulled down and towards the lava below.
//
// And it stays a constant while the seven around it become sliders, because
// this pack has no colour option to follow: every colour-bearing option it has -
// END_STAR_TINT, LIGHT_TINT_STRENGTH - is a scalar that
// moves a colour the shader already holds, and colorwheel.properties is the
// loader's OIT configuration rather than a colour picker. Inventing a picker for
// one constant would be a convention of one. See batch 525.
// (RAIN_COLOR_SATURATION was the third of those and is gone in batch 924: the rain drop's colour
// is the sky now, so there is no particle colour left for a scalar to move.)
const vec3 NETHER_PLUME_COLOR = vec3(1.00, 0.32, 0.09);
const float NETHER_PLUME_ABSORPTION = 2.0;

// The two colours the core-to-edge gradient ramps between, the density that
// counts as a core, and the share of its light the thinnest edge of a column
// keeps at full strength.
//
// Constants rather than options, for the reason the note above gives: this pack
// has no colour option to follow, so what is exposed is how far the ramp is
// pulled - NETHER_PLUME_CORE_GRADIENT - and not the colours it is pulled between.
//
// NETHER_PLUME_COLOR is where the ramp is anchored: it is the colour of the
// whole column at gradient 0.0, and of a core at the shipped 0.6 it is still 40%
// of the mix, the other 60% being the core colour. All three colours keep a red
// of exactly 1.00, which is what lets every emission figure in the options above
// be read as the red channel without adjusting it for the ramp.
//
// NETHER_PLUME_CORE_COLOR is the deeper, hotter end: less green and a third of
// the blue, which is the direction batch 525 took the base colour in when the
// plumes read as too pale - towards the lava's own orange rather than away from
// it. NETHER_PLUME_EDGE_COLOR is the pale end, a thin warm orange-grey, which is
// what the outside of a column should look like where there is almost nothing
// between it and the eye.
const vec3 NETHER_PLUME_CORE_COLOR = vec3(1.00, 0.16, 0.03);
const vec3 NETHER_PLUME_EDGE_COLOR = vec3(1.00, 0.58, 0.34);

// 0.5 for the core density is not a number picked for the ramp: it is the half
// density every figure in the options above is quoted at, and the median a
// measured pillar carries, so it is the field's own definition of a core. 0.35
// for the edge's share is where the pale end stops - an edge at a third of a
// core's light is a rim rather than a hole - and the gradient option's note has
// the weight that comes out of it at each of the field's own densities.
const float NETHER_PLUME_CORE_DENSITY = 0.5;
const float NETHER_PLUME_EDGE_GAIN = 0.35;

// How bright the smoke is: the emission's overall multiplier, and nothing else.
//
// Not how much smoke there is - that is NETHER_PLUME_DENSITY above - and not
// how much of what is behind it the smoke takes away either, which is
// NETHER_PLUME_EXTINCTION. This is the one number that scales the light the
// medium adds to the frame, and it leaves the medium's shape and its coverage
// alone.
//
// Doubled in batch 525, from 0.008 to 0.016, which puts it four times the air
// density rather than of the same order as it. The old comparison
// is gone because the two are not doing the same job: the Overworld's fog is lit
// by the sun and so needs only enough medium to catch it, while this one is its
// own light seen against a fog that already glows, and it needs more of it to
// read. The author's report was that the plumes were "not very visible"; this is
// the half of that which is about amount.
//
// A slider as of the same batch, and it has been moved twice since. 0.016 is
// the value that shipped from batch 525 to batch 528; 0.032 is batch 529's, which
// this note recorded at the time as the point past which the Nether stops being a
// place and becomes a lamp; 0.32 is what batch 534 ships, the author's own tuning
// in game, and it is ten times the one before it. The list is built around that
// value rather than ending on it: 0.32 sits sixth of ten, with five steps below
// it and four above, the nearest steps are a quarter of its own size (0.24 and
// 0.40), and the bottom of the list, 0.04, is about what the pair before this one
// put out - so the range is two builds of brightness either side of the tuned
// value, with no dead tail of settings nobody can see.
//
// And the old list ENDED at 0.032, which is worth remembering when reading the
// note that used to stand here: "0.32 is ten times this default, loud without
// being the lamp the old note feared" was written while 0.32 was the top of the
// range and could not be the default at all.
//
// Every figure below is against a reference frame brightness of 1.0 - white as
// the tonemap sees it - and with the emission's colour left out of it. The red
// channel is one in all three of the colours the core ramp uses, so a figure here
// is what that channel receives; NETHER_PLUME_COLOR has been vec3(1.00, 0.32,
// 0.09) since batch 525 and the two colours added beside it keep the same red.
//
// The emission is `(1.0 - exp(-2.0 * p)) * 0.25 * p * OPTICAL * DENSITY` per
// block of plume crossed at a local plume of p, before the core gradient's weight
// goes on it. At the pair batch 534 ships - OPTICAL 0.32, DENSITY 2.0 - that is
// 0.0506 per block at a column's own half density of p = 0.5, against 0.0076 for
// the pair batch 533 shipped (0.032 and 3.0) and 0.0019 for the pair before that
// (0.016 and 1.5), which is the figure batch 528 recorded as 0.00196 at a plume
// of 0.51. Those three are EMITTED light: light leaving the sample, with no
// absorbance weighting on it.
//
// What arrives at the eye is not that, and the difference is the trap this note
// has fallen into twice. A sample's light is weighted by the smoke in front of it
// twice over - pow(absorbance, NETHER_PLUME_SHADING) here and batch 524's own
// absorbance on the scatter, which is one more factor of the same thing - so a
// column's light arrives as the emission times absorbance raised to 3.0, and the
// mean of that over a crossing whose transmittance is T is (1 - T^3)/(3 * -ln T).
// At the shipped pair a half-density crossing has T = 45.8% and keeps 38.6% of
// its light, so the thirteen blocks a sight line crosses a column through (five
// of the 24 quadratic steps, in the ladder's middle) carry 65.7% of a white frame
// EMITTED and 25.4% of it ARRIVING. Every "arriving" figure in this note's
// earlier versions was really emitted light divided by a round quarter, which is
// why the two bases disagreed by a factor of four when a reader took them for
// one: the only figures here that are emitted are the ones that say so.
//
// On the arriving basis, and at the shipped pair: a half-density crossing is
// 25.4% of the reference, the field's own mean plume of 0.353 arrives at 18.2%,
// and a saturated core at 38.1%. The pairs before this one were not in the
// same league - the report batch 529 opened with was that a column that dim is a
// column nobody can see - and the older versions of this note gave their own
// columns of figures for those pairs on a round quarter basis rather than on this
// one, which is the discrepancy this paragraph exists to stop repeating.
//
// The 0.25 inside that expression is where batch 529's fault was, and it is
// left exactly where it is. It came from batch 520, where it was the constant
// that kept the inverted curve's brightest point at what exp(-density) had given
// it - see the note in the pass - and it has been carried ever since as a
// normalisation rather than as a brightness. What it normalises is a quantity
// nothing here reads. It is kept because it is the null case for the sliders that
// were tuned around it: a reader moving this option is moving the same thing at
// 0.32 as they were at 0.032.
//
// And the comparison that decides whether any of that is seen is not against
// white but against the thin haze the columns stand in, because the haze fills
// the whole sight line while a column crosses it in thirteen blocks. The haze
// emits 0.00025 per block at its own density - it has no density multiplier of
// its own, so its light per block is flat, and it carries no absorbance weighting
// either, so that one figure IS emitted light - which puts a half-density
// column's emitted light at 202 times the haze's own radiance per block and its
// arriving light at 78 times it. Over a whole crossing that ratio is the same 78,
// the haze putting 0.00325 across the same thirteen blocks; against the haze over
// the full 96-block march, 0.024 of it, the column's 0.254 is about eleven times
// as much. The "about twice the haze's own radiance to about four times it,
// with 7.6 times at a core" this note used to carry was three different
// quantities in one sentence: the two and the four were arriving figures at the
// 0.016/1.5 and 0.032/3.0 pairs, and the 7.6 was the EMITTED figure of the first
// of those, read as though it belonged to the second.
//
// What the two ends of the list do, so they are known rather than discovered:
// 0.80 is two and a half times the shipped value, which puts the same thirteen
// blocks at 63.5% arriving - one column crossing most of the frame's brightness -
// and 0.04 is an eighth of it, 3.2% arriving, which is a glow that can be seen
// but is not a plume. Neither end is what ships.
#define NETHER_PLUME_OPTICAL 0.32 // [0.04 0.08 0.12 0.16 0.24 0.32 0.40 0.48 0.64 0.80]

// And the same for the smoke under the ceiling. It is a flat layer rather than
// columns, so it is charged separately and has a colour of its own - a dark
// neutral, which is what Bliss gives it and what smoke under a roof looks like.
const vec3 NETHER_CEILING_SMOKE_COLOR = vec3(0.10, 0.075, 0.070);

// A slider as of batch 525, and left at the value it shipped with rather than
// doubled along with the plumes': this layer is a dark neutral that reads as the
// roof over the dimension rather than as the effect itself, and the report was
// about the columns. 0.001 makes the roof all but disappear into the fog, 0.004
// is the shipped value, and 0.010 fills the ceiling with smoke.
#define NETHER_CEILING_SMOKE_OPTICAL 0.004 // [0.001 0.002 0.004 0.006 0.010]

// And the haze's own, the smallest of the three because the haze is the
// thinnest thing here. 0.001 is the reference pack's own number for this
// medium, taken as it stands rather than measured: at the shipped haze density
// it is an optical depth of one over a thousand blocks, which is a tint rather
// than a veil.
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

// How much of the mist's layer there is at a height (batch 897).
//
// ⚠️ THE MIST LIVES ABOVE SEA LEVEL AND ONLY ABOVE IT. The instruction was "generate it at
// y >= 62 only, spreading thirty-two blocks upward". Before this the layer was an e-folding
// above 62 and FLAT BELOW it, so it ran to bedrock and a ravine opened in the ground was full
// of rain mist; b896 put a floor under it at 40, which was a guess at where the ground stops
// and wrong everywhere below sea level. 62 is not a guess - it is the pack's own
// VOLUMETRIC_FOG_BASE and the level every density in this file is measured from.
//
// The two edges are shaped rather than stepped:
//
//   * the bottom rises from zero at 62 to full four blocks above it, so the sea-level plane is
//     a feather rather than a razor: a hard step there would read as a horizontal sheet the
//     moment a view ray crossed it;
//   * the top falls from full to zero across the thirty-two blocks above the base, so the
//     layer ends at y = 94 with no tail to it.
//
// ⚠️ IT IS STILL NOT A CAVE TEST, and the difference is worth stating: the pass cannot ask
// whether the sky reaches a sample point - `caveFade` is built from the eye's sky light, so it
// knows the player is underground and nothing more. A ravine whose floor is above sea level
// still shows mist in it; below sea level it no longer can.
//
// Shared with VolumetricFogDensity rather than written twice, and that is not tidiness: it is
// what makes the rain's hand-over follow the mist's own layer (see the branch there). Two
// copies of a curve are two curves the moment one of them is edited.
float RainMistHeight(vec3 worldPosition) {
	float bottom = smoothstep(RAIN_MIST_BASE, RAIN_MIST_BASE + RAIN_MIST_EDGE, worldPosition.y);
	float top = 1.0 - smoothstep(RAIN_MIST_BASE, RAIN_MIST_TOP, worldPosition.y);

	return bottom * top;
}

// The mist that lies on the ground while it rains. See RAIN_MIST above for what it is for,
// and for why the fog hands its rain density over to it instead of growing thicker.
//
// Kept out of VolumetricFogDensity rather than threaded through it: that function is one
// medium with one height, one noise field and one gate, and a second of each inside it would
// be a branch in every term. This is a separate medium, so it is written beside it and added
// at the end.
float RainMistDensity(vec3 worldPosition, in float rainGate) {
	// The option and the cave are both checked before anything is fetched, and both fold away
	// when they are constants: with the mist switched off this function compiles to a return,
	// so turning it off costs nothing at all AND (see the branch in VolumetricFogDensity) puts
	// the rain fog back the way b891 had it.
	if (RAIN_MIST <= 0.0 || caveFade <= 0.0) {
		return 0.0;
	}

	// Squared, where the fog's rain term is linear: a drizzle should not float a mist, and
	// the square is what keeps the first half of the rain's ramp nearly free of one. It is the
	// MIST's weight and not the rain's as of b896 - see FOG_MIST_WEIGHT above for why the two
	// are separate.
	float strength = FOG_MIST_WEIGHT * FOG_MIST_WEIGHT;

	// Clear weather, and snow. `rainOnlyStrength` is rain alone, so a blizzard leaves this at
	// exactly zero and the fog keeps the density b891 gave it - which is the whole reason the
	// two weights exist rather than one.
	if (strength <= 0.0) {
		return 0.0;
	}

	// 1% of the shipped density is under a fifth of a percent of haze over a hundred blocks, so
	// this is where the fetches get skipped. It is worth being exact about which steps that is:
	// a ray that climbs leaves the thirty-two-block band and saves everything above it, and a
	// horizontal one never leaves it and saves nothing. So this pays for the upper half of the
	// view, not for "most steps".
	float height = RainMistHeight(worldPosition);

	if (height < 0.01) {
		return 0.0;
	}

	// The fog's wind, in WORLD BLOCKS. The fog adds its own offset to a 90-block field, so the
	// same number here would move a 24-block field at a quarter of the speed the fog moves at;
	// adding it to the position before the division is what makes both media travel with the
	// air rather than at two speeds.
	vec3 drift = vec3(1.0, 0.0, 0.6) * windTheta.w * 0.05 * VOLUMETRIC_FOG_SCALE;

	// Height is the y axis of the 2D field rather than its slice axis, which is the fog's own
	// arrangement above. The slice trick decorrelates its two reads by 17 units, and 17 units of
	// that axis (5 blocks to one) is 85 blocks of sky - fine at the fog's 90-block scale, but
	// here it would put an unrelated pattern on every 12-block step along z.
	vec3 at = (worldPosition + drift) / RAIN_MIST_SCALE;

	float coarse = VolumetricFogNoise(at);

	// ⚠️ THE CHURN, and all three parts of it are scaled by the option so that 0.0 really is the
	// comparison it claims to be - the two fields locked together, drifting as one sheet:
	//
	// * a vertical warp whose height follows the coarse field, so a dense wisp samples its own
	//   innards about a block and a half higher than a thin one does (0.5 x 1.2 units x 2.6
	//   blocks);
	// * a slow rise through the field, which is what turns that static warp into motion;
	// * a 29% faster drift for the fine layer, which is the rate the two fields slip past each
	//   other.
	//
	// ⚠️ WHAT THIS IS NOT: it is not "each lobe turns at a rate set by its own density", which is
	// what the Nether's plumes do and what it is tempting to claim here. The plume's erosion is
	// sampled at a height set by the column AND the whole erosion is scrolled up that column by
	// a clock; here the warp is static and the scroll is shared, so the per-lobe difference is a
	// fixed shear that the drift carries. It reads as lobes deforming as they pass, not as
	// separate vortices - and that is the honest description, because the cheaper construction
	// is the one this file can afford at 48 steps.
	float travelled = length(drift.xz);
	float scroll = travelled * 0.10 * RAIN_MIST_CHURN;

	vec3 fineAt = at * 1.9
		+ vec3(0.0, (coarse - 0.5) * 1.2 * RAIN_MIST_CHURN + scroll, 0.0)
		+ drift / RAIN_MIST_SCALE * (0.55 * RAIN_MIST_CHURN)
		+ vec3(41.0, 17.0, 23.0);

	float field = coarse * 0.65 + VolumetricFogNoise(fineAt) * 0.35;

	// ⚠️ A WINDOW, AND NOT A BAND WITH A FLOOR. 892 shipped `0.35 + 0.65 * smoothstep(...)`,
	// which is a veil by construction: the thinnest part of the screen was still a third of the
	// thickest, so there was no AIR between anything and the eye had nothing to read as a
	// shape. This one is exactly zero over most of the volume and goes to the full value over a
	// tenth of the field's range, which is what a wisp is - a separable lump with clear air
	// around it. The measurement behind it is in the note on RAIN_MIST.
	float wisp = smoothstep(RAIN_MIST_WISP_IN, RAIN_MIST_WISP_OUT, field);

	#ifdef RAIN_MIST_DEBUG
		// The whole layer with no noise in it: a solid band that cannot be missed if the pass
		// is drawing this density at all. See the note on the option.
		wisp = 1.0;
	#endif

	// ⚠️ AND THE RAIN MIST ASKS THE STRICTER QUESTION TOO (batches 928/929). It carried `caveFade`
	// alone, so a house with a window had a full mist band inside it. `min` rather than a
	// replacement keeps the cave behaviour exactly: wherever the sky cannot be seen, this is
	// still zero for the old reason.
	return RAIN_MIST * strength * height * wisp * min(caveFade, rainGate);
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
float VolumetricFogDensity(vec3 worldPosition, out float mistDensity, in float rainGate) {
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
	// RAIN_MIST_EXTINCTION.
	mistDensity = 0.0;

	if (isEyeInWaterFog == 1) {
		baseDensity = FOG_DENSITY_UNDERWATER;
	} else if (EndDimension()) {
		baseDensity = FOG_DENSITY_END;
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
		// ⚠️ AND THE RAIN'S SHARE IS WHAT THE MIST BELOW TAKES, not what adds to it
		// (batch 892). The hand-over follows `RainMistHeight`, so the fog is only displaced
		// where the mist actually is: at and below 62 the fog's rain density is zero and the
		// mist is the medium, above the band the fog is what b891 had. Written as a flat
		// `1 - rainOnlyStrength` it deleted the medium at every height, which left a
		// thunderstorm over a mountain with no volumetric fog at all - clearer than a clear
		// sky, and the wrong way round.
		//
		// ⚠️ IT RUNS ON THE MIST'S WEIGHT (b896), so the fog takes its rain density back at the
		// same speed the mist gives it up. On the rain weight the two would cross over a longer
		// fade than either of them is on screen for.
		//
		// ⚠️ IT ALSO SWITCHES ITSELF OFF. `RAIN_MIST > 0.0` is a constant, so with the mist
		// option at 0.0 this line is exactly b891 again rather than an emptied-out fog.
		//
		// Stacked rather than handed over, the two are 0.026 per block at ground level, an
		// e-folding of 38 blocks: see RAIN_MIST for why that is a wall.
		float handover = RAIN_MIST > 0.0
			? FOG_MIST_WEIGHT * RainMistHeight(worldPosition)
			: 0.0;

		// ⚠️ THE RAIN'S PART ASKS A STRICTER QUESTION THAN THE REST OF THE AIR DOES (batch 928).
		//
		// This used to be one expression multiplied by `caveFade`, which opens at a sky light of
		// 4 - and a room with a window reaches 4 to 12 while not being outdoors at all, so the
		// author watched the rain fog fill the house. The clear-weather medium keeps `caveFade`
		// (a dim corridor has fog, and the old curve is right for that); the rain term now asks
		// `rainGate`, which needs sky light 12 to 15 - somewhere the sky is overhead.
		//
		// The arithmetic is unchanged where it was already right: fully open sky gives
		// rainGate = caveFade = 1, so an outdoor scene matches the previous expression
		// exactly, and a cave matches it at zero.
		float rainTerm = RAIN_FOG_DENSITY * (1.0 - handover) * FOG_WEATHER;

		baseDensity = FogTimeDensity() * caveFade
			+ rainTerm * rainGate;

		mistDensity = RainMistDensity(worldPosition, rainGate);
	}

	float layer = exp(-max(worldPosition.y - VOLUMETRIC_FOG_BASE, 0.0)
		/ max(VOLUMETRIC_FOG_HEIGHT, 1.0));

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
	return baseDensity * layer
		* mix(1.0, patches, VOLUMETRIC_FOG_NOISE)
		+ mistDensity;
}

#ifdef NETHER_PLUMES
	// The Nether's smoke columns, as a density at a world position.
	//
	// Bliss Shader's cloudVol(), ported onto this file's own noise and clock.
	// What makes its result stand in columns rather than in clouds is two things,
	// and they are worth separating before changing anything here:
	//
	// * the field that makes the columns is read in the horizontal plane only,
	// so it cannot vary up a column's height. That is what a column is;
	// * the field that erodes them is read in three dimensions, but the
	// vertical axis of it is squashed 48 to one first - so the erosion is
	// slow vertically too, and the holes it carves are holes in a column
	// rather than slices across one.
	//
	// Take the first out and the columns go; take the second out and they become
	// pipes; un-squash the second and they become weather.
	//
	// clearArea is passed in rather than worked out here. It is the bubble
	// around the eye, and it is a parameter because this file does not declare
	// cameraPosition - the pass that includes it does - so reaching for the
	// position here would be a dependency this file has no way to state. Bliss
	// splits it the same way, for what that is worth.
	float NetherPlumeDensity(vec3 worldPosition, float clearArea) {
		// The two ends of the layer, because the Nether has a floor and a roof and
		// the smoke should thin at both.
		//
		// Asked before the noise rather than after. The march puts most of its
		// steps outside the layer - a camera on a hill is above all of it - and a
		// step out there should cost a comparison rather than the four texture
		// fetches the erosion takes. It is the same early out the Overworld path
		// gets from VolumetricFogDensity returning exactly zero.
		float floorFade = smoothstep(
			NETHER_PLUME_BASE - 4.0, NETHER_PLUME_BASE + 10.0, worldPosition.y);
		float roofFade = 1.0 - smoothstep(
			NETHER_PLUME_TOP - 30.0, NETHER_PLUME_TOP, worldPosition.y);
		float layer = floorFade * roofFade * clearArea;

		if (layer <= 0.0) {
			return 0.0;
		}

		// ⚠️ BATCH 824: THE COLUMNS NOW GATHER UNDER THE ROOF RATHER THAN AT THE
		// LAVA, and this is the whole of why their shape was not obvious.
		//
		// What stood here was `exp(-(y - BASE) / HEIGHT_SCALE)`, which is densest
		// at the lava and thins upwards. Measured against Bliss's profile in
		// _chain/_team_bfog/plume_shape_824.py: 15.4% of our density sat in the top half
		// of the layer against 91.2% of theirs. The two put the smoke in opposite
		// halves.
		//
		// That is a SHAPE difference and no amount of turbulence in the horizontal
		// field can supply a vertical profile. A column that is densest at its foot
		// and fades upwards has no head - it is a smudge rising off the lava, and
		// the eye has nothing to read as a plume. A column that gathers under the
		// roof and trails away below has one.
		//
		// ⚠️ The profile is a RIDGE rather than a monotonic fall, and that is the
		// part worth keeping from Bliss without copying its numbers. Theirs falls
		// monotonically from the ceiling, so a column is a wedge hanging off the
		// roof; a real plume is thickest somewhere in its upper third and thins
		// both ways, which is what gives it a head AND a stem.
		//
		// NETHER_PLUME_HEIGHT_SCALE is now the width of that ridge rather than the
		// length of a fall, so the option keeps its meaning: larger is a taller,
		// lazier column.
		float rise = max(worldPosition.y - NETHER_PLUME_BASE, 0.0);
		float ridgeCentre = (NETHER_PLUME_TOP - NETHER_PLUME_BASE) * 0.62;
		float ridge = (rise - ridgeCentre) / NETHER_PLUME_HEIGHT_SCALE;
		float riseFade = exp(-ridge * ridge);

		vec3 squashed = vec3(
			worldPosition.x, worldPosition.y / 48.0, worldPosition.z);

		// The columns lean, and lean more the higher they are, which is what makes
		// them read as something rising rather than as wallpaper.
		float lean = pow(
			max(worldPosition.y - NETHER_PLUME_BASE, 0.0) / 16.0, 2.1);

		// ⚠️ BATCH 823 REPLACED THE TWO `VolumetricFogNoise` CALLS HERE WITH
		// ITERATED DOMAIN-WARPED fBm, and the reason is what the old field could
		// not do rather than how it looked.
		//
		// `VolumetricFogNoise` is a 2D value-noise texture sampled at two slices
		// and blended, which gives a smooth field with ONE scale of structure. A
		// plume is not one scale: it is a broad column with finer turbulence
		// inside it, and the turbulence is what makes it read as rising rather
		// than as a shape standing still. Stacking octaves at fixed coordinates
		// does not give that either - the octaves stay isotropic, so the field
		// gets busier without getting more turbulent.
		//
		// What does give it is warping the coordinate before sampling, and then
		// warping THAT: the first warp bends the field into curves, the second
		// bends the curves into swirls. That is `IteratedWarpedFbm`, and it is the
		// same construction the nebula uses.
		//
		// ⚠️ The columns are still read in the HORIZONTAL PLANE ONLY - the sample
		// has no y in it - because that is what makes this a column field rather
		// than a cloud. The lean is what supplies the vertical variation.
		float columns = IteratedWarpedFbm(
			(worldPosition.xz + lean) / NETHER_PLUME_SCALE,
			NETHER_PLUME_OCTAVES, NETHER_PLUME_WARP);

		// The churn clock, and the third term below is what makes a column ROLL
		// rather than slide: the denser a column is, the further up it the erosion
		// is sampled, so every column churns at its own rate instead of the whole
		// world sharing one sheet of noise going past. That, and not the speed, is
		// what makes the motion read as boiling rather than as a texture being
		// panned. It is NETHER_PLUME_CHURN_OFFSET's own term, and at 0.0 it is not
		// there and every column churns in step.
		//
		// The clock is the pack's wind - the one the leaves and the clouds move on -
		// so the smoke does not run on a clock of its own.
		float churnPhase = windTheta.w * (0.05 + NETHER_PLUME_CHURN * 0.2);

		// ⚠️ BATCH 823: THE EROSION IS fBm TOO, AND IT IS WARPED SEPARATELY.
		//
		// It used to be `VolumetricFogNoise` at a second coordinate, which gave a
		// second one-scale field eating into the first. Two one-scale fields
		// subtracted from each other read as a texture being panned, because
		// neither of them has anything inside it to roll.
		//
		// The erosion is now its own iterated warp at a different scale and a
		// different strength, so the two fields are unrelated rather than being
		// the same noise at two offsets - which is what makes the columns boil
		// instead of sliding.
		//
		// ⚠️ The vertical axis is scaled hard (2.4 against 0.22 horizontally), and
		// that is what makes the erosion read as RISING: a slice of the field is
		// about twenty blocks tall, so the smoke climbs through it rather than
		// being a horizontal sheet that happens to move.
		vec2 erosionAt = vec2(
			squashed.x * 0.22,
			squashed.z * 0.22)
			+ vec2(0.0, squashed.y * 2.4
				+ churnPhase
				+ NETHER_PLUME_CHURN_OFFSET * columns * 0.35);

		float erosion = IteratedWarpedFbm(
			erosionAt, NETHER_PLUME_OCTAVES - 1, NETHER_PLUME_WARP * 0.7)
			* 0.7 + 0.3;

		// The bed at the foot of the layer, from the erosion that is already in
		// hand: see the options above for what it is for. Read as a density of
		// its own rather than as something subtracted from the columns, which is
		// why it takes the erosion as it comes and not (1.0 - erosion).
		//
		// The same value, and that is the point of doing it here: the bed
		// costs no fetch and no second clock, and it churns exactly when the
		// columns standing in it do.
		//
		// erosion is in [0.3, 1.0] - it is value noise brought into that band
		// - so the bed sits between a third and all of the floor amount, and
		// never at nothing, wherever it is.
		//
		// exp() of the height above the base, with the max() that keeps it
		// flat at and below the base: the same guard every other height term in
		// this file has, and without it a cave under the lava would be given a
		// thicker bed than the lava sea it is under.
		float floorFalloff = exp(-max(worldPosition.y - NETHER_PLUME_BASE, 0.0)
			/ NETHER_PLUME_FLOOR_SCALE);
		float floorBed = NETHER_PLUME_FLOOR_AMOUNT * erosion * floorFalloff;

		// Subtracted rather than multiplied, and that is what makes it smoke
		// rather than a sponge. Multiplying would only dim the field everywhere
		// the erosion is low; subtracting takes pieces of it away outright, so
		// that the gaps between columns are gaps and the light comes through them.
		//
		// And the square on the columns before that subtraction is what keeps
		// the field mostly empty. Value noise is mid-range almost everywhere, so
		// subtracting a constant from it would leave a sheet of thin smoke and a
		// few holes; squaring first pushes the low half towards zero and leaves
		// the subtraction something to bite on.
		//
		// What the square has in front of it as of batch 527 is
		// NETHER_PLUME_CONTRAST, and it is on the columns rather than on the
		// squared field because it is the shape of the noise that is wrong and not
		// the amount of smoke: without it the square's mean of 0.27 sits under the
		// erosion's mean of 0.35 and the subtraction takes three quarters of the
		// layer to nothing. The clamp is on the lift and not on the result, so a
		// column's core is a plateau at one and the erosion still carves it.
		float bodied = clamp(columns * NETHER_PLUME_CONTRAST, 0.0, 1.0);

		float plume = max(bodied * bodied - (1.0 - erosion), 0.0);

		// ⚠️ BATCH 825: THE COVERAGE THRESHOLD, and it is a different knob from
		// NETHER_PLUME_CONTRAST rather than a second name for it.
		//
		// Contrast LIFTS the field before the square, which widens the cores and
		// pushes more of the layer up towards the ceiling - it changes the shape of
		// the distribution. This CUTS the field at a density, which decides how
		// much of the layer carries a column at all - it changes how much of the
		// distribution survives. A player who wants fewer, more separate columns
		// wants this; one who wants fatter columns wants contrast.
		//
		// ⚠️ The cut is a smoothstep rather than a step, so that a column's edge is
		// a fade rather than a contour line. A hard threshold on a field this soft
		// draws the iso-surface of the noise, which reads as a topographic map.
		//
		// 0.0 is the null case: the smoothstep is then zero everywhere the field is
		// non-negative, so nothing is removed and the field is what it was before
		// the option existed.
		float coverage = smoothstep(
			NETHER_PLUME_COVERAGE, NETHER_PLUME_COVERAGE + 0.12, plume);
		plume *= coverage;

		// max() rather than a sum, and that is what makes this a bed rather
		// than brighter feet. Added, it would raise the columns' own bases -
		// already the densest part of the layer - and leave the gaps between
		// them as empty as they were. A max fills those gaps instead, and where
		// a column is already denser than the bed the column is what comes out,
		// unchanged. An argument of a max() is never lowered by the other, so no
		// point in the layer is left thinner than it was before the bed.
		return max(plume, floorBed) * layer * riseFade;
	}

	// The smoke that gathers under the ceiling.
	//
	// A flat layer rather than a column field, which is why it shares nothing with
	// the function above but the clock: Bliss's has no noise in it at all, and
	// what gives it its shape is the third power of the height above y=40.
	float NetherCeilingSmokeDensity(vec3 worldPosition) {
		float layer = pow(
			clamp((worldPosition.y - 40.0) / 50.0, 0.0, 1.0), 3.0);

		return layer * NETHER_CEILING_SMOKE_DENSITY;
	}

	// A very thin haze that fills the Nether's air rather than gathering into columns.
	//
	// Its colour is the game's own fog colour, which is a per-biome value, so the
	// crimson forest, the warped forest, the soul sand valley and the basalt deltas each
	// get their own tint without this pack declaring a single new uniform. That is the
	// whole reason it is written this way rather than with a colour of our own.
	//
	// worldPosition is not read, and that is the rest of the same decision: the
	// density is a constant, so there is nothing about the point to ask. It is a
	// parameter so that this is called like the two functions above it.
	float NetherHazeDensity(vec3 worldPosition) {
		return NETHER_HAZE_DENSITY;
	}
#endif // NETHER_PLUMES
