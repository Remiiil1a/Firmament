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

// Added 2026-09-25 by Remiiil1a for Firmament - the march through the medium.
// Replaces the screen-space shafts this pack used to draw; see
// /environment/effects/volumetric_fog.glsl for what that means and
// BATCH_LOG.md 169 for why.

// One ray per fog texel, from the eye to whatever the depth buffer shows
// (or to VOLUMETRIC_FOG_DISTANCE, whichever is nearer), accumulating what the
// medium scatters towards the eye and/or absorbs along the way.
//
// The target is a QUARTER of the frame on each axis by default - 0.25 x 0.25 in
// shaders.properties, i.e. 0.25^2 = 1/16 of the full-resolution pixels; only
// VOLUMETRIC_FOG_FULL_RES makes it one texel per pixel. The default march is
// VOLUMETRIC_FOG_STEPS = 24 steps up to VOLUMETRIC_FOG_DISTANCE = 48 blocks.
// The result is a wide smooth glow with few edges of its own, which upscaling
// in composite2.fsh handles best.
//
// It writes BOTH the scattered light AND the medium's transmittance:
// vec4(scatter.rgb, absorbance). In the Overworld, the End and underwater the
// air (and the rain mist where present) accumulates absorbance through the same
// per-step transmittance that attenuates the scatter, so this pass DOES fade
// what is behind it over its own path length - not only the Nether's plumes
// fade their background any more. The pack's per-fragment fog model still runs
// in the surface/deferred programs for the longer distance; composite2.fsh
// applies this buffer as shown = shown * absorbance + scatter.
//
// The fourth channel is therefore the transmittance of the medium this pass
// marched through: 1.0 at the eye and wherever no medium was accumulated, and
// the product of (1 - step extinction) along the ray otherwise. The Nether
// plume path and the Nether on branch keep their own transmittance in the same
// channel, unchanged; the Nether air path does the same as the other air.
//
// Why this pass, and not the deferred one
// --------------------------------------
// It runs in the `composite` stage, which is the slot the screen-space shafts
// used to occupy - so the pass count and the buffer are the ones that were
// already being paid for, and nothing in the frame's ordering changes. It has
// to run after the deferred pass, which is where the world's picture and the
// depth buffer are both complete.

// The depth the march stops at, WITHOUT the translucent pass in it.
//
// depthtex1 and not depthtex0, and that is the fix for the fog vanishing behind
// glass (batch 590). depthtex0 holds the surface the pixel actually shows, which
// includes the translucent pass - so at a pane of glass it holds the glass. The
// march used to break there, which meant that looking through glass accumulated
// only the hand's width of air between the eye and the pane and NOTHING beyond it:
// the world past the glass was drawn, but the medium it sits in had never been
// sampled. Through glass, ice or a Nether portal the fog was simply missing.
//
// depthtex1 is the OPAQUE pass alone, so the medium is accumulated all the way
// to the first thing that actually blocks light. A translucent surface is treated
// as if it were air, which is right for glass, ice and a portal because they are
// one block thick and light passes through them; the one-block error in the medium
// they occupy is far smaller than the whole ray of medium that stopping there threw
// away.
//
// What this does NOT affect: the upscale in composite2 (the TAA resolve + fog
// composite, renamed from composite1 in batch 1046) gates its taps by
// comparing depthtex0 with depthtex0 - fragment against fragment - so which depth
// the MARCH stopped at is a separate question from which fog texel belongs to which
// surface. The two are genuinely separable and only the march changes here.
uniform sampler2D depthtex1;

// The depth WITH the translucent pass in it: the surface the pixel actually shows.
//
// Read once per fog texel (batch 593; widened in batch 1060). It is the endpoint of
// the air ray only where the foreground is a marked boundary: water and the native
// AFTER_DEFERRED entity translucents that wrote colortex2.g (see lit.fsh), when the eye
// is dry. Elsewhere the opaque depth depthtex1 remains the endpoint, exactly as before
// - including behind an unmarked thin pane (b1061: a pane against sky is NOT a stop;
// the ray runs on to the depthtex1 sky far end, and unifiedAir still owns the pixel
// because translucentForeground is true). colortex2.g says which.
uniform sampler2D depthtex0;

// The pre-hand opaque depth. depthtex1 in this pass already has the solid hand in
// it, depthtex2 does not; a hand pixel has depthtex1 < depthtex2. Read once per fog
// texel, before the march, only to keep the unified air tail off the hand. The
// deferred hand-off in program/post/copy_and_fog.fsh asks the same question there.
uniform sampler2D depthtex2;

// b1063 N2: Distant Horizons depth and its own projection. DH draws into its own
// FBO, so depthtex0/1/2 stay at the far plane on DH pixels: depthtex1 is the DH
// opaque layer (WITHOUT DH translucents = dhDepthTex1) and depthtex0 the layer
// WITH DH translucents (dhDepthTex0). Both are sampled with dhProjectionInverse,
// never gbufferProjectionInverse. The #ifdef keeps every non-DH program unchanged.
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform sampler2D dhDepthTex1;
uniform mat4 dhProjectionInverse;
#endif

// Blindness, for the unified Overworld dry air predicate below. The raw march does
// not otherwise need it; declared here because composite's include chain does not
// reach environment/fog.glsl.
uniform float blindness;

// The render-distance border, for the analytic tail's far endpoint
// min(realSurfaceDistance, borderFogDistance). The same uniform deferred's border
// band and the old cubic read from environment/fog.glsl; composite's include chain
// does not reach that file, so it is declared here once.
uniform float borderFogDistance;

// The buffer the world programs write their sky light into - and, in its GREEN
// channel, the medium boundary mark this pass reads (water and hand-off native
// translucent entities; see /program/world/lit.fsh for what writes it).
//
// GREEN and not ALPHA: this buffer was R8 when the mask was first added, a
// single-channel format with no alpha at all, so the write was dropped and every read
// of `.a` came back 1.0 - every pixel read as water, the march stopped at the first
// translucent surface everywhere, and the glass fix of batch 590 was undone. It is
// RG8 now; red is still the sky light and every reader of it takes `.r`. See the note
// on the format in /program/post/copy_and_fog.fsh and the one at the write in
// /program/world/lit.fsh.
//
// This is how Bliss Shader does it too, at dimensions/composite2.fsh:592-595: the
// water program marks the pixel, and the pass that needs to know reads the mark. The
// alternative - guessing from depth and height - was tried first and does not work;
// see the note where this is tested.
uniform sampler2D colortex2;

// The shadow map, opaque casters only.
//
// shadowtex1 rather than shadowtex0 because the shafts should stop at what
// stops the sun itself: a pane of glass, or the surface of water, does not cast
// a shadow on the ground and should not cut a shaft in half either.
uniform sampler2DShadow shadowtex1;

uniform mat4 gbufferProjectionInverse;

// The view matrix, inverted, for the ONE thing the fog needs from it: its fourth
// column.
//
// Batch 596 deleted this declaration and batch 598 put it back, and the reason is
// worth reading before it is deleted a third time. The fog needs the view matrix
// twice and the two needs are different kinds of quantity:
//
// * a DIRECTION - the ray. Here the translation column does not enter at all, so
// the 3x3 block is the whole story, and `mat3(gbufferModelViewInverse)` and
// `transpose(mat3(gbufferModelView))` are the same rotation written twice (the
// pack checked that against Iris's own source at b502 and it is exactly true).
// * a POSITION - where the ray STARTS. Here the fourth column is the whole story,
// and no rearrangement of the 3x3 can supply it. See `eyeOffset` below.
//
// Batch 596 changed the ray from one spelling of the rotation to the other and
// expected the sway to stop. It could not have: the two are identical, so for a
// direction the edit was a no-op, which is exactly what the author reported. The
// error was never in the ray's direction.
uniform mat4 gbufferModelViewInverse;

// This frame's view matrix, for the one question the temporal stage asks about the
// camera: whether it MOVED. See where `cameraStill` is worked out - comparing
// positions is not enough, and getting that wrong is what made the fog swim when the
// player looked around (batch 592).
uniform mat4 gbufferModelView;

uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

// The colour of the light the medium is lit by, with the time-of-day exposure
// already folded in and the screen-space fades deliberately left out.
//
// That last part is the point of the whole change. The shafts this replaces had
// to fade themselves out as the sun left the view, because a blur towards a
// point off the screen is not a shaft; this one is lit by light that is in the
// volume whether or not its source is on screen, so fading with the sun's
// screen position would throw away the thing the volumetric version is for. The
// exposure is kept, because it is what keeps a noon sun from blowing the screen
// out, and it is built for this in shaders.properties - see fogSunColor.
uniform vec3 fogSunColor;

uniform vec3 cameraPosition;

// The frame's number, to stir the dither with. It is one of the mod's uniforms
// and the composite stage is given it - composite2.fsh (the TAA resolve + fog
// composite, renamed from composite1 in batch 1046) reads it too - so like
// cameraPosition this one is safe to use here.
// BATCH 777: GUARDED, BECAUSE THE REFLECTION NOISE NEEDS IT TOO.
// See the note at the same declaration in lib/taa.glsl.
#if !defined(FRAME_COUNTER_DECLARED)
#define FRAME_COUNTER_DECLARED
uniform int frameCounter;
#endif

// The fade of the shadow test at the map's own border needs no uniform of its
// own - see where it is worked out. shadowDistance is deliberately not used
// here: it is one of the mod's uniforms, but not one the composite stage is
// given, and declaring it to use it fails to compile with "undefined variable
// shadowDistance" on the driver. BATCH_LOG.md 171 records it.

uniform float viewWidth;
uniform float viewHeight;

// colortex1, which is the buffer this pass WRITES - declared here only to ask
// its SIZE (batch 533), which is what the screen coordinate below is built from.
//
// It used to be built from viewWidth and the scale written in
// shaders.properties, and that is one fact written down in two places: the
// properties side turned the buffer into the frame's own size and this pass kept
// the quarter, so the fog landed shrunken into a corner of the screen. Asking
// the target removes the second copy, and the reader asks the same question of
// the same buffer before it decides how to read it - see
// /program/post/postprocessing.fsh - so no macro can leave the two apart.
//
// textureSize is a query and not a sample: it returns the texture's own
// dimensions and reads no texel, which is what makes it legal in the pass that
// renders into this buffer. Since batch 1046 this pass only writes this frame's
// raw fog here; it does not read colortex1 as self-history any more. The
// temporal resolve is the separate composite1.fsh pass, which texelFetchs this
// raw as its current-frame neighbourhood and writes the resolved value back to
// the other side of colortex1 for composite2.fsh to composite.
uniform sampler2D colortex1;

// The dither that breaks up the banding between steps. The same 8 by 8 pattern
// the screen-space shafts used, and the same one the sky's dithering uses.
#include "/lib/bayer8.glsl"

// The medium's options and its density. Declares isEyeInWaterFog itself, which
// is the pack's own alias for the mod's underwater flag - see the note there.
#include "/environment/effects/volumetric_fog.glsl"

// WaterAbsorption(), for the one thing this pass needs from the water: how much of
// the light the medium scatters reaches the eye at all (batch 599).
//
// The pack's own function rather than a second set of coefficients, and that is the
// whole point: this is the same function that darkens the water's surface and the
// terrain seen through it, so the fog inside water attenuates exactly as the water
// around it does. Its curve is a user option - WATER_CHARACTER picks a preset, or the
// six numbers on the custom page - so the two cannot drift apart the first time either
// is tuned, and the sliders the player already has for the water govern the fog as
// well.
//
// Its argument is a normalised depth: 1.0 is "as deep as water gets", which this
// file's callers reach at 15 to 16 blocks. See the note at the use for why the march
// hands it metres divided by that same 16.
#include "/environment/water/absorption.glsl"

// WATER_ABSORPTION_METHOD / REFRACTION_ASSISTED. The unified air tail is compiled
// only for the default refraction-assisted absorption (the same build arm that runs
// the deferred FogBorderOnly hand-off). absorption.glsl does not declare it; this
// settings header is guarded by INCLUDE_ENVIRONMENT_WATER_ABSORPTION_SETTINGS, so a
// second route into it would be harmless.
#include "/environment/water/absorption_settings.glsl"

// distort(), which the shadow map has to be read through - see the note where it
// is used. The same include lit.vsh and shadowmap.glsl take.
#include "/lib/distort.glsl"

// How bright the colour the pack fades what is under water towards is, for the medium
// to take its own colour from down there. A custom uniform, so this stage has it. The
// colour itself is the water's own attenuation (WaterFogHue, batch 717), which is what
// makes the medium follow the water colour setting; only its brightness comes from
// here, as it does for the fog.
//
// `weatherStrength` is deliberately NOT declared here. It belongs to the
// medium's own file below, which is where the density that reads it lives, and an
// include expands into this same source: declaring it in both places is two
// declarations of one uniform, which the driver rejects with "declaration ...
// conflicts with previous declaration". BATCH_LOG.md 176 records it, and the same rule
// applied to `volumetricFogRainFactor` before the rain fog became a fixed density.
//
// volumetricFogTimeFactor used to be named here as well. It is gone as of batch
// 590: the fog's share of the day is now four settings blended by the medium's own
// file rather than one number built in shaders.properties, so there is no such
// uniform left either to declare or to avoid declaring.
uniform float underwaterFogIntensity;

// The scattered light in rgb, and in a the fraction of what is behind it that
// reaches the eye - 1.0 everywhere except the Nether, where the plumes fade.
//
// RGBA16F rather than the R11F_G11F_B10F this buffer used to be, and that is
// what makes the fourth channel exist at all: R11F_G11F_B10F is three
// components, so writing an alpha into it would have been silently dropped and
// the whole transmittance would have read back as 1.0 - no regression, but no
// effect either. The pack already keeps four other buffers in this format
// (colortex7, 9, 12, 13), so it is the familiar one here.
// It is a half float, so it is signed and tops out at 65504: the scattered
// light is nowhere near that, and the quantity in the fourth channel is a
// fraction between zero and one by construction - but see the note in
// lib/bloom.glsl about what a distance stored in a half float did once.
const int RGBA16F = 0;
const int colortex1Format = RGBA16F;

// Batch 1046 removed the old in-pass denoise that read the previous frame back
// out of this very buffer. colortex1 is now a pure current-frame raw -> resolved
// hand-off between composite and composite1, and the persistent history lives
// in the two fog_history images. The clear flag is kept false so colortex1's
// clear schedule is unchanged from before b1046; every texel is overwritten by
// this raw pass each frame anyway. The directive itself is read by Iris out of
// the GLSL sources; the properties copy beside size.buffer.colortex1 is only a
// visible mirror, not what Iris parses.
const bool colortex1Clear = false;

// colortex1 can be named by DRAWBUFFERS, which reaches as far as nine - so this
// pass keeps the older directive and matches the rest of the pack, unlike the
// bloom passes which have to reach past it.
/* DRAWBUFFERS:1 */

layout(location = 0) out vec4 fogScatter;

// What this pass writes (batch 1046).
//
// The march is still one dithered ray per fog texel, so this raw frame is still
// a single noisy sample of the medium. What changed in batch 1046 is where the
// averaging happens. The old in-pass denoise - which read the previous frame
// back out of colortex1 itself and lowered its own history weight when the
// noisy raw and history disagreed - was removed. This pass now stores only this
// frame's raw fog: scatter.rgb and absorbance.a. The separate composite1.fsh
// pass reads that raw, takes the per-channel min/max of its 3x3 fog-texel
// neighbourhood, clamps the independent persistent fog_history images against
// those bounds and mixes 10% raw into the bounded history. composite2.fsh then
// upsamples and composites the resolved value exactly as the old composite1.fsh
// did. The option definitions live in the shared header
// environment/effects/fog_options.glsl. It defines VOLUMETRIC_FOG,
// VOLUMETRIC_FOG_DENOISE and VOLUMETRIC_FOG_DENOISE_STRENGTH once; this file
// gets it by including environment/effects/volumetric_fog.glsl, composite1.fsh
// includes it for its resolve, and composite2.fsh includes it for its upscale
// and composite. It is the only place any of those macros is defined.

// How strongly the medium scatters light forwards, as the Henyey-Greenstein
// anisotropy parameter.
//
// 0.4, and the number was CHOSEN BY MEASUREMENT rather than by reaching for a
// realistic one. The physical range is 0 (scatters equally in every direction) to 1
// (scatters only forwards); real mist is high on it, and 0.75 is a defensible value
// for it - but a phase function is normalised so that its average over all
// directions is one, which means a TIGHTER lobe is paid for by a DIMMER sky
// everywhere else (phase_check.py, integrating over the sphere):
//
// g      looking at the sun     sun at 90 deg     back to the sun
// 0.40          x 3.9              x 0.67            x 0.31
// 0.50          x 6.0              x 0.54            x 0.22
// 0.75          x28.0              x 0.22            x 0.08
//
// At 0.75 the fog would be twenty-eight times brighter into the sun and less than a
// quarter as bright across the rest of the frame - which is what real mist does, and
// is why a photograph into the sun has no detail in it. It is also unusable as a
// default for a game: every fog brightness in the pack would have had to be retuned
// around the one direction the player is not usually looking. At 0.4 the shafts
// gain a factor of about four towards the sun and the rest of the frame moves by
// less than half either way.
//
// 3.9 at the sun is also the number the audit read out of Bliss Shader's own
// curve (fogPhase at full forward, times the 5.0 its caller applies), so this is
// the same visible strength as the reference rather than merely a safe one.
//
// Not a knob in the menu, deliberately, even though it is the one number here
// that a player might want to move. It is a property of the medium, like the
// density profile's shape; the dial for how bright the shafts are is
// GODRAYS_STRENGTH, and a second dial for how they respond to direction would be
// two ways to change the same picture.
const float FOG_PHASE_G = 0.4;

// And how strongly it scatters backwards, for the smaller second lobe.
//
// -0.2, which is a back-peaked lobe rather than a forward one - the sign of the
// parameter is what turns it round, and that is why it needs a constant of its own
// rather than reusing the one above. Small, because mist really is brighter looking
// INTO the light; its only job is to stop the medium being darkest exactly opposite
// the sun, which reads as the fog switching itself off behind the player.
const float FOG_PHASE_G_BACK = -0.2;

// b1058: the analytic tail extrapolates the last marched step's frozen density over
// the remaining distance to the surface or border. b1057 used that density unscaled,
// so the far field reached 1.6-2.4x the old b1056 optical depth and the bright orange
// stepLight dominated the terrain/sky silhouette. Scale only the tail's frozen
// density; the 0-48 prefix, old-cubic retirement and the four density defaults stay.
const float UNIFIED_TAIL_DENSITY_SCALE = 0.25;

// b1065: the same scale now meets a much longer tail on Distant Horizons, whose
// borderFogDistance is dhRenderDistance (up to 2048 blocks in the field). The
// b1058 value was calibrated against the native 192-block border, so the far DH
// tail could reach optical depth 2.6-3.0 while the sky kept its old raw-only
// 48-block window. The terrain side could accumulate far more fog than the sky,
// exposing the existing low-resolution edge.
// Cap only how much tail length may enter the tail attenuation of a DH-projected
// tail (unifiedAir && !nativeDepth), never the prefix, endpoint or native tail.
// 128 is a rounded conservative choice based on the historical b1058 old_total
// reference (which included the legacy cubic and is not the actual default sky).
// Against the raw-only sky window the capped terrain is still thicker in the
// model; the missing sky treatment is a separate structural issue. This cap
// limits the tail's attenuation length only, and does not claim the terrain is
// below the actual sky or that the sky is handled uniformly.
#ifdef DISTANT_HORIZONS
const float DISTANT_HORIZONS_TAIL_MAX_LENGTH = 128.0;
#endif

void main() {
	// Where this fragment is on the screen. Asked of the target this pass is
	// rendering into, and not worked out from viewWidth and the scale in
	// shaders.properties: those are one fact written down twice, and the defect
	// batch 533 is named for is the two disagreeing - the properties side put
	// this buffer at the frame's own size and this pass kept the quarter, so the
	// fog landed shrunken into a corner of the screen. The reader asks the same
	// question of the same buffer before it reads it, so the two cannot be left
	// apart by a compile-time option whatever the loader does with the macro.
	//
	// textureSize reads no texel, which is what makes it legal here - see the
	// note on the declaration above.
	//
	// A quarter of the frame rather than a half by default. The result is a wide
	// smooth glow with no edges of its own, which is the case upscaling handles
	// best - and the four times smaller target both pays for the higher step
	// count below and smooths what the dither leaves behind.
	//
	// "and this pack has no temporal filter to do it" stood at the end of that
	// sentence until batch 569, which is the batch that gave this pass one. The
	// quarter is still worth having on its own - it is what pays for 24 steps -
	// but it is no longer the only thing standing between the dither and the eye.
	vec2 screenCoord = gl_FragCoord.xy / vec2(textureSize(colortex1, 0));

	// The depth is POINT-SAMPLED at one full-resolution pixel, and that is the
	// fix for the "blurry mosaic at the edges" the author reported (batch 573).
	// What stood here was a plain texture() read of the depth buffer, and a
	// texture() is a BILINEAR read: at a quarter-resolution grid it averages the
	// depth of the four full-resolution pixels around this texel's centre. Away
	// from an edge those four are the same surface and the average is that
	// surface's depth; AT an edge they are not - two of them belong to the thing
	// in front and two to the thing behind - and the average is a distance that
	// belongs to neither. The march then stops there, so its far end and the
	// surface it is shaded against slide between the two real distances as the
	// camera moves, in whole fog texels. That is a mosaic on the fog buffer's own
	// four-pixel grid, and no filter downstream can remove it: the value was
	// already wrong when it was written.
	//
	// Bliss does not have this. Its march takes the depth with texelFetch at the
	// low-resolution pixel's own index (composite3.fsh's bilateralUpsample reads
	// depth with texelFetch), so its marched distance is one real surface's and
	// never a blend of two.
	//
	// The pixel is the one the fog texel's centre lands on, which is exactly
	// the pixel the reader reconstructs for this same texel and compares its
	// depth against - see fullTexel in /program/post/postprocessing.fsh. The two
	// have to be the same pixel or the depth the fog was built from and the depth
	// it is compared against are two different measurements of one texel.
	//
	// Clamped, because texelFetch outside a texture is undefined rather than
	// clamped, and a frame whose width is not a multiple of four can put this one
	// pixel past the end.
	ivec2 fullSize = ivec2(viewWidth, viewHeight);
	ivec2 depthPixel = clamp(ivec2(screenCoord * vec2(fullSize)),
		ivec2(0), fullSize - 1);

	// b1063 N2: which projection inverse linearises the final `depth` (classification
	// marker). True = native gbuffer projection, false = DH dhProjectionInverse.
	float depth = texelFetch(depthtex1, depthPixel, 0).r;
	bool nativeOpaqueDepth = depth < 1.0;
	#ifdef DISTANT_HORIZONS
		if (!nativeOpaqueDepth) {
			float dhOpaqueDepth = texelFetch(dhDepthTex1, depthPixel, 0).r;
			if (dhOpaqueDepth < 1.0) {
				depth = dhOpaqueDepth;
			}
		}
	#endif

	// The opaque depth as depthtex1 (or dhDepthTex1 on DH pixels) reports it, saved
	// before the medium-boundary swap below may replace `depth`. `depth` still drives
	// the march and its stopping step; `marchOpaqueDepth` is only the classification
	// snapshot.
	float marchOpaqueDepth = depth;

	// ⚠️ THE RAIN GATE, COMPUTED PER PIXEL AND NOT IN shaders.properties (batch 929).
	//
	// b928 tried to build it there with `smoothstep`, which the Iris properties language does not
	// have - the uniform was dropped and every rain medium in the pack went to zero, indoors and
	// outdoors alike. It is GLSL from here on, where `smoothstep` is an ordinary built-in.
	//
	// The second input is the SKY LIGHT OF WHAT THIS PIXEL IS LOOKING AT (colortex2.r, written by
	// lit.fsh). The eye's own light cannot separate a windowed room from the outdoors - sky light
	// spreads sideways losing one level per block, so both read 8..14 - but the surface can: a
	// room's wall is 6..12 while the ground outside is 15. Sky pixels have no surface and count
	// as open, so looking up through a hole still shows the fog that is out there.
	float surfaceSky = depth >= 1.0 ? 1.0 : texelFetch(colortex2, depthPixel, 0).r;
	float rainGate = RainSkyReach(eyeSkylight, surfaceSky);

	// depthtex1 leaves the SKY at the far plane exactly as depthtex0 does, so a
	// pixel whose only surface is translucent now reads as "nothing opaque here" and
	// its ray runs the whole march distance. That is the correct answer - there is
	// air behind the glass - and it costs the full step count on those pixels rather
	// than stopping early, which is the price of the fix and is what the step count
	// setting is for.
	//
	// ...BUT NOT THROUGH WATER (batch 593). The translucent pass is drawn before
	// this one, so a ray that runs to the opaque surface runs THROUGH the water and
	// picks up medium for the whole depth under it. Because the camera is not under
	// water, that medium is the AIR's - air density, air colour - so the water is
	// being reported as air, which the author saw from above the surface and
	// described as looking wrong.
	//
	// HOW THE WATER IS IDENTIFIED, and this is taken from Bliss Shader rather than
	// invented: the water program marks its own pixels and the fog reads the mark.
	// Bliss does it at dimensions/composite2.fsh:592-595 - it fetches the ALPHA of one
	// of its world buffers, calls the pixel water when that alpha is above 0.99, and
	// gates the water volumetrics on `iswater && isEyeInWater != 1`. This pack's
	// colortex2 alpha is the same thing: the fourth channel of the buffer the world
	// programs write skyLight into, which nothing reads and which therefore costs
	// nothing to give a meaning to. See where it is written in
	// /program/world/lit.fsh.
	// (The buffer Bliss uses is deliberately not named here by its index: this pack's
	// own gate for undeclared samplers reads these comments, and a bare buffer name in
	// prose reads to it as a use.)
	//
	// The FIRST attempt at this did not use a flag at all - it guessed water from
	// the depth buffers and the surface's height against sea level - and it did
	// nothing, twice over: a height test cannot separate water from glass, and ice and
	// glass sit at every height including sea level. A mark written by the program
	// that actually knows the material is the only thing that can.
	//
	// `isEyeInWaterFog == 0` is kept from that attempt and is not decoration: when
	// the camera IS under water the medium being marched is the water itself, which
	// is exactly what should happen, and stopping at the surface would delete it.
	// BATCH 1060 (P2c module 1): colortex2.g is now the MEDIUM BOUNDARY MARK, written
	// by the native translucent programs themselves (lit.fsh). One way a native
	// translucent foreground becomes the end of the air ray: a MARKED boundary (1.0) -
	// WATER and the native AFTER_DEFERRED entity programs (gbuffers_entities_translucent,
	// clrwl_gbuffers_translucent) that wrote 1.0 in the same takeover state that skips
	// their old FogV2. Stop at depthtex0, the visible surface - never under a wet eye,
	// where underwater keeps its own medium.
	//
	// BATCH 1061 (author feedback A): the b1060 "unmarked thin translucent over SKY
	// stops at the pane" term is REMOVED. It swapped depth to depthtex0 at ice, glass,
	// stained glass and portals against sky and cut the march to the pane, so the air
	// behind the glass was never integrated; the unified tail could not give it back
	// either (realSurfaceDistance == the pane distance, so the tail length was 0).
	// That was the b1060 regression. An unmarked thin translucent is treated as air
	// again: the ray keeps depthtex1 as its endpoint and marches on to the opaque
	// surface behind, or to the sky far end (depthtex1 == 1.0) when only sky is
	// behind. A pane against sky is NOT an air endpoint. The pixel is still classified
	// as unified air by unifiedAir below whenever that predicate holds, because
	// translucentForeground (depthtex0 < marchOpaqueDepth) is true; in fallback
	// states the predicate itself is false and unifiedAir stays false. That is a
	// classification only; it changes no endpoint.
	//
	// The mask rule is kept verbatim (old isEyeInWaterFog == 0 only): only WATER /
	// marked media stop at depthtex0, and only under a dry eye. One depthtex0 fetch
	// serves the classification; the saved opaque snapshot is not touched.
	// b1063 N2: on DH pixels (native depthtex0 at the far plane) the foreground is
	// dhDepthTex0, the DH layer WITH translucents (DH water); the same marked stop
	// applies and nativeDepth records which projection family the stopped `depth`
	// now belongs to.
	float mediumStopMask = texelFetch(colortex2, depthPixel, 0).g;
	float foregroundDepth = texelFetch(depthtex0, depthPixel, 0).r;
	bool nativeForegroundDepth = foregroundDepth < 1.0;
	#ifdef DISTANT_HORIZONS
		if (!nativeForegroundDepth) {
			float dhForegroundDepth = texelFetch(dhDepthTex0, depthPixel, 0).r;
			if (dhForegroundDepth < 1.0) {
				foregroundDepth = dhForegroundDepth;
			}
		}
	#endif
	bool translucentForeground = foregroundDepth < marchOpaqueDepth;
	bool nativeDepth = nativeOpaqueDepth;
	if (isEyeInWaterFog == 0 && mediumStopMask > 0.5) {
		depth = foregroundDepth;
		nativeDepth = nativeForegroundDepth;
	}

	// Which pixels the unified medium owns: native dry surfaces of the Overworld
	// and the End (and since b1063 N2 the Distant Horizons dry surfaces of those
	// dimensions too), in the default refraction-assisted absorption build, with
	// ATMOSPHERE_FOG on, and not in a VOXY build (deferred keeps the full old Fog
	// there, so raw must not enable the unified prefix/tail in that same compile
	// arm). The End keeps its existing EndPaletteColor lighting: mediumColor still
	// multiplies the direct term by VolumetricFogTint(), and stepLight below is not
	// given an End branch.
	//
	// BATCH 1060: the set is now (a) the old dry opaque background air, unchanged,
	// OR (b) a native translucent foreground at depthtex0 that is strictly nearer than
	// that opaque background (water, ice, glass, stained glass, portals, entities,
	// clrwl). For (b) the endpoint is the one the mask rule above leaves: water and
	// marked entities stop at their own surface; unmarked thin translucents keep
	// marching to the opaque surface behind, or - b1061 - to the depthtex1 sky far
	// end when only sky is behind (a pane against sky is NOT an endpoint). The march
	// stopping depth is therefore still untouched by this classification.
	// `marchOpaqueDepth` is depthtex1 before the swap; depthtex2
	// is read once here, before the march, and is the pre-hand opaque depth, so
	// `!(marchOpaqueDepth < preHandDepth)` excludes the solid hand; a hand-drawn
	// translucent foreground has depthtex0 == depthtex1, so it is not in (b) either.
	// Off / other water absorption / the Nether and other dimensions / underwater
	// or lava eye / blindness keep the full old march and its old farTaper window.
	// critical term equal FOG_NATIVE_TRANSLUCENT_DRY_AIR in environment/fog.glsl;
	// the guard asserts both spellings together. `translucentForeground` is true for
	// a thin pane against sky, so in the takeover arm unifiedAir is true for it
	// (-> translucentForeground) while its endpoint is still chosen by the
	// mediumStopMask rule alone; in a runtime fallback unifiedAir is false.
	// b1063 N2: DH pixels are inside the same predicate. Their opaque endpoint is
	// dhDepthTex1 and their foreground dhDepthTex0, so an unmarked DH glass pane
	// marches on to the DH opaque layer and DH water stops at its own surface.
	// The hand exclusion below must NOT compare a DH depth with native depthtex2:
	// on DH pixels that buffer is 1.0, which would reject every DH pixel. When no
	// native opaque depth exists the pre-hand reference is the DH opaque snapshot
	// itself, so the non-hand opaque term passes for DH terrain; a native hand
	// pixel still has its native depthtex2 and keeps the old exclusion.
#if defined(ATMOSPHERE_FOG) && WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED && !defined(VOXY)
	float preHandDepth = texelFetch(depthtex2, depthPixel, 0).r;
	#ifdef DISTANT_HORIZONS
		if (!nativeOpaqueDepth) {
			preHandDepth = marchOpaqueDepth;
		}
	#endif
	bool unifiedAir = (dimension == 0 || dimension == 1)
		&& !NetherDimension()
		&& isEyeInWaterFog == 0
		&& blindness <= 0.0001
		&& (translucentForeground
			|| (marchOpaqueDepth < 1.0 && !(marchOpaqueDepth < preHandDepth)));
#else
	bool unifiedAir = false;
#endif
	//
	// The ray, in camera-relative space, from the eye to the surface this pixel
	// shows - or to the far end of the medium, whichever comes first. Working
	// camera-relative rather than absolute because that is the space the shadow
	// matrices take, and it keeps the camera's own position out of a number that
	// is only ever used as a difference.
	// BATCH 793: THE DIVISION BY `w` IS GUARDED, AND IT IS THE SAME GUARD
	// composite1.fsh PUTS ON THE SAME OPERATION.
	//
	// `depth` is the opaque depth, and the sky sits at EXACTLY 1.0 - it is drawn
	// with depth writing off, which is what puts it at the far plane. At
	// `z_ndc = 1` the inverse projection's `w` is zero, so this division is 0/0 on
	// every sky pixel. `viewPos` becomes an infinity or a NaN, `surfaceDistance`
	// below inherits it, and `rayDirection` - which is `normalize()` of a vector
	// built from it - becomes a NaN for the whole pixel.
	//
	// That matters here more than it looks. A NaN `rayDirection` makes `cosSun`
	// NaN, which makes both Henyey-Greenstein bases NaN, which makes `stepLight`
	// NaN, which makes `raw` NaN - and `raw` is the value the temporal resolve
	// falls back to when its history is unusable. So a NaN here does not merely
	// spoil one pixel's fog: it disables the fallback that exists to recover from
	// a bad history.
	//
	// composite2.fsh (formerly composite1.fsh) guards the identical expression twice - an early
	// return for `!(depth < 1.0)`, and a ceiling on the quotient because `w`
	// reaches zero at the far end of the depth range. This file had neither.
	//
	// The early return is the honest answer for the sky: there is no surface
	// there, so there is no distance to it. The march below is given the far end
	// of the medium instead, which is what it already does when it finds nothing.
	vec3 viewPos;

	// THIS RAY'S OWN SURFACE DISTANCE, un-clamped. `viewPos` below is still pulled up to
	// the VOLUMETRIC_FOG_DISTANCE ceiling, and the march / surfaceDistance / steps are
	// unchanged; the analytic tail after the loop needs the real distance to the surface
	// so the prefix and the tail end on the same point of the same ray. Sky (the
	// `!(depth < 1.0)` arm) has no surface, so its tail endpoint is D itself. A non-finite
	// or non-positive length falls back to D (a NaN or infinity fails the finite test
	// below, since both comparisons are false).
	float realSurfaceDistance = VOLUMETRIC_FOG_DISTANCE;

	if (!(depth < 1.0)) {
		// No surface along this ray. The march still runs - the medium in front of
		// the sky is exactly what a godray is - so it is given a position that is
		// finite rather than being skipped.
		//
		// ⚠️ BATCH 794: THIS MUST BE A VIEW-SPACE POSITION, NOT A WORLD DIRECTION.
		//
		// The first version of this branch computed the ray's WORLD direction here
		// and multiplied it by the distance. That is wrong twice over, and the
		// second way is the visible one: `viewPos` is a position in VIEW space, and
		// the line below turns it into a world direction with
		// `transpose(mat3(gbufferModelView)) * viewPos`. Handing it a vector that
		// was already in world space puts it through that rotation a SECOND time -
		// which is exactly what the note below warns about, and what makes the fog
		// swing with the camera instead of staying in the world.
		//
		// The direction is taken from the projection's inverse at the MIDDLE of the
		// depth range rather than at the far plane. Every point along a ray from the
		// eye has the same direction from the eye, so any depth gives the same
		// answer - and the middle is the one depth where `w` cannot be zero, which
		// is the whole reason this branch exists.
		vec2 ndc = screenCoord * 2.0 - 1.0;
		vec4 midPoint = gbufferProjectionInverse * vec4(ndc, 0.0, 1.0);
		vec3 viewDirection = normalize(midPoint.xyz / midPoint.w);

		viewPos = viewDirection * VOLUMETRIC_FOG_DISTANCE;
	} else {
		// Everything below the near plane is pulled up to it: a depth outside 0..1
		// cannot come out of a depth buffer, but this clamp is what makes the
		// matrix product finite for every input rather than only for the inputs
		// the game happens to produce.
		depth = max(depth, 0.0);

		// b1063 N2: a DH depth is in dhProjectionInverse's near/far range, not the
		// native gbuffer's; linearise it with its own inverse projection.
		#ifdef DISTANT_HORIZONS
			mat4 fogInverseProjection = nativeDepth ? gbufferProjectionInverse : dhProjectionInverse;
		#else
			mat4 fogInverseProjection = gbufferProjectionInverse;
		#endif
		vec4 viewPosH = fogInverseProjection
			* (vec4(screenCoord * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0));
		vec3 divided = viewPosH.xyz / viewPosH.w;

		// A ceiling, because the division above is by a `w` that reaches zero at
		// the far end of the depth range. Written as a comparison rather than as
		// min(), because min() cannot order a NaN - a NaN fails this test and
		// takes the ceiling. That is what makes the guarantee hold for every input.
		float distance = length(divided);
		// Keep the un-clamped surface distance for the analytic tail before viewPos is
		// clamped. Pathological (non-finite, non-positive or absurdly far) values fall
		// back to D; the original `distance`, the viewPos clamp and the
		// `surfaceDistance = length(viewPos)` below are untouched.
		realSurfaceDistance = (distance > 0.0 && distance < 1.0e9)
			? distance : VOLUMETRIC_FOG_DISTANCE;
		viewPos = distance < VOLUMETRIC_FOG_DISTANCE
			? divided : normalize(divided) * VOLUMETRIC_FOG_DISTANCE;
	}

	// How far along the ray there is anything to light. The march does not use
	// this to place its steps - see below - only to know where to stop.
	float surfaceDistance = length(viewPos);

	// The ray's direction in the world's axes.
	//
	// WRITTEN AS THE TRANSPOSE OF THE FORWARD MATRIX, which is exact for a
	// direction - and batch 596 changed it to this from `mat3(gbufferModelViewInverse)`
	// expecting the fog's sway to stop, which it could not do, because the two are the
	// same rotation. The pack verified that against Iris's own source and bytecode at
	// b502 and recorded the conclusion as "the same rotation written twice"; six earlier
	// attempts to swap between the two had failed for the same reason. The form is kept
	// because it is the one that needs no inversion, not because it was the fix.
	//
	// The sway was never here. A direction does not involve the matrix's
	// translation column, and the translation column is the part that moves when the
	// player walks. The ray's ORIGIN was the defect - see `eyeOffset` just below.
	//
	// Where this idiom is genuinely load-bearing: copy_and_fog.fsh:503 and
	// environment/clouds/volumetric.glsl:443-448, which also convert DIRECTIONS.
	vec3 rayDirection = normalize(transpose(mat3(gbufferModelView)) * viewPos);

	// Where the ray starts, in camera-relative world space - and it is NOT the origin.
	//
	// THE DEFECT EVERY EARLIER ATTEMPT MISSED (batch 598, found by audit).
	// `viewPos` is a position measured from the eye the world was DRAWN from, and
	// `gbufferModelView` carries Minecraft's view bobbing, so that eye is not
	// `cameraPosition` while the player walks. The difference between the two is exactly
	// the fourth column of the inverse: for M = [R | t], the full inverse of a view-space
	// point is R^T(v - t) = R^T v - R^T t, and only the first term was being kept. So
	// every sample this march took - the medium's noise and the shadow lookup alike - was
	// displaced by R^T t, at the bob's own frequency, and its horizontal part swings with
	// the player's heading. That is the structure sliding relative to the world.
	//
	// Its size is the pack's own measurement and not a guess: BATCH_LOG.md records
	// that `normalize(worldSunVector)` differs from the exact 4x4 form by 0.03-0.3
	// degrees, and identifies that difference as this column divided by 100 - so 0.05 to
	// 0.5 blocks, which is up to four shadow map texels and several pixels of coherent
	// slide at the distances the shafts are read at.
	//
	// The same term is already added in lit.vsh:405 (the terrain - which is exactly
	// why the terrain's own shadows never moved), composite1.fsh:614 (the TAA anchor) and
	// lit.vsh:224 (the wind field). This pass was the only world-position rebuild in the
	// pack that used the 3x3 alone. Bliss adds it too - lib/overworld_fog.glsl:290 is
	// `gbufferModelViewInverse[3].xyz + cameraPosition + d * rayStartPos` - and so do
	// Mellow, Sundial and this pack's own ancestor.
	//
	// Do NOT "fix" this by pushing the world direction through the 4x4: that
	// applies the rotation twice. The origin is the term that was missing.
	vec3 eyeOffset = gbufferModelViewInverse[3].xyz;

	// The offset into the first step, so that neighbouring pixels do not all put
	// their boundaries in the same place. It is stirred by the frame counter as
	// well as by the pixel: a pattern fixed to the screen stays put while the
	// world slides underneath it, which reads as dirt on the lens rather than as
	// fog. Stirring makes it noise that changes every frame, and the
	// quarter-resolution target is what keeps that noise from being obvious.
	float dither = fract(Bayer8(gl_FragCoord.xy)
		+ float(frameCounter) * 0.6180339887);

	// What colour the medium scatters. Under water it is the water's own fog
	// colour rather than the sunlight, because the pack's underwater light has
	// been faded towards its own luma before it is handed out - so using it here
	// paints a white haze over a blue world, which is what it looked like.
	//
	// The End's tint is multiplied into the sunlight side of this and NOT
	// into the underwater side, and the ternary is what guarantees it rather
	// than a second test somewhere: a camera under water in the End takes the
	// left branch, which the tint is not on. The water column has an absorption
	// colour of its own and the pack already fades its light towards it, so
	// tinting the air inside the water as well would have the pack contradicting
	// its own underwater lighting. Added in batch 340; see BATCH_LOG.md 197.
	vec3 mediumColor = isEyeInWaterFog == 1
		? underwaterFogIntensity * WaterFogHue()
		: fogSunColor * VolumetricFogTint();

	// HOW THE MEDIUM SCATTERS, BY THE ANGLE BETWEEN THE RAY AND THE LIGHT (batch 582;
	// the light rather than the sun from batch 920 - see the selection below).
	//
	// Until this existed the fog's brightness did not depend on WHERE THE CAMERA
	// WAS LOOKING AT ALL: one colour, times a shadow test, and the shafts were
	// exactly as bright viewed from the sun's side as from the far side. That is not
	// what air does, and it is the difference an audit found between this fog and
	// Bliss's - its `sunPhase` runs to about 2.5 at the sun and its `phaseRayleigh`
	// varies by a factor of nearly two across the sky, so its medium reads as a
	// volume the light is travelling through rather than as a glow laid on the
	// screen.
	//
	// Henyey-Greenstein rather than Bliss's own curve, and the reason is that
	// Bliss's is two exponentials of a power tuned to its own light levels - a shape
	// ported without its numbers is a shape with nothing behind it, which is the
	// mistake this whole line of work has already made three times. HG is the
	// standard single-lobe phase function, it is one line, and its parameter means
	// something physical:
	//
	// g = 0.4    forward-peaked, which is what makes looking towards the sun
	// through mist flare and looking away from it not
	//
	// Normalised so that the AVERAGE OVER ALL DIRECTIONS IS ONE, which is what
	// makes it a redistribution of the light rather than a source of more of it.
	// Integrating HG over the sphere gives `1 - g^2` of the isotropic case, so the
	// division by `1 - g^2` puts the mean back to one: the fog is not made brighter
	// on average by this line, only brighter towards the sun and dimmer away from it.
	// Without it the peak at the sun would multiply the medium in addition to
	// peaking, and every fog setting in the pack would have had to be retuned to
	// compensate.
	float cosSun = dot(rayDirection, worldSunVector);

	// WHICH BODY THE LOBE POINTS AT, AND WHY IT IS NOT THE DIRECTION THE SHADOW MAP
	// READS (batch 920).
	//
	// `cosSun` was used directly until this batch, so the phase was built around the
	// sun's direction at every hour. That is exact from sunrise to sunset and wrong
	// for the whole night: after dark the medium is lit by the moon - its colour is
	// the moon's, because `fogSunColor` follows `directLightSurface`, which picks
	// the moon whenever the sun is down - and the shadow map is drawn from the moon
	// too, while the sun this phase pointed at was below the horizon on the opposite
	// side of the sky. Looking at the moon therefore read the BACK of the forward
	// lobe: 0.32 where it should be 3.77, which is 11.7-fold AND reversed - the
	// fog was darkest towards the only light in the sky and brightest away from it.
	// (godray_phase_probe.py in Firmament-Programs prints that table.)
	//
	// The moon is `-worldSunVector` rather than a uniform of its own, because that is
	// how the rest of the pack already treats it and it is true by construction: the
	// mod builds `moonPosition` as the sun's position negated, and this pack's own sky
	// leans on it - /environment/sky/gradient.glsl:99 calls the sign what makes the
	// moon the sun's antipode, and /environment/sky/minishita.glsl:396-402 derives
	// `muMoon = -muSun` instead of measuring the angle twice. So one dot product
	// answers both bodies and the selection is one comparison.
	//
	// THE OBVIOUS ALTERNATIVE IS NOT THIS, and it is worth writing down because an
	// earlier plan for the batch named it: `worldLightVector` (built in
	// shaders.properties from `shadowLightPosition`) is the direction the shadow map
	// is drawn for, so it does follow the moon - but it SWITCHES, and it does not
	// switch at the horizon. Iris takes the sun while `getSunAngle() <= 0.5` and the
	// moon after, which puts the change about 780 ticks past sunset: the sun at
	// y = -0.2, some 39 seconds after it has set (Iris issue #2980, and BATCH_LOG.md
	// 28 measured the same switch in this pack's clouds, which is why they stopped
	// reading that uniform). At that moment the light is the moon's at full strength,
	// so a phase built on it would turn 180 degrees in one frame - and nothing smooth
	// can mask that, because the switch happens at -0.2 and any mask would have to
	// spell -0.2 out.
	//
	// SO THE HANDOVER HERE IS THE HORIZON, WHERE IT IS FREE. The pack's own light
	// colour goes through that crossing already: `lightTransitionFade` in
	// shaders.properties is `pow(min(1.0, 66.0 * abs(worldSunVector.y)), 2.0)`, so
	// `directLightSurface` - and with it `fogSunColor` - is EXACTLY zero at the
	// horizon and rises again as the moon gains height. The sun term below is that
	// colour times this phase, so turning the lobe exactly where its colour is zero
	// leaves the product continuous with nothing to mask. (That is also why
	// `lightTransitionFade` cannot do the masking by itself: it has already reached
	// 1.0 by y = -0.2. See the note in the hand-over of the clouds, which had the
	// same problem and solved it by not reading the uniform at all.)
	//
	// `> 0.0` and not `>= 0.0` to agree with the `if(worldSunVector.y > 0.0, ...)`
	// that built that colour: at exactly zero this takes the moon, which is the
	// branch the colour takes too, and both are zero there either way.
	//
	// Not an option: a dial here would be a dial for which body is in the sky.
	float cosLight = worldSunVector.y > 0.0 ? cosSun : -cosSun;

	float hgForward = (1.0 - FOG_PHASE_G * FOG_PHASE_G)
		/ pow(1.0 + FOG_PHASE_G * FOG_PHASE_G
			- 2.0 * FOG_PHASE_G * cosLight, 1.5);

	// A little of the light comes back towards the eye from the other side, and
	// without it the medium is darkest exactly opposite the sun - which reads as the
	// fog being switched off behind the player rather than as air. Bliss has the same
	// second lobe (`backScatterPhase`, an HG at -SdotV). 0.06 is small, and it is
	// deliberately smaller than the forward lobe rather than symmetric: mist really
	// is brighter looking into the light, which is the whole reason sunbeams are
	// visible from the sun's side and not from behind.
	float hgBack = (1.0 - FOG_PHASE_G_BACK * FOG_PHASE_G_BACK)
		/ pow(1.0 + FOG_PHASE_G_BACK * FOG_PHASE_G_BACK
			+ 2.0 * FOG_PHASE_G_BACK * cosLight, 1.5);

	float lightPhase = mix(hgForward, hgBack, 0.06);

	// The cloud transmittance that used to be worked out here was taken back out
	// in b318: read once per pixel, at one point along the ray, it made the
	// shafts wander and flicker as the clouds drifted, and what it bought was not
	// worth that. See BATCH_LOG.md 175. The clouds still shade the terrain
	// exactly as they did - this was only ever the fog's own copy of it.

	vec3 scatter = vec3(0.0);

	// What the medium lets through to the eye: 1.0 at the eye, then multiplied
	// per step by the shared farWindow on the air/mist path (so Overworld, End
	// and underwater accumulate it too, since batch 930), and by the plume
	// extinction in the Nether branch. The pack's per-fragment fog also fades
	// the far distance; both are present (see the note at the top).
	float absorbance = 1.0;

	// What the medium's OWN scattered light loses on the way back to the eye, and
	// it is deliberately NOT the variable above (batch 599). The two look alike and
	// are not the same question: `absorbance` multiplies what is BEHIND the shafts,
	// while this weights the light the march itself gathered - which nothing else
	// has touched. Keeping them apart is what fixes the far end of an underwater
	// march without darkening the scene behind it a second time.
	//
	// Both are updated by the same farWindow in the shared air/mist branch
	// (batch 1054), so scatter and the attenuation of what is behind it use the
	// same far-end window. The mediumTransmittance also picks up WaterAbsorption
	// under water, which absorbance deliberately does not.
	//
	// One in air, and exactly one: the step below multiplies by
	// WaterAbsorption(0.0), which is exp(0). So above the surface the sum is the same
	// number it has always been.
	// A VEC3 AND NOT A FLOAT, and the type is the whole point rather than a
	// formality (batch 600). WaterAbsorption is per channel - red is absorbed many
	// times faster than blue, which is what makes deep water blue instead of grey -
	// so the weight this multiplies the scatter by has to carry that per-channel
	// difference. A single float here would have meant one colour fading uniformly,
	// which is a different and worse picture, and writing it as a float is a hard
	// error at compile time rather than a subtle one at runtime.
	vec3 mediumTransmittance = vec3(1.0);

	// Asked once for the pixel rather than once per step. It is a uniform
	// comparison, so it costs nothing either way, but a branch inside the loop
	// whose answer cannot change within the pixel is the kind of thing a
	// compiler is not always free to lift out on its own.
	// Declared unconditionally (b1050): the shared march below needs it when
	// NETHER_PLUMES is off, and the plume branch still uses it when they are on.
	bool inNether = NetherDimension();

	// Nether air is the Nether's own air, not the water column a camera under
	// water marches through. Underwater keeps the original path below.
	bool netherAir = inNether && isEyeInWaterFog != 1;

	// The unified medium's own far endpoint and march stop. unifiedTailEnd is this
	// ray's real surface distance capped at the render-distance border; marchStopDistance
	// is the existing clamped march stop for every ordinary pixel, and for unified air
	// it is additionally capped at unifiedTailEnd. Only unified air ever shortens its
	// final step there (see the end trim inside the loop), so no unified prefix light is
	// accumulated beyond the real surface or the border, and far rays stop at D instead
	// of drifting with the dither. Every non-unified pixel keeps marchStopDistance ==
	// surfaceDistance and is not trimmed at all.
	float unifiedTailEnd = max(0.0, min(realSurfaceDistance, borderFogDistance));
	float marchStopDistance = surfaceDistance;
	if (unifiedAir) {
		marchStopDistance = min(marchStopDistance, unifiedTailEnd);
	}

	// The analytic tail's frozen state, captured from the LAST EXECUTED step of the one
	// march loop below (never a second loop, sample, shadow, density or noise evaluation).
	// O(1) ALU approximation: the tail holds the last valid step's local densities and
	// light constant over the remaining distance, rather than re-sampling the procedural
	// medium or its lighting point by point.
	// `tailStart` advances to each executed step's `end`; a step skipped by the density <=
	// 0 continue still counts as executed and clears the frozen sample to zero, so the
	// tail never inherits an earlier step's sample. Only a break (or no iteration at all
	// because start >= marchStopDistance) leaves hasLastStep false. None of these names
	// is the locked `farWindow`.
	bool hasLastStep = false;
	float tailStart = 0.0;
	float tailAirDensity = 0.0;
	float tailMistDensity = 0.0;
	vec3 tailLight = vec3(0.0);

	for (int i = 0; i < VOLUMETRIC_FOG_STEPS; i++) {
		// The steps are spread quadratically rather than evenly: two thirds of
		// them fall inside the first third of the ray. That is where the medium
		// is thickest and where the edges of the shafts are, while the far end is
		// a smooth wash that a long step covers without anything being lost. A
		// fixed step count spent evenly would put most of its samples where they
		// change nothing.
		float t0 = (float(i) + dither) / float(VOLUMETRIC_FOG_STEPS);
		float t1 = (float(i) + 1.0 + dither) / float(VOLUMETRIC_FOG_STEPS);

		// The steps sit at fixed distances along the ray, the same ones for
		// every pixel in the frame - as much for one showing a wall two blocks
		// away as for one showing the horizon. That is why this is
		// VOLUMETRIC_FOG_DISTANCE and not the distance to whatever this pixel
		// happens to show: a ladder packed into the surface distance rescales
		// itself whenever anything in the frame moves, so the places the medium
		// is sampled slide around under the world, and the fog shimmers as the
		// player walks. Fixed places cannot slide.
		float start = VOLUMETRIC_FOG_DISTANCE * t0 * t0;
		float end = VOLUMETRIC_FOG_DISTANCE * t1 * t1;
		float stepLength = end - start;

		// And where the surface is nearer than this step there is nothing left
		// to light, because the medium behind an opaque thing is not seen.
		// Stopping here keeps the saving the surface distance was there for,
		// without letting it move the ladder.
		//
		// "Opaque" is now literal (batch 590). This used to break at depthtex0,
		// which is the surface the pixel shows INCLUDING the translucent pass - so
		// a pane of glass stopped the march and the whole medium behind it was
		// never sampled, which is why the fog was missing behind glass, ice and
		// Nether portals. depthtex1 is the opaque pass alone, so glass and ice are
		// treated as the thin air they are for this purpose and the ray runs on to
		// the first thing that actually blocks light.
		if (start >= marchStopDistance) {
			break;
		}

		// O(1) final-step trim for unified air only. The step ladder, t0/t1, start and
		// the 24-step count are untouched; when the real surface or border lies inside
		// the last executable step, that one step's end is cut to marchStopDistance and
		// its Beer-Lambert length follows. stepMid above is evaluated from the trimmed
		// end, and samplePos below from the trimmed midpoint. This is the necessary
		// condition for the unified prefix not to march past the surface or border, and
		// for far rays to stop at D rather than at the dither-dependent end. Non-unified
		// pixels skip the trim completely and keep their original end / stepLength.
		if (unifiedAir) {
			end = min(end, marchStopDistance);
			stepLength = end - start;
		}

		// This step is actually executed, so the tail (if this is the last one) starts
		// where its trimmed end is. A later break leaves this at the last executed
		// step's `end`, never at the skipped step's.
		tailStart = end;
		hasLastStep = true;

		// `eyeOffset` is not decoration (batch 598): everything the march samples is
		// placed relative to this, so leaving it out displaced every sample by the bob's
		// own translation. See where it is worked out.
		vec3 samplePos = eyeOffset + rayDirection * ((start + end) * 0.5);

		// b1064: the Nether's media are independent switches. The columns
		// (NETHER_PLUMES), the ceiling smoke (FOG_NETHER_CEILING) and the thin
		// haze (FOG_NETHER_HAZE) each write their own emission only; the air fog
		// (FOG_NETHER_AIR) is the shared branch further down.
		{
			// The Nether's smoke, which is a different medium lit by a different
			// thing, so it takes the whole step rather than sharing any of it.
			//
			// No shadow map is read on this path, and that is not an
			// optimisation. There is no sun in the Nether to trace: the answer the
			// map holds is about a light that is not in this dimension, so asking
			// it would light the smoke with the Overworld's sun. The glow added
			// below is the medium's own.
			//
			// Because nothing below this runs, the whole rest of the loop - the
			// density, the shadow projection, the distortion, the border fade - is
			// skipped for the Nether as well, which is most of what a step costs.
			if (inNether) {
				vec3 worldPos = cameraPosition + samplePos;
				vec3 emission = vec3(0.0);
				float plume = 0.0;
				#ifdef NETHER_PLUMES
				// The bubble around the eye. samplePos is camera-relative, so its
				// length is the distance along the ray - this needs the camera's
				// own position for nothing.
				//
				// And this is the one suspect batch 527 left: it is not a fading
				// of something at the screen's edge, it multiplies the WHOLE plume
				// term - the emission along with the extinction - by the distance
				// out to NETHER_PLUME_CLEAR, so at the 24 that shipped, a player
				// standing on the lava sea had every column within 24 blocks scaled
				// down and the ones they were standing next to taken out entirely.
				// The report that opened batch 529 - one thin stripe against the
				// horizon - is that bubble seen from inside. The option's own note
				// has the numbers; the default is 8 now.
				float clearArea = clamp(
					length(samplePos) / NETHER_PLUME_CLEAR, 0.0, 1.0);

				plume = NetherPlumeDensity(worldPos, clearArea);

				// The glow is shaped by the density: the expression below is
				// (1 - exp(-NETHER_PLUME_ABSORPTION * density)) * 0.25 * density,
				// which climbs with density so the core of a column is the brighter
				// part and its edges fall away. It was inverted in batch 520 from the
				// earlier exp(-density), which was brightest where the smoke is
				// thinnest. That shape is what makes the looping baked field read as
				// a lit mass rather than an outline. The 0.25 is the same fixed
				// normalisation as before; the overall brightness is
				// NETHER_PLUME_OPTICAL, kept at its shipped 0.32.
				//
				// The colours come from the shared helpers in volumetric_fog.glsl
				// (batch 1051). NetherPlumeColor(plume, height01) keeps the warm
				// layered palette (batch 1049): a warm orange base
				// NETHER_PLUME_COLOR, a bright orange core NETHER_PLUME_CORE_COLOR
				// and a deep red edge NETHER_PLUME_EDGE_COLOR, layered by coreness
				// through NETHER_PLUME_CORE_GRADIENT. On top of that,
				// NetherPlumeHeight01(worldPos.y) feeds the height-keyed warm-to-cool
				// ramp: the red-orange bottom turns towards the blue-grey
				// NETHER_PLUME_TOP_COLOR near the top (heightT smoothstep 0.55..0.95).
				// The defaults of OPTICAL, DENSITY, ABSORPTION, EXPONENT,
				// EXTINCTION, CORE_GRADIENT and EDGE_GAIN are unchanged, and so are
				// the emission curve and absorbance weighting below.
				//
				// The glow is weighted by what already stands between it and the eye:
				// pow(absorbance, NETHER_PLUME_EXPONENT), with NETHER_PLUME_EXPONENT a
				// fixed internal 2.0 since batch 1048. The scatter below multiplies by
				// absorbance once more (batch 524's front-to-back term), so the
				// plume's light actually arrives as absorbance raised to 3.0: a column
				// that has already taken half of what is behind it dims the glow
				// behind it to an eighth where one absorbance would leave it at a
				// half. That puts the light on a column's near face and leaves its far
				// side dark. The ceiling smoke and the haze below carry no such
				// weighting.
				//
				// The core-to-edge gradient (NETHER_PLUME_CORE_GRADIENT) lives in the
				// helpers: coreness is still a smoothstep of the returned density
				// between 0 at the thin edge and 1 from NETHER_PLUME_CORE_DENSITY
				// (0.5) upward. NetherPlumeColor uses it for the warm column's
				// centre and edge (NETHER_PLUME_COLOR towards a mix of the deep red
				// edge and bright orange core); NetherPlumeWeight uses it for the
				// brightness between NETHER_PLUME_EDGE_GAIN and 1.0. At 0.0 the warm
				// colour is exactly NETHER_PLUME_COLOR and the weight 1.0; at the
				// shipped 0.6 the thin edge keeps 0.35 of its light and leans to the
				// deep red edge, while a core is the bright orange colour at full
				// weight. The gradient does not control the height ramp: the cool top
				// from NETHER_PLUME_TOP_COLOR is mixed in by height alone. Both
				// helpers change light only, not the density the baked volume
				// returned, and neither costs a fetch.
				//
				// The absorbance the march is holding is deliberately NOT part of the
				// gradient: it is the near/far-face weighting above, and folding it
				// in here as well would darken the same side twice.
				float height01 = NetherPlumeHeight01(worldPos.y);
				vec3 plumeColor = NetherPlumeColor(plume, height01);
				float plumeWeight = NetherPlumeWeight(plume);

				emission = plumeColor * plumeWeight
					* ((1.0 - exp(-NETHER_PLUME_ABSORPTION * plume)) * 0.25 * plume
						* NETHER_PLUME_OPTICAL * NETHER_PLUME_DENSITY)
					* pow(absorbance, NETHER_PLUME_EXPONENT);
				#endif // NETHER_PLUMES

				// The ceiling smoke goes in plainly instead. It has no inside and
				// outside to be brighter than - it is a flat layer under a roof.
				#ifdef FOG_NETHER_CEILING
				//
				// And it fades at half weight, by what the plumes have taken
				// rather than by a coefficient of its own: it is a sheet the ray
				// crosses briefly, not the column it spends its length in, so it
				// should not blot out as much. It adds no extinction of its own.
				emission += NETHER_CEILING_SMOKE_COLOR
					* (NetherCeilingSmokeDensity(worldPos)
						* NETHER_CEILING_SMOKE_OPTICAL)
					* (absorbance * 0.5 + 0.5);
				#endif // FOG_NETHER_CEILING

				// And the third of the Nether's three: the thin haze that is
				// simply in the air rather than gathered into anything.
				//
				// Emission only. It adds nothing to absorbance, and that is
				// not an oversight: this haze is far too thin to take anything
				// out of what is behind it, and the reference pack says the same
				// of its own.
				//
				// Its colour is gl_Fog.color, the fixed-function built-in,
				// because the game fills that in per biome in the Nether - so the
				// crimson forest, the warped forest, the soul sand valley and the
				// basalt deltas each tint it themselves, and it costs no uniform
				// of this pack's. That is the whole reason it is read here.
				//
				// But this pack has never read gl_Fog anywhere before, and the
				// composite stage is not where that built-in is normally
				// populated: a black one would come out of the normalize below as
				// a flat grey haze, which is not what this dimension looks like.
				// So it is guarded, and below a small length the colour is
				// replaced by a plain constant instead.
				#ifdef FOG_NETHER_HAZE
				vec3 hazeColor = gl_Fog.color.rgb;

				if (length(hazeColor) < 1e-4) {
					hazeColor = vec3(0.35, 0.12, 0.10);
				}

				// The 0.25 scales the colour down: this is a tint over the air
				// rather than a light of its own.
				emission += normalize(hazeColor + 1e-6) * 0.25
					* (NetherHazeDensity(worldPos) * NETHER_HAZE_OPTICAL);
				#endif // FOG_NETHER_HAZE

				// Where the order matters. What a step sends towards the eye
				// is what reaches it through everything the ray has already
				// crossed, so it goes in weighted by the absorbance the march is
				// holding as the step begins, and the extinction this step
				// charges is applied after it - front to back, which is the order
				// the single-scattering integral is written in. Until batch 524
				// every step went in at full weight, so the glow of the plumes
				// behind a near one reached the eye as though that plume were not
				// there, and the layer glowed through itself. The composite
				// cannot answer for that on its own: what it multiplies by this
				// pass's fourth channel is the frame BEHIND the medium, not the
				// medium's own light.
				// The whole of what this step sends towards the eye, in the order
				// the integral is written in - see the notes above the two lines
				// this replaces.
				scatter += emission * stepLength * absorbance;

				// The other half of what smoke does: it takes light out of what
				// is behind it as well as putting its own in. Charged per block
				// of plume the ray crosses, which is how a medium's optical
				// depth is charged.
				//
				// The density option is in here as well as in the emission, so
				// that turning the smoke up thickens it rather than only
				// brightening it.
				//
				// NETHER_PLUME_EXTINCTION is the number to tune. Every figure
				// in this note is at the pair batch 534 ships - density 2.0, extinction
				// 0.03 - and every one of them is a transmittance, which is the fraction
				// of what is behind the medium that reaches the eye. A sight line
				// through a column's core of about 0.5 keeps 30.1% of it over twenty
				// blocks and 5.0% over fifty; one through the field at its own mean
				// plume of 0.353 keeps 42.9% over the same twenty blocks and 1.71% over
				// the whole 96-block march, where the core keeps 0.31%. So the columns
				// silhouette against the lava without the layer becoming a black wall,
				// which is what this dial is for.
				//
				// What a transmittance does when the density or this is changed is
				// not proportional, and that is the trap: what doubles is the OPTICAL
				// DEPTH, which is the exponent, so doubling it squares the transmittance
				// and halving it takes the square root. Batch 534 lowered the density
				// from batch 529's 3.0 to 2.0 and this from 0.06 to 0.03, so the product
				// that scales every depth fell to a third of what it was: every figure
				// above is batch 529's own raised to the power one third - its core's
				// twenty blocks go from 2.7% to 30.1%, and its whole-march mean from
				// five parts in a million to 1.71%.
				//
				// The figures the earlier versions of this note carried are kept
				// here as the pairs that produced them, because each was true of one:
				// 17% and about 1% are batch 528's twenty- and fifty-block core rows at
				// density 1.5 with the extinction at 0.06; 41% and 10% are the same two
				// rows at 1.5 with 0.03, which is the pair before that batch and the
				// reason it raised this option, a column that leaves the background as
				// it was having no edge to read; 2.7%, 7.9% and five parts in a million
				// are batch 529's rows at density 3.0 with 0.06, the last of them being
				// the 96-block march at the field's own mean plume of 0.353; and the
				// 1.9% and 23% that stood here for that same march are batch 528's, the
				// first at the density the contrast raise had just produced and the
				// second at the mean plume of 0.168 it measured then. 54% and 1.3%
				// were not the pair any of those batches shipped: 54% is the twenty-block
				// row with the extinction still at 0.03 and 1.3% is the core's own
				// 96-block row at that same 0.03.
				//
				// The formula is untouched, and this is the dial if the Nether reads as
				// too closed in. Raise it for smoke you cannot see through, lower it for
				// smoke that only veils, and set it to 0.0 to take the fading out
				// altogether - which is a bottom the slider still has, although the
				// shipped 0.03 is now the second step on it rather than the step below
				// the top.
				#ifdef NETHER_PLUMES
				absorbance *= exp(-plume * NETHER_PLUME_ABSORPTION
					* NETHER_PLUME_DENSITY * stepLength * NETHER_PLUME_EXTINCTION);
				#endif // NETHER_PLUMES

				// b1064: the air fog is its own switch. On, a dry Nether ray
				// falls through to the shared air branch below with netherAir
				// true (fixed NETHER_FOG_LIGHT, no Overworld shadow). Off, the
				// pixel stops here exactly as the plumeful branch did before.
				#ifndef FOG_NETHER_AIR
				continue;
				#endif
			}
		}

		// The density is asked for a world position, not a camera-relative one:
		// the patches are fixed to the world, so that walking past them shows
		// them sliding by rather than standing still.
		// This test CANNOT FIRE, and saying so is the fix (batch 580). The
		// comment here used to claim it skips the shadow fetch for every step above
		// the layer and keeps a high camera as cheap as a low one. It does not:
		// VolumetricFogDensity returns `exp(-max(y - base, 0) / height)` times the
		// noise and the option dials, and an exp() is never zero - it is small, not
		// absent - so the branch has never been taken and the saving it promises has
		// never been banked. An audit found it by asking what the function actually
		// returns rather than what the comment said.
		//
		// It is left in place, unreachable, rather than replaced with a threshold:
		// a threshold would change the fog, since the medium above the layer is thin
		// but not empty and the whole point of an exponential layer is that it has no
		// edge. Making the saving real would mean deciding how thin is nothing, and
		// that is a decision about how the fog looks rather than about how it costs.
		// What is fixed is the claim, not the branch.
		float mistDensity;
		// b1064: the third out parameter is the tail's source air (analytic-tail
		// density before the near-field switches). With default switches it equals
		// density - mistDensity; with VOLUMETRIC_FOG off and ATMOSPHERE_FOG on it
		// is still the air the analytic tail integrates after an empty near field.
		float tailSourceAirDensity;
		float density = VolumetricFogDensity(cameraPosition + samplePos, mistDensity, tailSourceAirDensity, rainGate);

		if (density <= 0.0 && (!unifiedAir || tailSourceAirDensity <= 0.0)) {
			// This executed step is empty, so it is the tail's frozen state: both densities
			// zero, accumulated light drops out of the tail and the tail window is 1.
			// Never keep an earlier step's sample.
			// (b1064: a unified-air step with only the near field switched off still
			//  needs the shadow/light sample below for the tail, so it is not skipped.)
			tailAirDensity = 0.0;
			tailMistDensity = 0.0;
			tailLight = vec3(0.0);
			continue;
		}

		// Whether the sun reaches this point of the medium, which is the whole
		// of what makes a shaft. The shadow map answers it directly and at the
		// same resolution the world's shadows are drawn at, so the shafts end
		// where the shadows do.
		//
		// The shadow map is drawn distorted, so it has to be read distorted.
		//
		// This is the whole of why the fog jumped as the player walked, and it
		// took a reader pointing at the shadow distortion to find it. shadow.vsh
		// pushes the map's clip position through distort() before drawing it,
		// and the surface programs push their sampling position through the same
		// function before reading it - see lit.vsh. Reading it undistorted lands
		// on a different place in the map than the one the answer was stored at,
		// and the error is largest exactly where it matters: the distortion
		// packs the map's texels towards the player, so without it one step of
		// the world moves the sample across several texels at once, and the
		// shadow the fog is standing in changes in jumps. That is the same thing
		// the distortion exists to stop the terrain's own shadows doing.
		//
		// The three steps are lit.vsh's, in its order: project to clip space,
		// distort there, and only then move into the map's 0 to 1 space. The
		// distortion works on -1 to 1 coordinates and halves z itself, so
		// applying the viewport transform first would scale the distortion by
		// two and put the depth in the wrong half of the buffer.
		// b1050: the shadow map answers for the sun, and Nether air has no Overworld
		// sun. Its visibility stays at 1.0 without projecting into the map, finding
		// the border or sampling shadowtex1. Every other path runs the block below
		// unchanged.
		float sunVisibility = 1.0;

		if (!netherAir) {
			vec3 shadowPos = (shadowProjection
				* (shadowModelView * vec4(samplePos, 1.0))).xyz;

			shadowPos = distort(shadowPos) * 0.5 + 0.5;

			// And the answer is faded out at the edge of the map rather than cut off
			// there, and it fades towards lit rather than towards shadowed.
			//
			// This is what the surface programs do, and here it is the difference
			// between fog that sits still and fog that jumps: the map covers a box
			// centred on the camera and travels with it, so calling everything
			// outside it shadowed lays a hard edge across the medium where the map
			// ends. Walking one block moves that edge one block, and the whole far
			// half of the fog changes brightness with it. Fading towards lit leaves
			// nothing to move, and being lit by the sun is also what is true out
			// there.
			//
			// The distance is measured to the map's own border, in the map's own
			// coordinates, rather than to the culling box the surface programs use -
			// that one is built from shadowDistance, and this stage is not given it.
			// It is the same border read the other way round, and it needs nothing
			// that is not already in hand: the map spans two shadow distances corner
			// to corner, so a fade of 0.026 of its width is about five blocks, which
			// is the width the surface programs fade over.
			vec2 borderDistance = min(shadowPos.xy, vec2(1.0) - shadowPos.xy);

			float withinShadowMap = smoothstep(
				0.0,
				0.026,
				min(borderDistance.x, borderDistance.y));

			if (withinShadowMap > 0.0001) {
				// FILTERED OVER THE STEP'S OWN FOOTPRINT, and that is the fix for
				// the flicker through leaves (batch 584).
				//
				// The single fetch that used to stand here is a POINT SAMPLE of a
				// high-frequency function. The shaft through a canopy is not a smooth
				// field - it is a hard pattern of lit gaps and dark leaves, and a gap a
				// block or two across subtends less than one shadow texel from far
				// enough away. Point-sampling that at 48 places along a ray, where each
				// sample's position moves with the camera, is textbook aliasing: the
				// sample lands in a gap or on a leaf, and which one changes as the player
				// walks, so the ray's answer swings the full way between lit and dark from
				// one frame to the next.
				//
				// The resolution is what makes it visible, and the author reported
				// exactly that: bad at a quarter of the frame, absent at full resolution.
				// This pass marches ONE ray per fog texel, so at a quarter of the frame
				// one ray stands for sixteen pixels and its single shadow answer is asked
				// to represent all sixteen - but the leaf pattern varies across those
				// sixteen at a scale the one ray cannot see, so the texel flickers as a
				// unit. At full resolution each pixel has its own ray, the pattern is
				// resolved across pixels rather than aliased into one, and any flicker
				// left is sub-pixel and the frame's own temporal resolve handles it.
				//
				// Why the temporal denoise could not save it, which is worth knowing
				// before trusting a filter to: the denoise drops the history in proportion
				// to how much the colour DISAGREES, and a swing between fully lit and
				// fully shadowed is not noise to it - it looks exactly like the fog
				// genuinely changing, which is the case the history is supposed to be
				// dropped for. Filtering is the only answer; averaging cannot fix a signal
				// that is wrong in the same way every frame it is wrong.
				//
				// The width is the STEP'S FOOTPRINT and not a fixed softness, because
				// that is the quantity the aliasing is against. A step of the march covers
				// a volume, not a point - that is what stepping through a medium means -
				// and its cross-section is (stepLength / distance) radians across. Asking
				// the map for the average over that cross-section is therefore not a
				// blur laid over the answer; it IS the answer the sample was always meant
				// to stand for, and the unfiltered version was the approximation.
				//
				// And that is also why this does NOT change the full-resolution path,
				// which the author could see was already right: the footprint is a
				// property of the march, and the march is identical at both resolutions.
				// The filter widens for the quarter-resolution case because it makes the
				// same request of the map; it does not widen because the buffer got
				// smaller. Nothing here reads the buffer size or the option, so the
				// resolution bug cannot come back through this door.
				//
				// The width is the loop's own `stepLength`, declared above with the
				// two ends of the step rather than recomputed here: one name for one
				// quantity, and the two ends are what the sample's position was made
				// from as well.

				// ONE WHOLE STEP, where the two earlier attempts used half of one. The
				// sweep is what decided it: sixteen taps at 0.50 x step jitter 3.89% over
				// frames and at 1.00 x step they jitter 1.85%, and the radius is the only
				// thing that changed. Half a step does not span the volume the sample
				// stands for, so the canopy's gaps fall between the taps instead of being
				// averaged across them.
				//
				// `spread` here is a RADIUS and `pcfScale` applies it to a kernel whose
				// own RMS radius is 0.783, so the taps end up spanning about one step.
				//
				// The distance is `samplePos`'s own length and not a fresh one: that
				// vector is this step's centre in camera-relative space, and it is made
				// from the same `start` and `end` the step's length is, so the two
				// quantities in the ratio describe the same volume. Taking the distance
				// from anywhere else - the fragment's own depth, say - would measure the
				// footprint of a different step.
				//
				// Why there is a division at all, given that a shadow map for a
				// directional light is ORTHOGRAPHIC and a length in blocks is therefore a
				// constant number of map texels wherever it is: because the map is
				// DISTORTED, and the distortion divides the map's coordinates by
				// `length(pos.xy) + factor` (see /lib/distort.glsl). That gathers the map
				// towards the player, which is a perspective-like compression of the map's
				// own coordinates, so the width this filter has to ask for in those
				// coordinates is the world-space width divided by the distance it is being
				// gathered from.
				//
				// `shadowProjection[0][0]` is the map's own blocks-to-clip scale, which
				// for an orthographic projection is 1 over the half-width of the box the
				// map covers - 1/128 here, the shadow distance the pack ships.
				//
				// The ceiling: a ray that grazes along the layer has a long step and a
				// short distance to it, and without a bound the taps would walk the whole
				// map and read the shadow of somewhere else entirely. 0.02 of the map is
				// about five blocks at these settings, which is already wider than any gap
				// this is for.
				float spread = min(stepLength / max(length(samplePos), 1.0)
					* shadowProjection[0][0], 0.02);

				// AN IRREGULAR KERNEL, SPANNING ONE WHOLE STEP, AND DELIBERATELY NOT
				// ROTATED (batch 586). This replaces two earlier attempts, and the
				// measurement that replaced them is the whole of the reasoning - see
				// _chain/_team_bfog/fog_jitter_sweep.py and fog_jitter_spatial.py.
				//
				// The march sums a fixed pattern of shadow answers over 48 steps, and as
				// the camera moves every sample slides across the canopy. What the eye
				// reads as crawling is how much that sum CHANGES from frame to frame, so
				// that is what was measured: one fog texel's brightness over 240 frames of
				// walking, as a percentage of its own mean.
				//
				// a single point sample (before b584)          6.93%
				// 4 taps on a square, radius 0.50 x step        27.13%   <- b584 shipped this
				// 16 taps, radius 1.00 x step, not rotated       1.85%
				//
				// SO b584 MADE THE CRAWL WORSE, by nearly four times, and that is why
				// the author reported the artifact right after it. Four taps at half a step
				// apart put their spacing at about the canopy's own period, which is
				// resonance rather than filtering - the taps land in the same gaps together
				// and miss together, and the sum swings. The sweep shows the same filter at
				// other radii swinging between 5% and 27%, which is what aliasing against a
				// regular pattern looks like, and it is exactly the reason a single radius
				// was not enough to see it with.
				//
				// AND THE PER-FRAME ROTATION WAS PURE COST. It was added to break a
				// static pattern, and measured, it does not: a 16-point kernel is already
				// irregular enough that neighbouring texels do not share a pattern to
				// break, so rotating each of them by its own hash makes neighbour-to-
				// neighbour contrast 3.46 times WORSE and the row's spread 2.86 times
				// worse - it manufactures the noise it was meant to remove. In time it
				// makes every frame differ from the last, which is the definition of the
				// artifact being fixed. It is gone.
				//
				// What did work is the radius and the tap count TOGETHER, and neither
				// alone: at one whole step the kernel spans the volume the sample stands
				// for - a step through a medium is a volume, not a point - and sixteen
				// points fill it evenly enough that the canopy cannot resonate with them.
				//
				// The kernel is the same 16-point list the world's shadow filter uses.
				// See /environment/lighting/shadowmap.glsl, which is where it is written
				// down and where its provenance and its measured properties are. It is
				// repeated here rather than reached by an include because that file
				// declares `shadowtex1` and `shadowDistance` for the world's own purposes
				// and this pass declares both itself - two declarations in one program do
				// not compile.
				float shadowAverage = 0.0;

				// The kernel's RMS radius is 0.783, so dividing by it makes the filter as
				// wide as `spread` says rather than about a quarter wider.
				float pcfScale = spread / 0.783;

				for (int i = 0; i < 16; i++) {
					vec2 pcfOffset = pcfDisk[i] * pcfScale;

					// texture() on a shadow sampler compares the third component against
					// what the map holds there and returns the result, with the hardware
					// doing the filtering.
					shadowAverage += texture(shadowtex1,
						vec3(shadowPos.xy + pcfOffset, shadowPos.z));
				}

				shadowAverage /= 16.0;

				sunVisibility = mix(
					1.0,
					shadowAverage,
					withinShadowMap);
			}
		}

		// The light this step of the medium sends towards the eye: what the
		// medium is lit by, how much of it the sun reaches, and how much medium
		// there is. There IS a transmittance term in the loop now: further down,
		// mediumTransmittance weights the scattered light that reaches the eye
		// from this step (and mid-step mediumTransmittance is the running
		// product before this step is added); absorbance accumulates the
		// transmittance of the scene behind the medium, and both are attenuated
		// by the same air/mist transmittances and the same farTaper window.
		//
		// TWO TERMS because a volume of air has two sources of light, and until
		// batch 580 there was only the first (batch 580; the audit that found it is
		// the one that read both implementations side by side). With only the sun
		// term a step in shadow contributed EXACTLY zero - `sunVisibility` is the
		// whole of the light - so the fog was not dimmed where the sun was blocked,
		// it was deleted, and the shape of the hole was the shadow map's silhouette.
		// Air takes light from the whole sky, so what a shadow does is change the
		// colour the medium scatters and barely change how much of it there is.
		//
		// The ambient term is NOT weighted by `sunVisibility`, and that is the
		// entire point: what blocks the sun does not block the sky. Bliss makes the
		// same split - `LightColor*shadows*... + AmbientColor*...`, its
		// lib/overworld_fog.glsl:338 - and it is the same arrangement the pack's own
		// clouds already use, where `cloudLightAmbient` and `cloudLightDirect` are
		// separate uniforms.
		//
		// 0.5 on the ambient, and it is the one number here rather than a
		// derivation: a medium lit from a hemisphere receives about half of what the
		// same medium lit by a disc of the same radiance would, and the pack's sky
		// ambient is already the average over the sky. Too high and the fog stops
		// responding to the sun at all, which is the old artifact with the sign
		// reversed; too low and the shadow outline comes back.
		// The phase applies to the SUN term and NOT to the ambient one, and that
		// split is the whole reason the phase is worth having (batch 582). An
		// ambient term is light that arrived at the medium from every direction
		// before it was scattered towards the eye, so it has no angle to the sun to
		// depend on - weighting it by `lightPhase` would make the sky's own light
		// directional, which is the one thing it is not. Bliss separates them the
		// same way: its `shadows*sunPhase` multiplies the light term and its
		// `AmbientColor` is added outside the angle entirely.
		// b1050: Nether air gets its own fixed colour and nothing from the
		// Overworld's sun, ambient or shadow answer. Every other path keeps the
		// original two-term expression below unchanged.
		vec3 stepLight = netherAir
			? NETHER_FOG_LIGHT
			: (fogAmbientColor * 0.5
				+ mediumColor * (sunVisibility * lightPhase));

		// Freeze this valid step's sample for the analytic tail. `tailLight` is a copy of
		// `stepLight` at this point (NOT a reassignment of stepLight); tailAirDensity is
		// the same air/mist split the step below uses. Only the unified dry Overworld air
		// reads these after the loop; every later valid step overwrites them. density > 0
		// was already guaranteed here, and an empty step cleared them above.
		if (unifiedAir) {
			tailAirDensity = tailSourceAirDensity;
			tailMistDensity = mistDensity;
			tailLight = stepLight;
		}

		// HOW MUCH OF THIS STEP'S LIGHT ACTUALLY REACHES THE EYE (batch 599).
		//
		// Until this existed the fog was added with NOTHING attenuating it: every step
		// contributed in full no matter how far away it was, so under water the far end
		// of the march accumulated light without limit and read as a glow. Air gets
		// away with that because the pack's own per-fragment fog fades what is behind
		// the shafts, and the note on `absorbance` below says as much; water does not,
		// because there the medium is six times denser AND the water itself absorbs, so
		// the far field came out bright where it should have been a deep dark blue.
		//
		// The argument is the step's LENGTH, not its distance from the eye, because
		// this is the light lost on the way BACK along that piece of the ray: each step
		// attenuates by its own thickness, and the running product is the transmittance
		// from that step to the camera. That is the same quantity the medium's density
		// is measured in, and it is why the weight is the product and not a distance.
		//
		// Divided by 16 because WaterAbsorption's argument is normalised to 1.0 at
		// full water depth, which both of its other callers reach at 15 to 16 blocks -
		// 16 here rather than 15 to match the 1/16 slope those callers use, so that a
		// block of ray and a block of depth cost the same. At that scale
		// WaterAbsorption(1.0) is exp(-16, -3, -1): the red is gone, the green is at
		// 5%, the blue at 37%. That is the deep blue-green the pack's own comments call
		// the correct look for water, reached here by the same arithmetic.
		//
		// In air the argument is exactly zero and WaterAbsorption(0.0) is exactly
		// one, so this is a no-op above the surface and the shipped air look does not
		// move. That is deliberate rather than a happy accident: the air's own
		// attenuation is a separate question and this batch does not answer it.
		//
		// AND THE MARCH'S OWN FAR END FADES OUT (batch 601). Without this the
		// medium was a straight ramp - light added in proportion to distance, since
		// nothing attenuates it in air - and that ramp was then CUT at
		// VOLUMETRIC_FOG_DISTANCE. A gradient that stops moving while it is still
		// steep reads as an edge, and the author saw it as a bright band with a fixed
		// horizontal border near the horizon.
		//
		// Evaluated at the step's MIDPOINT, because the window is a property of
		// where the step is rather than of either end of it, and a step at the very
		// end of the march must be able to come out at zero. The last step overshoots
		// VOLUMETRIC_FOG_DISTANCE slightly - the dither can push `t1` past one - and
		// this is what keeps that overshoot from contributing anything.
		//
		// smoothstep, so the window's slope is zero at both of its ends. The
		// accumulated light therefore arrives at its final value flat, and it leaves
		// the untouched part of the ramp flat too - a linear taper would put a corner
		// at its own start, which is the same defect moved rather than removed.
		//
		// Only the medium takes it. The Nether's plumes do not need it and are
		// deliberately left alone: they already attenuate their own light
		// (`absorbance`, NETHER_PLUME_EXTINCTION), so their far end is already flat.
		// This is for the path that had nothing shaping its far end at all.
		//
		// SCATTER AND EXTINCTION SHARE THIS WINDOW. farTaper weights both
		// `scatter += ... * farTaper` terms below, and the same taper is mixed
		// with the step's transmittance into farWindow =
		// mix(1.0, airTransmittance * mistTransmittance, farTaper), which now
		// multiplies BOTH `absorbance` and `mediumTransmittance`. The scatter
		// weight of a step is therefore (1 - T) * farTaper and its kept
		// transmittance is T * farTaper + (1 - farTaper) = 1 - (1 - T) * farTaper:
		// at farTaper = 1, farWindow = T and this is the original expression
		// exactly; at farTaper = 0, farWindow = 1 and the scatter and the
		// extinction of that step are both switched off together, so the far
		// quarter closes down without the "darkening only" mismatch the old
		// separately-weighted absorbance/mediumTransmittance had.
		float stepMid = (start + end) * 0.5;
		float farTaper = 1.0 - smoothstep(
			VOLUMETRIC_FOG_DISTANCE * (1.0 - VOLUMETRIC_FOG_FAR_TAPER),
			VOLUMETRIC_FOG_DISTANCE,
			stepMid);

		// For the unified Overworld dry air only, drop the old closing window
		// (farTaper = 1) on this step and let the analytic tail continue the
		// Beer-Lambert accumulation to the real surface / border endpoint. Every other
		// pixel keeps the taper's original value. The locked declaration and the scatter /
		// farWindow / WaterAbsorption statements below are textually unchanged.
		if (unifiedAir) farTaper = 1.0;

		// ⚠️ THE MIST IS LIT AND OCCLUDED ON ITS OWN TERMS (batches 901-902). The medium's
		// `stepLight` is `fogAmbientColor * 0.5` plus what the sun gets through, which on an
		// overcast day is a dark grey; a wisp that only brightened by that amount, and then had
		// its own light attenuated by the extinction added in 901, read as dust rather than as
		// mist. So the mist's scatter is scaled by RAIN_MIST_BRIGHTNESS - the stand-in for the
		// multiple scattering this march does not integrate - and its absorption by
		// RAIN_MIST_EXTINCTION, which ships at 0.35 rather than the physical 1.0 for the same
		// reason. The air keeps both at exactly 1.0.
		float airDensity = density - mistDensity;

		// ⚠️ THE SCENE HAS TO BE ATTENUATED BY THE SAME DENSITY THAT LIGHTS IT (batch 930).
		//
		// What stood here was `scatter += stepLight * litDensity * stepLength * ...` and an
		// extinction that only the mist paid. That is additive light with nothing taken away, so
		// the brighter the fog the whiter the terrain behind it - the author's screenshot is a
		// snowfield washed to a white sheet with the hillsides showing through as pale grey. It is
		// not a density that is too high and not a colour that is too bright: it is the composite.
		//
		// BOTH REFERENCE PACKS COMPOSITE AS A CONVEX MIX, `scene * T + fog * (1 - T)`, so the fog
		// can never be brighter than the brighter of the two and never adds unbounded light:
		// Bliss `composite3.fsh:392` `color * volumetrics.a + volumetrics.rgb` where its rgb is
		// `fogLighting - fogLighting * fogVolumeCoeff` (lib/overworld_fog.glsl:345), and Sundial
		// `libs/Atmosphere.glsl:271` `mix(scatteringColor, color, absorption)`.
		//
		// So the air gets the same treatment: Beer-Lambert over one step, `1 - exp(-density*step)`
		// of light added and `exp(-density*step)` of scene kept. The rain mist keeps its own
		// optical depth and its two non-physical multipliers (brightness 2.0, extinction 0.35) for
		// the reasons above - they are about what the march cannot integrate, not about whose
		// light it is.
		float airTransmittance = exp(-airDensity * stepLength);
		float mistTransmittance = mistDensity > 0.0
			? exp(-mistDensity * stepLength * RAIN_MIST_EXTINCTION)
			: 1.0;

		scatter += stepLight * (1.0 - airTransmittance) * mediumTransmittance * farTaper;
		scatter += stepLight * RAIN_MIST_BRIGHTNESS * (1.0 - mistTransmittance)
			* mediumTransmittance * farTaper;

		// And the occlusion half, which used to be the mist's alone: the scene behind this step is
		// attenuated by the same optical depth that was just lit. `mistDensity` is exactly 0
		// outside the band and `exp(-0.0)` is exactly 1.0, so clear weather is untouched in that
		// term and only gains the air's, which is the point of the batch.
		float farWindow = mix(1.0, airTransmittance * mistTransmittance, farTaper);
		absorbance *= farWindow;
		mediumTransmittance *= farWindow;

		mediumTransmittance *= WaterAbsorption(
			isEyeInWaterFog == 1 ? stepLength * (1.0 / 16.0) : 0.0);

	}

	// THE ANALYTIC TAIL, after the one march loop and before the non-finite guard below.
	// Only ATMOSPHERE_FOG-on, default-absorption, unified Overworld/End dry opaque
	// non-hand pixels take it. It starts at `tailStart`: the end of the last actually executed step
	// (a skipped step's start >= surfaceDistance break exits before the state update, and
	// a density <= 0 executed step cleared the frozen sample), and ends at this ray's own
	// surface, capped at the render-distance border. With the prefix no longer closing
	// farTaper for unified pixels, prefix and tail are one Beer-Lambert accumulation over
	// the same ray.
	//
	// O(1) APPROXIMATION: the tail is NOT a per-step re-evaluation. It freezes the last
	// valid step's local air / rain-mist densities and its stepLight and holds them
	// constant over the remaining length. NO new texture / shadow fetch, NO
	// VolumetricFogDensity or VolumetricFogNoise / phase / shadow sample, NO new
	// WaterAbsorption call (dry air is its exact no-op), and no second loop.
	//
	// The endpoint is min(realSurfaceDistance, borderFogDistance). The old border band is
	// drawn separately by deferred's FogBorderOnly under BORDER_FOG, not applied here
	// again. A non-finite or absurd length fails the positive, bounded test and leaves the
	// prefix alone; the original non-finite guard below still protects raw.
#if defined(ATMOSPHERE_FOG) && WATER_ABSORPTION_METHOD == REFRACTION_ASSISTED
	if (unifiedAir && hasLastStep) {
		float tailEnd = min(realSurfaceDistance, borderFogDistance);
		float tailLength = max(0.0, tailEnd - tailStart);
		if (tailLength > 0.0 && tailLength < 1.0e9) {
			// b1065: only a DH-projected tail has its attenuation length capped; the
			// native tail, the prefix, the endpoint and the frozen sample are untouched.
			float tailExtinctionLength = tailLength;
			#ifdef DISTANT_HORIZONS
				if (!nativeDepth) { tailExtinctionLength = min(tailLength, DISTANT_HORIZONS_TAIL_MAX_LENGTH); }
			#endif
			float tailAirT = exp(-tailAirDensity * UNIFIED_TAIL_DENSITY_SCALE * tailExtinctionLength);
			float tailMistT = tailMistDensity > 0.0
				? exp(-tailMistDensity * UNIFIED_TAIL_DENSITY_SCALE * tailExtinctionLength * RAIN_MIST_EXTINCTION)
				: 1.0;
			// Same order as one step: the air's scattered light first, then the rain
			// mist's own brightness-weighted share, each weighted by what the prefix lets
			// reach the eye; then the same window attenuates what is behind and the
			// medium's own scattered light.
			scatter += tailLight * (1.0 - tailAirT) * mediumTransmittance;
			scatter += tailLight * RAIN_MIST_BRIGHTNESS * (1.0 - tailMistT)
				* mediumTransmittance;
			float tailWindow = tailAirT * tailMistT;
			absorbance *= tailWindow;
			mediumTransmittance *= tailWindow;
		}
	}
#endif

	// ⚠️ A NON-FINITE STEP MUST NOT REACH THE HISTORY (batch 931). A lightning strike was putting an
	// inf/NaN through this march, and the temporal denoise then smeared it across the frame as the
	// black patches the author photographed. The idiom is the pack's own - `!(x < big)` is true for
	// both NaN and infinity, where `isnan`/`isinf` are not available in every profile this file is
	// built for - and the replacement is "no fog", which is the only answer that cannot be worse.
	if (!(dot(scatter, scatter) < 1.0e18) || !(absorbance < 1.0e6)) {
		scatter = vec3(0.0);
		absorbance = 1.0;
	}

	vec4 raw = vec4(scatter, absorbance);

	// This pass writes THIS FRAME'S RAW fog only. The temporal resolve lives in
	// /composite1.fsh: it reads this raw as its current-frame neighbourhood and
	// clamps a separately kept history against that neighbourhood before
	// upscaling in composite2. Keeping the raw and the history in different
	// places is the point - the old self-referential denoise (which read the
	// previous frame out of this same colortex1) was removed with batch 1046.
	fogScatter = raw;
}
