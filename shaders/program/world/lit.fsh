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

#ifdef MC_GL_ARB_texture_gather
	// This needs to be at the top of the preprocessed shader
	#extension GL_ARB_texture_gather : require
#endif

// The light source mask this program writes for the light bleed pass - see
// DRAWBUFFERS at the bottom of this file, and /program/post/light_bleed.fsh for
// what reads it.
//
// The format name on the right is not a name the shader mod provides to GLSL.
// It is read out of the declaration as text and then replaced, but the line is
// also an ordinary GLSL declaration, so the name has to exist as a constant for
// the shader to compile at all - hence the line above it. Every place in this
// pack that names a format does this; leaving the constant out fails with
// "'R11F_G11F_B10F' : undefined variable" from the driver.
const int R11F_G11F_B10F = 0;
const int colortex6Format = R11F_G11F_B10F;

// The material the environment reflection is computed from, read back by the
// deferred pass. See the material outputs at the bottom of this file.
//
// RGBA16F for the normal, because a reflection is only as accurate as the
// direction it is sampled in and half floats are the cheapest thing that keeps
// that direction smooth. RGBA8 for the reflectance, which is a colour that
// hardly varies across a surface and does not need more.
const int RGBA16F = 0;
const int RGBA8 = 0;
const int colortex7Format = RGBA16F;
const int colortex8Format = RGBA8;

// Water absorption configuration, has wide-reaching impacts across the codebase
// Uniforms: none
#include "/environment/water/absorption_settings.glsl"

// Water absorption, if being done with the refraction-assisted method.
// Uniforms: none
#include "/environment/water/absorption.glsl"

// The vanilla render distance, in blocks: where the terrain the game's own
// renderer draws ends and another renderer's - Distant Horizons, Voxy - begins.
//
// Declared up here, ahead of the includes, for the same reason the matrix below
// is: the water parallax fade is limited by it, and that is pulled in further
// down. It used to sit with the stipple that reads it, near the bottom of the
// file, which put the parallax code above its own declaration.
uniform float far;

// The camera's position in the world, in blocks.
//
// Nothing here turns a view-space position into a world-space one with it: this
// file works in camera-relative space, where the camera is the origin, and the
// geometry was handed to it that way. The one use is the world-position
// diagnostic below, which is a gradient of the world coordinate and so needs to
// know where the origin of camera-relative space sits in the world. See
// cameraRelativePos in main() for the space everything else here is in.
uniform vec3 cameraPosition;

// The forward half of the camera's matrix pair - world to view - which is the
// one the geometry here was drawn with.
//
// Declared up here, ahead of the includes, because a shader has to see a
// declaration before the code that uses it, and because the file that uses it
// below - /environment/lighting/translucent.glsl, at the #if defined(TRANSLUCENT)
// further down - declares it too. The macro tells that file the declaration has
// already been made, because a repeated uniform declaration is an error. (That
// file is the only include of this program that wants this matrix at all, and
// nothing here reads it before that include, so moving this line down to where
// it is used would work as well as leaving it where it is.)
#define GBUFFER_MODEL_VIEW_DECLARED
uniform mat4 gbufferModelView;

// Water waves and caustics scrolling.
//
// Declared behind a guard because more than one file in a program wants this
// and a repeated uniform declaration is an error. See the note in
// /environment/sky/end.glsl.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(FRAME_TIME_COUNTER_DECLARED)
	#define FRAME_TIME_COUNTER_DECLARED
	uniform float frameTimeCounter;
#endif

// The block entity being drawn. The two portal surfaces that are block entities -
// the end portal and the gateway that shares its renderer - have no mc_Entity to
// arrive in, so their block.properties number reaches this file here instead.
// Declared behind the same guard as everything else the pack adds, because Voxy
// compiles these programs against a uniform list of its own and a name it does not
// know is a compile error there. See END_PORTAL_BLOCK_ID in materialIDs.glsl.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
	uniform int blockEntityId;
#endif

// Whether to freeze animations (useful for testing).
//#define FREEZE_ANIMATION_TIMER
#ifdef FREEZE_ANIMATION_TIMER
	float timeSeconds = 500.0;
#else
	float timeSeconds = frameTimeCounter;
#endif

#include "/environment/materialIDs.glsl"

// The End's palette: the star-tint option and the two nebula colours. Included
// UNCONDITIONALLY since b616 - the portal's stars follow END_STAR_TINT, and an
// include that exists only inside a portal switch is exactly how turning one
// off once broke every lit program (b614). The palette has an include guard and
// declares no uniforms, so it is safe here.
#include "/environment/sky/end_palette.glsl"

// The portal effect depends on NOTHING outside this file's normal includes: its
// palette is in /environment/materialIDs.glsl with the rest of the pack's constants,
// and its star field is its own. The batch-612 attempt to borrow the End sky's
// framework ended with the gate needing a file that only some programs include, which
// is how turning the portal effect off once produced C1503 in basic (b615).

// The color of each light source's light. Uniforms: none.
#include "/environment/lighting/light_colors.glsl"

#if !defined(NEVER_REALTIME_SHADOWS) && !defined(NEVER_RECEIVES_SHADOWS)
	#define REAL_TIME_SHADOWS // Enables real-time shadows using shadow mapping.
#endif

#if defined(REAL_TIME_SHADOWS)
	#include "/environment/lighting/shadowmap.glsl"
	in vec3 shadowPos;

	// The same position without the normal offset, for the coloured-shadow buffer
	// (batch 809). See the note where it is written in /program/world/lit.vsh.
	#if defined(COLORED_SHADOWS)
		in vec3 shadowPosUnbiased;
	#endif
#endif

#include "/environment/lighting/diffuse.glsl"

// The world image, samplable, for the LIGHT_VOLUME_DEBUG view at the end of
// main(). The shadow pass writes this image and the propagation pass reads it
// with imageLoad; nothing sampled it until the diagnostic existed, which is why
// its declaration in shaders.properties now carries a sampler name instead of
// `none`.
//
// The guard is two tests on purpose. At NONE no sampler is declared at all, and
// when the option's names are undefined - which happens when COLORED_LIGHTS
// itself is off and light_volume.glsl is therefore not in this translation unit
// - both sides of the comparison are zero. The `defined` test is what keeps the
// declaration out of that build, where it would be a sampler for an image the
// pack never creates.
#if defined(LIGHT_VOLUME_DEBUG) && LIGHT_VOLUME_DEBUG == LIGHT_VOLUME_DEBUG_WORLD
	uniform sampler3D light_volume_world_sampler;
#endif

#if defined(AFTER_DEFERRED)
	#define APPLY_FOG
#endif

#if WATER_ABSORPTION_METHOD != REFRACTION_ASSISTED && !defined(VOXY)
	#define APPLY_FOG
#endif

#if defined(TRANSLUCENT) || defined(APPLY_FOG) || defined(WEATHER)
	// The weather program wants the sky for its colour only (batch 907), so it is the one caller
	// that takes sky.glsl without fog.glsl; the file carries its own include guard and is
	// self-contained, which is what makes asking it for one function legitimate.
	#if defined(TRANSLUCENT) || defined(APPLY_FOG)
		#include "/environment/fog.glsl"
	#endif

	// Sky reflection
	#include "/environment/sky.glsl"
#endif

#if defined(TRANSLUCENT) || defined(EXPLICIT_OPAQUE_DEPTH_TEST) \
	|| (defined(AFTER_DEFERRED) && defined(PBR_ENTITIES) && defined(PBR_SSR))
	// Used for SSR tracing and for depth-testing on DH translucents, and for the
	// trace an entity drawn after the deferred pass takes for itself - see the
	// note beside PBR_ENTITIES further down.
	uniform sampler2D depthtex1;
#endif

// Batch 1043: the half-resolution SSR depth source colortex12 (written by
// deferred3 in the same frame). Declared only for the two readers that may
// trace it: vanilla TRANSLUCENT programs that are neither DH_TERRAIN nor
// EXTERNALLY_DEFINED_UNIFORMS (gbuffers_water and its siblings), and the
// post-deferred translucent entity trace (AFTER_DEFERRED && PBR_ENTITIES &&
// PBR_SSR). Not declared for gbuffers_hand or any other program.
#if (defined(TRANSLUCENT) && !defined(DH_TERRAIN) && !defined(EXTERNALLY_DEFINED_UNIFORMS)) \
	|| (defined(AFTER_DEFERRED) && defined(PBR_ENTITIES) && defined(PBR_SSR))
	uniform sampler2D colortex12;
#endif

uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;

// NOTE: Behind the pack's duplicate guard (batch 845), because
// /environment/clouds/cloud_shadow.glsl declares it too - the cloud shadow needs
// the fourth column to turn the light position into a world direction, and this
// file is on the include chain of every program that reaches it. A repeated
// uniform declaration is an error, so whichever arrives first declares it.
//
// NOTE: The EXTERNALLY_DEFINED_UNIFORMS half is not decoration: the Voxy programs
// are handed this uniform by the mod and list it in voxy.json, so declaring it
// there is a redeclaration. Both halves have to match the other site exactly, or
// _check_uniform_dups.ps1 reports the pair - it accepts two declarations of one
// name only when they carry the same marker.
#if !defined(EXTERNALLY_DEFINED_UNIFORMS) && !defined(GBUFFER_MODEL_VIEW_INVERSE_DECLARED)
	#define GBUFFER_MODEL_VIEW_INVERSE_DECLARED
	uniform mat4 gbufferModelViewInverse;
#endif

// Distant Horizons terrain is rendered with a different projection matrix, and
// we must be aware of it in our transformations.
#ifdef DH_TERRAIN
	uniform mat4 dhProjection;
	uniform mat4 dhProjectionInverse;
	uniform sampler2D dhDepthTex1;

	// Workaround for an apparent Iris bug:
	//
	// gl_ProjectionMatrixInverse is well-defined with Distant Horizons, but
	// dhProjectionInverse (what you are supposed to use) is not correct.
	#define inverseProjectionMatrix gl_ProjectionMatrixInverse
	#define projectionMatrix gl_ProjectionMatrix
	#define opaqueDepth dhDepthTex1
#else
	// Workaround continues:
	//
	// Naturally, since things couldn't be that simple, 
	// gl_ProjectionMatrixInverse seems to have garbage outside of Distant
	// Horizons passes, but gbufferProjectionInverse is identical.
	#define inverseProjectionMatrix gbufferProjectionInverse
	#define projectionMatrix gbufferProjection
	#define opaqueDepth depthtex1

	#ifdef DISTANT_HORIZONS
		uniform mat4 dhProjection;
		uniform mat4 dhProjectionInverse;
		uniform sampler2D dhDepthTex1;

		// TODO: It seems like this is still not correct and leads to
		// discontinuities in things like fog between nearby water
		// reflecting distant terrain and distant terrain reflecting
		// distant terrain, unfortunately I am not sure how to work around
		// this.
		#define inverseProjectionMatrixDistant dhProjectionInverse
		#define projectionMatrixDistant dhProjection
		#define opaqueDepthDistant dhDepthTex1
	#endif
#endif

// Batch 1043: which depth source and read mode the two main translucent SSR
// traces use. Only compiled for TRANSLUCENT programs; lit.fsh without
// TRANSLUCENT does not declare colortex12 here.
//
// Vanilla gbuffers_water (PLAN: TRANSLUCENT with neither DH_TERRAIN nor
// EXTERNALLY_DEFINED_UNIFORMS) reads the half-resolution SSR source colortex12
// written by deferred3 this frame, through texelFetch (RaytraceDepthRead).
// DH_TERRAIN (dh_water) and EXTERNALLY_DEFINED_UNIFORMS (voxy) read their own
// native full-resolution opaqueDepth (dhDepthTex1 / vxDepthTexOpaque): c12 is built
// from depthtex1 and holds no DH/Voxy terrain. The DH water retry and
// RefractTrace are not moved to c12. TRANSLUCENT_REFLECTION_FULL_SIZE is the
// full-res grid the reader floors the UV against before mapping the full
// texel to its c12 owner (vanilla: textureSize(depthtex1, 0), and depthtex1
// is already declared for TRANSLUCENT above); native paths pass ivec2(0)
// because it is unused when the half-res flag is false.
#if defined(TRANSLUCENT)
	#if defined(DH_TERRAIN) || defined(EXTERNALLY_DEFINED_UNIFORMS)
		#define TRANSLUCENT_REFLECTION_DEPTH opaqueDepth
		#define TRANSLUCENT_REFLECTION_FULL_SIZE ivec2(0)
		#define TRANSLUCENT_REFLECTION_HALF_RES false
	#else
		#define TRANSLUCENT_REFLECTION_DEPTH colortex12
		#define TRANSLUCENT_REFLECTION_FULL_SIZE ivec2(textureSize(depthtex1, 0))
		#define TRANSLUCENT_REFLECTION_HALF_RES true
	#endif
#endif

uniform vec2 windowToNdc;

// Note: using #if defined instead of #ifdef to prevent this from being picked
// up as a shader configuration option.
//
// ⚠️ ASK FOR THE CLOUD MAP'S SAMPLER HERE (batch 914). `reflections.glsl` below is what defines
// SkyReflectionColor - the sky with the cloud layer composited into it - and it is shared by the
// hand, the entities drawn after the deferred pass and the deferred PBR path. The sampler has to be
// asked for before the first file that includes the panorama header, whichever that turns out to
// be, or the stub wins and the whole cloud term compiles away: b910 made exactly that mistake one
// translation unit over, and it cost a batch to find.
#define CLOUD_PANORAMA_READ

#if !defined(DEPTHTEX_HAND_PAIR_DECLARED)
	#define DEPTHTEX_HAND_PAIR_DECLARED
	uniform sampler2D depthtex0;
	uniform sampler2D depthtex2;
#endif

#if defined(TRANSLUCENT)
	#include "/environment/lighting/translucent.glsl"
#endif

// The pair of depth buffers the hand test below compares, declared here
// because the translucent include above reads them and a shader has to see a
// declaration before the code that uses it. depthtex0 has the hand and the
// translucents in it; depthtex2 has neither, so the hand is where the first
// is the nearer - the same pair composite1's handInFront compares, and the
// same test environment_reflection.glsl makes at the end of its trace. The
// read itself is in TranslucentLighting, at the end of the water and pane
// traces, so a hit that lands on the hand is treated as no hit and the
// surface keeps its sky reflection.
//
// The declaration itself already stands above the translucent include
// (b1034): the trace there reads the pair, so it has to be declared before
// the include, not after it. The marker keeps it to one declaration per
// program whichever file arrives first, the same reason gbufferModelView
// Inverse carries one.

// The environment reflections for materials, which need the sky model above and
// bring it in themselves if this program did not already ask for it. Only
// compiled when one of the two options is on, since it is one sky evaluation
// per pixel.
//
// Both options rather than the sky one alone: the file's own guard is the same
// pair, and the hand's reflection below is a traced one - it needs these
// whether or not the sky half of the world's reflection is switched on.
#if defined(PBR_SSR)
	#include "/environment/lighting/reflections.glsl"
#endif

// How much of the diffuse response a metal keeps on a held item, from none of
// it to all of it - the number, and why it exists, are where it is used, at the
// end of the material block in main().
//
// Declared here rather than in gbuffers_hand.fsh, which is where a constant
// about the hand belongs, because this file is included by every world program:
// a name the hand's program defines alone would be missing from the expansion
// of all the others, and which of them compile the line that uses it is then a
// question about the preprocessor rather than about the hand. Whoever uses it
// declares it, which is the same rule the includes in this file follow.
#if defined(PBR_HAND_ITEMS)
	#define PBR_HAND_METAL_DIFFUSE 0.5
#endif

// The two buffers a held item's reflection is traced against.
//
// depthtex2 is the depth buffer the hand is not in. depthtex1 - the one the
// world's own reflections march - holds the item itself at the item's own
// pixels, so a ray leaving the item meets the item first and paints it with
// whatever is behind it; that was measured twice on this pack, and it is why a
// held item was left out of the reflection altogether. Mellow Shader, which
// does reflect held items, solves the same problem by hand: its ray gives up
// when the depth under it is nearer than 0.56, and the same number appears in
// its SSAO pass with the comment "Skip hand". Sundial documents depthtex2 in
// its own option list as the depth without the hand, which is the same rule
// kept by the loader instead of by the shader.
//
// colortex4 is the world's colour with no reflections in it, which is what the
// world's reflections sample - except that at this point in the frame the pass
// that writes it has not run yet, so what is there is the last finished frame.
// That is the same one-frame-old picture Mellow's reflection reads (gaux1,
// with gaux1Clear set so that it survives), and it is the only one there is:

// The bundle below also serves an entity drawn after the deferred pass
// (batch 629): gbuffers_entities_translucent.fsh - the program the third-person
// player, its armour, whatever it holds and the dropped items are drawn by -
// defines AFTER_DEFERRED, so it runs after the deferred array and before
// composite1. The material this file writes for it therefore arrives after the
// deferred pass that would have used it - which is why a dropped item had a
// highlight and no reflection while a mob had both. (This note used to say
// "after composite1"; it is not, and b1021 corrected it.)
// The trace this bundle exists for is the answer, and it is the hand's answer for
// the hand's reason: trace here, against the last finished frame. (Batch 1043:
// the translucent entity branch now traces depth through the half-resolution
// colortex12 source written earlier this frame; its hit colour still comes
// from full-res colortex4 and its fades are unchanged - only depth reads moved.)
#if (defined(PBR_HAND_ITEMS) || (defined(AFTER_DEFERRED) && defined(PBR_ENTITIES))) \
	&& defined(PBR_SSR)
	// depthtex2 is declared above, beside the TRANSLUCENT include, under
	// DEPTHTEX_HAND_PAIR_DECLARED: the translucent trace reads it there, and a
	// second declaration of one uniform in one program is an error. This
	// bundle asks for colortex4; colortex12 is declared once above under the
	// guard for TRANSLUCENT vanilla programs and the AFTER_DEFERRED entity trace.
	uniform sampler2D colortex4;

	// The one test a hit has to pass that the trace does not make itself: it
	// has to be beyond the item. See where it is used, at the end of the
	// material block in main().
	//
	// A reflected ray only ever travels away from the surface it left, so a
	// genuine hit is always further from the eye than the fragment that cast
	// it, and anything nearer is the item meeting itself. That test is exact
	// and needs no threshold - which is what the first version of this got
	// wrong. It refused every hit closer than a block instead, and a block is
	// most of what a held item reflects when the player is anywhere near
	// anything: mining, standing against a wall, looking down. The result was a
	// reflection that covered part of the item and not the rest, with the
	// boundary moving as the player walked.

	// The trace's step budget, which is the option the world's screen-space
	// reflections use, and for the same reason: this is one trace per pixel of
	// the item rather than one per pixel of the screen.
	#define RAYMARCH_STEPS PBR_SSR_STEPS

	// Raytrace(...), for the trace itself. Nothing else in this file includes
	// it: the deferred pass and composite1 are different programs.
	#include "/lib/raytrace.glsl"

#endif

// The 8x8 ordered dither, used for the stippling between vanilla and distant
// terrain and - since batch 772 - for the noise the hand and the dropped item
// draw their reflection direction from. Unconditional now: it used to be inside
// the DISTANT_HORIZONS test, which is why the two private reflection paths could
// not reach it and had no VNDF at all.
	#include "/lib/bayer8.glsl"

// sRGB to Linear RGB
// Uniforms: none
#include "/lib/srgb.glsl"

#if !defined(COLORWHEEL)
	// The interpolated vertex color directly from the vertex buffer.
	in vec4 tinting;

	// The lightmap texture coordinates. The x / "s" component is the block
	// light, and the y / "t" component is the sky light. The block light will
	// be negative when this face can be emissive - see the emissive term in
	// main, which tests for exactly that.
	//
	// Their range is a texel-centre range and not 0 to 1: they are the sixteen
	// texel centres of the lightmap texture, (i + 0.5) / 16, so the low value is
	// 0.03125 and the high one 0.96875. That follows arithmetically from the
	// convention lib/encoding/lightmap.glsl inverts - it subtracts half a texel
	// and rescales by 16/15 to get 0 to 1 back - rather than from anything in
	// this file.
	in vec2 lightMap;

	// Must match the guard in lit.vsh, or one stage would have a varying the
	// other does not. The entity programs get here through
	// PBR_MATERIALS_ANY_TEXTURE rather than PBR_ATLAS.
	#if defined(PBR_ATLAS) || defined(PBR_MATERIALS_ANY_TEXTURE)

		// The tangent this geometry actually carries, from lit.vsh, with the
		// handedness in w. Zero for geometry that has none, which
		// PbrAttributeFrame detects and falls back on.
		in vec4 pbrTangent;

		// The sprite this fragment's coordinate belongs to, from lit.vsh: the
		// middle of it in xy and how far it reaches from that middle in zw, in
		// the same atlas space texcoord is in. Zero where the program had no
		// sprite to measure, which the parallax march reads as "no bounds".
		in vec4 pbrSpriteBounds;
	#endif

	// Note: using #if defined instead of #ifdef to prevent this from being
	// picked up as a shader configuration option.
	#if defined(MIX_ENTITY_COLOR)
		// ⚠️ WHICH ENTITY IS BEING DRAWN (batch 952). Iris fills this from entity.properties, which
		// this pack shipped in the same batch; without that file the loader passes -1 and neither
		// the creeper's alpha whitelist nor the A-table range test below ever fires. Declared inside
		// the entity guard so the terrain programs
		// do not carry a uniform they never read.
		uniform int entityId;

		// This is an overlay color used when rendering entities in some cases.
		// It has two functions:
		// 
		// 1. Implement the about-to-explode flash on creepers and primed TnT
		// (white direction of overlay texture)
		// 2. Implement the red hurt flash on damaged entities
		// (red direction of overlay texture)
		// 
		// However, that is abstracted away from us. All we have to care about
		// is that we have an RGB color, and an interpolation factor from 0.0 to
		// 1.0 (0.0 = no overlay visible, 1.0 = only overlay visible).
		// 
		// File reference on how this relates to the Minecraft concept in Iris:
		// 
		// https://github.com/IrisShaders/Iris
		// Commit: f0f6a27453d44a18e1c655880dca0baf2de03c9a
		// /src/main/java/net/coderbot/iris/pipeline/transform/transformer
		// /AttributeTransformer.java#L139-L229
		uniform vec4 entityColor;
	#endif
#endif

// ENTITY IDENTITY (batch 954). The ids this pack names in entity.properties, plus the one constant that
// is not an id: how bright a self-lit experience orb is.
// File scope on purpose: the reflection material block further down asks about the
// first three long before the alpha whitelist at the bottom of main does, and a #define has to be
// visible at its first use rather than at its own line - the mistake _check_macro_order.ps1 exists
// to catch, and the one this move exists to avoid.
//
// ⚠️ The two halves must agree. `_chain/_check_entity_alpha.ps1` fails the chain when a number used
// here has no `entity.<N>=` line in entity.properties, and when two ids collide.
#define CREEPER_ENTITY_ID 3001
#define WITHER_ENTITY_ID 3002
#define EXPERIENCE_ORB_ENTITY_ID 3003

// The A table of RECON_entity_layers_953.md, as a contiguous range (batch 957).
//
// 122 entity types, every one of them "one draw call, no extra layer", and the author's instruction is
// that the whole table is opaque. They are numbered 4001..4122 in entity.properties in the order the
// reconnaissance lists them, so this file only needs the two endpoints and the test is a comparison
// rather than a list. See the note at the whitelist below for why a range and not 122 `||` terms.
#define A_TABLE_FIRST_ID 4001
#define A_TABLE_LAST_ID 4122

// How bright a self-lit experience orb is, as a multiple of its own texture.
//
// ⚠️ A CONSTANT, NOT AN OPTION, and that is deliberate. The loader can draw an orb through
// gbuffers_entities_translucent (ENTITY_TRANSLUCENT) or through gbuffers_spidereyes
// (ENTITY_TRANSLUCENT_EMISSIVE -> ENTITIES_EYES_TRANS -> ProgramId.SpiderEyes). This file is only
// compiled for the first of those; the second is the pack's `unlit` program, which already draws at
// UNLIT_BRIGHTNESS 5.0, so an orb there is bright by construction. A menu entry would therefore be a
// slider that does nothing in the configuration the author actually runs - which is the failure mode
// this project keeps adding gates against. 1.0 is "its own colour with no surface lighting"; raise it
// here to put the orb into the bloom.
#define EXPERIENCE_ORB_GLOW 1.0

// Note: using #if defined instead of #ifdef to prevent this from being picked
// up as a shader configuration option.
#if !defined(NO_GTEXTURE)
	// The base material (block/entity/etc) texture
	uniform sampler2D gtexture;

	// The interpolated texture coordinate, taken through the texture matrix.
	//
	// "Through the texture matrix" is the part that matters to a reader: this is
	// a place in the block atlas and not a place on the sprite, which is what
	// the assignment in lit.vsh makes it, and it is what makes the two weather
	// varyings below necessary. The coordinate from the vertex buffer is not
	// carried on under this name anywhere; the unmatrixed one is
	// weatherSpriteCoord.
	in vec2 texcoord;
#endif

#if defined(WEATHER)
	// Rain particle options. Snow is drawn by the same program and neither applies to it - see
	// the note where the weather coordinate is chosen, below.
	//
	// Declared behind this guard rather than in a shared file, for the reason
	// WAVING_FOLIAGE is declared beside its own: only this program draws
	// weather, so only this program should carry the options, and nothing that
	// Distant Horizons patches has to know about them.
	//
	// AMOUNT tiles the rain texture across each quad, which packs more drops
	// into the same column of rain; SIZE then keeps only the middle of each
	// drop, which makes the drops thinner. SIZE is scaled by AMOUNT where it is
	// used, so the drops stay the same thickness on screen as AMOUNT changes
	// and the two controls stay independent of each other. Snow is drawn by
	// this program too, so both act on snow as well, and 1.0 is the untouched
	// vanilla particle for either one.
	#define RAIN_DROP_AMOUNT 2.0 // [0.5 0.75 1.0 1.25 1.5 2.0 2.5 3.0 4.0 6.0 8.0]
	#define RAIN_DROP_SIZE 0.2 // [0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]

	// ⚠️ HOW BRIGHT A DROP IS, AGAINST THE SKY IT TRANSMITS (batch 924).
	//
	// The drop's colour is the sky behind it (see the override in main()), and this is the one
	// number on top of that: a raindrop is a lens as well as a window, so it is a little
	// brighter than the sky it shows. 1.5 is not a taste, it is Bliss's rain read back through
	// this pack's blend: Bliss brightens the picture by RAIN_SNOW_BRIGHTNESS = 0.2 wherever a
	// drop is (`dimensions/composite3.fsh:635`), which under this pack's alpha blend -
	// `alpha * drop + (1 - alpha) * background` - needs `drop = background * (1 + 0.2 / alpha)`.
	// At the alphas this program leaves (the texture's own, halved: about 0.2 to 0.5) that is
	// 1.4 to 2.0, and 1.5 is the cautious end of it.
	//
	// What it is NOT: a dial for how heavy the rain looks. That is RAIN_DROP_AMOUNT and
	// RAIN_DROP_SIZE, and how dark the rain WAS is the bug this replaces.
	const float WEATHER_DROP_BRIGHTNESS = 1.5;

	// See the matching outputs in /program/world/lit.vsh.
	in vec2 weatherSpriteCoord;
	in vec2 weatherSpriteScale;
#endif

#define STANDARD 1
#define NONE 2
#define VERTEX_COLOR 3
#define WORLD_POSITION 4
#define WORLD_NORMAL 5
#define SURFACE_COLORS STANDARD // [STANDARD NONE VERTEX_COLOR WORLD_POSITION WORLD_NORMAL]

// Alpha test threshold - any pixels with an alpha less than this will be
// discarded.
#if !defined(ALPHA_TEST_CUTOFF)
	uniform float alphaTestRef;
#else
	#define alphaTestRef ALPHA_TEST_CUTOFF
#endif

#include "/lib/encoding/lightmap.glsl"

// Per-face data encoded by EncodePerFace (/lib/encoding/face.glsl)
#include "/lib/encoding/face.glsl"
flat in uint perFace;

// The raw block ID, from lit.vsh, before FetchMaterialID maps it to a material -
// which it does deliberately for the nether portal (it answers GLASS, because a
// portal is drawn as a translucent surface). That mapping is exactly why the
// portal is identified by this value and not by materialID below.
flat in uint rawMaterialID;

#if defined(PORTAL_NETHER) || defined(PORTAL_END) || defined(PORTAL_GATEWAY) || defined(PORTAL_DEBUG)
	// The portal pattern's coordinate, from lit.vsh: this fragment's place in the world,
	// interpolated from the vertices rather than rebuilt from gl_FragCoord - see the
	// note where it is written.
	in vec3 portalWorldPos;
#endif

// The coloured light field's coordinate, from lit.vsh: this fragment's place in
// the world, relative to the camera, interpolated from the vertices.
//
// WHY THE FIELD DOES NOT USE cameraRelativePos BELOW. That value is rebuilt in
// this stage from gl_FragCoord, and the rebuild is
// transpose(mat3(gbufferModelView)) * viewPos. With View Bobbing on,
// gbufferModelView is AFFINE - vanilla's bobView opens with a translate() - so
// the 3x3 transpose cannot undo the translation and the rebuild carries a
// residual of about a tenth of a block. It contains no position, so it is a
// constant per-frame offset whose direction turns with the camera's heading;
// against the field's one-block staircase that is nothing at a ring centre and
// tens of percent on a ring boundary. That is the author's pulsing rings.
//
// The vertex stage's position is the full 4x4 inverse applied to the position
// the geometry was drawn at, which is exact, so it carries no residual at all.
// It is the same value the portal effect samples, and the reason the portal has
// never been affected by the bob.
//
// cameraRelativePos itself is NOT changed: it has more than twenty readers -
// the shadow map, the held light, the portals, the reflections - and none of
// them is wrong. Only the field moves to this one.
in vec3 fieldWorldPos;


// --- portal surfaces ---------------------------------------------------------
//
// WHY THE END PORTAL NEEDS AN ID OF ITS OWN. The nether portal has had one since
// block.10038 was written: it is chunk geometry, so block.properties reaches a
// program as mc_Entity and becomes a material. The end portal and the gateway that
// shares its renderer are BLOCK ENTITIES: they never carry mc_Entity, so until now
// they arrived here as anonymous surfaces, and their texture was even decoded as if
// it sat in the block atlas, which it does not. A block entity's number arrives as
// the blockEntityId uniform, and block.10039 gives the end portal one.
//
// WHY THE PATTERN IS SAMPLED IN WORLD POSITION, INTERPOLATED RATHER THAN REBUILT.
// Two earlier attempts failed, and each failure named the next constraint. Sampled at
// the position the FRAGMENT rebuilds from gl_FragCoord, it shimmers and pops: that
// position carries this pack's TAA jitter, and the error grows with distance. Sampled
// on the quad's own texture coordinate, it is rock steady but every block gets its own
// copy of the pattern - which is the block-by-block surface the author reported.
// What is wanted is a coordinate that is continuous across the blocks AND exact: the
// world position the VERTEX stage interpolates (portalWorldPos in lit.vsh), projected
// onto the face. It belongs to the world rather than to the camera, so it cannot
// shimmer, and every block of one portal shares it, so the pattern runs over all of
// them. Depth is built into the pattern instead; see PortalWell.
//
// WHY THE TWO BRANCHES IN main() WRITE ALL FIVE BUFFERS. The attachment list at
// the bottom of this file is fixed, and a fragment that leaves after writing one
// buffer leaves four holding whatever was drawn there last - stale sky light, a
// stale reflection material. The same note appears above the writes at the end of
// the file.
// The switches themselves are in /environment/materialIDs.glsl: the vertex stage
// has to see them too, because it decides whether portalWorldPos exists.

// Everything from here to the end of PortalSurface is inside the portal switches. It
// used to be outside them while the include it depends on was inside, so turning
// an option off removed the include and kept the code - C1503 in every lit program.
#if defined(PORTAL_NETHER) || defined(PORTAL_END) || defined(PORTAL_GATEWAY)

// How much light a portal is treated as giving off. The bleed pass spreads this onto
// the surfaces around the portal; the surface itself is drawn at its own brightness,
// so this only decides how loud the glow on the surroundings is.
const float PORTAL_LIGHT_STRENGTH = 2.0;

// Three-dimensional value noise. The pack's other noise helpers read a 2D noise
// texture and have no depth, which is the one thing this effect cannot do without:
// the density has to depend on how far behind the surface the sample is. Three
// octaves is 24 hashes, on a surface that covers a small part of the screen.
float PortalHash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float PortalNoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(PortalHash(i + vec3(0.0, 0.0, 0.0)),
		        PortalHash(i + vec3(1.0, 0.0, 0.0)), f.x),
		    mix(PortalHash(i + vec3(0.0, 1.0, 0.0)),
		        PortalHash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(PortalHash(i + vec3(0.0, 0.0, 1.0)),
		        PortalHash(i + vec3(1.0, 0.0, 1.0)), f.x),
		    mix(PortalHash(i + vec3(0.0, 1.0, 1.0)),
		        PortalHash(i + vec3(1.0, 1.0, 1.0)), f.x), f.y),
		f.z);
}

float PortalFbm(vec3 p) {
	float sum = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 3; i++) {
		sum += PortalNoise(p) * amplitude;
		p = p * 2.03 + vec3(11.7, 5.3, 7.1);
		amplitude *= 0.5;
	}
	return sum;
}

// THE PORTALS HAVE A FRAMEWORK OF THEIR OWN, AND IT SAMPLES THE WORLD.
//
// The coordinate is the surface's own world position, projected onto the face, taken
// from the vertex stage rather than rebuilt in the fragment: a rebuilt position
// carries the temporal jitter (b607) and the modulo that a borrowed framework needed
// seamed at every wrap (b615). A world position has neither problem.
//
// DEPTH has two sources, and both are the author's calls: PARALLAX (b616) - each
// sample sits at its own depth along the view's slope through the surface, using the
// eye the geometry was drawn with - and the grading of the pattern itself, near
// larger, brighter and faster than far. Parallax is view-dependent by construction;
// that trade was accepted explicitly, and the grading is what remains if it ever has
// to be switched off.
//
// THE STARS ARE THE GATE'S OWN, but they answer to the SKY'S OPTIONS (b617):
// END_STAR_DENSITY decides how many cells hold one, END_STAR_SIZE how big it is,
// END_STAR_BRIGHTNESS how bright, END_STAR_TINT what colour. They are relative to the
// sky's defaults, so the shipped look is unchanged while the four settings still do
// what they say - turn the sky's stars down and the gate's follow.
vec3 PortalStars(vec2 p, float cells, float seed, float t) {
	vec2 s = p * cells;
	vec2 cell = floor(s);
	vec2 f = fract(s) - 0.5;
	float roll = PortalHash(vec3(cell, seed));
	vec2 offset = vec2(PortalHash(vec3(cell, seed + 3.1)),
		PortalHash(vec3(cell, seed + 5.7))) - 0.5;
	float magnitude = 0.35 + 0.65 * PortalHash(vec3(cell, seed + 9.3));
	// Size scales against the sky's DEFAULT (2.0), so the shipped look is what it
	// always was at that value and the option still does what it says.
	float radius = (0.10 + 0.10 * magnitude) * (END_STAR_SIZE / 2.0);
	float d = length(f - offset * 0.7);
	float kernel = smoothstep(radius, 0.0, d);
	// END_STAR_DENSITY uses the sky's own threshold formula, 0.04 * density.
	float present = step(roll, 0.04 * END_STAR_DENSITY);
	// FADE (batch 616): each star breathes on a phase of its own, so the gate moves
	// with the camera still. Slow enough for the temporal resolve to follow.
	float phase = PortalHash(vec3(cell, seed + 13.7)) * 6.2831;
	float fade = 0.60 + 0.40 * sin(t * 0.8 + phase);
	// TINT follows END_STAR_TINT, the option the sky's own stars answer to: at 1.0
	// that is the violet the author asked for; at 0.0 a blue-white.
	vec3 cool = mix(vec3(0.72, 0.82, 1.0), vec3(0.60, 0.40, 1.15), END_STAR_TINT);
	vec3 warm = mix(vec3(1.0, 0.86, 0.72), vec3(0.85, 0.58, 1.10), END_STAR_TINT);
	vec3 tint = mix(cool, warm, PortalHash(vec3(cell, seed + 17.3)));
	// PORTAL_STAR_GAIN raises the default brightness; END_STAR_BRIGHTNESS still
	// scales on top of it, so the sky page keeps control of both.
	return tint * kernel * present * magnitude * fade
		* (END_STAR_BRIGHTNESS / 3.0) * PORTAL_STAR_GAIN;
}

// The nether portal: ONE body of violet plasma, integrated along the view ray
// (batch 617) rather than three stacked pictures.
//
// The author asked for the three parallax layers to be integrated into one continuous
// effect. So this walks the ray through a single medium - the same field at the same
// scale at every depth, displaced only by the parallax - and composites front to back
// with a transmittance. What changes with depth is how much substance the light has
// crossed; the substance itself is one. The seams that three separate layers leave
// are what this removes.
vec3 PortalRift(vec2 p, vec2 parallax, float t) {
	const int STEPS = 10;
	// A static, per-pixel phase offset: it breaks the banding of discrete samples
	// without adding anything that changes between frames, which the temporal resolve
	// would turn into shimmer.
	float jitter = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233)))
		* 43758.5453);
	// The warp is computed ONCE, outside the walk. It is the medium's low-frequency
	// structure; recomputing it per sample made consecutive samples differ quickly
	// enough to read as separate planes, which is the discontinuity the author saw.
	float warp = PortalFbm(vec3(p * 0.9, t * 0.10));
	vec3 colour = vec3(0.0);
	float transmittance = 1.0;
	for (int i = 0; i < STEPS; i++) {
		float fraction = (float(i) + 0.5 + jitter) / float(STEPS);
		// SQUARED FRACTION, the same crowding the pack's PBR parallax uses
		// (PbrParallaxMapping in environment/lighting/pbr.glsl): samples bunch towards
		// the shallow end and thin out with depth. The author asked for exactly this
		// scheme here, and the reason is the same in both places - the near surface is
		// where a screen pixel spans the least depth, so it needs the most samples.
		float depth = fraction * fraction;
		// Each sample sits at its own depth along the view's slope through the surface:
		// the real parallax the author chose over a still surface. By the author's
		// request the first plane is now 1.0 block behind the face and the last 5.8 -
		// twice the spacing of b617.
		// From 0.2 blocks behind the face to six, with the gaps growing as the
		// squared depth does: the first samples sit almost on the surface, which is what
		// stops the noise near the plane the author reported.
		vec2 q = p + parallax * (0.2 + depth * 5.8);
		// One field at one scale, and its depth phase moves SLOWLY: that plus the ten
		// samples is what makes the walk read as one body instead of stepping.
		float veins = PortalFbm(vec3(q * 2.2 + vec2(warp) * 1.6,
			t * 0.16 + depth * 0.55));
		// A vein is where the field crosses its own middle: thin bright filaments
		// rather than blobs, which is what gives the surface an edge.
		float filament = 1.0 - smoothstep(0.0, 0.10, abs(veins - 0.5));
		float glow = smoothstep(0.25, 0.62, veins) * 0.35;
		// The far end is denser and dimmer: more substance to cross, less light out.
		// The per-step extinction is gentler than when there were five samples, so the
		// total the ray crosses is about the same.
		float density = (0.30 + 0.60 * depth) * (0.5 + warp);
		float absorb = exp(-density * 0.70);
		vec3 hot = mix(PORTAL_RIFT_TINT, vec3(1.0, 0.45, 0.95), 0.30)
			* 1.20 * (1.0 - 0.35 * depth);
		colour += hot * (filament * 1.35 + glow) * (1.0 - absorb)
			* transmittance;
		transmittance *= absorb;
	}
	return colour + vec3(0.030, 0.0, 0.048) * transmittance;
}

// The end portal and its gateway: a void with the gate's own stars in it.
vec3 PortalVoid(vec2 p, vec2 parallax, float t) {
	// DEPTH WITHOUT THE EYE (batch 616), as in PortalRift: three layers graded from
	// near (large, bright, fast) to far (small, dim, slow), each with its own haze
	// that hides part of the ones behind it. The stars fade on their own phases, so
	// the gate is never completely still.
	vec3 colour = vec3(0.0);
	float visibility = 1.0;
	for (int layer = 0; layer < 3; layer++) {
		float depth = float(layer);
		float cells = 4.0 * pow(2.6, depth);
		float brightness = pow(0.55, depth);
		float driftSpeed = 0.045 * pow(0.45, depth);
		vec2 drift = vec2(driftSpeed, -driftSpeed * 0.6) * t;
		// The same parallax as the nether gate: each star layer sits at its own depth,
		// so they separate as the eye moves - the one cue a flat quad cannot fake.
		// By the author's request: the first star layer is 1.2 blocks behind the face
		// and the spacing is doubled, so the layers separate twice as far as in b617.
		vec2 q = p + parallax * (1.2 + depth * 2.4) + drift + depth * 13.0;
		float haze = PortalFbm(vec3(q * 0.5, t * 0.008 + depth * 1.7));
		colour += PortalStars(q, cells, 1.0 + depth * 7.0, t)
			* brightness * visibility;
		// The layer's own haze, and the occlusion it casts on the layers behind it.
		colour += mix(PORTAL_VOID_VIOLET, PORTAL_VOID_TEAL, haze)
			* haze * 0.05 * visibility;
		visibility *= mix(1.0, 0.45, haze);
	}
	colour += vec3(0.004, 0.003, 0.010) * visibility;
	return colour;
}

vec3 PortalSurface(int kind, vec2 facePos, vec2 parallax, float t) {
	// kind 1 is the nether portal; 2 and 3 are the end portal and the gateway, which
	// share their renderer and therefore their look. The three are switched
	// separately (PORTAL_NETHER / PORTAL_END / PORTAL_GATEWAY) but drawn by two bodies.
	if (kind == 1) {
		return PortalRift(facePos, parallax, t);
	}
	return PortalVoid(facePos, parallax, t);
}
#endif // any portal surface enabled

void main() {

	// End debug: paint everything this program draws in a flat color, so that an
	// effect whose program is not known can be traced to the program that draws
	// it by looking at what color it turns. See END_DEBUG in
	// /environment/dimension.glsl.
	#if defined(END_DEBUG) && defined(END_DEBUG_TINT)
		if (EndDimension()) {
			gl_FragData[0] = vec4(END_DEBUG_TINT, 1.0);
			return;
		}
	#endif

	// The selection outline, removed outright when the option says so.
	//
	// discard rather than writing something invisible, because the point of
	// NONE is that the box is not there - and discarding also skips the depth
	// write, so nothing of the outline is left behind for anything downstream to
	// find. It is here, at the top, so that a fragment which is not going to be
	// drawn does not pay for the rest of the shader either.
	//
	// After the debug block above rather than before it: that block is how a
	// program is identified, and an option that could hide the evidence would
	// make identifying one harder.
	//
	// ⚠️ A RUNTIME TEST INSIDE THE GUARD, NOT A `#if` (batch 989). The outline is
	// recognised from the fragment's own colour varying, which no preprocessor can
	// see, so the `#if` here decides only whether this program could ever be asked
	// the question, and SELECTION_BOX_IS_OUTLINE answers it per fragment. The guard
	// names the macro because _check_shader_sources.ps1 requires a use to sit under
	// a guard on its own name.
	#if defined(DRAWING_LINES) && defined(SELECTION_BOX_IS_OUTLINE) && SELECTION_BOX == SELECTION_BOX_NONE
		if (SELECTION_BOX_IS_OUTLINE) {
			discard;
			// Paired with a return for the reason the alpha test's own discard
			// gives further down: the spec guarantees a discarded fragment has no
			// framebuffer effect, but not that the shader stops running.
			return;
		}
	#endif

	#if defined(SUPPRESS_END_FLASH)
		#if !defined(MC_VERSION) || MC_VERSION >= 12109
			// ⚠️ BATCH 827 REMOVED THE DISCARD THAT STOOD HERE, and the reason is
			// that the premise it rested on is no longer true.
			//
			// It read: the flash is a textured quad the mod has no binding for, so
			// it samples the block atlas and shows up as a patch of a random
			// block's texture, and there is nothing to be done with it from here.
			// That was correct when it was written - Iris had no End flash support
			// at all - and it is not correct now. Iris 1.21.11 exposes the whole
			// thing: `endFlashIntensity`, `previousEndFlashIntensity`,
			// `endFlashPosition`, and the `endFlashShadows` directive that makes
			// ShadowMatrices build the shadow matrix from the flash. So the pack
			// can light it, and discarding it was throwing away a feature the
			// loader had already implemented.
			//
			// The directive itself is off, and batch 829 is why: it cannot be
			// ramped, so the pack fades the body's shadow itself instead. See
			// /environment/sky/end_flash_fade.glsl.
			//
			// ⚠️ What is kept is the VERSION TEST, because the uniforms above only
			// exist on 1.21.9 and up. On an older game the flash does not exist, so
			// there is nothing to keep and nothing to discard - the branch is
			// compiled away entirely.
			//
			// ⚠️ And the END_FLASH option is what turns it back off. The author
			// asked for the End to be exactly what it is today when the option is
			// off, so the discard is still here behind it - see the option in
			// /environment/sky/end.glsl for why it is read there rather than here.
			#if !defined(END_FLASH)
				if (EndDimension() && gl_FragCoord.z > 0.99) {
					discard;
					// Paired with a return for the reason the alpha test's own
					// discard gives further down.
					return;
				}
			#endif
		#endif
	#endif

	// Transform back from window coordinates to view-space position and world
	// space positions (camera-relative and absolute).
	//
	// It is cheaper to do this transform back from the fragment coordinates in
	// the fragment shader rather than passing these positions as varyings from
	// the vertex shader, as the cost of buffering and interpolating is more
	// expensive than the following matrix math.
	vec3 ndcPos = gl_FragCoord.xyz * vec3(windowToNdc, 2.0) - 1.0;
	vec4 viewPosH = inverseProjectionMatrix * vec4(ndcPos, 1.0);
	vec3 viewPos = viewPosH.xyz / viewPosH.w;
	// The fragment's position relative to the camera, in world axes.
	//
	// Read out of the view-space position against the world's axes taken from
	// gbufferModelView: what is wanted here is a position relative to the camera, so
	// it is the matrix's axes and not its translation that it is dotted against.
	//
	// This is the same rotation as gbufferModelViewInverse's 3x3 block rather than a
	// different one: that inverse is the exact inverse of that matrix, so its 3x3
	// block IS that matrix's transpose and the two cannot disagree, with the view
	// bobbing or without it. (BATCH_LOG.md b502 carries the source citations; this
	// file used to give a different reason, which was wrong.) It is written this way
	// so that the position and the matrix it was drawn with stay visibly paired.
	//
	// The history is still worth keeping: the reflections used to shiver as the
	// player walked because their DIRECTION was built by putting a view-space
	// position through the inverse with w = 1, which mixes a translation into a
	// direction. They stopped once the direction came from the view position instead
	// (see the note in /program/post/copy_and_fog.fsh).
	mat3 viewRotation = mat3(gbufferModelView);
	vec3 cameraRelativePos = vec3(
		dot(viewPos, viewRotation * vec3(1.0, 0.0, 0.0)),
		dot(viewPos, viewRotation * vec3(0.0, 1.0, 0.0)),
		dot(viewPos, viewRotation * vec3(0.0, 0.0, 1.0)));

	uint materialID = DecodePerFaceMaterialID(perFace);
	vec3 worldNormal = DecodePerFaceWorldNormal(perFace);

	// --- portal surfaces -------------------------------------------------------
	// Detection first, the debug view second, the effect last: the debug view has to
	// work with the effect off, because its whole job is to say whether the two portal
	// surfaces are being identified at all. See the long note above PortalRift.
	#if defined(PORTAL_NETHER) || defined(PORTAL_END) || defined(PORTAL_GATEWAY) || defined(PORTAL_DEBUG)
		int portalKind = 0;
		if (rawMaterialID == NETHER_PORTAL) {
			portalKind = 1;
		}
		#if !defined(EXTERNALLY_DEFINED_UNIFORMS)
			else if (blockEntityId == int(END_PORTAL_BLOCK_ID)) {
				portalKind = 2;
			} else if (blockEntityId == int(END_GATEWAY_BLOCK_ID)) {
				portalKind = 3;
			}
		#endif

		#ifdef PORTAL_DEBUG
			if (portalKind != 0) {
				// Magenta nether, cyan end portal, yellow gateway: the colour names what
				// the pack believes it is looking at. Written with the whole attachment list
				// so that a debug run leaves no stale buffer behind.
				vec3 debugColour = portalKind == 1 ? vec3(1.0, 0.0, 1.0)
					: (portalKind == 2 ? vec3(0.0, 1.0, 1.0) : vec3(1.0, 1.0, 0.0));
				gl_FragData[0] = vec4(debugColour, 1.0);
				// Same mark as the effect branch: the diagnostic must not be fogged either.
				gl_FragData[1] = vec4(0.0, 1.0, 0.0, 0.0);
				gl_FragData[2] = vec4(0.0);
				gl_FragData[3] = vec4(0.0);
				gl_FragData[4] = vec4(0.0);
				return;
			}
		#endif

		#if defined(PORTAL_NETHER) || defined(PORTAL_END) || defined(PORTAL_GATEWAY)
			// Which surface this configuration draws. portalKind says what the pack is
			// looking at; these switches say whether that one is turned on. A surface whose
			// switch is off is left entirely to the game - vanilla texture and all.
			int effectKind = 0;
			#ifdef PORTAL_NETHER
				if (portalKind == 1) { effectKind = 1; }
			#endif
			#ifdef PORTAL_END
				if (portalKind == 2) { effectKind = 2; }
			#endif
			#ifdef PORTAL_GATEWAY
				if (portalKind == 3) { effectKind = 3; }
			#endif
			if (effectKind != 0) {
				// The surface's own place in the world. Everything the pattern is made of
				// comes from this and from the clock - nothing that moves with the camera - so
				// the effect cannot shift when the view bobs, and being a world position it has
				// no wrap to seam at.
				vec3 portalAbsPos = portalWorldPos + cameraPosition;

				// Two of the world's axes, chosen by the face's dominant normal: the coordinate
				// has to run across the plane the face lies in.
				vec3 faceAxes = abs(worldNormal);
				vec2 portalFacePos;
				vec2 portalFaceDir;
				// The direction from the DRAWN eye to this fragment. portalWorldPos comes from
				// the vertex stage in the space the geometry was drawn in, so normalizing it is
				// that direction exactly - never the fragment's rebuilt position, which carries
				// the temporal jitter.
				vec3 portalViewDir = normalize(portalWorldPos);
				if (faceAxes.y > faceAxes.x && faceAxes.y > faceAxes.z) {
					portalFacePos = portalAbsPos.xz;
					portalFaceDir = portalViewDir.xz;
				} else if (faceAxes.x > faceAxes.z) {
					portalFacePos = portalAbsPos.zy;
					portalFaceDir = portalViewDir.zy;
				} else {
					portalFacePos = portalAbsPos.xy;
					portalFaceDir = portalViewDir.xy;
				}

				// How far a layer slides for a given view angle: the slope of the view ray
				// through the surface, softened by 0.75 and floored so a grazing look cannot
				// send the layers off to infinity.
				vec2 portalParallax = portalFaceDir
					/ max(0.15, -dot(portalViewDir, worldNormal)) * 0.75;

				vec3 portalColour = PortalSurface(
					effectKind, portalFacePos, portalParallax, timeSeconds);

				gl_FragData[0] = vec4(portalColour, 1.0);

				// The MEDIUM BOUNDARY mark, and it is what makes the surface read as opaque.
				// The colour write is already opaque - blending is premultiplied alpha, so
				// alpha 1 kills the destination term - but the volumetric fog does not read the
				// framebuffer: it marches to the first surface it is TOLD about, and its idea of
				// what is solid is this buffer's green channel (see volumetric_fog.fsh, batch
				// 593). Written as zero, the portal said air-keep-marching, so the fog integrated
				// the medium behind the gate and composite1 painted it back on top: that is the
				// terrain and plume the author could see through the surface.
				// Green = stop the medium here, at the portal's own depth in depthtex0.
				// Red stays zero: this surface is not lit by the sky and must stay out of the
				// reflection data downstream.
				gl_FragData[1] = vec4(0.0, 1.0, 0.0, 0.0);

				// The colour the bleed pass spreads onto whatever stands around the
				// portal. Off leaves the light of the room alone and only changes the door.
				#ifdef PORTAL_LIGHT
					gl_FragData[2] = vec4(portalColour * PORTAL_LIGHT_STRENGTH, 1.0);
				#else
					gl_FragData[2] = vec4(0.0);
				#endif

				// A neutral normal at roughness 1.0: there is no material here for the
				// environment pass to reflect, and it must not try.
				gl_FragData[3] = vec4(worldNormal, 1.0);
				gl_FragData[4] = vec4(0.0);
				return;
			}
		#endif
	#endif


	// Whether the world's own lighting treats this face as a light source.
	//
	// Iris and OptiFine mark a face that can emit light by making the block
	// light coordinate of its lightmap negative, which is the signal that does
	// not depend on the resource pack at all. The second test is a fallback for
	// shader mod versions that do not provide that marker: a face sitting at the
	// maximum block light level is a light source itself rather than merely
	// something lit by one. Only the brightest level is taken, so that the
	// blocks around a torch do not glow along with it.
	//
	// Worked out here, above the alpha test, rather than down where it is used:
	// the material debug view needs it too, and hoisting it out keeps this one
	// expression in one place. Left at zero for the Colorwheel programs, which
	// do their own material shading and have no lightmap of their own to read.
	float emissive = 0.0;

	#if !defined(COLORWHEEL)
		emissive = lightMap.x < 0.0
			? 1.0
			: smoothstep(14.5 / 15.0, 1.0, LightMapToLight(lightMap.x));
	#endif

	// The material the environment reflection will be computed from, written out
	// at the bottom of this file for the deferred pass to read back.
	//
	// The neutral values - an up normal, fully rough, no reflectance - are what
	// that pass reads as "there is nothing here to reflect anything", so a
	// program with no material data at all writes those rather than skipping the
	// write. The buffers are cleared every frame, so anything that draws no
	// material and writes none either reads back the same way.
	vec3 reflectionNormal = vec3(0.0, 1.0, 0.0);
	float reflectionRoughness = 1.0;
	vec3 reflectionF0 = vec3(0.0);

	// Which metal this is, or 0 for anything that is not one. Carried alongside
	// the reflectance because the deferred pass needs it to know which metals
	// reflect which colour at a grazing angle, and because a metal is also
	// allowed to reflect at a roughness where everything else is not. See
	// PbrMetalF82 and PbrReflectionSmoothness.
	float reflectionMetalID = 0.0;

	#ifdef PBR_SURFACE
		// Sample the derivatives that the material decoding needs up here,
		// before the discards below.
		//
		// dFdx and dFdy have undefined results once a fragment has been
		// discarded or after non-uniform control flow, and a texture sample with
		// an implicit level of detail has the same restriction. The alpha test
		// further down throws away a large number of fragments (think of a
		// player shoving their camera into a block of leaves), so this ordering
		// is not optional.
		//
		// The alpha test also means the landscape below is not one of our
		// choice: the parallax ray march would much rather sample before it has
		// to worry about any of this.
		// The gradients, with their mip level clamped by PBR_MATERIAL_MAX_LOD.
		// See PbrMaterialGradients - without that clamp a distant surface's
		// normal map picks up the empty space beside its sprite and appears to
		// invert.
		PbrGradients pbrGradients = PbrMaterialGradients(
			PbrSampleGradients(texcoord, cameraRelativePos));
		#ifdef PBR_TANGENT_ATTRIBUTE
			// The geometry's own tangent, which is what the frame should have
			// been built from all along: see PBR_TANGENT_ATTRIBUTE.
			mat3 pbrFrame = PbrAttributeFrame(worldNormal, pbrTangent, pbrGradients);
		#else
			mat3 pbrFrame = PbrCotangentFrame(worldNormal, pbrGradients);
		#endif

		PbrSurface pbr = PbrNone();
		vec3 pbrNormal = worldNormal;
		vec2 pbrTexCoord = texcoord;

		#ifdef PBR_PARALLAX
			// How much of the direct light the height field lets through to the
			// point it moves this fragment to, where 1.0 is nothing in the way.
			// The march below fills it in, and the material carries it to
			// DiffuseLighting, which is the only place that reads it. It is left
			// at 1.0 whenever the march stands down, and whenever the material is
			// one this file does not decode at all - a water surface has no
			// material maps under it to displace.
			float pbrSelfShadow = 1.0;
		#endif

		// Water has its own reflection model in TranslucentLighting, which
		// relies on the unperturbed face normal to decide whether a face can
		// reflect at all. Leave it to that rather than fighting over the same
		// highlight.
		//
		// Ice is different: it is a solid surface drawn by the translucent pass
		// rather than a body of liquid, and TranslucentLighting gives it no
		// reflectance of its own. Decoding it here is what gives it one, so it
		// is included whenever PBR_TRANSLUCENT is on; see the option there.
		bool pbrMaterial = materialID != WATER;

		#if !defined(PBR_TRANSLUCENT)
			pbrMaterial = pbrMaterial && materialID != ICE;
		#endif

		// BATCH 774: THE PBR_HAND_ITEM_MATERIALS BRANCH IS GONE.
		//
		// It excluded a held item from the block atlas, on the argument that the
		// material maps are generated sprite for sprite for blocks and an item's
		// coordinates would land on another sprite's material.
		//
		// ⚠️ BATCH 773 DELETED THE #define AND LEFT THIS, WHICH INVERTED IT. While
		// the option was defined unconditionally this branch never ran; once the
		// define was gone, `!defined(PBR_HAND_ITEM_MATERIALS)` became always true
		// and the branch started excluding every held item from its material -
		// which is the author's "all held item PBR is gone".
		//
		// Deleting an option means deleting the branch it guarded, not only the
		// name it was switched by.

		// This branch is safe even though it contains texture samples because
		// every one of them uses explicit gradients (see PbrGradients) - only
		// the derivatives above had to be taken unconditionally. The parallax
		// march below is one of those samples: it is a loop of reads at
		// coordinates of its own, so every read in it takes the gradients rather
		// than an implicit level of detail.
		if (pbrMaterial) {
			#ifdef PBR_PARALLAX
				// Where the eye's ray meets the height field in this material,
				// which is what the maps below are read at. It is called here, and
				// not from inside the decode, because it is the one thing in the
				// material path that needs to know where the eye is and where the
				// light is - and because the coordinate it returns is the one the
				// decode, the normal map and the base texture are all to be read
				// at. See PbrParallaxMapping.
				pbrTexCoord = PbrParallaxMapping(
					texcoord,
					pbrSpriteBounds,
					pbrFrame,
					pbrGradients,
					cameraRelativePos,
					worldLightVector,
					pbrSelfShadow);
			#endif

			pbr = PbrDecode(pbrTexCoord, pbrGradients);
			pbrNormal = PbrNormal(pbrFrame, pbrTexCoord, pbrGradients);

			#ifdef PBR_PARALLAX
				// What the march found standing between this point and the light.
				// Set after the decode rather than before it, because the decode
				// starts from PbrNone and would overwrite it.
				pbr.selfShadow = pbrSelfShadow;
			#endif

			// AFTER_DEFERRED only, since batch 630, and that is the whole of why a
			// mob must not come through here: the clamp below smooths whatever it is
			// given, and a mob already reflects - it is drawn before the deferred pass,
			// so its own material is read normally. Smoothing that material was what
			// put a large white highlight on every animal in the world. What needs the
			// clamp is the entity drawn AFTER the deferred pass, whose material the
			// deferred reflection never sees: it is given its own trace in batch 629,
			// and that trace needs a surface the gate accepts.
			// The material is NOT touched here any more (batch 638).
			//
			// The block that stood here clamped an entity's roughness down to
			// PBR_ENTITY_ROUGHNESS so that its reflection could clear the gate. Batch 630
			// narrowed it to the entity drawn after the deferred pass, which took the white
			// patch off every mob - and left it on the one thing that program draws: the
			// third-person player and the armour on it. A surface made smoother than its
			// pack says is a surface catching a highlight it should not have, and no
			// threshold is a reason to argue with the material - the rule the iron golem
			// made in batch 625.
			//
			// What needed the help was never the material but the WEIGHT. The trace below
			// is the only reflection path such an entity has, and it was multiplying by the
			// same smoothness gate the deferred pass uses. The floor lives there now
			// (PBR_ENTITY_REFLECTION_MIN), where it can only decide how much is reflected and
			// never what the surface is made of.
		}

	#endif

	#if defined(WEATHER)
		// Whether this particle is rain rather than snow, decided where the
		// weather coordinate is built below and used by the drop width and the
		// colour saturation further down. It starts true so that a program which
		// never reaches that code (one with no texture to sample) keeps the
		// behaviour it had.
		bool weatherIsRain = true;
	#endif

	#if !defined(NO_GTEXTURE)
		// The coordinate used to sample the base material texture. It is the
		// fragment's own coordinate unless the material path above displaced it,
		// which is the case whenever the height field moved the coordinate the
		// material maps are read at: the albedo has to be read where the material
		// was read, or the colour and the shape of the same surface come from two
		// different places and the displacement shows the wrong texture.
		vec2 surfaceTexCoord = texcoord;

		#ifdef PBR_SURFACE
			surfaceTexCoord = pbrTexCoord;
		#endif

		#if defined(WEATHER)
			// Rain particles, tiled RAIN_DROP_AMOUNT times across
			// each quad.
			//
			// The tiling has to be done on the sprite's own coordinate and not
			// on an atlas one. **At this point in the file** the two differ by
			// the texture matrix: the value assigned to surfaceTexCoord just
			// above is texcoord, which lit.vsh has already multiplied by
			// gl_TextureMatrix[0] and which therefore names a place in the
			// atlas, while weatherSpriteCoord is gl_MultiTexCoord0 as it arrived
			// - a place on the sprite. Folding the atlas coordinate would leave
			// the sprite entirely. Subtracting the untransformed coordinate and
			// adding the tiled one back, scaled into atlas space by
			// weatherSpriteScale, is the same fold carried out in the space the
			// sprite actually lives in. At the default of 1.0 the two folds
			// agree and this is the identity.
			vec2 weatherRainCoord = vec2(
				fract(weatherSpriteCoord.x * RAIN_DROP_AMOUNT),
				weatherSpriteCoord.y);

			vec2 weatherTiledTexCoord = texcoord
				+ (weatherRainCoord - weatherSpriteCoord) * weatherSpriteScale;

			// Rain, or snow?
			//
			// The three options on this page are ways to draw a *rain* drop, and
			// neither snowflake has any business being redrawn by them: a flake is
			// not a streak, and thinning one is not "lighter rain", it is a
			// different particle. Until batch 463 this program applied all three to
			// whatever the weather program handed it, which is both.
			//
			// The test is Sundial's (programs/gbuffers/Weather.frag, its
			// `rainOrSnow`), and the pack's own tiling and drop width were taken
			// from that same file - the test is the one part of it that did not
			// come across. What it reads is the colour of the particle texture:
			// rain is a pale blue-grey and carries a little colour between its
			// channels, snow is white and carries none. Both the plain and the
			// tiled sample are measured, so a pixel that happens to be colourless
			// in one of them cannot decide it on its own, and the threshold is a
			// thousandth of a unit - far below the tint that separates the two
			// textures and far above the noise of an eight-bit one.
			//
			// A sample of the base texture is taken here rather than reusing the
			// one the surface block reads below, and that is not an oversight: the
			// whole question is which coordinate to read it at, so it has to be
			// asked before that read. These are the only two samples in the file
			// with implicit derivatives, and they are taken before any discard,
			// which is where the rule at the top of the surface block puts them.
			vec4 weatherPlainSample = texture(gtexture, texcoord);
			vec4 weatherTiledSample = texture(gtexture, weatherTiledTexCoord);

			float weatherColour = abs(weatherPlainSample.r - weatherPlainSample.g)
				+ abs(weatherPlainSample.g - weatherPlainSample.b)
				+ abs(weatherTiledSample.r - weatherTiledSample.g)
				+ abs(weatherTiledSample.g - weatherTiledSample.b);

			weatherIsRain = weatherColour > 0.001;

			// The lean is NOT done here, and that is the point of batch 906. It is a shear of the
			// quad's vertices (lit.vsh), so the sprite coordinate arriving here is the game's own
			// and this program samples the texture exactly where it always did.
			//
			// ⚠️ 905 SHEARED `weatherRainCoord` HERE, with a `fract` to hold the sample on the
			// sprite. The motion was right - the shear was against world height, which the
			// animation does not touch - but the sprite is one block wide and a lean of any great
			// angle shifts it by more than its own width, so every wrap cut a drop in half. The
			// author's first look at it was a sky of short dashes. A texture coordinate can be
			// scaled and tiled (which is what RAIN_DROP_AMOUNT does, and why it survives), but it
			// cannot be sheared past the sprite's edge without losing pieces of the drop.

			// Snow keeps the coordinate it arrived with, which is also what
			// RAIN_DROP_AMOUNT of 1.0 produces - the option is the identity at its
			// default, so a flake is untouched by it rather than merely untouched
			// at that one setting.
			surfaceTexCoord = weatherIsRain ? weatherTiledTexCoord : texcoord;
		#endif
	#endif

	// Distant Horizons translucent terrain needs a manual depth test against
	// the non distant depth buffer.
	//
	// It is rendered after all opaque objects but before translucent normal
	// terrain, but uses the depth buffer for distant terrain.
	#if defined(EXPLICIT_OPAQUE_DEPTH_TEST)
		float opaqueDepth = texelFetch(depthtex1, ivec2(gl_FragCoord), 0).r;

		if (opaqueDepth != 1.0) {
			// Project back to view space from the fragment coordinates
			vec3 ndcPosOpaque = vec3(ndcPos.xy, opaqueDepth * 2.0 - 1.0);
			vec4 ndcPosHOpaque = vec4(ndcPosOpaque, 1.0);
			vec4 viewPosOpaque = gbufferProjectionInverse * ndcPosHOpaque;

			if (viewPosOpaque.z / viewPosOpaque.w > viewPos.z) {
				discard;
				return;
			}
		}
	#endif

	vec4 surfaceColor;

	#if defined(COLORWHEEL)
		vec4 entityColor;
		vec2 lightMap;
		float ignoredAo;

		vec4 sampledColor = texture(gtexture, surfaceTexCoord);

		#if SURFACE_COLORS == VERTEX_COLOR
			sampledColor.rgb = vec3(1.0);
		#endif

		clrwl_computeFragment(
			// Input: the result obtained from sampling gtexture.
			sampledColor,
			// Output: the result of sampledColor times the tinting (vertex 
			// color), with ambient occlusion applied.
			surfaceColor,
			// Output: the final lightmap value, with values ranging from
			// 0.03125 to 0.96875.
			lightMap,
			// Output: the ambient occlusion value, not needed in our case.
			ignoredAo,
			// Output: equivalent to entityColor.
			entityColor);
	#else
		surfaceColor = tinting;
	#endif

	float skyLight = LightMapToLight(lightMap.y);

	// ⚠️ NOT ON ENTITIES, AND THAT IS BATCH 933 (b927's real defect).
	//
	// The author's report is exact: with `PBR_RAIN_WETTING` on, the pixels of a lightning bolt and
	// of a charged creeper's aura go black, and only those - and the shapes are the sprites
	// themselves, not the ground behind them.
	//
	// Both are drawn by `gbuffers_entities` (there is no `gbuffers_lightning` in this pack, and
	// Iris falls back to the entity program for it; the aura is the vanilla energy-swirl layer,
	// which Iris hands to the same program). Those pixels write their own material, and where a
	// sprite has nothing to decode the neutral value is roughness 1.0 - which
	// `PbrReflectionPossible` REJECTS. Wetting loweres it to 0.06, the rejection stops firing, and
	// the deferred reflection runs for the first time on a bolt of lightning, with a material that
	// describes nothing. That is where the non-finite value came from; b931 and b932 only tried to
	// catch it afterwards.
	//
	// The marker is `MIX_ENTITY_COLOR` rather than `PBR_ENTITIES`, and that is deliberate:
	// `PBR_ENTITIES` is also listed as an OPTION in the labPBR profile (shaders.properties), so
	// `defined(PBR_ENTITIES)` could be true in every program once Iris injects the option, which
	// would switch wetness off for the whole world. `MIX_ENTITY_COLOR` exists only in the entity
	// sources, so it says what it means.
	//
	// Bliss does the same thing by a different name (`applyPuddles` is called with
	// `if (!hand && !entities)`), and the reason is not about NaN at all: rain does not wet a bolt
	// of lightning. The NaN is only the symptom that told us it was being wet.
	#if defined(PBR_SURFACE) && (defined(PBR_POROSITY_WETNESS) || defined(PBR_RAIN_WETTING)) \
		&& !defined(MIX_ENTITY_COLOR)
		// Rain leaves a film on the surfaces water can reach, and a film is a mirror: a wet
		// surface is glossier as well as darker. Both reference packs move smoothness for
		// this - Sundial adds to it, Bliss mixes the roughness toward a mirror - and this
		// pack only ever darkened, so a wet path looked like a dirty path.
		//
		// Applied HERE rather than inside the decode because it needs the sky light and the
		// face's own geometric normal, neither of which the decode has; and here is the
		// last point before anything reads `pbr.roughness` - the reflection buffer at 1767,
		// the specular terms, and the sky reflection all come after.
		pbr.roughness = PbrWetnessRoughness(pbr, pbr.roughness, skyLight, worldNormal.y);
	#endif

	#if defined(TRANSLUCENT)
		// The strenght of sky reflections (separate from terrain reflections)
		// 0.0 to 1.0, this is modulated into the fresnel value.
		// 
		// Only ice and water can reflect the sky / terrain currently.
		//
		// We only enable sky & terrain reflections on faces pointing upwards.
		// This is due to a few factors:
		//
		// - The player view angle is generally horizontal. As a result, when
		// looking at upwards-facing water surfaces, generally there are
		// plenty of things in the background to reflct, so upwards-facing
		// faces look good as a baseline.
		//
		// - When looking at the sides of faces, the screenspace reflections
		// cannot often actually trace to what the block is reflecting, due to
		// either there being things in the way or the object-to-be-reflected
		// simply not being on screen.
		//
		// - Flowing water sides should be rough anyways and should not have
		// glassy, specular reflections. We do not support rough reflections,
		// so even if we permitted reflections on the sides of water, it looks
		// bad.
		//
		// - Reflecting underwater terrain while underwater is OK, but is
		// not really impactful and not particularly worth our time, so we can
		// skip it.
		//
		// Water that is not lying flat - the side of a waterfall, or water
		// running down a slope - used to be demoted to a generic material here,
		// which left it with nothing but the vanilla water texture: every branch
		// downstream asks for water by material, so the surface style, the water
		// colour and the reflections were all skipped. The demotion was there
		// because the wave normal on those faces used to come out pointing at the
		// sky - see parallaxWaterNormal - so everything built on it was wrong.
		// They have a normal of their own now, so the faces are left as water.

		// Fade out reflections to zero as the skylight goes away, needed to
		// avoid water being reflective underground which looks bad.
		// Whether ice reflects, on its own switch (batch 914). Water always has, and still does; ice
		// and glass are the two surfaces an author may want without the mirror - a frozen ocean is
		// the obvious one, where every ice block being a mirror turns the surface into a sheet of
		// sky. The ice is left in `waterOrIce` below either way, because that variable decides how
		// the reflection FADES with sky light, which is a different question from whether it exists.
		#if defined(ICE_REFLECTIONS)
			bool iceReflective = materialID == ICE;
		#else
			bool iceReflective = false;
		#endif

		bool reflective = materialID == WATER || iceReflective;

		#ifdef GLASS_REFLECTIONS
			// Glass and stained glass reflect with the same code, which is what
			// gives a window a mirror side when seen at an angle - and, because
			// that code includes the screen-space pass, what lets it reflect the
			// world rather than only the sky. See GLASS_REFLECTIONS in
			// translucent.glsl for what that costs.
			reflective = reflective
				|| materialID == GLASS
				|| materialID == STAINED_GLASS;
		#endif

		// Water and ice lose their reflection as the skylight goes away - that is
		// what keeps cave water from being a mirror. Glass must not: its
		// reflectance is the material's own, not something the sky above it
		// supplies, and under GLASS_REFLECTIONS it shares this same variable.
		bool waterOrIce = materialID == WATER || materialID == ICE;
		float skylightFade = waterOrIce
			? max(0.0, (1.25 * skyLight) - 0.25)
			: skyLight;
		float reflectionStrength = reflective ? skylightFade : 0.0;
	#endif

	// No need for this with Colorwheel as it handles this in its material
	// shader.
	#if !defined(NO_GTEXTURE) && !defined(COLORWHEEL)
		#if defined(TRANSLUCENT)
			if (materialID == WATER) {
				// This alpha value is tuned for clear water but you can
				// increase it for dirtier/murkier water (it might be better to
				// adjust the water absorption though.)
				//
				// Note: When underground, don't tint the water with the sky
				// color.
				
				// Whether to enable a different style water.
				//#define VANILLA_ISH_WATER 
				#ifndef VANILLA_ISH_WATER
					// The surface carries no colour of its own. This is upstream
					// 0.9.0's water, ported in batch 676, and it is the change the
					// author was looking for: everything the water shows is added
					// afterwards by TranslucentLighting - the reflection at its
					// Fresnel weight, the refraction of what stands behind it, and
					// the absorption over the distance through the water.
					//
					// What stood here before was 0.8.0's: the water texture's own
					// colour, mixed towards the sky's ambient colour by the
					// reflection strength, at an alpha of up to a quarter. In a cave
					// there is no sky light for that strength, so the mix left the
					// texture's blue alone and laid it over the stone behind at a
					// quarter opacity - which is the blue film the author saw on the
					// sides of water in dark places. In daylight the same quarter of
					// a bright texture is the sheet that made the underside of a
					// surface read as sky instead of water.
					//
					// 0.01 rather than 0, in upstream's words: "I would rather use
					// 0, but that results in water being discarded via the alpha
					// test". The floor this used to need at full sky light - the
					// note that stood here about the brightest water disappearing -
					// is exactly what that number is for.
					surfaceColor = vec4(0.0);
					surfaceColor.a = 0.01;
				#else
					surfaceColor *= texture(gtexture, surfaceTexCoord);

					// We blend in HDR, meaning that there can be a large
					// difference in brightness between the water surface
					// and the background.
					//
					// To maintain a similar level of perceptual opacity,
					// we need to scale the alpha value accordingly.
					surfaceColor.a *= 0.25;
				#endif
			} else {
		#endif
				// The base texture is sampled at the displaced coordinate so
				// that the albedo lines up with the surface the height field
				// describes rather than staying flat.
				//
				// What the displaced coordinate is not allowed to do is decide
				// the alpha test below. The height field is a 2D claim about a
				// 3D surface, and a ray that walks off a groove can land on a
				// texel the fragment's own surface does not have at all: the
				// transparent pixels a resource pack keeps inside a cutout
				// sprite, of which a door's window is one. The alpha read there
				// is zero, the alpha test throws the fragment away, and both
				// symptoms land in the same band - a point of fine grain per
				// pixel, because where the ray lands moves with the view, and
				// sky through the middle of a solid surface. That band is
				// exactly the texels whose own height sits below the reference
				// height, which is the seams, the frame edges and the border of
				// the window, and it is also the only place the march runs at
				// all: a texel at the reference height returns before the march
				// starts, which is why the flat parts of the same surface stay
				// clean.
				//
				// So a sample that would fail the test is retaken at the
				// coordinate the fragment arrived with. A fragment is inside
				// opaque material by construction - it is drawn from that texel
				// - so it stays opaque, and what it gives up is the
				// displacement it could not have shown anyway, there being no
				// material at the point the ray chose. The cost is one fetch,
				// and only for the fragments that would otherwise be discarded:
				// a surface with no transparent texel in it never enters the
				// branch.
				//
				// Sundial and Mellow both sample the albedo at the displaced
				// coordinate and both alpha test what they get - which is where
				// this march came from, and where this guard does not - so this
				// is a departure from the reference rather than a port of it.
				//
				// Written against alphaTestRef rather than against zero on
				// purpose: in a program whose alpha test is off the reference is
				// zero, so the branch cannot be taken there, and nothing changes
				// for a surface that was never cut out.
				// Fetched with the gradients of the undisplaced coordinate,
				// not with implicit ones. The material maps already protect
				// themselves this way (PBR_MATERIAL_MAX_LOD in
				// PbrMaterialGradients) and gtexture does not: a mip level taken
				// from a coordinate that is not smooth from pixel to pixel can
				// climb, and a high mip blends across the sprite's edge into the
				// atlas gutter, whose transparent black is both the black
				// speckle and the semi-transparent edge. Holding the level to
				// the one the undisplaced coordinate asks for is what removes it.
				vec4 baseTexture = textureGrad(gtexture, surfaceTexCoord, dFdx(texcoord), dFdy(texcoord));

				#if defined(PBR_PARALLAX) && defined(PBR_SURFACE)
					// The retake the note above describes, and the two conditions
					// on it are both about asking for it only where there is a
					// displacement to retake from.
					//
					// The comparison is against pbrTexCoord rather than against
					// surfaceTexCoord because the two are not the same thing in
					// the program that draws rain: weather tiles the coordinate
					// after the material path has had its say, and that is not a
					// displacement - retaking the sample at the untiled coordinate
					// there would rewrite the rain's own transparency.
					//
					// The test itself is written as the alpha the fragment is
					// about to be drawn with, which is what the alpha test below
					// compares, rather than against alphaTestRef alone: surfaceColor
					// is the tint and the light that have been folded in and not
					// yet the sampled texture, so multiplying by it makes this the
					// same number the discard will look at.
					if (pbrTexCoord != texcoord
						&& baseTexture.a * surfaceColor.a < alphaTestRef) {
						baseTexture = textureGrad(
							gtexture,
							texcoord,
							dFdx(texcoord),
							dFdy(texcoord));
					}
				#endif

				surfaceColor *= baseTexture;
		#if defined(TRANSLUCENT)
			}
		#endif
	#endif

	#if SURFACE_COLORS == NONE
		surfaceColor.rgb = vec3(1.0);
	#elif SURFACE_COLORS == VERTEX_COLOR && !defined(COLORWHEEL)
		surfaceColor.rgb = tinting.rgb;
	#elif SURFACE_COLORS == WORLD_POSITION
		// In this case, we only care about the offset of the camera position
		// relative to the block grid. Then, offsetting with the normal vector
		// gives us consistent results for the positions that exactly on the
		// grid.
		vec3 worldPosOffset = fract(cameraPosition) - 0.025 * worldNormal;
		surfaceColor.rgb = fract(cameraRelativePos + worldPosOffset);
	#elif SURFACE_COLORS == WORLD_NORMAL
		surfaceColor.rgb = 0.5 * worldNormal + 0.5;
	#endif

	// BATCH 805: THE DISTANT WATER PROGRAM NO LONGER DECIDES THAT EVERYTHING IT
	// DRAWS IS WATER.
	//
	// What stood here was `materialID = WATER;` unconditionally, under a TODO that
	// said "for now, we make all water fully reflective with Distant Horizons". The
	// intent was to give the mod's water a full reflection, and the way it was
	// written gave that to every fragment the program draws - including the mod's
	// ICE and GLASS, which are drawn by the same `dh_water` program because the mod
	// puts its translucents in one pass. So a pane of ice on distant terrain was
	// shaded as water: no texture of its own, the water's colour, the water's
	// reflection, the water's wave normal. The author reported exactly that.
	//
	// The material is now left as the vertex stage decoded it, and only the
	// fragment that really is water gets the treatment. That is the whole fix: the
	// assignment was the bug, not the reflection it was reaching for.
	//
	// ⚠️ The `#else` below is the ordinary translucent path and it is what ice and
	// glass now take. It reads `surfaceColor` from the block's own texture, which
	// this program does not have (`NO_GTEXTURE`) - so the branch that samples
	// gtexture is already compiled out, and what is left is the tint the vertex
	// stage supplied. That is the same thing the mod's own terrain gets.
	#if defined(NO_GTEXTURE) && defined(TRANSLUCENT) && defined(DH_TERRAIN)
		if (materialID == WATER) {
			surfaceColor = vec4(0.0);
			reflectionStrength = 1.0;
		}
	#else

	// Reduce alpha of weather (rain, snow) for better visibility
	//
	// Note: using #if defined instead of #ifdef to prevent this from being
	// picked up as a shader configuration option.
	#if defined(WEATHER)
		surfaceColor.a *= 0.5;

		// Rain drop width.
		//
		// The rain texture is a grid of drops with the gaps already painted in
		// as transparency, so the only way to thin a drop without new art is to
		// take another bite out of its alpha. The bite is a repeating band that
		// keeps the middle of every texel of the sprite, RAIN_DROP_SIZE wide as
		// a fraction of the drop - at 1.0 the band is the whole texel period and
		// nothing is removed.
		//
		// The band is measured in the tiled coordinate, so scaling it by
		// RAIN_DROP_AMOUNT is what keeps the drops the same thickness on screen
		// when the tiling above packs more of them into the same quad.
		#if !defined(NO_GTEXTURE)
			float weatherDropTexels = weatherSpriteScale.x * textureSize(gtexture, 0).x;

			// The band is a fraction of the texel period, `RAIN_DROP_SIZE` of it, so half of it
			// is the distance from the middle of the texel that the band reaches.
			float weatherDropBand = clamp(RAIN_DROP_AMOUNT * RAIN_DROP_SIZE, 0.0, 1.0);
			float weatherDropHalfWidth = weatherDropBand * 0.5;

			// Where this fragment sits inside its texel, as a distance from the middle of it:
			// 0 is the centre, 0.5 is the seam.
			float weatherDropAxis = abs(fract(weatherDropTexels * weatherRainCoord.x) - 0.5);

			// One screen pixel, in the units the axis above is measured in - which is exactly
			// what the derivative gives.
			//
			// ⚠️ THE WRAP IS HARMLESS. `fract` makes the derivative meaningless on the one pixel
			// that straddles the seam, and that pixel sits at the axis's maximum, where the mask
			// is zero for every band narrower than the whole period; the one case that keeps it
			// is answered by the `>= 1.0` branch below.
			float weatherDropPixel = max(fwidth(weatherDropAxis), 1.0 / 512.0);

			// ⚠️ THE EDGE IS SMOOTH, AND THE FEATHER IS ONE PIXEL RATHER THAN A FRACTION OF THE
			// BAND. A hard `step()` is a discontinuity by construction - that is the hard pixel
			// that could be seen - and a feather proportional to the band would leave a band a
			// tenth of a texel wide as hard as a wide one. One pixel is the width of the thing
			// that can actually show an edge, so it is the only honest unit here.
			//
			// ⚠️ AND A BAND NARROWER THAN A PIXEL FADES INSTEAD OF BREAKING. RAIN_DROP_SIZE's
			// bottom settings ask for a band a tenth of a texel wide, which is a fraction of a
			// pixel at any ordinary distance; a hard test then keeps whichever fragments happen
			// to land inside it and drops their neighbours, which reads as a dashed line. Scaling
			// by the band's width in pixels turns that into one continuous line at a fraction of
			// the alpha - the faint line that was asked for - and it is also what keeps distant
			// rain from shimmering.
			float weatherDropMask = weatherDropBand >= 1.0
				? 1.0
				: (1.0 - smoothstep(
						weatherDropHalfWidth - weatherDropPixel,
						weatherDropHalfWidth + weatherDropPixel,
						weatherDropAxis))
					* clamp(2.0 * weatherDropHalfWidth / weatherDropPixel, 0.0, 1.0);

			// A sprite of no width gives no texel period to measure the band in,
			// and the band then collapses to a constant that happens to sit on
			// the discard side for every value of the two options below 1.0 -
			// which is a whole world of rain disappearing at once because one
			// option moved, and that is exactly what was reported. When the
			// width of the sprite is unknown there is nothing to measure a drop
			// against, so nothing is taken away.
			surfaceColor.a *= weatherIsRain && weatherDropTexels > 0.5
				? weatherDropMask
				: 1.0;
		#endif

		// ⚠️ A DROP'S COLOUR IS THE SKY IT TRANSMITS, AND THAT IS SET AFTER THE LIGHTING
		// (batch 924). What stood here was the particle's own colour with its saturation mixed
		// and the sky's hue multiplied into it - and then the whole thing was lit like a
		// surface, which in rain is a dark surface (the sun is dimmed and the lightmap is the
		// weather quad's own, in whatever shade the column stands). The author's report is the
		// arithmetic of that: the drops came out BLACK against a bright overcast, which is the
		// opposite of the semi-transparent water the reference packs draw - Bliss does not draw
		// a drop at all, it brightens the finished picture wherever one is, and Sundial writes
		// the drop into a mask and adds it in a later pass. Both of those are "a drop shows the
		// light behind it", and neither can come out darker than the scene.
		//
		// This path can only choose a colour and an alpha, so it chooses the colour the drop is
		// a window onto - the sky along the view direction, which is what b907's tint was
		// already reaching for, now as the colour rather than as a factor - and lets the alpha
		// do the transparency. Setting it after the lighting, rather than before, is the whole
		// fix: nothing downstream may multiply it by a surface's light any more.
		//
		// The flash of a strike comes with it: SkyColor carries it (batch 894 puts it at the two
		// Overworld returns of SkyColorWithEndAxis), so the explicit term b907 added is gone
		// with the lighting, and `LIGHTNING_FLASH = 0` still removes it from the drops as it
		// removes it from everything else.
	#endif

	#endif
	
	#if defined(MIX_ENTITY_COLOR)
		// Apply hurt flash / tnt flash on entities.
		surfaceColor.rgb = mix(
			surfaceColor.rgb, entityColor.rgb, entityColor.a);
	#endif

	#if !defined(SKIP_ALPHA_TEST)
		// Run the alpha test immediately to avoid shading fragments
		// that would fail the alpha test.
		// 
		// There's no penalty to running it early as we have to run it
		// either way, but if it lets us skip a whole block of pixels
		// (think player shoving their camera into a block of leaves),
		// then maybe we will get a little boost!
		// 
		// Ideally, this helps us save on memory bandwidth when
		// and sampling the shadowmap as well as overall TMU load.
		//
		// Note: Even if you discard, you must also explicitly
		// return or else shader execution will continue with
		// some drivers (NVIDIA).
		//
		// - https://community.khronos.org/t/use-of-discard-and-return/68293/3
		// - https://community.khronos.org/t/probable-nvidia-glsl-compiler-bug/66129/2
		//
		// > An implementation might or might not continue executing the shader,
		// > but it is guaranteed that there is no effect on the framebuffer.
		//
		// The reason why is likely - "Non-uniform_flow_control":
		// https://wikis.khronos.org/opengl/Sampler_(GLSL)
		//
		// You cannot retrieve implicit derivatives (dFdx / etc) or sample with
		// mipmapping after this location if any of the materials you render are
		// subject to alpha testing.
		// The test is on the alpha this fragment is about to be drawn with, which
		// is the alpha of the retaken sample where the height field displaced the
		// coordinate - see the base texture block above, which takes the sample
		// this test would have thrown away back at the coordinate the fragment
		// arrived with. A fragment is therefore never discarded for a texel the
		// ray chose rather than for the one it was drawn from.
		if (surfaceColor.a < alphaTestRef) {
			discard;
			return;
		}
	#endif

	// Because of the significant difference in style between Distant Horizons
	// terrain and vanilla terrain, to avoid significant pop-in we need to fade
	// between the two.
	//
	// Distant Horizons has a feature called "overdraw", where it will draw
	// distant terrain even within the vanilla render distance, which gives us
	// the opportunity to fade between vanilla and distant terrain.
	//
	// However, one challenge is that we do not have the straightforward ability
	// to use translucency (alpha blending) to implement this fade. As a result,
	// we need to resort to alternatives, in this case, stippling.
	//
	// To remain seamless, this fade progresses in 5 stages as we get farther
	// from the camera:
	//
	// 1. Vanilla terrain only
	// 2. Fading in distant terrain
	// 3. Distant terrain and vanilla terrain both visible
	// 4. Fading out vanilla terrain
	// 5. Distant terrain only
	//
	// We cannot trivially fade in distant terrain at the same time as we fade
	// out vanilla terrain, as otherwise we would end up with holes where the
	// vanilla and distant terrain have different geometry.
	//
	// TODO: (3) does not work with non-fancy translucents, which get double
	// blended! It only works with opaques! This breaks Retro / vanilla water.
	//
	// TODO: These thresholds were iterated on before I discovered and fixed a
	// bug causing a discontinuity in cameraRelativePos between DH and non
	// DH terrain, so they should be redone.
	float fragDistance = length(cameraRelativePos);

	#if (!defined(AFTER_DEFERRED) || defined(FANCY_TRANSLUCENTS)) \
		&& defined(DISTANT_HORIZONS)
		float stipple = Bayer8(gl_FragCoord.xy);

		#if defined(DH_TERRAIN)
			if (smoothstep(far - 8, far - 6, fragDistance) <= stipple) {
				discard;
				return;
			}
		#elif defined(DISTANT_HORIZONS)
			if (1.0 - smoothstep(far - 2, far, fragDistance) <= stipple) {
				discard;
				return;
			}
		#endif
	#elif defined(DH_TERRAIN)
		surfaceColor.a *= smoothstep(far - 5, far - 3, fragDistance);
	#elif defined(DISTANT_HORIZONS)
		surfaceColor.a *= 1.0 - smoothstep(far - 2, far, fragDistance);
	#endif

	vec4 fragmentColor = vec4(vec3(0.0), surfaceColor.a);

	// Apply sRGB to linear conversion
	//
	// We do this after multiplying texture color with vertex color
	// and after including entity color (if applicable) as to mimic
	// Minecraft, as it does the same multiplications (incorrectly)
	// in sRGB color space.
	surfaceColor.rgb = SrgbToLinear(surfaceColor.rgb);

	// The color of the light this block gives off, if it is a light source, for
	// the bleed pass to spread onto the surfaces around it. Left black for
	// everything that is not a light source, which is what the pass reads as
	// "nothing glows here".
	vec3 emitterColor = vec3(0.0);

	// Skip all these lighting calculations if we are going to throw away the
	// result anyhow.
	#if defined(SKIP_ALPHA_TEST)
		if (fragmentColor.a > 0.01) {
	#endif
		#ifdef PBR_SURFACE
			// This is the first point at which the surface color is final, so
			// it is where albedo-based metals pick up their reflectance.
			pbr = PbrResolveAlbedo(pbr, surfaceColor.rgb);

			// BATCH 773: THE HELD ITEM'S METALNESS IS NO LONGER HALVED.
			//
			// This multiplied it by 1 - PBR_HAND_METAL_DIFFUSE, which is 0.5, and
			// the reason was that the hand had no environment reflection at all:
			// both halves of it were refused, so a metal held item had nothing to
			// show and was black, and it kept half its diffuse response to
			// compensate.
			//
			// That is no longer true. The hand traces for itself (batch 629), it
			// draws its direction from the visible-normal cone (772) and it samples
			// by LOD (770), so a metal held item has a reflection to show. Halving
			// the metalness on top of that halves the highlight and the reflection
			// with it, which is the author's "loss of gloss".
			//
			// `handMetalness` is kept because the reflection weight below reads it,
			// and it is now the material's own value rather than an adjusted one.
			#if defined(PBR_HAND_ITEMS)
				float handMetalness = pbr.metalness;
			#endif

			// Hand the material on to the environment reflection, which the
			// deferred pass applies. Set after the albedo is resolved so that a
			// metal reflects with the colour it actually has.
			//
			// The normal goes through PbrVisibleNormal on the way out, which
			// pulls a mapped normal back towards the face it is painted on as it
			// turns past the eye. A bevel texel that faces away from the viewer
			// otherwise reflects at full Fresnel along a ray that points into the
			// floor, and that is the line the colour of the sky along every block
			// edge: see the note on the function, and BATCH_LOG b621 section 31.
			// Only where the reflection exists. reflections.glsl is included
			// under this same pair of options - see its include at the top of this
			// file - so with both off the function is not there to call, and the
			// state with both off is reachable: the sky half is off by default and
			// the screen-space half is on, so turning the screen-space half off is
			// exactly it.
			//
			// That combination compiled nowhere in this project's own checks: the
			// shipped configuration has PBR_SSR on, so the default run never saw
			// it, and the check that would have - a run with PBR_SSR forced off -
			// was the one not run alongside this change. It was found in game, as a
			// C1503 on PbrVisibleNormal in every terrain program.
			#if defined(PBR_SSR)
				reflectionNormal = PbrVisibleNormal(
					pbrNormal,
					worldNormal,
					normalize(-cameraRelativePos));
			#else
				// Nothing reads the material buffer with both off, so the value
				// written is the unadjusted normal it always was.
				reflectionNormal = pbrNormal;
			#endif
			reflectionRoughness = pbr.roughness;
			reflectionF0 = pbr.f0;
			reflectionMetalID = pbr.metalID;

			// ⚠️ ENTITY MATERIAL IS NEUTRAL AGAIN (b947), AND THIS TIME THE REASON IS NAMED.
			//
			// b934 found the real cause of the black sprites and fixed it here - correctly, but
			// for a reason it could not yet state. b943 gave the material back to every entity
			// program so that a mob drawn with a real labPBR material could reflect again (the
			// author's report was that entity reflections had gone quietly dead), and the black
			// came back within a few batches. The author's report is b947's starting point.
			//
			// ⚠️ AN ENTITY PROGRAM HAS NO MATERIAL IT CAN TRUST, AND now there are two distinct
			// ways that goes wrong:
			//
			//   - gbuffers_entities_translucent takes PBR_MATERIALS_ANY_TEXTURE, which reads the
			//     material out of the surface's OWN texture. A mob texture carries a `_s` map
			//     beside it; a charged creeper's aura does not, so the aura's own bright pixels
			//     BECOME the material, and a bright pixel is a smooth pixel.
			//   - gbuffers_entities takes PBR_ATLAS, whose decode remaps the texcoord through the
			//     BLOCK atlas. An entity draw is not in the block atlas, so what it samples is a
			//     random texel of the specular map - smooth for a large part of it.
			//
			// ⚠️ b954 READ THE LOADER AND THOSE TWO ARE NOT WHAT IT DOES (both bullets describe the
			// material sampler as a fixed atlas; it is not - see the b954 paragraph below, where the
			// sampler is shown to follow the bound albedo). They are left in place because they are
			// what the batch concluded at the time rather than a claim that still stands, and because
			// the picture they describe - a smooth material arriving where the pack cannot vouch for
			// one - is still the thing the three ids below are there to prevent.
			//
			// Either way the effect can decode as a mirror. A mirror refuses nothing, the dry gate
			// goes to one, and composite1's `resolved * (1 - weight) + reflection` replaces the
			// whole pixel with a reflection of a surface that is not there: a black blob in the
			// shape of the effect, in patches that follow which texel was sampled.
			//
			// The wet share is already zero on these pixels (colortex2.a, b943) - what kept the
			// black possible was the DRY gate, i.e. the material itself. The emissive test below is
			// a second belt, not the fix: `pbr.emission` is forced to zero at alpha >= 0.999
			// (PbrDecode), so a fully opaque sprite would not have been caught by it.
			//
			// ⚠️ BATCH 954 NARROWS THIS FROM "EVERY ENTITY" TO THREE IDS, AND THE AUTHOR SAID WHY.
			//
			// b947's answer was to stop giving an entity a material at all, and the price it stated was
			// that no entity gets a deferred reflection again. The author's instruction is the opposite
			// trade: everything should reflect, except the four surfaces known to go wrong - the charged
			// creeper's aura, lightning, the wither's armour shell and the dragon's death rays.
			//
			// Two of those four are not decided here. Lightning and the dragon's rays are drawn by
			// gbuffers_lightning, which writes no material buffer at all and now also marks its own
			// pixels as too rough for the trace to accept - see that program. The other two are entity
			// ids, because a charged creeper's aura and the wither's shell are second passes over an
			// entity and the loader reports the same id for both passes:
			//
			//   entityId 3001  creeper          (the aura and the body are the same id)
			//   entityId 3002  wither           (the invulnerability shell)
			//   entityId 3003  experience_orb   (a light source with no surface; SPBR ships it a `_s`
			//                                    map, so without this it would take a mirror)
			//
			// ⚠️ AND NOTHING ELSE. Every other entity keeps the material it decodes now, which is what
			// gives a mob a reflection when the resource pack ships it an `_s`. What that material is
			// when the pack ships nothing is still safe, and that is the whole reason this narrowing is
			// allowed at all: the loader binds the PBR samplers from the albedo that is CURRENTLY bound
			// (MixinGlCommandEncoder#iris$setupState -> onSetAlbedoTex), so a sprite with no `_s` beside
			// it decodes from a one-texel transparent black default - which PbrMissingSpecular rejects,
			// which falls back to PBR_DEFAULT_ROUGHNESS 0.5, whose smoothness gate is exactly zero. A
			// mob with no material data still reflects nothing, and it gets there by arithmetic rather
			// than by being excluded here.
			//
			// The three ids are the ones `_chain/_check_entity_alpha.ps1` watches: it fails the chain if
			// any of the three assignments below appears outside an `entityId ==` branch.
			#if defined(MIX_ENTITY_COLOR)
				if (entityId == CREEPER_ENTITY_ID
					|| entityId == WITHER_ENTITY_ID
					|| entityId == EXPERIENCE_ORB_ENTITY_ID) {
					reflectionRoughness = 1.0;
					reflectionF0 = vec3(0.0);
					reflectionMetalID = 0.0;
				}
			#endif

			// Surfaces drawn by the translucent pass have their own reflection
			// path in TranslucentLighting, which reflects the world as well as
			// the sky. Leaving them with no material here is what keeps the same
			// environment from being reflected twice, from two different places.
			#if defined(TRANSLUCENT)
				reflectionRoughness = 1.0;
				reflectionF0 = vec3(0.0);
				reflectionMetalID = 0.0;
			#endif

			// Everything drawn after the deferred pass is left out for a
			// sharper version of the same reason. Four programs define
			// AFTER_DEFERRED - water, Distant Horizons water, Colorwheel's
			// translucents and the translucent entities - and the first three
			// were already neutral here through the #if defined(TRANSLUCENT)
			// above, because all three also define TRANSLUCENT. The translucent
			// entities were the one that did not, and they are where the
			// third-person player is drawn: a player is a translucent entity, so
			// the player, its armour and whatever it holds arrive here rather
			// than at gbuffers_entities the way a mob does.
			//
			// What goes wrong without it is not a wrong reflection but a
			// reflection of nothing: colortex4 - the picture of the world the
			// hand's reflection reads, written each frame by the deferred pass
			// (/program/post/copy_and_fog.fsh, included by deferred.fsh) and by
			// then already overwritten with this frame's geometry - is copied
			// during the deferred pass, and
			// the deferred pass is over by the time any of this geometry is
			// drawn. So the surface is in the depth buffer the ray marches and
			// not in the colour buffer it samples: the ray meets the surface
			// itself, and takes the colour of whatever is standing behind it.
			// A held item in third person showing the scene through itself is
			// exactly that, and it is what a held item and a held block differ
			// by - a block goes to gbuffers_entities and is drawn before the
			// copy is taken.
			//
			// There is nothing to give them instead. The trace would need a
			// depth buffer with the entities left out and a colour buffer with
			// them left in, and neither exists - the hand's reflection has the
			// first of those in depthtex2 and no need of the second, which is
			// why it could be done there and cannot be done here.
			#if defined(AFTER_DEFERRED)
				reflectionRoughness = 1.0;
				reflectionF0 = vec3(0.0);
				reflectionMetalID = 0.0;
			#endif

			// The hand is left out of the environment reflection for a reason of its
			// own: it is not part of the world that reflection is built from.
			//
			// The hand is a quad hanging in front of the camera, a foot from the eye,
			// with nothing behind it that the reflection pass can see. Both halves of
			// that pass therefore produce something that is not a reflection:
			//
			// - The traced ray marches the world's depth buffer, which at these
			// pixels holds the hand itself and at the pixels around them holds
			// the world. It finds the world standing behind the item and paints
			// that onto the item.
			// - The sky reflection needs no depth at all. The item faces the
			// camera, so its mirror direction points back past the eye, and the
			// sky that lands on it is the sky behind the player.
			//
			// Either one leaves a held item showing the scene through itself - which
			// is what a material on a held item looked like it was doing - and turning
			// both off is the only configuration that reads correctly, so both are
			// off here.
			//
			// Nothing else is given up: the material still has its normal, its
			// roughness, its ambient response and the highlight the sun puts on it.
			// What is dropped is the part of the environment a fragment that sits
			// outside the world cannot reflect.
			#if defined(PBR_HAND_ITEMS)
				reflectionRoughness = 1.0;
				reflectionF0 = vec3(0.0);
				reflectionMetalID = 0.0;
			#endif
		#endif

		SurfaceFragment surface = SurfaceFragment(
			// Where this fragment sits relative to the camera. The shadow map and
			// the held light read it; the coloured light field does NOT - it reads
			// fieldWorldPos below, because this value carries the view bobbing's
			// translation and the field is anchored to world blocks. See the note
			// on SurfaceFragment.fieldWorldPos.
			cameraRelativePos,
			// The coloured light field's sample position, from the vertex stage.
			// It is the same value as cameraRelativePos above whenever the view is
			// not bobbing, and it is the one that stays put when it is. See the
			// note on SurfaceFragment.fieldWorldPos.
			fieldWorldPos,
			#if defined(REAL_TIME_SHADOWS)
				// The projected shadowmap position to sample from.
				shadowPos,
				#if defined(COLORED_SHADOWS)
					// The same position without the normal offset, for the
					// coloured-shadow buffer. See the note where it is written in
					// /program/world/lit.vsh.
					shadowPosUnbiased,
				#endif
			#endif
			// The linear RGB color of the surface at this position, including
			// all AO and tinting.
			surfaceColor.rgb,
			// The predefined material ID of this fragment.
			materialID,
			// The normal vector of the surface where this fragment is, in
			// world-space.
			#ifdef PBR_SURFACE
				// The normal-mapped normal, so that ambient lighting, direct
				// lighting and the subsurface scattering decision all agree
				// with the surface detail that is actually visible.
				pbrNormal,
			#else
				worldNormal,
			#endif
			// The geometric normal, which is the same on both branches: the
			// coloured light field is sampled along it, and which neighbouring
			// voxel is air is a property of the block's geometry rather than of
			// the shading detail painted on its surface. See the note on
			// SurfaceFragment.geometricNormal.
			worldNormal,
			// Where this fragment sits in the lightmap, which is where the
			// color of its block light comes from.
			lightMap,
			// The sky light strength, where 1 is light level 15 and 0 is no
			// light.
			skyLight,
			// The block light strength, where 1 is light level 15 and 0 is no
			// light.
			LightMapToLight(lightMap.x),
			// The held light strength, where 1 is light level 15 and 0 is no
			// light.
			HeldLightStrength(cameraRelativePos)
		);

		#ifdef PBR_SURFACE
			// The camera sits at the origin of camera-relative space, so the
			// view direction is simply the direction back towards the origin.
			vec3 viewDirection = normalize(-cameraRelativePos);

			fragmentColor.rgb = DiffuseLighting(surface, pbr, viewDirection);

			// The reflection a held item is given, which is the one the world's
			// surfaces are given: the same direction, the same Fresnel, the same
			// smoothness gate, the same strength, and the same trace. See the
			// notes on the two buffers at the top of this file for what it is
			// traced against and why those and not the world's.
			//
			// It is applied here rather than in the deferred pass because the
			// deferred pass cannot tell the hand from the world - it must refuse
			// the hand - and because this is the one point in the frame at which
			// the item is known to be the item.
			//
			// What stood here two batches ago was a sky term with no trace
			// behind it, and it read as a wash of pale sky over the item: a
			// held item shows its faces to the camera, and a face turned towards
			// the eye reflects whatever is behind the player. The trace is what
			// answers that. The faces whose reflected ray leaves the item are
			// given the world; only the ones that genuinely point back past the
			// eye are left with the sky, which is what a mirror held up in front
			// of you would show as well.
			#if defined(PBR_HAND_ITEMS) && defined(PBR_SSR)
				// The camera sits at the origin of view space, so the item's
				// view position is its camera-relative position turned out of
				// the world's axes - the transpose of the matrix the geometry
				// was drawn with, which for a rotation is its inverse.
				mat3 handView = mat3(gbufferModelView);
				vec3 handViewPos = handView * cameraRelativePos;

				// The reflected direction, in view space - the space the depth
				// buffer the ray is marched through is in. The normal and the
				// view direction are both world-space, so what comes back is
				// turned out of the world's axes by the same matrix as the
				// position above.
				// BATCH 772: DRAWN FROM THE CONE, NOT THE EXACT DIRECTION.
				//
				// Batch 764 gave the shared reflection a visible-normal draw around
				// the exact direction, so a rough surface reflection spreads over its
				// cone rather than being a sharp picture of one direction. The hand
				// traces for itself and was never given it, so its reflection stayed
				// pinned - the author report that the hand has no VNDF.
				//
				// The noise is Bayer8 of the fragment, the same spatial dither the
				// rest of this file uses, so the cost is zero and the two paths stay
				// correlated with the world one.
				//
				// BATCH 783: DRAWN PBR_SSR_SAMPLES TIMES, LIKE THE WORLD'S PATH.
				// The cone is a range and one draw is one sample of it; the note
				// on the option in pbr.glsl has the reasoning. The hand traces
				// with Raytrace rather than ScreenSpaceRaytrace, so the loop is
				// written out here rather than shared - but the contract is the
				// same: average the hits, and a pixel with no hit keeps what it
				// already had.
				//
				// BATCH 786: AND IT IS BEHIND PBR_ROUGH_REFLECTION, like the
				// world's. With the switch off this runs once over the exact
				// mirror direction, which is what the pack had before batch 764.
				#ifdef PBR_ROUGH_REFLECTION
					const int handSamples = PBR_SSR_SAMPLES;
				#else
					const int handSamples = 1;
				#endif

				vec3 handEnvironment = vec3(0.0);
				float handHits = 0.0;

				// Kept outside the loop for the sky fallback below, the way the entity path does:
				// every draw is a sample of the same cone, so the last one is as good a direction
				// as any to look up in.
				vec3 handViewReflected = vec3(0.0, 0.0, 1.0);

				for (int sampleIndex = 0; sampleIndex < handSamples; sampleIndex++) {
					#ifdef PBR_ROUGH_REFLECTION
						handViewReflected = handView * PbrReflectionDirectionJittered(
							pbrNormal,
							viewDirection,
							pbr.roughness,
							PbrReflectionNoisePair(float(sampleIndex)));
					#else
						handViewReflected = handView * PbrReflectionDirection(
							pbrNormal,
							viewDirection);
					#endif

					vec2 handHitPos;
					vec3 handHitViewPos;

					// Batch 1043: gbuffers_hand is drawn before deferred3, so the
					// half-resolution SSR source c12 is not written yet in this
					// program. The hand trace stays on native full-res depthtex2,
					// half-res flag false - the one general SSR exception besides
					// the DH/Voxy own-depth paths and refraction (which is not SSR).
					if (Raytrace(
						false,
						ivec2(0),
						depthtex2,
						gbufferProjection,
						gbufferProjectionInverse,
						handViewPos,
						handViewReflected,
						vec2(0.5, 1.0),
						handHitPos,
						handHitViewPos
					) && length(handHitViewPos) > length(handViewPos)) {
						// Faded out near the edge of the screen, where the ray is
						// about to leave the buffer and there is nothing left to
						// find. The world's reflection does the same, for the same
						// reason, and with the same width.
						vec2 handHitAbs = abs(handHitPos * 2.0 - 1.0);
						float handHitFade = min(
							1.0,
							(1.0 - max(handHitAbs.x, handHitAbs.y)) / 0.10);

						// BATCH 770: THE HAND IS BLURRED LIKE THE WORLD IS.
						//
						// This sampled with a plain texture(), whose implicit LOD is
						// always 0, so a held item's reflection was the sharp picture
						// however rough the material was - the author's report that held
						// items have no blur where blocks do. The world's formula is
						// PbrReflectionLod in reflections.glsl, and it is shared now
						// rather than copied so the three paths cannot drift apart.
						//
						// pbr.roughness, NOT reflectionRoughness: the latter is 1.0 on
						// this path because the SHARED reflection is switched off for the
						// hand (see the note where it is set), and 1.0 would make the LOD
						// zero - which is what batch 770 did, and why the author reported
						// that the hand still had no blur after it.
						//
						// The material itself is untouched: the hand has its own trace
						// precisely so that it can reflect the world without the shared
						// path painting the scene through it.
						float handLod = PbrReflectionLod(
							pbr.roughness,
							length(handHitViewPos - handViewPos));

						handEnvironment +=
							textureLod(colortex4, handHitPos, handLod).rgb * handHitFade;
						handHits += 1.0;
					}
				}

				// BATCH 921: WHETHER THE TRACE FOUND THE WORLD, ASKED OF THE TRACE.
				//
				// What stood at the sky fallback below was
				// `dot(handEnvironment, handEnvironment) < 1.0e-8` - the sky was used when the
				// AVERAGE OF THE HITS WAS BLACK, which is the same defect batch 725 found on
				// the world's path and fixed there: a gate whose input is the value it gates.
				// "There is nothing to reflect" is a question for the trace, which answers it
				// with a bool; the colour of what was hit is CONTENT, and content is allowed
				// to be zero.
				//
				// b725 fixed only the world's copy of this because there the flag already had
				// a name of its own (`reflectionHitOut`, a parameter of the function it was
				// in). Here the trace's answer is consumed inside the loop - `if (Raytrace(...))`
				// - and never kept, so the pixel-level question was re-derived from the colour
				// instead, and the two paths have disagreed ever since.
				//
				// It is not a smaller version of the same thing because the threshold is
				// tighter (|environment| < 1e-4 here, a luminance floor of 0.02 there): the
				// band only holds hits that are essentially black, which is to say the
				// DARKEST content there is, and what it is answered with is the SKY. The
				// reflected term jumps from the hit's 0.00007 to the sky's 0.15 - a factor of
				// 2165 - and the composition switches from `+=` to `mix` as it does so, so the
				// pixel also stops being an addition. `_chain/_team_bfog/item_reflection_chain_921.py`
				// sweeps it: as shipped the map from hit colour to output is not monotone, and
				// on a pale item it is a 0.15 step instead.
				//
				// TWO PIXELS THAT SHOULD AGREE. With PBR_SSR_SAMPLES at 3, a pixel whose three
				// draws all missed and a pixel whose draws landed on a black surface get
				// opposite answers from the same picture - one keeps the sky, the other keeps
				// nothing - so the artifact is a dither pattern rather than a shape, which is
				// what a neighbouring-pixel disagreement looks like.
				//
				// A MISS IS STILL A MISS, AND IT STILL GETS THE SKY: that is what the note
				// above promises ("a pixel with no hit keeps what it already had") and it is
				// the only thing that changes here.
				bool handTraced = handHits > 0.0;

				if (handTraced) {
					handEnvironment /= handHits;
				}

				// ⚠️ THE HELD ITEM REFLECTS THE SKY, CLOUDS INCLUDED (batch 914). It had no sky term
				// at all: with nothing of the world behind it, a held metal reflected nothing, and
				// nothing is not a colour the eye can tell from "the pack forgot". The note further
				// down records why it was left out - a wash of sky over a dielectric reads as the
				// item going pale - and that argument still holds for a stone pickaxe; it does not
				// hold for the metals that are the reason this path exists. So the term is here, at
				// the same place and with the same exposure gate the entity path uses one screen
				// over, and the material's own weight decides how much of it is visible.
				//
				// ⚠️ THE CONE IS WHAT MAKES IT FOLLOW THE ROUGHNESS, and it is why the cloud layer had
				// to live in the direction rather than in the finished term: a rough held item
				// averages five directions and its clouds blur with the sky, a mirror takes one. The
				// half angle is the GGX alpha, atan(roughness squared), which is the same quantity
				// PbrReflectionLod builds the traced half's blur from.
				// BATCH 921: the trace's own answer, not the environment's brightness. See the
				// note on `handTraced` above - a hit is a hit at any brightness, and only a
				// miss has no world to show.
				//
				// One consequence worth naming: `handHitFade` reaches zero at the very edge of
				// the screen, so a hit there now contributes nothing instead of flipping the
				// pixel to the sky. The fade stays a fade, which is what it is for.
				if (!handTraced) {
					vec3 handWorldReflected =
						mat3(gbufferModelViewInverse) * normalize(handViewReflected);

					#if defined(PBR_ROUGH_REFLECTION)
						float handCone = clamp(
							2.0 * atan(pbr.roughness * pbr.roughness),
							0.0,
							PBR_SKY_REFLECTION_MAX_CONE);
						vec3 handAxis = abs(handWorldReflected.y) < 0.99
							? vec3(0.0, 1.0, 0.0)
							: vec3(1.0, 0.0, 0.0);
						vec3 handTangent = normalize(cross(handAxis, handWorldReflected));
						vec3 handBitangent = cross(handWorldReflected, handTangent);

						handEnvironment = (
							ItemSkyReflection(handWorldReflected)
							+ ItemSkyReflection(normalize(
								handWorldReflected + handTangent * handCone))
							+ ItemSkyReflection(normalize(
								handWorldReflected - handTangent * handCone))
							+ ItemSkyReflection(normalize(
								handWorldReflected + handBitangent * handCone))
							+ ItemSkyReflection(normalize(
								handWorldReflected - handBitangent * handCone))
						) * 0.2;
					#else
						handEnvironment = ItemSkyReflection(handWorldReflected);
					#endif

					// ⚠️ AND ONLY A MATERIAL THAT DECLARES A SPECULAR RESPONSE GETS IT (batch 915).
					// b914 gave every held item the sky, and the author saw the whole item lift by a
					// wash of white - which is exactly what the note on the entity path warned about
					// for dielectrics. Bliss has no wash to fix because its held item reflects
					// through the same deferred specular as the terrain, weighted by the material's
					// own labPBR specular value: a vanilla texture has no `_s` map, its specular is
					// zero, and so it reflects no sky at all. Metalness is the same gate here, since a
					// metal's specular is its own colour and everything else in this pack scales by it
					// anyway - and it is soft, so a half-metal gets half the sky rather than none.
					handEnvironment *= clamp(handMetalness, 0.0, 1.0)
						* (EndSkyDimension() ? 1.0 : PbrSkyExposure(skyLight));
				}

				float handNdotV = max(dot(pbrNormal, viewDirection), 1.0e-4);

				vec3 handWeight = mix(
					PBR_REFLECTIONS_STRENGTH,
					PBR_METAL_REFLECTION_STRENGTH,
					clamp(handMetalness, 0.0, 1.0))
					* PbrReflectionFresnel(
						pbr.f0,
						PbrMetalF82(pbr.metalID),
						handNdotV,
						pbr.roughness)
					* PbrReflectionSmoothness(pbr.roughness, handMetalness);

				// ⚠️ THE SKY REPLACES A SHARE OF THE ITEM, IT DOES NOT GO ON TOP OF IT (batch 916).
				//
				// b914 and b915 both added it - `fragmentColor.rgb += weight * environment` - and the
				// author's report is the arithmetic of that: the item already carries the sky in its
				// own shading, through the lightmap's ambient and through PBR_METAL_DIFFUSE, which is
				// not zero for a metal in this pack. Adding the sky's raw radiance on top counts the
				// same light twice, so a held item is pale in daylight and, at dusk, takes the whole
				// of the sky's colour and goes red. Neither b914's exposure gate nor b915's metalness
				// gate could fix that, because both were deciding HOW MUCH to add and the question was
				// whether to add at all.
				//
				// A reflection is a share of the surface's appearance, not an extra: Bliss mixes
				// (`mix(DarkenedDiffuseLighting, backgroundReflection, backgroundReflectMask)` and
				// then `mix(result, that, F0)`), which is the same thing stated the other way round.
				//
				// ⚠️ AND THE TRACED HALF HAS TO MIX TOO, WHICH IS BATCH 922 (batch 916 kept it
				// additive). The argument above is not about the sky, it is about a REFLECTION, and
				// the author's next report says exactly that: after b921 stopped qualifying the
				// trace by its colour, the held item's reflection of every terrain and entity came
				// out under a grey-white film. The film is the ITEM'S OWN COLOUR - an addition can
				// only raise a pixel, so a hit on something dark adds nothing and the surface keeps
				// its own shading, which on a pale metal is a flat pale wash laid over the whole
				// reflected picture. A mirror has to be able to go DARK, and only a replacement can.
				//
				// So the composition is the world's, and it is the same switch: `composite1.fsh`
				// resolves a reflection as `current * (1 - weight) + environment` under
				// PBR_ENERGY_CONSERVATION and as `current += environment` without it. The held item
				// now takes the same two shapes, which also makes the switch a live dial for this
				// path: an author who prefers the old additive look turns it off and judges it in
				// the menu rather than waiting for a build.
				//
				// The weight is clamped for the same reason the world's is: a mix with a weight
				// above one would extrapolate past the environment. The shipped strengths keep it
				// under one (0.75 at full metalness), so the clamp is inert at the defaults and
				// only stops the sliders from turning a reflection into a light source.
				#if PBR_ENERGY_CONSERVATION
					fragmentColor.rgb = mix(
						fragmentColor.rgb,
						handEnvironment,
						clamp(handWeight, vec3(0.0), vec3(1.0)));
				#else
					fragmentColor.rgb += handWeight * handEnvironment;
				#endif
			#endif

			// An entity drawn after the deferred pass reflects here, the way the
			// hand does, because the deferred pass has already run when this program
			// draws (batch 629). See the declaration at the top of this file for why
			// a dropped item needs it and a mob does not.
			#if defined(AFTER_DEFERRED) && defined(PBR_ENTITIES) && defined(PBR_SSR)
				{
					mat3 entityView = mat3(gbufferModelView);
					vec3 entityViewPos = entityView * cameraRelativePos;

					// BATCH 772: drawn from the cone, for the hand reason above.
					//
					// BATCH 783: and drawn PBR_SSR_SAMPLES times, for the same
					// reason the hand is. The sky fallback below is applied to the
					// AVERAGE, not to each sample: a pixel where some draws hit
					// and some missed is a pixel that reflects the world, and
					// filling the misses with sky before averaging would dilute
					// every reflection by the miss rate.
					//
					// BATCH 786: and behind PBR_ROUGH_REFLECTION, like the other
					// two paths.
					#ifdef PBR_ROUGH_REFLECTION
						const int entitySamples = PBR_SSR_SAMPLES;
					#else
						const int entitySamples = 1;
					#endif

					vec3 entityEnvironment = vec3(0.0);
					float entityHits = 0.0;

					// The last drawn direction, kept for the sky fallback: a pixel
					// where nothing hit still has to be given a direction to look
					// up, and any of the draws will do - they are all samples of
					// the same cone.
					vec3 entityViewReflected = vec3(0.0, 0.0, 1.0);

					for (int sampleIndex = 0; sampleIndex < entitySamples; sampleIndex++) {
						#ifdef PBR_ROUGH_REFLECTION
							entityViewReflected = entityView * PbrReflectionDirectionJittered(
								pbrNormal,
								viewDirection,
								pbr.roughness,
								PbrReflectionNoisePair(float(sampleIndex)));
						#else
							entityViewReflected = entityView * PbrReflectionDirection(
								pbrNormal,
								viewDirection);
						#endif

						vec2 entityHitPos;
						vec3 entityHitViewPos;

						// Batch 1043: a translucent entity is drawn after the
						// deferred array, so the half-resolution SSR depth source
						// colortex12 (written by deferred3 from depthtex1) is
						// available in the same frame here. The trace reads it via
						// RaytraceDepthRead (texelFetch); hit colour still comes
						// from full-res colortex4 and the fade stays full-res.
						if (Raytrace(
							true,
							textureSize(depthtex1, 0),
							colortex12,
							gbufferProjection,
							gbufferProjectionInverse,
							entityViewPos,
							entityViewReflected,
							vec2(0.5, 1.0),
							entityHitPos,
							entityHitViewPos)
							&& length(entityHitViewPos) > length(entityViewPos)) {

							vec2 entityHitAbs = abs(entityHitPos * 2.0 - 1.0);
							float entityHitFade = min(
								1.0,
								(1.0 - max(entityHitAbs.x, entityHitAbs.y)) / 0.10);

							// BATCH 770: THE DROPPED ITEM IS BLURRED LIKE THE WORLD IS.
							//
							// Same defect as the hand above: a plain texture() has an
							// implicit LOD of 0, so a dropped item's reflection was the
							// sharp picture however rough the material was. The formula
							// is PbrReflectionLod in reflections.glsl.
							//
							// pbr.roughness, for the hand reason above: the shared
							// reflection is switched off on this path, so
							// reflectionRoughness is 1.0 and would make the LOD zero.
							float entityLod = PbrReflectionLod(
								pbr.roughness,
								length(entityHitViewPos - entityViewPos));

							entityEnvironment +=
								textureLod(colortex4, entityHitPos, entityLod).rgb
									* entityHitFade;
							entityHits += 1.0;
						}
					}

					// BATCH 921: THE SAME QUESTION AS THE HAND'S, AND THE SAME ANSWER FROM THE
					// SAME PLACE. What follows this was
					// `dot(entityEnvironment, entityEnvironment) < 1.0e-8` - a dark hit read as
					// no hit, which is batch 725's defect and the hand's note above is the
					// whole argument: existence comes from the trace, content is allowed to be
					// zero. A dropped item's reflection is where the author would have seen it
					// first, because the sky it falls back to is not gated by metalness here.
					bool entityTraced = entityHits > 0.0;

					if (entityTraced) {
						entityEnvironment /= entityHits;
					}

					float entityNdotV = max(dot(pbrNormal, viewDirection), 1.0e-4);

					// The same weight the deferred pass would have used, clamped the
					// same way: a surface reflects at most all of the environment it
					// stands in. See the note in environment_reflection.glsl.
					// BATCH 770: THE FLOOR IS GONE, SO PBR_REFLECTION_SMOOTHNESS_MIN
					// HAS ITS VETO BACK.
					//
					// This was max(PbrReflectionSmoothness(...),
					// PBR_ENTITY_REFLECTION_MIN) with the constant at 0.35, so a
					// material the gate rejected outright - the gate returns 0 - was
					// still given 0.35 of the environment. The author's report is
					// that PBR_REFLECTION_SMOOTHNESS_MIN does not control dropped
					// items, and this is why: no setting of it could take the weight
					// below 0.35.
					//
					// The floor was added in batch 625 for the iron golem, whose
					// reflection the gate was cutting off. That is a real case and it
					// is now handled where it belongs - by the gate itself, which
					// halves its zero point for a metal (reflections.glsl:267-268) -
					// so the floor is redundant as well as harmful.
					//
					// The hand never had a floor (see its weight above), so this also
					// makes the two paths agree.
					vec3 entityWeight = clamp(mix(
						PBR_REFLECTIONS_STRENGTH,
						PBR_METAL_REFLECTION_STRENGTH,
						clamp(pbr.metalness, 0.0, 1.0))
						* PbrReflectionFresnel(
							pbr.f0,
							PbrMetalF82(pbr.metalID),
							entityNdotV,
							pbr.roughness)
						* PbrReflectionSmoothness(pbr.roughness, pbr.metalness),
						vec3(0.0),
						vec3(1.0));

					// No sky fallback, for the hand`s reason: a face turned towards
					// the camera reflects what is behind the player, and a wash of sky
					// over an item reads as the item going pale.
					//
					// A metal has almost no diffuse - that is what metalness means - so
					// its appearance is its environment and nothing else. When the trace
					// misses there is no environment here at all, the surface keeps only
					// the fraction of a diffuse a metal has, and it reads as black: an
					// iron sword on open ground, with the sky all round it and no ray
					// landing on the few blocks of ground the screen still holds.
					//
					// The world's reflection never had this gap, because its environment
					// half is the sky model. This is the same half: SkyColor of the
					// reflected direction, the function the deferred pass calls, with the
					// same absence of sun and moon in it (taken out of the sky reflection
					// in batch 623, at the author`s request). Applied only where the trace
					// missed, so a hit is never diluted.
					//
					// The note above says the opposite - no fallback, because a wash of sky
					// over an item reads as the item going pale - and that is still true of
					// a dielectric. It is not true of a metal, which has no diffuse to go
					// pale in the first place.
					// BATCH 770: THE SKY FALLBACK IS GATED NOW, AND THAT IS THE
					// AUTHOR'S NETHER REPORT.
					//
					// This was unconditional, and SkyColor has no Nether branch
					// (environment/sky.glsl:75-94) - it returns the OVERWORLD's
					// atmosphere in every dimension. So a dropped item or a
					// third-person player in the Nether reflected a blue sky that
					// does not exist there, which is the "strange sky reflection"
					// the author reports.
					//
					// The deferred path never had this problem: it scales its sky by
					// PbrSkyExposure(skyLight), and the Nether's skyLight is zero
					// (diffuse.glsl:371 says so, and lightMap.y is level 0 there).
					// This is the same gate, and EndSkyDimension is the same
					// exception the deferred path makes - the End has a sky of its
					// own and no sky light to say so.
					//
					// Both are already in scope: skyLight is computed above, and
					// reflections.glsl is included at the top of this file.
					// BATCH 921: the trace's own answer. See the hand's note above.
					if (!entityTraced) {
						vec3 entityWorldReflected =
							mat3(gbufferModelViewInverse) * normalize(entityViewReflected);

						entityEnvironment = ItemSkyReflection(entityWorldReflected)
							* (EndSkyDimension() ? 1.0 : PbrSkyExposure(skyLight));
					}

					// The composition is the hand's, and the hand's note is the whole argument
					// (batch 922): a reflection replaces a share of the surface, whether what it
					// found was the sky or a piece of the world, and it takes the same switch the
					// world's own reflection takes. What stood here was `mix` for the sky and `+=`
					// for the trace, and the addition is why the reflected world could never come
					// out dark.
					#if PBR_ENERGY_CONSERVATION
						fragmentColor.rgb = mix(
							fragmentColor.rgb,
							entityEnvironment,
							clamp(entityWeight, vec3(0.0), vec3(1.0)));
					#else
						fragmentColor.rgb += entityWeight * entityEnvironment;
					#endif
				}
			#endif
		#else
			fragmentColor.rgb = DiffuseLighting(surface);
		#endif

		#if defined(WEATHER)
			// ⚠️ THE RAIN DROP'S COLOUR, SET WHERE NO LIGHTING CAN REACH IT (batch 924).
			//
			// A drop is transparent water: what a viewer sees through it is the sky behind it,
			// so that - and not a shaded surface - is what this fragment is given. The note where
			// the alpha is decided says why the lighting had to be taken out of this path and
			// what the reference packs do instead; the short of it is that a lit drop in rain is
			// a dark drop, which is what the author reported as black rain.
			//
			// `weatherIsRain` keeps snow out of it: a flake is an opaque thing and is lit like
			// one, which is also what it was before this batch.
			//
			// The sky is read along the direction the fragment is seen in, so the drops take the
			// colour of whatever part of the sky stands behind them - warm at sunset, grey under
			// an overcast - and the brightness multiplier is the note at the constant.
			if (weatherIsRain) {
				fragmentColor.rgb = WEATHER_DROP_BRIGHTNESS
					* SkyColor(normalize(cameraRelativePos));
			}
		#endif

		// Emission, from both of the sources that can provide it.
		//
		// This is added on top of the lighting rather than being part of it: a
		// glowing block looks the same in a cave as it does in direct sunlight.
		// Adding it here rather than at the very end of the shader means that
		// fog, water absorption, and the reflections applied to translucent
		// surfaces all still apply to it, so a glowing block in the distance
		// fades into the fog rather than shining through it.
		#if !defined(COLORWHEEL)
			// Block self-emission, from the light source signal worked out above.
			//
			// Which block this is decides what color its light is, where the
			// block is one we know: a soul lantern burns blue and a torch does
			// not, even though both light their own faces the same way.
			//
			// This is also what the bleed pass spreads onto the surfaces around
			// each source, so it is computed even with self-emission turned off -
			// the two effects are separate, and the mask is only a comparison and
			// a lookup.
			vec3 emissiveColor = LightSourceSurfaceColor(
				materialID,
				surfaceColor.rgb);

			// Only the color of the source matters to the bleed; how bright the
			// bleed ends up is a control of its own, in the pass that applies it.
			emitterColor = emissiveColor * clamp(
				emissive * BLOCK_EMISSION_STRENGTH, 0.0, 1.0);

			#ifdef BLOCK_EMISSION
				fragmentColor.rgb += BLOCK_EMISSION_STRENGTH
					* emissive * emissiveColor;
			#endif
		#endif

		#ifdef PBR_SURFACE
			#ifdef PBR_EMISSION
				// Emission authored by the resource pack, which LabPBR stores in
				// the alpha channel of the specular map.
				//
				// It is weighted by two things, and both of them exist to keep
				// missing or meaningless data from turning a block into a lamp.
				//
				// The first is the same signal the block self-emission above is
				// built on - whether the game's own lighting treats this block as a
				// light source - and it is only applied when
				// PBR_EMISSION_ANY_BLOCK is off. On, which is the default, the
				// alpha channel decides on any block at all, because that is what
				// the channel is for: an ore is not a light source in the game, and
				// a pack that paints a glowing vein into one is asking for exactly
				// this. See the option in pbr.glsl for what turning it off protects
				// against.
				//
				// The second is how much of the pixel the fragment covers, which
				// is LabPBR's rule for cut-out materials: a pack that leaves the
				// gaps in a leaf, or the space around a tuft of grass, at alpha
				// zero is describing holes rather than asking for them to emit.
				float pbrEmission = pbr.emission;

				#ifndef PBR_EMISSION_ANY_BLOCK
					pbrEmission *= emissive;
				#endif

				fragmentColor.rgb += PBR_EMISSION_STRENGTH
					* pbrEmission * surfaceColor.rgb * fragmentColor.a;
			#endif
		#endif
	#if defined(SKIP_ALPHA_TEST)
		}
	#endif

	// ⚠️ AN EXPERIENCE ORB IS SELF-LIT (batch 954).
	//
	// An orb is a light source with no surface: the game hands it the lightmap of wherever it happens to
	// be, so an orb in a cave was being shaded like a rock in a cave - which is what the author asked
	// to stop. The whole of the fix is to give the fragment its own linear albedo instead of the lit
	// result. `surfaceColor` is that albedo and was converted to linear space at the top of main, so
	// EXPERIENCE_ORB_GLOW 1.0 is exactly "the texture's own brightness" - raise it (at the definition)
	// to push the orb over the bloom threshold.
	//
	// Placed AFTER the lighting block and BEFORE the translucent and fog steps, which is what keeps the
	// orb from being a hole in the weather: fog still mixes over it with distance, and the alpha is
	// untouched, so its own transparency and the loader's blend are unchanged.
	//
	// Which program draws an orb is the loader's business and there are two candidates - the entity
	// program this file is in, and `gbuffers_spidereyes` for the emissive render type, which is already
	// fullbright and needs nothing here. See EXPERIENCE_ORB_GLOW for why that is a constant and not an
	// option.
	#if defined(MIX_ENTITY_COLOR)
		if (entityId == EXPERIENCE_ORB_ENTITY_ID) {
			fragmentColor.rgb = surfaceColor.rgb * EXPERIENCE_ORB_GLOW;
		}
	#endif

	#if defined(TRANSLUCENT)
		// Programs with no material data pass PbrNone() and the face normal, so
		// that TranslucentLighting has one shape to compile in every case.
		PbrSurface translucentPbr = PbrNone();
		vec3 translucentNormal = worldNormal;

		#if defined(PBR_SURFACE)
			translucentPbr = pbr;
			translucentNormal = pbrNormal;
		#endif

		// The frame this face has, which a water surface is expressed in.
		//
		// Water needs the real thing rather than an assumed one: its waves are
		// a field that lives in the plane of the face, so the frame decides
		// which way they run across it, and on a face that is not lined up with
		// the world's axes an assumed frame lays them out wrong. The per-face
		// encoding is the only place a frame the geometry actually has can come
		// from - see /lib/encoding/face.glsl.
		//
		// Ice and glass never build a surface of their own - they reflect the
		// material the resource pack authored, against the face normal - so for
		// them this is only kept because the call has one shape.
		mat3 translucentTBN = DecodePerFaceWorldTBN(perFace, worldNormal);

		fragmentColor = TranslucentLighting(
			fragmentColor,
			worldNormal,
			translucentTBN,
			cameraRelativePos,
			viewPos,
			reflectionStrength,
			skyLight,
			materialID,
			translucentPbr,
			translucentNormal
		);
	#endif

	// BATCH 1060 (P2c module 1, native translucent takeover). A native translucent
	// program still compiles APPLY_FOG (lit.fsh:169-171), but in the dry air of the
	// Overworld and the End the volumetric pass now owns that air: raw marches to
	// this surface (or through ice and glass to the opaque one behind, or - b1061 -
	// on to the depthtex1 sky far end when only sky is behind the pane; a pane is
	// never the air endpoint), unifies the pixel as unifiedAir through
	// translucentForeground and is applied once
	// in composite2 (current * volumetrics.a + volumetrics.rgb). Calling the old
	// FogV2 here as well would count the air twice, so it is skipped for those
	// pixels only. The policy and the raw pass's matching predicate live in
	// environment/fog.glsl (FOG_NATIVE_TRANSLUCENT_TAKEOVER / _DRY_AIR).
	//
	// Everyone else keeps the full old block below exactly as it was: wet or lava
	// eye, blindness, Nether and other dimensions, WATER_ABSORPTION_METHOD other
	// than REFRACTION_ASSISTED, VOLUMETRIC_FOG or ATMOSPHERE_FOG off, VOXY and
	// EXTERNALLY_DEFINED_UNIFORMS, the hand and opaque programs. Weather does not
	// define APPLY_FOG. Since b1063 N2 DH_TERRAIN (dh_water) is no longer excluded:
	// it compiles the takeover macro and its old FogV2 is skipped in dry Overworld/
	// End air exactly like the native translucents; the raw pass owns DH air too.
	#if defined(APPLY_FOG)
		bool nativeFogHandedOff = false;
		#if defined(FOG_NATIVE_TRANSLUCENT_TAKEOVER)
			nativeFogHandedOff = FOG_NATIVE_TRANSLUCENT_DRY_AIR;
		#endif
		if (!nativeFogHandedOff) {
			// Determining the fragment distance for fog
			float fogDistance = max(
				abs(cameraRelativePos.y),
				length(cameraRelativePos.xz));

			// FogV2 does not immediately require the sky color, which enables an
			// optimization where we skip the atmospheric fog (requiring the sky
			// color) at low fog strengths.
			float skyFogStrength;
			vec4 fog = FogV2(skyFogStrength, fogDistance, fogDistance, skyLight);

			fragmentColor.rgb = mix(fragmentColor.rgb, fog.rgb, fog.a);

			// FogV2 instead just tells us the amount of sky color to add in to the
			// final fogged fragment color, so we can skip computing the sky color
			// when we do not need to add in any of the sky color.
			//
			// This can actually be quite impactful with the new Minishita sky model
			// and when looking at a lot of water, since we have to compute the sky
			// color twice (once for reflection, once for fog) otherwise and this
			// is basically as if the sky color calculation was twice as fast.
			skyFogStrength *= fog.a;

			if (skyFogStrength > 0.0) {
				vec3 sky = SkyDither(
					gl_FragCoord.xy, 
					SkyColor(normalize(cameraRelativePos)));
				fragmentColor.rgb += sky * skyFogStrength;
			}

			// We also fade away the background (effectively, because we need to
			// blend it with the fog, too) based on the same factor used to fade
			// away the fragment color.
			fragmentColor.a = mix(fragmentColor.a, 1.0, fog.a);

		// The old alpha fade above is deliberately not applied any more for handed-off
		// fragments: it pushed the translucent's own alpha towards 1 so the blend would
		// expose fog instead of the scene behind it. The raw pass now composites the air
		// over the already blended pixel in composite2, so the fragment keeps the alpha
		// its own path chose (premultiplied water, srcAlpha of stained glass).
		}
	#endif

	#if defined(PBR_SURFACE) && PBR_DEBUG != PBR_DEBUG_NONE
		// The material debug view replaces the shaded image entirely, so that it
		// shows the data the resource pack provides rather than something the
		// lighting has already been applied to. The light source mask goes with
		// it, so that the bleed pass does not tint the debug view.
		//
		// Worked out here rather than where the material was decoded, because
		// the emission view also needs the light source signal, and that is only
		// known once the lightmap has been read.
		vec3 pbrDebugColor = PbrDebugColor(
			pbrFrame,
			pbrTexCoord,
			pbr,
			pbrGradients,
			emissive);


		fragmentColor = vec4(pbrDebugColor, 1.0);
		emitterColor = vec3(0.0);
	#endif


	// The buffers this program writes: the shaded color, the sky light the
	// deferred pass reads for refraction and reflections, and the light source
	// mask the bleed pass spreads.
	//
	// The light source mask has to be recorded here rather than recovered from
	// the finished image later: block light in this pack is bright, so a wall
	// lit by a torch is brighter than the torch itself, and no threshold on
	// brightness can tell a light source from the light it casts.
	//
	// Note that this is one fixed list rather than a different list per
	// configuration, as it used to be. Programs that have no use for the sky
	// light - the translucent ones, which run after the only pass that reads it
	// - write it regardless, which costs nothing that anything can observe.
	// Keeping the list the same for every program means the attachments can
	// never disagree with the writes, which is the failure a conditional list
	// risks and which would be very hard to see: the writes would land in
	// whichever buffers the directive happened to name.
	// The selection outline's own colour, when it has one.
	//
	// Overridden here, immediately before the writes, rather than returned
	// early somewhere above - and the reason is the fixed list of attachments
	// this file keeps. A fragment that returned after writing gl_FragData[0]
	// alone would leave the other four buffers holding whatever was in them from
	// the last thing drawn at that pixel: stale skylight, stale reflection
	// material. Letting the shader run to the end and changing only the colour is
	// what keeps every write paired with a value.
	//
	// And the colour is written several times over its own brightness, which
	// is what the bloom turns into the glow - see SELECTION_GLOW_STRENGTH where
	// it is defined, including what it costs.
	// The guard is on the macro's own name, and the macro is defined by the
	// selection box options only when there is something to write - so this block
	// is compiled in the one program that draws lines and dropped in the other
	// fourteen. See where it is defined for why the guard is written this way
	// rather than as a test on that program's flag.
	//
	// ⚠️ AND ONLY THE OUTLINE, WHEN THE SCOPE SAYS SO (batch 989). Same shape as
	// the discard above: the `#if` asks whether this program draws lines at all, and
	// the scope macro answers per fragment, so a hitbox keeps the pack's ordinary
	// shading while the selection box gets the colour.
	#if defined(SELECTION_BOX_OVERRIDE) && defined(SELECTION_BOX_IS_OUTLINE)
		if (SELECTION_BOX_IS_OUTLINE) {
			SELECTION_BOX_OVERRIDE
		}
	#endif

	// ⚠️ THE CREEPER'S AURA IS SOLID, AND SO IS THE WHOLE A TABLE (b952/b953, b957).
	//
	// A charged creeper's aura is the vanilla energy-swirl layer, drawn by the same renderer over
	// the same entity, and Iris maps it to this very program with the same entityId. The author's
	// answer to "you cannot tell them apart" was to stop trying, and then to ask how Sundial manages
	// to make that layer look solid - see the blend note in shaders.properties: it does it by
	// throwing away the additive blend of the whole entity program, with no entity named at all.
	//
	// This pack does both halves. The blend state (b953) makes every entity layer non-additive, and
	// the WHITELIST below adds the second half Sundial does not have: for the entities listed, the
	// fragment's alpha is forced to one, so a layer that used to ghost over the mob becomes a solid
	// shell that is lit once with the mob's own shading.
	//
	// Batch 959 deleted the creeper-lift option that used to sit in this block (see PROGRESS.md under
	// b959). Once the layer is solid it needs no lift, and the option was gated on entityId 3001,
	// which an ordinary and a charged creeper share - so it brightened both. The solid shell is the
	// half the author asked to keep.
	//
	// ⚠️ `entityId` NEEDS `entity.properties` (shipped in b952). Without that file Iris passes -1 for
	// every entity and neither the alpha whitelist nor the A-table range test below ever fires.
	//
	// The list is deliberately short. It is the entities whose extra layer we want flattened, not
	// every entity: making everything opaque would take the slime's outer shell, the player's cape
	// and an enchanted mob's glint with it. To add one, name it in entity.properties and add its id
	// to the comparison - the ids are ours to choose.
	//
	// ⚠️ AND SINCE BATCH 957 IT IS "EVERY A-TABLE ENTITY PLUS THE CREEPER", WHICH IS THE AUTHOR'S
	// ANSWER TO THE TRANSPARENT MOB. `RECON_entity_layers_953.md` sorts every entity into A (one draw
	// call, no extra layer), B (a second translucent or additive layer) and C (no model). The author's
	// instruction is that the whole A table is opaque - which is exactly the set where forcing alpha to
	// one cannot cost a layer, because there is no second layer to lose. The B table stays as it was:
	// its extra layers are the slime's shell, the player's cape, the glint, and those are meant to
	// blend.
	//
	// The A table's ids are a contiguous range in entity.properties (4001..4122) precisely so that this
	// is ONE range test rather than 122 comparisons, and so that "is this an A entity" is a fact about
	// the properties file rather than about a list someone has to keep in step here. The endpoints are
	// the only numbers that reach this file, and both are checked against the properties file by
	// `_chain/_check_entity_alpha.ps1`.
	//
	// ⚠️ CREEPER_ENTITY_ID is defined at the top of the file (batch 954), not here: the reflection
	// material block asks for it long before this point, and a #define has to be visible at its first
	// use. The number itself still lives in entity.properties with the others.

	#if defined(MIX_ENTITY_COLOR)
		// ⚠️ THE A TABLE: OPAQUE, BY RANGE (batch 957).
		//
		// ⚠️ AND SINCE BATCH 958 THE BLEND STATE DOES THE SAME JOB MORE SIMPLY, so read this as intent and
		// as the thing that keeps the rule true if the blend ever comes back. b958 replaced the program's
		// blend with `ONE ZERO ONE ZERO` - because SRC_ALPHA there was multiplying each attachment's RGB by
		// its own alpha and this program keeps payload in three alphas - and with no blending at all,
		// everything drawn here is opaque whatever its alpha says. That makes this write inert today. It
		// stays because it costs one comparison, it is the statement the author asked for, and it is what
		// would keep an ordinary mob solid the day the colour buffer needs blending again (the dragon's
		// death explosion would like it to).
		//
		// The alpha test above has already thrown away the texels the texture paints as holes, so
		// everything still alive here is surface - and a surface with no second layer under it is
		// meant to be solid.
		if (entityId >= A_TABLE_FIRST_ID && entityId <= A_TABLE_LAST_ID) {
			fragmentColor.a = 1.0;
		}

		// The charged creeper, which is B-table: its energy swirl is a second layer over the body and
		// the author asked for that layer to read as a solid shell (b952). The comparison stays on its
		// own rather than joining the range above, because the two reasons are different - one is
		// "there is no layer to lose", the other is "this layer is wanted solid".
		if (entityId == CREEPER_ENTITY_ID) {
			fragmentColor.a = 1.0;
		}
	#endif

	gl_FragData[0] = fragmentColor;

	// The GREEN channel of this buffer is the MEDIUM BOUNDARY MARK (batch 593,
	// corrected in batch 595; widened for native translucents in batch 1060). Red is
	// the sky light and stays what it always was; readers take `.r`, and the mark went
	// into `.g` after an attempt to put it in the ALPHA failed for a reason worth
	// recording: colortex2 used to be R8, a single-channel format with no alpha at
	// all, so the write was silently dropped and every read of `.a` returned 1.0 -
	// making every pixel in the frame look like water and undoing the batch-590 fix
	// for glass. The buffer is RGBA8 now; see the note on its format in
	// /program/post/copy_and_fog.fsh.
	//
	// Why a mark is needed at all: a post stage can tell that a surface is
	// translucent from the depth buffers but not WHAT it is translucent of, because
	// the material is decoded here from the block's own attributes and never reaches
	// a buffer. The volumetric fog has to know where the air medium ends: water is a
	// medium of its own and the air's fog has no business being inside it, while the
	// native translucent entity programs draw a visible surface (player outer skin,
	// armour, dropped items, slimes, colourwheel layers) that the air should stop at.
	//
	// This is how Bliss Shader marks its water too, and its fog reads the mark the
	// same way - see the note at the read in /program/post/volumetric_fog.fsh.
	//
	// What is marked, and what is not: WATER is always 1.0. The two native entity
	// translucent programs write 1.0 only when their old FogV2 is handed off to the
	// raw pass (the same takeover state as environment/fog.glsl's macro below); in a
	// fallback state - wet or lava eye, blindness, Nether, another absorption mode,
	// fog switched off, Voxy/DH build - they write 0.0 and keep the old path exactly
	// as before. Ice, glass, stained glass and Nether portals are deliberately left
	// at zero: light passes through them and the air fog behind them should remain
	// visible (raw walks on to the opaque surface behind, or - b1061 - to the
	// depthtex1 sky far end when there is only sky behind the pane; a pane against
	// sky is not an air endpoint, and unifiedAir still owns it through
	// translucentForeground).
	//
	// BATCH 803: BLUE IS THE MATERIAL ID ITSELF, and it is here because the mark
	// above says whether the air stops here and nothing answered "what is this". The two are
	// not the same question and the difference is the whole of the batch: a pane
	// shaded as GLASS writes 0.0 to green and 6 to blue, while one that has been
	// handed the water material writes 1.0 and 4. The diagnostic view in
	// /program/post/postprocessing.fsh draws blue, so the answer is a number in a
	// screenshot rather than an argument about the code.
	//
	// Divided by 255 because the buffer is eight bits per channel and the ID is a
	// small integer: 4 arrives as 4/255, which the view multiplies back. The
	// division is written here rather than there so that the buffer holds the ID
	// itself and any other reader can take it the same way.
	// BATCH 1060: the green channel is the MEDIUM BOUNDARY mark the raw pass reads.
	// 1.0 where the visible native translucent foreground is a surface the air fog
	// should stop at: WATER (always, as before), and the native AFTER_DEFERRED
	// entity programs (gbuffers_entities_translucent, clrwl_gbuffers_translucent),
	// which write 1.0 only in the exact takeover state their old FogV2 is skipped in.
	// In every other state they keep 0.0, so the raw pass keeps its old opaque-behind
	// march there. Ice, glass, stained glass and portals remain 0.0: the air behind
	// them is still part of the picture and raw walks on to it (or to the depthtex1
	// sky far end when there is only sky behind; b1061: the pane is not an endpoint).
	// DH/Voxy programs are explicitly excluded so
	// module 2 owns their path unchanged.
	float mediumBoundary = materialID == WATER ? 1.0 : 0.0;
	#if defined(AFTER_DEFERRED) && !defined(TRANSLUCENT) && !defined(DH_TERRAIN) && !defined(EXTERNALLY_DEFINED_UNIFORMS)
		#if defined(FOG_NATIVE_TRANSLUCENT_TAKEOVER)
			if (FOG_NATIVE_TRANSLUCENT_DRY_AIR) {
				mediumBoundary = 1.0;
			}
		#endif
	#endif
	gl_FragData[1] = vec4(
		skyLight,
		mediumBoundary,
		float(materialID) / 255.0,
		// ⚠️ "MAY THIS PIXEL TAKE THE RAIN'S WET SHARE" (batch 943). Written as a hard zero until
		// there was anything to put here; the reader is PbrReflectionWeight's fourth argument, by
		// way of composite1. An entity answers no - see the note at the reflection material above.
		#if defined(MIX_ENTITY_COLOR)
			0.0
		#else
			1.0
		#endif
	);

	gl_FragData[2] = vec4(emitterColor, 1.0);

	// The material the deferred pass reflects the environment with: the normal
	// to reflect around, how rough the surface is, and its reflectance. Written
	// for every surface program, with the neutral values from the top of main()
	// wherever there is no material to speak of.
	//
	// These two buffers are paid for whether or not the reflection options are
	// on, which is the price of the fixed list below and cheaper in the end than
	// a list that changes with the options - see the note above.
	gl_FragData[3] = vec4(reflectionNormal, reflectionRoughness);

	// The metal ID rides in the alpha channel of the reflectance, which was
	// written as a hard zero before there was anything to put there. The byte it
	// is divided by is the byte it came from, so the eight-bit buffer carries it
	// without loss - see PbrMetalF82 for what reads it back.
	gl_FragData[4] = vec4(reflectionF0, reflectionMetalID / 255.0);

	// The coloured-light diagnostic. What the two views are for, and how their
	// answers are read together, is written at the option in
	// /environment/lighting/light_volume.glsl; this is only the drawing.
	//
	// An override at the very end rather than an early return: this file's
	// attachment list is fixed, and a fragment that left after one write would
	// leave four buffers holding whatever was drawn there last. All five are
	// written below for that reason, not because the view uses them.
	//
	// The field is sampled exactly the way BlockLighting samples it: the same
	// function, the same parity and anchor offset, and the same normal offset.
	// The normal is the GEOMETRIC one, which is what the consumer offsets along -
	// not the normal-mapped one, even where PBR is on. The field is a voxel grid
	// and the offset picks the empty voxel on this side of the surface, which is a
	// property of the block's geometry rather than of the shading detail painted on
	// it. See SurfaceFragment.geometricNormal.
	//
	// The POSITION is fieldWorldPos, the vertex stage's, and that is not a detail:
	// this view claims to show what the consumer samples, and the consumer samples
	// the vertex-stage value. It used to read cameraRelativePos, which carries the
	// view bobbing's translation - so with View Bobbing on this view and the real
	// picture disagreed by about a tenth of a block, and a diagnostic that
	// disagrees with its consumer is worse than none. That mismatch is part of why
	// batch 742 looked like it worked here while the real view was broken.
	#if LIGHT_VOLUME_DEBUG != LIGHT_VOLUME_DEBUG_NONE
		vec3 lightVolumeDebugColor = vec3(0.0);

		#if LIGHT_VOLUME_DEBUG == LIGHT_VOLUME_DEBUG_FIELD
			// The geometric normal on both branches, because that is the one the
			// consumer offsets along - see the note above.
			vec3 volumeDebugNormal = worldNormal;

			// BATCH 739: LightVolumeSample returns the colour in rgb and the light
			// level in alpha, so the view shows the colour the field carries. The
			// level is what the consumer adds to the lightmap's own, and it is
			// visible in the FIELD view as brightness only through the colour -
			// which is the right reading, because a field with a level and no
			// colour is a field that lights nothing.
			lightVolumeDebugColor = LightVolumeSample(
				fieldWorldPos
					+ volumeDebugNormal * LIGHT_VOLUME_NORMAL_OFFSET,
				fract(cameraPosition)).rgb * 4.0;
		#else
			ivec3 volumeVoxel = ivec3(floor(LightVolumeCoord(
				fieldWorldPos,
				fract(cameraPosition))));

			if (all(greaterThanEqual(volumeVoxel, ivec3(0)))
				&& all(lessThan(volumeVoxel, ivec3(LIGHT_VOLUME_SIZE)))) {
				vec4 volumeWorld = texelFetch(
					light_volume_world_sampler, volumeVoxel, 0);

				// BATCH 739: the image holds the block's material ID in red and
				// the tint it passes light with in green, blue and alpha. The
				// states the old encoding tagged in alpha are gone, so this view
				// paints the ID as a grey level and calls out the three blocks
				// whose identity is worth seeing at a glance: water (the water
				// interaction's source test reads it), stained glass (a filter)
				// and the nether portal (an emitter with no palette entry).
				uint volumeId = uint(volumeWorld.r * 255.0 + 0.5);

				if (volumeId == WATER) {
					lightVolumeDebugColor = vec3(0.0, 0.35, 0.45);
				} else if (volumeId == STAINED_GLASS) {
					lightVolumeDebugColor = vec3(0.0, 0.0, 0.4);
				} else if (volumeId == NETHER_PORTAL) {
					lightVolumeDebugColor = vec3(0.4, 0.0, 0.4);
				} else if (volumeId == 0u) {
					// Air: the cleared state, and the one a voxel the shadow pass
					// did not draw also reads as.
					lightVolumeDebugColor = vec3(0.0);
				} else {
					// Everything else as a grey level, so that "the writer is
					// filling the volume" is visible without a table.
					lightVolumeDebugColor = vec3(float(volumeId) / 64.0);
				}
			}
		#endif

		gl_FragData[0] = vec4(lightVolumeDebugColor, 1.0);
		gl_FragData[1] = vec4(0.0);
		gl_FragData[2] = vec4(0.0);
		gl_FragData[3] = vec4(0.0);
		gl_FragData[4] = vec4(0.0);
	#endif

	/* RENDERTARGETS: 0,2,6,7,8 */
}





