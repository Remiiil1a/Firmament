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

// Guarded against a second inclusion: this file is pulled in by the sky drawing
// itself, by fog, by the water reflections, and by the material reflections
// added under PBR_REFLECTIONS. As the pack stands, every program that wants it
// names it once - lit.fsh (under TRANSLUCENT or APPLY_FOG), composite1.fsh,
// copy_and_fog.fsh, gbuffers_skytextured.fsh, sky.fsh,
// clouds.vsh and lit_voxy.fsh - so the guard is what would make a second
// inclusion harmless rather than something the pack relies on today.
//
// It is not the only include guard in the pack: dimension.glsl, the cloud march
// in /environment/clouds/volumetric.glsl, end_lighting.glsl, motion_blur.glsl,
// sky/bodies.glsl, sky/stars.glsl, sky/end_palette.glsl, lib/reproject.glsl and
// lib/bayer8.glsl all carry one, and bayer8.glsl is the one that is genuinely
// reached twice in a single program - sky.fsh includes it directly and then
// again through this file.
#ifndef SKY_GLSL_INCLUDED
#define SKY_GLSL_INCLUDED

#define MINISHITA 1
#define GRADIENT 2
// Which atmosphere model draws the sky: the physical scattering one in
// sky/minishita.glsl, or the gradient in sky/gradient.glsl. It chooses the
// include below, and is tested again in SkyDither. Both names are defined above.
#define ATMOSPHERE_MODEL MINISHITA // [MINISHITA GRADIENT]

// How bright the rain's overcast sky is, as a fraction of the sky the model would have drawn
// without the rain recolour (batch 946).
//
// ⚠️ THE RAIN RECOLOUR KEEPS THE SKY'S LUMINANCE AND ONLY CHANGES ITS HUE (see
// daySkyOverridePremultiplied in shaders.properties), so before this the rainy sky was exactly as
// bright as the clear one - the brightest thing in a rainy frame, since the sun itself keeps only
// 5-8% of its light in rain. That is what the author saw as a white reflection of the sky: it is
// not a reflection of anything mysterious, it is a sky that never dimmed.
//
// The references answer the same question two different ways. Bliss replaces the rainy sky with
// the sky's own HEMISPHERE AVERAGE (dimensions/deferred.fsh:317), which is a flat colour below the
// sunward radiance - and then AgX on top. Sundial instead multiplies its Mie extinction by up to
// 11 in rain (shaders.properties:261 rainyMieBeta), which makes the sky whiter, and veils
// reflections with a 1600 m fog. This pack follows Bliss: the hue override stays, and a scalar
// takes the brightness down.
//
// ⚠️ 1.0 IS "NO CHANGE" and is the value to use to get batch 945's look back. The default is a
// guess at an overcast day, not a measurement - it is a slider because it is a look.
//
// ⚠️ THE TRANSITION NEEDS NO CODE: the override's alpha IS rainStrength, which the game already
// smooths over several seconds in both directions, so clear -> rain -> clear fades through this
// factor instead of switching. Nothing here decides when it rains.
#define RAIN_SKY_DIM 0.15 // [0.05 0.15 0.25 0.35 0.5 0.7 1.0]

// The day/night style names, declared for every model - see the file's own header for
// why they cannot live in gradient.glsl.
#include "/environment/style_options.glsl"

#if ATMOSPHERE_MODEL == GRADIENT
	#include "sky/gradient.glsl"
#else
	#include "sky/minishita.glsl"
#endif

// The sun and the moon as discs in the sky, for the reflections to use. The
// model above is atmosphere only and has neither of them in it, so this reads
// its sun direction and has to come after it.
#include "sky/bodies.glsl"

// The star field. Included here rather than only where the sky is drawn,
// because a reflection of the sky needs it for the same reason it needs the two
// discs above: it is part of the sky, and what a reflection is handed is this
// model alone, which has no stars in it either.
#include "sky/stars.glsl"

// The nebula, for the same reason and after the stars so that it is drawn behind
// them - see the note on the order in SkyStars.
#include "sky/nebula.glsl"

// The End's own sky, which is not an atmosphere at all.
#include "sky/end.glsl"

// Lightning, and how much of it reaches the eye (batch 894).
//
// ⚠️ THE BOLT LIGHTS THE WHOLE SKY, WHICH IS A DELIBERATE SIMPLIFICATION OF BLISS'S POINT
// LIGHT. Bliss carries the bolt as a position and evaluates a distance falloff per fragment
// (lib/lightning_stuff.glsl), which is right for a cloud deck and wrong for a dome: a flash
// seen through cloud is the sky brightening, not a spot painted on it. What is kept is the
// distance term, folded into the uniform in shaders.properties - the bolt's distance from the
// eye is one number per frame, not one per fragment - so a bolt three hundred blocks away
// lifts the sky less than one overhead.
//
// ⚠️ THE PULSE IS BUILT IN shaders.properties, NOT HERE: `smooth()` is the pack's temporal
// filter, and the file where the weather uniforms are built is where it belongs. This file
// spends the result. LIGHTNING_FLASH is the dial, and it is read there too, so one number
// moves the sky and the ambient together rather than two numbers that drift apart.
//
// NOTE: THE SAME `EXTERNALLY_DEFINED_UNIFORMS` GUARD THE WEATHER WEIGHT HAS, and here it is a
// live path rather than a dead one: the Voxy program includes this file, and it is handed only
// the uniforms voxy.json names. `lightningBoltPosition` is not one of them, so under Voxy the
// flash is a constant zero - which is the safe direction, because a bolt is a thing the terrain
// pass has no way to place.
#define LIGHTNING_FLASH 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0]

#if defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define LIGHTNING_TERM 0.0
#else
	#if !defined(LIGHTNING_FLASH_DECLARED)
		#define LIGHTNING_FLASH_DECLARED
		uniform float lightningFlash;
	#endif
	#define LIGHTNING_TERM lightningFlash
#endif

// What a bolt adds to the sky, in linear RGB. Cool rather than white: that is what Bliss uses,
// and it is what reads as a strike instead of as an exposure pop on a grey overcast.
vec3 LightningSkyFlash() {
	return vec3(0.9, 0.95, 1.0) * LIGHTNING_TERM;
}

// The color of the sky in the given direction, in linear RGB, with the End's giant axis
// handed in by the caller.
//
// This is the single entry point every program uses - the sky itself, fog, and water
// reflections all ask for the sky through it - which is what keeps them agreeing with
// each other, and what means the End's sky only has to be chosen in one place.
//
// The axis is a parameter because it is the one quantity in the End's sky that cannot be
// rebuilt from a direction: it is the mod's sunPosition turned into world space, and the
// exact way to do that needs the full 4x4 inverse with w = 1, which only some callers
// have declared (BATCH_LOG.md b502 and b504). SkyColor below passes the pack's own
// worldSunVector, which is that rotation to within the residual b504 removed.
vec3 SkyColorWithEndAxis(vec3 worldDir, vec3 endAxis) {
	#ifdef END_DEBUG
		// See END_DEBUG in /environment/dimension.glsl. Replaces the sky with
		// what the dimension checks returned, so that they can be read off the
		// screen instead of guessed at.
		return EndDebugColor();
	#elif END_SKY == END_SKY_OFF
		// The flash is added at the two Overworld returns and NOT inside SkyColorModel, because
		// the model is the atmosphere and the flash is a light that lands on it - and because
		// the End's branch must not get one: there is no weather there to strike with.
		return SkyColorModel(worldDir) + LightningSkyFlash();
	#else
		if (EndSkyDimension()) {
			return EndSkyColorWithAxis(worldDir, endAxis);
		}

		return SkyColorModel(worldDir) + LightningSkyFlash();
	#endif
}

vec3 SkyColor(vec3 worldDir) {
	return SkyColorWithEndAxis(worldDir, normalize(worldSunVector));
}

#include "/lib/bayer8.glsl"

// Returns the sky color it was handed, dithered for the given fragment / pixel
// coordinate on the screen. It is not a factor: the color comes back multiplied.
//
// Recorded: credit to MakeUp Ultra Fast for the idea of dithering the sky
// gradient - it really helped fix the otherwise obvious banding.
vec3 SkyDither(vec2 fragCoord, vec3 skyColor) {
	// Intensity of sky dithering. Fixed at the value this option used to default
	// to: the image-wide dither (lib/dither.glsl, COLOR_DITHER) is the adjustable
	// one now, and this stays because it acts on the HDR sky before the tonemap
	// and inside reflections, where the output dither cannot reach. A constant
	// keeps the two from being tuned against each other.
	const float SKY_DITHER = 0.1;

	float ditherFactor = SKY_DITHER;
	
	#if NIGHT_ATMOSPHERE == RETRO && ATMOSPHERE_MODEL == GRADIENT
		// Workaround for near-black sky colors under a filmic tonemap: the
		// tonemap exaggerates the contrast of the black colors, and the adaptive
		// term added below does not dither them enough on its own.
		//
		// The guard tests the night atmosphere and the model, not the tonemap,
		// so once NIGHT_ATMOSPHERE is RETRO this fires under whichever TONEMAP is
		// selected. Today that means the Retro profiles, which are what set the
		// value (shaders.properties, profile.RETRO_MEDIUM and the two that derive
		// from it), and they select a filmic tonemap alongside it - but the guard
		// does not say so.
		//
		// Both names in the guard come from the model included above. Under
		// MINISHITA neither NIGHT_ATMOSPHERE nor RETRO is defined, so the first
		// test reads 0 == 0 and is true, and it is the ATMOSPHERE_MODEL test that
		// makes the whole condition false. Dropping that second test would turn
		// this on with the physical model as well.
		//
		// Recorded: this is not perfect, but it was judged an OK workaround for
		// the only case where this happens, the Retro profile at night, without
		// impacting any other situation.
		float skyColorLuminance = dot(skyColor, vec3(0.2126, 0.7152, 0.0722));
		ditherFactor *=
			1.0 + 3.0 * (1.0 - smoothstep(0.0, 0.5, skyColorLuminance));
	#endif

	// Basically just darkening or brightening the color relative to its
	// existing brightness, to automatically adapt to colors of any brightness.
	//
	// Bayer8 is read here as if it ran 0 to 1. It very nearly does: lib/bayer8.glsl
	// divides its matrix by 1.3, which leaves a range of about 0 to 1.0096, so the
	// dither is skewed bright by at most a hundredth of ditherFactor. (The NB
	// above Bayer8 in that file quotes the undivided range, 0 to 1.3125.)
	float dither = 1.0 + ditherFactor * (Bayer8(fragCoord) * 2.0 - 1.0);
	return skyColor * dither;
}

#endif // SKY_GLSL_INCLUDED
