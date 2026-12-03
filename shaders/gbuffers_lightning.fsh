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

// ⚠️ THE BOLT IS DRAWN BY US NOW (batch 948). PLAN_lightning_948.md has the reconnaissance.
//
// WHY THIS FILE EXISTS AT ALL. Iris gives the lightning its own program - ProgramId.Lightning,
// source name `gbuffers_lightning` - in every version this pack targets, and falls back to
// `gbuffers_entities` only when the pack has no such file. This pack never had one, which is why
// the bolt used to arrive in the entity program as an ordinary opaque sprite: its bright pixels
// were decoded as a material, the dry reflection gate opened on them, and composite1 replaced them
// with a reflection of a surface that does not exist. That is the black blob of batch 947. A
// program of its own takes the bolt out of that path completely.
//
// WHAT THE GAME HANDS US. The vertex format is POSITION_COLOR: position and colour, nothing else
// (no UV, no lightmap, no normal). The bolt has no texture at all - Iris's lightning RenderType
// never sets a texture state - so its appearance is entirely the vertex colour of the four
// concentric tubes the game generates. We keep the geometry and replace the look.
//
// ⚠️ NOTHING IS DISCARDED, AND THAT IS DELIBERATE. On Iris 1.21.11 this program also receives
// DRAGON_RAYS and DRAGON_RAYS_DEPTH (IrisPipelines assigns both to ShaderKey.LIGHTNING), so a
// blanket discard here would delete the ender dragon's death beams. Everything drawn through this
// program is an additive energy effect, so everything gets the same treatment and nothing vanishes.
//
// WHY ADDITIVE, AND WHERE. `blend.gbuffers_lightning=ONE ONE` in shaders.properties makes this an
// additive write into colortex0 - the opaque scene - so the bolt adds light instead of replacing
// pixels. Being part of the opaque stage means the translucents blend over it afterwards (water and
// glass darken the bolt correctly), and that it reaches TAA, SMAA and the bloom chain downstream:
// the bloom is rebuilt from colortex0, so the glow blooms with no wiring of its own.
//
// THE LOOK. The vertex alpha is the tube's own mask (about 0.3 in vanilla), so it is used as a
// coverage term and squared to separate a hot core from a cold halo: the core is white-hot, the
// halo blue, and the whole thing is driven by `lightningFlash` - the pack's existing smoothed
// strike pulse (smooth(0.5, 2.0) in shaders.properties) - and by the option below. It is a straight
// column on purpose: the geometry is the game's, and a simple shape reads as lightning better than
// a noise-displaced one.

#define LIGHTNING_BOLT_GLOW 1.0 // [0.0 0.5 1.0 1.5 2.0]

// The strike's own smoothed pulse: lightningPulse * lightningReach * LIGHTNING_FLASH, built in
// shaders.properties. `lightningPulse` is a property variable, not a uniform, which is why this
// file reads the composed one.
uniform float lightningFlash;

in vec4 boltColour;

// The pack writes its programs in `#version 150 compatibility`, where `layout(location = ...)` on a
// fragment output is not available (it arrived with GLSL 4.10), so the attachment is chosen the way
// every other program here chooses it: with DRAWBUFFERS plus gl_FragData.
//
// ⚠️ TWO ATTACHMENTS, NOT ONE, SINCE BATCH 954 - see what is written to the second one at the bottom.
/* RENDERTARGETS: 0,7 */

void main() {
	// The tube's coverage. Vanilla writes 0.3 on the outer tube and more on the inner ones, which is
	// the only shape information that survives into the fragment stage.
	float mask = clamp(boltColour.a, 0.0, 1.0);

	if (mask <= 0.0) {
		// An additive pass has nothing to add here, and discarding also keeps the depth write out.
		discard;
	}

	// Squared, so the inner tubes read as a core and the outer one as a halo.
	float core = mask * mask;

	// The halo is the pack's own lightning blue (the flash in environment/sky.glsl is 0.9/0.95/1.0,
	// a cool white); the core is pushed just past white so it blooms instead of clipping to grey.
	vec3 energy = mix(vec3(0.42, 0.62, 1.00), vec3(1.00, 1.00, 1.06), core);

	// ⚠️ THE BOLT KEEPS A FLOOR OF ITS OWN. `lightningFlash` is zero when the author turns
	// LIGHTNING_FLASH down to 0 or when the strike is beyond its 384-block reach, and a bolt that
	// goes completely black because of a *light* option would be worse than one that is merely
	// dim - the geometry is still there and still means "lightning".
	float strike = 0.4 + 0.6 * clamp(lightningFlash, 0.0, 1.5);

	// HDR on purpose: the core sits far above 1 so the bloom threshold, whatever it is set to,
	// picks the bolt up and the halo is already wide when it does.
	gl_FragData[0] = vec4(energy * (0.35 + 1.65 * core) * mask * strike * 24.0 * LIGHTNING_BOLT_GLOW, 1.0);

	// ⚠️ AND THIS PIXEL MAY NOT BE REFLECTED (batch 954). Additive is the only way to say it here.
	//
	// The environment reflection runs in composite1, after this program, and it reads the MATERIAL
	// buffers - not the depth buffer's opinion. This program writes no material, so a bolt's pixel
	// carries whatever the surface behind it wrote: in rain, a wet floor with a 0.75 share. composite1
	// then does `resolved * (1 - weight) + reflection`, which replaces three quarters of the bolt's own
	// light with a reflection of a floor the bolt is not - the black blob the author reported, and the
	// reason lightning is on the list of surfaces that may not take the environment.
	//
	// The fix cannot be "write a neutral material" the way lit.fsh does, because the blend state for
	// this program is additive for every attachment: a neutral zero adds nothing and changes nothing.
	// Addition is the only direction available, so the value is written to the one channel where
	// growing is the same as refusing - roughness. `PbrReflectionPossible` rejects any pixel whose
	// roughness is not below 1.0, before the trace, so a pixel pushed to 1.0 or past it takes no
	// reflection whatever its normal says.
	//
	// 1.0 and not something larger on purpose: roughness maxes out at 1.0 on the ground this is added
	// to, so +1 always crosses the test, and that argument holds whether colortex7 is floating point
	// (it is RGBA16F today) or eight bits.
	//
	// The ender dragon's death rays are drawn through this same program on 1.21.11 - IrisPipelines
	// assigns DRAGON_RAYS and DRAGON_RAYS_DEPTH to ShaderKey.LIGHTNING - and they are on the same list
	// for the same reason, so they want the same treatment rather than an exception.
	gl_FragData[1] = vec4(0.0, 0.0, 0.0, 1.0);
}
