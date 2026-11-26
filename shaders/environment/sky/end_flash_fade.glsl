// Firmament: how far into the End's light flash we are, as the lighting
// programs need it.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THIS IS A FILE OF ITS OWN rather than part of /environment/sky/end.glsl,
// where the rest of the flash lives. Two programs that are not the sky need this
// number - the shadow map, which a vertex stage builds, and the End's own
// ambient light - and neither has any reason to include the whole End sky (the
// body, the lens, the nebula and the starfield) to get it. This is the part of
// the feature those two share, and nothing else.
//
// WHY THE PACK DRIVES THE SHADOWS ITSELF. Iris has an `endFlashShadows`
// directive that looks like it does this, and it cannot be used: with it on, the
// loader builds the shadow matrix from the flash's yaw and pitch UNCONDITIONALLY,
// on the dimension alone, with no test on the intensity
// (ShadowMatrices.java:44, CelestialUniforms.java:131). So every shadow in the
// End would be cast from the flash whether one was happening or not, from the
// NEXT flash's position, which the game decides about six seconds before it
// starts. That is the author's four reports exactly: shadows that swing when
// nothing is happening, that swing six seconds early, that stay where the last
// flash left them, and that switch instantly because there is no ramp.
//
// WHAT THE AUTHOR ASKED FOR INSTEAD, in their own words: the body's projection
// is gone while the flash is at its brightest, and comes back as the flash
// fades. That is a fade and not a move, which is why this file carries one
// number and no direction - batch 828 mixed the two directions, and the author
// took that back out.
//
// THE CURVE IS A SMOOTHSTEP OF THE INTENSITY rather than the intensity itself,
// and that is what turns the game's own linear ramp into one that starts and
// ends at rest. Without it the fade has a visible corner at both ends, which is
// the "instant switch" the author reported moved from the switch to its corners.
//
// THE INTENSITY PEAKS AT EXACTLY 1.0, which is what lets the fade reach 1.0 and
// the shadow be gone at the peak rather than merely dimmer. The game computes it
// as sin((tick - offset) * PI / duration) over the flash's life
// (EndFlashState.calculateIntensity), so the peak is the sine's own.
#ifndef END_FLASH_FADE_GLSL_INCLUDED
#define END_FLASH_FADE_GLSL_INCLUDED

#include "/environment/dimension.glsl"

// THE OPTION ITSELF, and this is where it lives as of batch 830.
//
// It used to be defined in /environment/sky/end.glsl, which is the file that
// draws the flash. That was wrong for a reason that took a report to find: the
// fade below is read by the shadow map and by the End's ambient light, and
// NEITHER of those programs includes end.glsl - it arrives through sky.glsl,
// which lit.fsh includes only under TRANSLUCENT or APPLY_FOG, and both of those
// come after the shadow map in the translation unit. So the option was invisible
// here, the fade ran whether it was on or off, and the author's report was
// exact: with the option off the End's body shadow was still faded out.
//
// The option is defined HERE because this is the file every reader of the flash
// passes through, and end.glsl includes this file to get it. One definition,
// visible to all three.
//
// The version gate is the whole of the "1.21.9 and below is unchanged"
// requirement: the flash was added in Minecraft 1.21.9 and Iris only exposes its
// uniforms there, so on anything older this is not defined at all and every
// branch that reads it compiles away.
//
// ⚠️ AND IT IS NOT DEFINED IN A PROGRAM WHOSE UNIFORMS COME FROM OUTSIDE THE
// PACK (batch 834). That is Voxy's translucent terrain, which reaches this file
// through /environment/sky.glsl and is handed a fixed set of uniforms by the mod
// that calls it - `endFlashIntensity` and `endFlashPosition` are not in that set.
// The declarations below are skipped there, so every reader of the flash would
// be an undeclared name and the whole program would fail to compile, which is
// what the author's log shows:
//
//   0(11840) : error C1503: undefined variable "endFlashIntensity"
//   0(11846) : error C1503: undefined variable "endFlashPosition"
//
// and Voxy then falls back to its unpatched pipeline, which is the water it
// draws itself. Turning the flash off there is the honest answer: that terrain
// is not this pack's sky, and it has no flash to be lit by.
#if (!defined(MC_VERSION) || MC_VERSION >= 12109) && !defined(EXTERNALLY_DEFINED_UNIFORMS)
	#define END_FLASH

	#if !defined(END_FLASH_DECLARED)
		#define END_FLASH_DECLARED
		uniform float endFlashIntensity;
	#endif
#endif

// How far into the flash we are, 0.0 to 1.0, and 0.0 everywhere but the End.
//
// Zero outside the End rather than left to the caller, because both callers want
// the same answer to that question and one of them - the shadow map - would
// otherwise have to ask it separately.
//
// The function is defined on every version, and only its BODY is gated. Defining
// it inside the gate instead would leave the two callers calling a name that does
// not exist on 1.21.8 and below, which is a compile error on exactly the game
// versions the gate exists to leave alone - and the expander cannot see it,
// because it does not type-check.
//
// AND IT IS GATED ON THE OPTION, which is the other half of the same lesson: a
// version test says whether the feature CAN exist, and the option says whether it
// DOES. Anything that reads the flash has to ask both. Iris turns an option off
// by commenting out its #define, so `!defined(END_FLASH)` is the test every
// reader of it makes.
float EndFlashFade() {
	#if !defined(END_FLASH)
		// Either the game has no flash to be part-way into, or the option is off
		// and the End is exactly what it was before this pack drew one. Both
		// answers are zero, and both are the same answer: there is no flash.
		return 0.0;
	#elif defined(EXTERNALLY_DEFINED_UNIFORMS)
		// A program whose uniforms come from outside the pack cannot be given
		// this one, so it reads zero. That is the answer everywhere but the End
		// anyway; see the note on EXTERNALLY_DEFINED_UNIFORMS in
		// /program/world/lit_voxy.fsh.
		return 0.0;
	#else
		if (!EndDimension()) {
			return 0.0;
		}

		return smoothstep(0.0, 1.0, clamp(endFlashIntensity, 0.0, 1.0));
	#endif
}

#endif // END_FLASH_FADE_GLSL_INCLUDED
