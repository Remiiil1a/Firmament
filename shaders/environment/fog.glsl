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

// The water's own colour and the thickness of its haze, for the underwater branch
// below (batch 717, batch 718). Both come from the attenuation coefficients rather
// than from a fixed blue and a fixed number in shaders.properties, so the file that
// owns those coefficients is part of this one's include graph. It is guarded, so the
// programs which already include it (lit.fsh, lit_voxy.fsh) are unaffected by the
// second path. The water settings file is no longer included here: the haze was its
// only reader in this file, and the haze is now derived from the coefficients.
#include "/environment/water/absorption.glsl"

// ATMOSPHERE_FOG now lives in fog_options.glsl, the one place this pack defines its
// fog options. BORDER_FOG below stays here: the distance haze and the edge band are
// two separate switches (batch 903), and the raw march only needs the first one.
#include "/environment/effects/fog_options.glsl"

// BATCH 1060 (P2c module 1, native translucent takeover). Who owns the air fog
// of a native translucent fragment. One source for the two callers that can act on
// it: the old FogV2 call in program/world/lit.fsh and the reflection Fog call in
// environment/lighting/translucent.glsl. The raw march in
// program/post/volumetric_fog.fsh cannot include this file, so its own compile arm
// and runtime terms repeat the same set and _check_reflection_paths.ps1 7h-10
// pins both spellings together.
//
// Compile guard: the march and the analytic tail exist (VOLUMETRIC_FOG),
// the switch that owns the air is on (ATMOSPHERE_FOG), the default refraction-
// assisted absorption build is in force (both macros must be defined: another
// translation unit including this file without absorption_settings.glsl must not
// read two undefined identifiers as equal zeroes), and the program is not a VOXY
// build and not a Voxy external-uniform translation unit. Voxy includes this
// file for its own fog, so without the exclusions it would inherit a macro it
// cannot use. Since b1063 N2 the Distant Horizons programs (DH_TERRAIN:
// dh_water, and dh_terrain which does not define APPLY_FOG) are inside the
// takeover: dh_water skips its old FogV2 in dry air and its reflection uses
// FogBorderOnly, like the native translucents.
//
// Runtime guard: Overworld or End (not the Nether), dry eye, no blindness. The
// shaders only expand this where fog.glsl's uniforms and sky.glsl's dimension /
// NetherDimension() are already in scope (lit.fsh main and its translucent
// include), never in a declaration or in a Voxy/DH arm. With the guard false
// (wet or lava eye, blindness, Nether, other dimension) the old FogV2 and the old
// Fog stay as they were.
//
// The raw pass owns these same pixels: native dry air whose visible surface is
// opaque, or native translucent foreground over any background. Its unifiedAir
// excludes the same eyes, dimension, blindness, switched-off arms and Voxy.

#if !defined (EXTERNALLY_DEFINED_UNIFORMS)
	uniform vec3 caveFogColor;
	uniform float eyeSkylight;
#if !defined(IS_EYE_IN_WATER_FOG_DECLARED)
#define IS_EYE_IN_WATER_FOG_DECLARED
uniform int isEyeInWaterFog;
#endif

	uniform float underwaterFogIntensity;
	uniform float atmosphereFogCoefficient;
	uniform float blindness;
	uniform float borderFogDistance;

	// How much haze rain adds, from 0 up to the option's value at full rain -
	// uniform.float.rainFogAmount in shaders.properties, which builds it from the
	// mod's rainStrength and the pack's own rain option. It is computed there
	// rather than here because of where it has to work as much as what it is; the
	// reasoning is recorded in BATCH_LOG.md 171. It is listed in voxy.json as
	// well, because the Voxy patch compiles this file with
	// EXTERNALLY_DEFINED_UNIFORMS and declares the pack's custom uniforms itself
	// - see BATCH_LOG.md 178.
	uniform float rainFogAmount;
#endif
#if defined(ATMOSPHERE_FOG)
	#if defined(WATER_ABSORPTION_METHOD) && defined(REFRACTION_ASSISTED) && WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED
		#if !defined(VOXY) && !defined(EXTERNALLY_DEFINED_UNIFORMS)
#define FOG_NATIVE_TRANSLUCENT_TAKEOVER
#define FOG_NATIVE_TRANSLUCENT_DRY_AIR ((dimension == 0 || dimension == 1) && !NetherDimension() && isEyeInWaterFog == 0 && blindness <= 0.0001)
		#endif
	#endif
#endif

// The rain's own "is the sky really overhead" gate (batch 929): 0 indoors, 1 in the open.
//
// GLSL rather than shaders.properties because the properties language has no `smoothstep` - b928
// tried exactly that and silently zeroed every rain medium in the pack, indoors and outdoors alike.
//
// TWO QUESTIONS, NOT ONE, and they are written out at the use site below rather than in a shared
// function: the harness finds a function definition only at column 0 of the assembled program and
// reported the one in volumetric_fog.glsl as "called but never defined" for this program's include
// chain, even though glslang compiles it. Inlining removes that whole class.
//
//   open   - is the surface this pixel looks at under the sky? (room wall 6..12 -> 0, ground 15 -> 1)
//   inside - how much of the viewer is indoors? (1.0 outdoors, 0.30 at worst)
//
// `open` alone also cleared the view out of a window (the eye sat at 12 while the far ground was
// 15), and a house whose windows showed a fogless world is its own kind of wrong; `inside` is the
// attenuation that keeps that view. Outdoors the eye is always 15, so it is exactly one.
//
// The same curve is `RainSkyReach` in volumetric_fog.glsl; keep the two in step.

// Whether to enable fog that hides the render distance border.
#define BORDER_FOG

// ATMOSPHERE_FOG: whether the distance air haze is enabled. Defined once in
// environment/effects/fog_options.glsl (included above) - do not define it here.
//
// It is a SEPARATE switch from `BORDER_FOG` (batch 903). `BORDER_FOG` stays owned by
// this file: it is the band in the last eight blocks before the render distance that
// hides the seam where the loaded world stops. ATMOSPHERE_FOG owns the air haze. The
// two are deliberately independent so a viewer can keep or drop either.
//
// What the switch does now (as of batch 1060, P2c module 1):
//   * Native dry air of the Overworld and the End: ordinary opaque background pixels
//     (not the hand; see program/post/volumetric_fog.fsh and program/post/copy_and_fog.fsh)
//     AND native translucent foreground pixels - gbuffers_water (water, ice, glass,
//     stained glass, portals), gbuffers_entities_translucent and
//     clrwl_gbuffers_translucent. The raw march still stops only at a marked boundary:
//     water and marked entity translucents stop at their own surface. Ice/glass over
//     opaque terrain walk on to that terrain; ice/glass with only sky behind walk on
//     to the depthtex1 sky far end (b1061: a pane against sky is not an air endpoint).
//     A native translucent foreground is unifiedAir through translucentForeground;
//     the march continues into the analytic tail under this switch where the endpoint
//     lies beyond it, and the air is applied once in composite2. The deferred hand-off
//     keeps only the independent
//     border band (FogBorderOnly); the native translucent programs skip their old
//     FogV2 (lit.fsh, guarded by FOG_NATIVE_TRANSLUCENT_TAKEOVER / _DRY_AIR defined
//     below) and the terrain reflection uses FogBorderOnly instead of the old Fog
//     (environment/lighting/translucent.glsl). The old closed-form cubic and rain
//     haze are not added on top there. The End keeps its existing EndPaletteColor
//     lighting; the sky is unmigrated.
//   * Since b1063 N2 DH is inside the takeover as well: dh_water is a native
//     AFTER_DEFERRED/DH_TERRAIN/TRANSLUCENT program, so in dry Overworld/End air
//     it skips the old FogV2 like the native translucents and its reflection uses
//     FogBorderOnly; deferred uses ApplyFogBorderOnlyDistant for DH pixels, and
//     raw marches DH pixels with dhDepthTex0/dhDepthTex1 and dhProjectionInverse.
//   * Every other path still calls the full old FogV2/Fog below: underwater / lava /
//     blindness, Nether and other dimensions, Voxy, sky, the hand and held items,
//     other water absorption modes, and every node when VOLUMETRIC_FOG or this switch is off. The cubic and
//     the closed-form rain haze are inside FogCore, with the cubic gated by
//     #ifdef ATMOSPHERE_FOG. With this switch on, both run there as before.
//   * ATMOSPHERE_FOG off: the analytic tail is not compiled; the raw march runs its old
//     farTaper closing window; the old cubic in FogCore compiles out; the takeover
//     macro below is not defined, so native translucents are back on old FogV2. All
//     pixels (back on FogV2, includeAir=true) keep the border band from BORDER_FOG, the
//     old closed-form rain haze (weather-gated; RAIN_FOG_DENSITY defaults to 0.0) and
//     the marched volume with its old farTaper window - not the old cubic. The border
//     band follows BORDER_FOG alone.
//   * VOLUMETRIC_FOG off: the raw pass and its resolve are disabled by the properties and
//     the takeover macro is not defined; the old full FogV2 (cubic included when
//     ATMOSPHERE_FOG is on) still runs for ordinary and native translucent pixels; Low
//     keeps its old look.
//
//
// The old closed-form rain haze below is weather, not the air switch: it is gated by
// `RAIN_FOG_DENSITY` (0.0 turns it off) and is weather-driven. It now runs only on the
// compatibility paths (FogCore with includeAir true), never on the border-only hand-off.
// The retired noon-strength option's share is the fixed constant 0.5 in FogCore.

// The shared closed-form core. `includeAir` keeps the old atmosphere:
// true is the original FogV2 (cubic distance haze + rain haze); false is the border-only
// hand-off used by deferred for Overworld/End native dry air and by the native translucent
// reflection for the far band, where the march and its analytic tail own the air. Both
// keep the BORDER_FOG band, the sky gradient wrapper, and the blindness / underwater /
// lava branches. FogCore's bodies are unchanged by batch 1060.
vec4 FogCore(
	out float skyFogStrength,
	float fragDistance,
	float borderFragDistance,
	float skyLightStrength,
	bool includeAir
) {
	// ⚠️ THE DISTANCE IS CLAMPED TO THE BORDER (batch 900), and this is what makes the fog on
	// level-of-detail terrain behave like the fog on the border rather than saturating on it.
	//
	// `borderFogDistance` is the vanilla render distance unless a LOD mod says otherwise, and
	// Voxy never says otherwise: its `#if defined(VOXY)` branch in shaders.properties is dead,
	// because nothing in this pack or in Iris defines `VOXY`. So Voxy's terrain, which is drawn
	// out to two or three times the vanilla distance, was fed a `fragDistance` far past the
	// distance the two terms are normalised to: the band `smoothstep(D-8, D, d)` was 1.0 for
	// everything past D, and the cubic term `(0.60 d / D)^3` passed 1.0 at about 2.1 D and was
	// clipped there. The whole LOD region was therefore fully fogged - and neither switch could
	// clear it, because turning one term off left the other at 1.0. That is exactly the report:
	// `BORDER_FOG` off did nothing, and the noon strength to 0 did nothing either.
	//
	// Clamping here means nothing past the border can carry more fog than the border does. It
	// changes no vanilla pixel, because vanilla terrain never goes past `borderFogDistance`.
	float reach = min(fragDistance, borderFogDistance);
	float borderReach = min(borderFragDistance, borderFogDistance);

	// HISTORY (batch 900): the cubic used to be unconditional, so one switch could not clear
	// the edge. ATMOSPHERE_FOG_STRENGTH_NOON was retired; the cubic's noon share is the fixed
	// 0.5 below. The split now: BORDER_FOG owns only the band; ATMOSPHERE_FOG owns the air
	// (the cubic in this core under #ifdef, and the unified tail in the volumetric pass).
	// The border band reaches the deferred pass, the four AFTER_DEFERRED programs and the
	// water reflection; the unified volume+tail is for the raw march's Overworld dry air.
	//
	// Bliss does the same thing in one switch (`composite3.fsh:578`, `#if defined BorderFog`),
	// and it also normalises its band to the LOD render distance when one is in use
	// (`composite3.fsh:421-424`). The clamp above is the part of that we can have without
	// knowing Voxy's render distance, which is a per-player setting this pack cannot read.
	//
	// NOT under the switch: the blindness / underwater / lava branches, which are not
	// distance fog at all. (Rain haze is under `includeAir` only, as above.)
	// ⚠️ THE BAND AND THE HAZE ARE TWO DIFFERENT THINGS (batches 900-902).
	//
	// b900 put BOTH terms under `BORDER_FOG`. That fixed the LOD saturation, but it made the
	// switch mean "no distance fog anywhere" - and with it off the only atmosphere left was the
	// volumetric march's 96 blocks, so the far field ended in a visible edge. The author's
	// report of "a strange cutting-off" is that edge.
	//
	// So the division is the one the option's own name describes:
	//
	//   * `borderFog` is the EDGE - the last eight blocks before `borderFogDistance`, the band
	//     that hides the seam where the loaded world stops. `BORDER_FOG` owns it, on every path
	//     that asks (the deferred pass, where vanilla / Voxy / DH terrain all get their fog, the
	//     four AFTER_DEFERRED programs, and the water reflection);
	//   * `atmosphereFog` is the AIR - the old closed-form cubic that made distance read as
	//     distance. It is no longer always on: it is compiled under `#ifdef ATMOSPHERE_FOG`,
	//     and on the unified Overworld dry air path it is skipped entirely (includeAir false;
	//     the raw march + analytic tail are that path's air, with farTaper = 1).
	//     Compatibility paths with the switch on keep it.
	//
	// NOT under the switch, either: the blindness / underwater / lava branches (not
	// distance fog at all). Rain haze is under `includeAir` only, as above.
	float borderFog;
	float atmosphereFog = 0.0;

	#ifdef BORDER_FOG
		borderFog = smoothstep(
			borderFogDistance - 8,
			borderFogDistance,
			borderReach);
	#else
		borderFog = 0.0;
	#endif

	// `includeAir` is true for the compatibility paths and false for the
	// border-only hand-off. The old closed-form cubic and the old rain haze are the
	// AIR; the independent border band stays for both.
	#ifdef FOG_LEGACY_ATMOSPHERE
		if (includeAir) {
			atmosphereFog = pow(reach, 3.0) * atmosphereFogCoefficient;
		}
	#endif

	// Transition the fog color in caves.
	float caveFogTransition = smoothstep(
		0.0,
		0.25,
		max(skyLightStrength, eyeSkylight));
	skyFogStrength = caveFogTransition;
	vec3 fogColor = (1.0 - caveFogTransition) * caveFogColor;

	// Rain hazes the view out, and this is added here rather than multiplied into
	// the term above it.
	//
	// Multiplying that term was the first attempt and it did nothing visible at
	// any setting, not even at four times: the coefficient behind it is
	// normalised to the render distance, so at fifty blocks the whole term is a
	// small fraction of one. atmosphereFogCoefficient is
	// renderDistanceFogTweak * pow(0.60 / borderFogDistance, 3.0) *
	// 0.5 * fogInCaveAdjustment
	// (shaders.properties; the noon-strength option is retired, so the old
	// cubic's noon share is the fixed constant 0.5 that was its default), and the term is
	// pow(fragDistance, 3.0) times that, so
	// at fifty blocks it is 125000 * pow(0.60 / D, 3.0) * S with D the border fog
	// distance in blocks and S the noon strength - about 0.0033 at D = 160 and
	// S = 0.5, but 0.015 at D = 96. It is not one number, and the figure the
	// argument was made with is the one at the render distance it was made at.
	// The cull just below this block then throws away most of what is left: it
	// zeroes the sum outright at or under 0.01 and only reaches full by 0.015. A
	// far-distance term scaled up is still a far-distance term.
	//
	// What rain does to a view is bend the distance out of sight, and the shape
	// of that is an optical depth growing with distance - exponential. Recorded:
	// this is said to be what Sundial's rain fog is, and why it shows in the
	// middle distance rather than only at the horizon; that is a comparison with
	// another pack and nothing here stands behind it. RAIN_FOG_DISTANCE is the
	// distance at which the haze is 1 - 1/e, about two thirds of the way to its
	// full strength.
	//
	// ⚠️ 55 AND NOT 96 (batch 895). At 96 the haze only reached 63% by the end of the march,
	// so rain left the middle distance clear and the boundary fog did the work at the horizon -
	// the opposite of the paragraph above. At 55 the same weight gives 60% at fifty blocks, 84%
	// at a hundred and 95% at a hundred and sixty: a view that closes in as the rain builds,
	// rather than one with a clear middle and a grey edge. The number is an e-folding, not a
	// cut-off - nothing about the term stops at 55 blocks.
	//
	// Gated by the cave transition, the smoothstepped skylight the pack's own
	// atmosphere coefficient is gated by as well - fogInCaveAdjustment in
	// shaders.properties, which is the smoothstep polynomial applied to a
	// clamped eyeSkylight and multiplies that coefficient: rain does not thicken
	// the air inside a cave, and someone under cover sees the sky darken without
	// the fog following it in.
	const float RAIN_FOG_DISTANCE = 55.0;

	// The reach, not the raw distance: past the border it would ride to its ceiling and hide
	// everything the LOD mods draw, which is the same saturation the clamp above removes from
	// the other two terms.
	// The gate described above, written out: what the pixel looks at decides whether there is any
	// rain medium here at all, and where the viewer stands only ever attenuates it.
	// ⚠️ THE SAME EYE VOTE AS RainSkyReach, AND THE TWO HAVE TO STAY IN STEP (batch 960).
	// The two notes above describe one gate; this is the other copy of it, written from the same
	// `surfaceSky` premise, so it deleted the rain haze over the level-of-detail water too -
	// Voxy's LOD water writes sky light 0 (batch 960's DEBUG_WATERFLAG view). The eye under open
	// sky counts by the same argument and with the same `max`: it can only open this gate, and
	// indoors the eye reads 8 to 14, where the added term is under one per cent.
	float rainOpen = max(
		smoothstep(0.80, 1.00, skyLightStrength),
		smoothstep(0.95, 1.00, eyeSkylight));
	float rainInside = mix(0.30, 1.0, smoothstep(0.67, 0.93, eyeSkylight));

	#ifdef FOG_LEGACY_RAIN
		if (includeAir) {
			atmosphereFog += (1.0 - exp(-reach / RAIN_FOG_DISTANCE))
				* rainFogAmount * rainOpen * rainInside;
		}
	#endif

	// The End is deliberately not given a fog colour of its own here.
	//
	// It has no sky light, so the transition above already treats the whole
	// dimension as a cave and picks the cave colour - which is only half the
	// story. The other half is that the pack switches atmospheric fog off
	// wherever the eye's sky light is low: fogInCaveAdjustment in
	// shaders.properties is a smoothstep of clamp(eyeSkylight / 0.25) and it
	// multiplies atmosphereFogCoefficient, so the atmosphere term is exactly zero
	// wherever the eye's sky light is zero, which in the End is everywhere. What
	// is left there is the thin border band at the render distance. So there was
	// no fog in the End for a colour to be applied to, and the option that used
	// to do it here could only be seen in that band, between two colours that are
	// both very nearly black.
	//
	// Recorded: batch 333 removed it. See BATCH_LOG.md 189.

	if (blindness > 0.0001) {
		// Blindness is essentially just a very strong fog.
		atmosphereFog = max(
			0.85, 
			1.0 - exp(-pow(fragDistance * blindness * 0.5, 2)));
		fogColor = vec3(0.0);
		skyFogStrength = 0.0;
	} else if (isEyeInWaterFog == 1) {
		// Underwater fog is much more dense than atmospheric fog.
		// This is relatively similar to exp2 fog from the OpenGL
		// fixed function pipeline.
		//
		// The coefficient comes from the water's own attenuation coefficients, and is
		// shared with the frame-wide boundary fog in composite2.fsh (batch 718): the two
		// have to fall off at the same rate for the seam between them to stay invisible,
		// and both have to move with WATER_CHARACTER - otherwise changing the water's
		// colour would leave its haze at the old thickness, which is what the author
		// reported.
		//
		// The colour is the water's own attenuation (batch 717), so the haze follows the
		// water colour setting instead of a fixed blue; only its brightness is a uniform.
		atmosphereFog = 1.0 - exp(-pow(fragDistance * UnderwaterHazePerMetre(), 2));
		fogColor = underwaterFogIntensity * WaterFogHue();
		skyFogStrength = 0.0;
	} else if (isEyeInWaterFog == 2) {
		// Lava fog, also uses exponential fog but with a very high minimum
		// fog intensity as you aren't really supposed to be able to see much
		// when in lava (though in survival mode you won't be in the lava for
		// long!)
		atmosphereFog = max(0.85, 1.0 - exp(-pow(fragDistance * 0.5, 2)));
		fogColor = vec3(1.0, 0.05, 0.0);
		skyFogStrength = 0.0;
	}

	// ⚠️ THE TWO TERMS COMPOSE AS TRANSMITTANCES, NOT AS A SUM (batch 895). The border band and
	// the atmosphere are two opacities in series along the same ray, so what reaches the eye is
	// `(1 - border)(1 - atmosphere)` of the scene and the fog factor is one minus that. Adding
	// them instead and clipping with min() is the same thing wherever either term is one and
	// too dark in between - and it is wrong in the one place the two overlap, which is the band
	// of world where the border fog is already climbing and the atmosphere is not yet finished.
	// Each term is clamped before the product because a term above one would make the product
	// negative and send the factor above one, which is a value no fog can have.
	float fogFactor = 1.0
		- (1.0 - clamp(borderFog, 0.0, 1.0)) * (1.0 - clamp(atmosphereFog, 0.0, 1.0));

	// There used to be a cull here that zeroed the fog outright below 0.01 and
	// only reached full by 0.015:
	//
	// if (skyFogStrength > 0.0) {
	// fogFactor *= smoothstep(0.01, 0.015, fogFactor);
	// }
	//
	// It was written as an optimization for close terrain, and the guard was meant
	// to disable it for the three cases that are close fog (blindness, underwater
	// and lava all set skyFogStrength to 0.0 above). What it did not account for is
	// the shape of the haze in *light* rain: rainFogAmount is VOLUMETRIC_FOG_RAIN
	// STRENGTH times the square of rainStrength, so at a third of full rain the
	// whole rain term is under 0.01 out to about fifteen blocks and over it by
	// twenty - which is a ring of clear air around the player with the haze
	// switching on at the edge of it. Reported as a boundary close to the player in
	// rain, and removed in batch 462.
	//
	// What is left is the number itself, which fades in from zero: at the distances
	// where the cull used to bite, the fog factor is a hundredth or so, which is
	// invisible in a mix. Removing it costs nothing that can be seen and is one
	// smoothstep less per pixel.
	//
	// NOTE: THE SHAPE ARGUMENT ABOVE IS HISTORY NOW (2026-11-28). `rainFogAmount` used to be
	// the rain option times the square of `rainStrength`, so light rain really was a
	// hundredth out to fifteen blocks; it is now `min(1, RAIN_FOG_DENSITY * 100) *
	// weatherStrength`, which is 1.0 at full weather and still fades in from zero. The cull
	// stays removed: it was removed for the ring it drew, not for the shape of the number.

	return vec4(fogColor, fogFactor);
}

// The original public FogV2 signature and behaviour. All old callers go
// through here with includeAir true, so the cubic atmosphere, the rain haze and every
// non-distance branch are unchanged on the compatibility paths.
vec4 FogV2(
	out float skyFogStrength,
	float fragDistance,
	float borderFragDistance,
	float skyLightStrength
) {
	return FogCore(
		skyFogStrength,
		fragDistance,
		borderFragDistance,
		skyLightStrength,
		true);
}

// The border-only hand-off. Same signature, same independent BORDER_FOG
// band, sky gradient wrapper, blindness / underwater / lava branches; it skips the
// old cubic atmosphere and the old rain haze because the unified volumetric medium
// and its analytic tail now own the Overworld dry air. Called by program/post/copy_and_fog.fsh
// for that guarded native opaque pixel set and for the deferred DH hand-off
// (ApplyFogBorderOnlyDistant / ApplyFogCore borderOnly=true), and by
// environment/lighting/translucent.glsl for the native and DH translucent reflections.
vec4 FogV2BorderOnly(
	out float skyFogStrength,
	float fragDistance,
	float borderFragDistance,
	float skyLightStrength
) {
	return FogCore(
		skyFogStrength,
		fragDistance,
		borderFragDistance,
		skyLightStrength,
		false);
}

// Kept around while we move over to FogV2
// TODO: Move everything to FogV2 and just have one Fog function
//
// Not dead yet: this is the wrapper FogV2 needs anyway, since FogV2 returns the
// fog colour and the fog factor separately and does not add the sky gradient
// in. Its callers are translucent.glsl, copy_and_fog.fsh and clouds.vsh; lit.fsh
// is the one that asks FogV2 directly.
vec4 Fog(
	vec3 skyGradient,
	float fragDistance,
	float borderFragDistance,
	float skyLightStrength
) {
	float skyFogStrength = 0.0;
	vec4 fogv2 = FogV2(
		skyFogStrength,
		fragDistance,
		borderFragDistance,
		skyLightStrength);
	fogv2.rgb += skyGradient * skyFogStrength;
	return vec4(fogv2.rgb * fogv2.a, 1.0 - fogv2.a);
}

// The border-only wrapper for the old vec4 Fog(skyGradient, ...) form.
// Returns the same shape as Fog, but hands the core false so no old closed-form air
// is added; the sky gradient is still added weighted by skyFogStrength, as it always was.
// b1063 N2: the deferred DH hand-off also reaches this through FogBorderOnly.
vec4 FogBorderOnly(
	vec3 skyGradient,
	float fragDistance,
	float borderFragDistance,
	float skyLightStrength
) {
	float skyFogStrength = 0.0;
	vec4 fogv2 = FogV2BorderOnly(
		skyFogStrength,
		fragDistance,
		borderFragDistance,
		skyLightStrength);
	fogv2.rgb += skyGradient * skyFogStrength;
	return vec4(fogv2.rgb * fogv2.a, 1.0 - fogv2.a);
}
