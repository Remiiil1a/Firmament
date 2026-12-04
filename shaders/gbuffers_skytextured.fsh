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

#version 150 compatibility
#include "/environment/tonemap_settings.glsl"
// The Uchimura and Uncharted 2 tonemaps have a much different white point, so
// for the sun and moon we need a bit of hardcoding per tonemap for now.
#if TONEMAP == TONEMAP_UNCHARTED2
	#define UNLIT_BRIGHTNESS 12.0
#else
	#define UNLIT_BRIGHTNESS 2.0
#endif

// The whole sky, rather than only the End's part of it, because the End's sky
// is asked for through the same SkyColor entry point everything else uses, so
// that the END_DEBUG view reaches here too.
#include "/environment/sky.glsl"

// HORIZON_OCCLUDES_SUN_AND_MOON is declared in /environment/sky/bodies.glsl,
// which this program includes through /environment/sky.glsl and the water
// includes as well, so that the body above and the body in the water are one
// decision. It is on by default; its off state is what the game does on its
// own - the body is there, and then it is gone in one frame.

// This program draws every textured thing in the sky. In the overworld that is
// the sun and the moon, which are just passed through - but the End draws its
// sky as a texture on a box around the player rather than as the generated sky
// the overworld uses, and that box arrives here. Left alone it would be drawn as
// whatever texture it carries, so in the End this draws the sky instead.
//
// One main since batch 670. Until then the END_SKY == END_SKY_OFF state included
// /program/world/unlit.fsh and let that file's main do the pass-through, which
// meant two copies of it (the note further down used to say so). The two say the
// same thing for this program: with the option off EndSkyDimension() is false for
// every fragment, so the branch below is the pass-through, and unlit.fsh's other
// blocks - END_DEBUG_TINT, SUPPRESS_END_FLASH, DROP_TRANSLUCENT_FRAGMENTS - are
// dead here, because this program defines none of those macros. Keeping one main
// is also what lets the sun and the moon fade in one place.
#include "/lib/srgb.glsl"

uniform sampler2D gtexture;

in vec4 tinting;
in vec2 texcoord;

uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform vec2 windowToNdc;
uniform float blindness;

void main() {
	// The direction is worked out from the pixel rather than from the box the
	// pixel came from, so that it agrees with the generated sky drawn by the
	// program next to this one, and so that the sun and moon cannot appear in the
	// End on top of it.
	vec2 ndcPos = gl_FragCoord.xy * vec2(windowToNdc) - 1.0;
	vec4 viewVecH = gbufferProjectionInverse * vec4(ndcPos, 1.0, 1.0);
	vec3 viewVec = normalize(viewVecH.xyz / viewVecH.w);

	// Note: w must be 0.0 in homogenous coordinates, as 1.0 means a point in
	// space rather than a vector.
	vec3 worldDir = (gbufferModelViewInverse * vec4(viewVec, 0.0)).xyz;

	if (!EndSkyDimension()) {
		// The sun and the moon, and anything else textured in the sky.
		//
		// Note: the two bodies' images are the game's here, and are not replaced
		// with the pack's own. That was tried, by sampling the pack's sun image and
		// phase row with this same texcoord instead, and what it drew was a large,
		// half-transparent body: the coordinate this program is handed is not the
		// sprite's own. See BATCH_LOG.md 185. Since batch 964 the pack's images are
		// photographs rather than copies, so replacing them here is a decision about
		// which style the sky shows, not about which pixels are legal.
		vec4 srgb = tinting * texture(gtexture, texcoord);
		vec4 fragmentColor = SrgbToLinear(srgb);
		fragmentColor.rgb *= UNLIT_BRIGHTNESS;

		#if CELESTIAL_STYLE == REAL
			// The same two bodies, drawn from the pack's own pictures instead of the game's.
			//
			// Which body this pixel belongs to is read off the pixel's own direction rather than
			// from renderStage: the two are exactly opposite, so one dot product decides, and
			// this is the test the fade below has trusted since batch 671. It also keeps the
			// End's box out of this branch without a second guard, because the whole block is
			// already inside !EndSkyDimension().
			//
			// (The name is bodyIsSun and not isSun because the fade below declares isSun in the
			// same function, and a preprocessor block is not a scope - two of them is the
			// "declaration conflicts with previous declaration" that BATCH_LOG 324 is about.)
			bool bodyIsSun = dot(worldDir, worldSunVector) > 0.0;

			// The cell the game drew into, mapped onto the crop the pack carries: the sprite
			// holds the body and its margin, not the whole quad.
			vec2 bodySprite = (texcoord - 0.5) * CELESTIAL_SPRITE_ZOOM + 0.5;
			vec4 body = bodyIsSun
				? textureLod(sunTex, bodySprite, 0.0)
				: textureLod(moonPhasesTex,
					vec2((float(worldDay % 8) + bodySprite.x) / 8.0, bodySprite.y), 0.0);

			// body.rgb is LINEAR LIGHT - it must not go through SrgbToLinear a second time, and
			// that is not a detail: a second decode lifts the dark side by about 2.4 and flattens
			// a crescent back into a half disc. The tint is multiplied in linear here, where for
			// the game's own sprite it is multiplied before the decode.
			fragmentColor.rgb = mix(fragmentColor.rgb,
				body.rgb * UNLIT_BRIGHTNESS * tinting.rgb,
				body.a);
		#endif

		#ifdef HORIZON_OCCLUDES_SUN_AND_MOON
			// The game draws the bodies as flat quads on a sphere: they do not fade,
			// they simply stop being drawn once the quad is under the horizon. Two
			// terms make this read as a body setting.
			//
			//  * The body fades as its centre reaches the horizon. worldSunVector is
			//    the direction to the sun, so its y is the sine of the sun's
			//    altitude, and the factor of five spreads the fade over the last ten
			//    degrees or so - about the size of the quad the game draws.
			//  * The part of the quad that is already below the horizon is dropped
			//    per pixel. That is horizonOcclusion, and it is what makes the disc
			//    sink into the horizon instead of dimming where it stands.
			//
			// The moon needs its own curve: the sun does not wash it out, it arrives
			// as the sun leaves, so it comes in at a tenth and brightens as it
			// clears the horizon.
			//
			// None of this touches the pack's own two sprites - those are the images
			// the water reflects, and bodies.glsl fades them on the same reasoning but
			// on its own curve, because a reflection is seen from below the horizon as
			// well as above it.
			bool isSun = dot(worldDir, worldSunVector) > 0.0;
			float fade = clamp(5.0 * worldSunVector.y, 0.0, 1.0);
			if (!isSun) {
				fade = 0.1 * (1.0 - fade);
				fade += 0.9 * clamp(10.0 * -worldSunVector.y, 0.0, 1.0);
			}
			float horizonOcclusion = clamp(20.0 * worldDir.y, 0.0, 1.0);
			fragmentColor.rgb *= fade * horizonOcclusion;
		#endif

	/* DRAWBUFFERS:0 */
		gl_FragData[0] = fragmentColor;
		return;
	}

	// Asked for through SkyColor rather than directly, so that the END_DEBUG view
	// is visible here too - this is the path the End's own sky takes, and a
	// diagnostic that only worked in the overworld would not be much of one.
	vec3 sky = SkyColor(worldDir);

/* DRAWBUFFERS:0 */
	gl_FragData[0] = vec4(sky * max(0.0, 1.0 - 10.0 * blindness), 1.0);
}
