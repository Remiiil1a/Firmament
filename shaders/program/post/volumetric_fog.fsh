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

// One ray per half-resolution pixel, from the eye to whatever the depth buffer
// shows, accumulating the light the medium scatters towards the eye on the way.
//
// It writes the scattered light and nothing else - not the fading of what is
// behind it. The pack's own fog already owns that, per fragment, in the surface
// programs; doing it here as well would count it twice, and doing it here
// instead would mean moving a term that four other things read. See the same
// note in the settings file.
//
// The one exception is the Nether's plumes, which do fade what is behind
// them. That fading travels in the fourth channel of this pass's own buffer,
// which is why the output below is a vec4 and no longer the bare colour it
// used to be. Every other path leaves the fourth channel at 1.0, so for them
// the pass is still the addition it has always been - see where absorbance is
// worked out in main().
//
// Half resolution, and the result is a wide smooth glow with no edges of its
// own, which is the case upscaling handles best: the sampling is bilinear and
// nothing in it needs a sharp boundary kept.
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
// What this does NOT affect: the upscale in composite1 gates its taps by
// comparing depthtex0 with depthtex0 - fragment against fragment - so which depth
// the MARCH stopped at is a separate question from which fog texel belongs to which
// surface. The two are genuinely separable and only the march changes here.
uniform sampler2D depthtex1;

// The depth WITH the translucent pass in it: the surface the pixel actually shows.
//
// Read for one purpose only (batch 593), and never to stop at blindly: where the
// water program has marked this pixel as water and the camera is not under water,
// this is the water's surface and the march ends there. See where the two depths are
// used, and colortex2's alpha for how the mark is made.
uniform sampler2D depthtex0;

// The buffer the world programs write their sky light into - and, in its GREEN
// channel, the water mask this pass needs.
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
// and the composite stage is given it - composite1.fsh reads it, for its resolve
// and for the reflection it now applies - so like cameraPosition this one is safe
// to use here.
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
// renders into this buffer - and it is asked and not sampled at the top of
// main() for exactly that reason. The buffer IS sampled further down, by the
// temporal denoise, and that is legal for a different reason: Iris gives each
// colortex two sides and has a composite pass read one while writing the other,
// which is what makes the history read at the bottom of main() a read of the
// previous frame rather than a read of this one. See the note there, and
// BATCH_LOG.md b569 for the documentation that was checked.
uniform sampler2D colortex1;

// Where a world point was on the previous frame's screen, for the temporal
// denoise at the bottom of main().
//
// The four uniforms are declared here rather than in /lib/reproject.glsl,
// which declares none of its own on purpose: a second declaration of one uniform
// in one program does not compile, and that file is included by a vsh and by
// three programs that each declare their own set.
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform vec3 previousCameraPosition;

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

// distort(), which the shadow map has to be read through - see the note where it
// is used. The same include lit.vsh and shadowmap.glsl take.
#include "/lib/distort.glsl"

// ReprojectWorldPosition(), the pack's one copy of "where was this point on the
// screen a frame ago" - the same function the temporal resolve, the reflection's
// history and the motion blur all take their movement from. The temporal denoise
// below is its fourth caller, which is the point of it being a file: a second
// copy of a reprojection is a second place to fix the next time one is found
// wrong. See the note on it in /lib/reproject.glsl.
//
// Included here, after the uniforms above, and not at the top of the file:
// that file declares no uniforms of its own and needs four in hand before it can
// be expanded - gbufferPreviousProjection, gbufferPreviousModelView,
// previousCameraPosition and viewWidth/viewHeight, the last two of which are
// declared above as well.
#include "/lib/reproject.glsl"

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

// And it keeps its contents between frames, which is what makes the temporal
// denoise at the bottom of main() possible at all: the denoise reads the
// previous frame's result back out of this very buffer as its history, and a
// buffer cleared every frame would have nothing in it to read.
//
// This line is the whole effect, and deleting it kills the denoise silently -
// the buffer goes back to being cleared to vec4(1.0) every frame, every frame is
// then averaged against that instead of against the fog, and a still frame looks
// plausible while the accumulation converges on "no fog at all". The copy in
// shaders.properties does NOT do the same job: Iris reads this directive out of
// the GLSL sources (its documentation puts it in "any GLSL shader file", and
// Bliss ships all sixteen in one included file) and its shaders.properties
// parser has no case for it. The properties line is there so that the flag is
// visible beside the size.buffer line it belongs to, and for no other reason.
const bool colortex1Clear = false;

// colortex1 can be named by DRAWBUFFERS, which reaches as far as nine - so this
// pass keeps the older directive and matches the rest of the pack, unlike the
// SMAA and bloom passes which have to reach past it.
/* DRAWBUFFERS:1 */

layout(location = 0) out vec4 fogScatter;

// The temporal denoise.
//
// The march takes ONE ray through each texel of this buffer, with its steps
// offset by a dither that changes every frame, so a single frame of it is a
// single sample of a noisy estimator: what the eye is given is the step
// boundaries and the patch noise of the medium, and nothing in this pass can
// average them away because there is nothing else to average them with. This
// stage is that average. It reads the previous frame's result back through the
// camera's own reprojection, keeps it if it looks like a plausible value for
// this texel, and mixes the two - which is the "denoise" half of what
// Bliss Shader's VLTemporalFiltering() does for its own volumetrics
// (shaders/dimensions/composite3.fsh, and see BATCH_LOG.md b569 for the
// line-by-line comparison of what was taken from it and what was not).
//
// It is a SEPARATE stage rather than more steps in the march, because the two
// buy the same thing at very different prices: the march's cost is the shadow
// fetch per step - the single most expensive instruction in this pack - while
// this stage's is ONE fetch of a quarter-resolution buffer plus the one depth
// read the march had already made, on a target a sixteenth of the frame's size.
//
// One fetch, and not the nine this started with. The first version bounded
// the history by the mean and the deviation of the texel's 3x3 neighbourhood,
// and that could not work for a reason worth keeping in front of a reader: every
// read of this buffer inside this pass returns the PREVIOUS frame's accumulated
// value (see the note on colortex1 below), so a neighbourhood of it measures an
// already-averaged signal, its spread is far below the per-frame noise, and the
// bound it makes contains the very ghost it was meant to reject. Nine fetches to
// reject nothing. What replaced it costs no fetches at all: the history against
// the frame being drawn, which is a measurement the one-pass shape can actually
// make. See the note on FOG_DENOISE_CHANGE_TOLERANCE.
//
// The options are in /environment/effects/volumetric_fog.glsl with the rest
// of the medium's, NOT here: the menu registers an option by finding its
// `#define` in the sources, and where that define lives is where a reader looks
// for what the option does. What is here is only what the option switches on,
// plus the one tuning constant below.

// The variance clamp this stage was designed around, kept as a note rather than
// as a constant.
//
// The plan was Salvi's variance clipping - the same bound the temporal resolve
// uses in composite1.fsh, the history held inside the current texel's
// neighbourhood mean plus or minus a multiple of its standard deviation. It is
// the right bound for a resolve because a resolve HAS the current frame's
// neighbourhood: composite1 reads colortex0, which this frame's geometry has
// just written.
//
// This pass does not have it, and that is the whole story of this stage's
// first attempt. The only buffer it can read is the one it is writing, and a
// composite pass reads the side of a colortex that holds the PREVIOUS frame (see
// the note on colortex1 below). So a 3x3 of it is a 3x3 of already-averaged
// values: its spread is that of the accumulated signal rather than of the
// per-frame noise, the band built from it is narrow AND contains the ghost it is
// supposed to exclude, and the clamp cannot reject anything. It measured nine
// fetches per texel and did nothing with them.
//
// What replaced it is on the other side of the same problem: instead of bounding
// the history by data that is not the current frame, compare the history against
// the current frame directly. That is VOLUMETRIC_FOG_DENOISE_TOLERANCE below,
// and it is a measurement one pass CAN make.

// How far a history's brightness may be from this frame's before the history
// starts to be distrusted, as a fraction of the brighter of the two.
//
// 1.0 - so the falloff only begins when the two differ by the whole of the
// brighter one, which is a doubling or a halving. That is a scene change: a door
// opening on a lit room, the water closing over the eye, a portal. Everything
// below it is the marching noise and must be averaged, not distrusted.
//
// This started at 0.25, and the user's report is what found it: "the denoise
// on and off look about the same". They were right, and the arithmetic says why.
// `raw` is one sample of the estimator while `history` is an average of ten, so
// the difference between them is dominated by raw's own per-frame error - at the
// relative noise a 24-step march reaches over a thin medium, a quarter threshold
// fires on about a THIRD of all texels every frame (see the model in BATCH_LOG.md
// b569). A hard test cannot sit above that noise and below a real change at the
// same time; this one no longer has to, because it scales the weight instead of
// throwing the history away.
const float VOLUMETRIC_FOG_DENOISE_TOLERANCE = 1.0;


// How far along the ray the temporal denoise's anchor sits, in blocks.
//
// A distance with NO DEPTH IN IT, and that is the whole point. At a silhouette
// the depth the march stopped at flips between the thing in front and the thing
// behind - a point-sampled depth does, which is what fixed the mosaic - so
// anything built from that depth flips with it, and an anchor that flips hands the
// reprojection a different world point every other frame. That is the drag the
// author reported after batch 573. A point at a fixed distance along the ray has
// no depth in it and nothing to flip.
//
// A median filter over the neighbouring depths was tried first and abandoned
// on measurement, not on taste: at a silhouette a neighbourhood is about half near
// samples and half far ones, so the middle of nine sits exactly on the boundary
// between the two groups and moving ONE sample across it moves the answer the
// whole way from one surface to the other. filter_choice.py shows the true median
// of nine swinging the full 30 blocks; every order statistic does. Only a mean is
// stable, and a mean is what caused the mosaic - it returns a distance no surface
// has.
//
// The cost of anchoring on the ray instead of the surface: a texel whose fog
// belongs to a wall right in front of it is reprojected as though it belonged to a
// point further along the same ray. That is a small error - and it is the SAME
// error every frame, which is the difference between a history that can be
// averaged and one that cannot.
//
// Not a knob, and not in the menu: it wants to be a typical distance into the
// medium, the same for every texel and every frame. A quantity that varies per
// texel is a quantity that can vary per frame, which is the failure being fixed.
const float FOG_DENOISE_ANCHOR_DISTANCE = 64.0;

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

	float depth = texelFetch(depthtex1, depthPixel, 0).r;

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
	float waterMask = texelFetch(colortex2, depthPixel, 0).g;

	if (isEyeInWaterFog == 0 && waterMask > 0.5) {
		depth = texelFetch(depthtex0, depthPixel, 0).r;
	}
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
	// falls back to when it distrusts its history. So a NaN here does not merely
	// spoil one pixel's fog: it disables the fallback that exists to recover from
	// a bad history.
	//
	// composite1.fsh:255-276 guards the identical expression twice - an early
	// return for `!(depth < 1.0)`, and a ceiling on the quotient because `w`
	// reaches zero at the far end of the depth range. This file had neither.
	//
	// The early return is the honest answer for the sky: there is no surface
	// there, so there is no distance to it. The march below is given the far end
	// of the medium instead, which is what it already does when it finds nothing.
	vec3 viewPos;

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

		vec4 viewPosH = gbufferProjectionInverse
			* (vec4(screenCoord * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0));
		vec3 divided = viewPosH.xyz / viewPosH.w;

		// A ceiling, because the division above is by a `w` that reaches zero at
		// the far end of the depth range. Written as a comparison rather than as
		// min(), because min() cannot order a NaN - a NaN fails this test and
		// takes the ceiling. That is what makes the guarantee hold for every input.
		float distance = length(divided);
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

	// What the medium lets through to the eye: one everywhere but the Nether,
	// where every step through a plume takes a bite out of it. It is left
	// exactly at one on every other path on purpose - what is behind the shafts
	// is already faded per fragment by the pack's own fog, and fading it a
	// second time here would count it twice. See the note at the top.
	float absorbance = 1.0;

	// What the medium's OWN scattered light loses on the way back to the eye, and
	// it is deliberately NOT the variable above (batch 599). The two look alike and
	// are not the same question: `absorbance` multiplies what is BEHIND the shafts and
	// is left at one on purpose, because the pack's per-fragment fog has already faded
	// that, while this weights the light the march itself gathered - which nothing else
	// has touched. Keeping them apart is what fixes the far end of an underwater march
	// without darkening the scene behind it a second time.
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

	#ifdef NETHER_PLUMES
		// Asked once for the pixel rather than once per step. It is a uniform
		// comparison, so it costs nothing either way, but a branch inside the loop
		// whose answer cannot change within the pixel is the kind of thing a
		// compiler is not always free to lift out on its own.
		bool inNether = NetherDimension();
	#endif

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
		if (start >= surfaceDistance) {
			break;
		}

		// `eyeOffset` is not decoration (batch 598): everything the march samples is
		// placed relative to this, so leaving it out displaced every sample by the bob's
		// own translation. See where it is worked out.
		vec3 samplePos = eyeOffset + rayDirection * ((start + end) * 0.5);

		#ifdef NETHER_PLUMES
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

				vec3 worldPos = cameraPosition + samplePos;

				float plume = NetherPlumeDensity(worldPos, clearArea);

				// Inverted in batch 520. This used to be exp(-density), which is
				// brightest where the smoke is THINNEST and leaves a dense column with a
				// dark core - the shape the reference pack has, and the reason its plumes
				// read as outlined ropes. Here the core is the bright part and the edges
				// fall away, which is also what makes the churn legible: what rolls past is
				// a lit mass rather than a moving outline. The 0.25 keeps the brightest a
				// column can get at about what that curve gave it, so the change is about
				// where the light sits and not about how much of it there is.
				//
				// And batch 529 measured what "what that curve gave it" actually was,
				// which is where that batch's report came from. Its figures are that
				// batch's and are quoted here at ITS pair, optical 0.016 and density
				// 1.5: at a column's own half density of 0.5 the emission expression
				// below comes out at 0.0019 of a white frame per block of plume crossed,
				// and that batch put a quarter of it at the eye once the absorbance
				// weighting was on the glow - so its 0.6% for a 13-block crossing and
				// its 1.7% for a saturated core are light DELIVERED, not light emitted.
				// A column that is half a percent of the frame is a column nobody can
				// see, which is the near-black picture that opened that batch.
				//
				// That quarter was a round number for a weighting worth working out
				// rather than rounding: a sample's light arrives as the emission times
				// absorbance raised to NETHER_PLUME_SHADING + 1.0 - this option's
				// exponent and batch 524's own multiply, which is one more - and the
				// mean of that over a crossing of transmittance T is (1 - T^3)/(3 * -ln
				// T). At the pair batch 534 ships - optical 0.32, density 2.0,
				// extinction 0.03 - a half-density crossing has T = 45.8%, so 38.6% of
				// the light put into it arrives, which makes the same thirteen blocks
				// 65.7% of a white frame emitted and 25.4% of it delivered. Both of
				// those are the numbers this note is now built on, and every figure
				// below that is called ARRIVING is on that definition. The 0.25 is left
				// alone anyway: it is the null case for the sliders that were tuned
				// around it, and the gain belongs on NETHER_PLUME_OPTICAL, where it can
				// be seen and undone. See that option for the arithmetic on both sides
				// of it.
				//
				// Batch 528: and the glow is weighted by what is already between it
				// and the eye. Every term above is a function of the local density and of
				// nothing else, so on its own it cannot draw a form - a sample in the
				// middle of a column and a sample at its near face come out identical, and
				// what the eye is given is a soft blob with no edge to it, which is the
				// report that opened the batch. A medium is also not lit through itself:
				// what a sample sends towards the eye arrives through the smoke in front
				// of it, so it goes in weighted by that fraction raised to
				// NETHER_PLUME_SHADING. The near face of a column comes out bright and
				// the far face dark, and the column reads as a form against the lava
				// instead of as haze.
				//
				// This is an ADDITIONAL weighting and not the only one. The scatter
				// below is multiplied by the absorbance once more, in the front-to-back
				// order the integral is written in, and that multiply is batch 524's - so
				// the exponent the plume's light actually arrives with is
				// NETHER_PLUME_SHADING + 1.0, which is three at the shipped 2.0: a column
				// that has already taken half of what is behind it dims the glow behind
				// it to an eighth, where one absorbance would leave it at a half.
				//
				// absorbance is a product of exp()s over a march that never reaches
				// past VOLUMETRIC_FOG_DISTANCE, and its worst case over those 96 blocks -
				// a full-density column end to end, at the top of the extinction range -
				// is about 1e-20 rather than zero at the density batch 534 ships, so
				// pow() here is never handed the one input it has no value for. (The
				// 1e-15 this note carried until batch 534 is the same arithmetic at the
				// 1.5 the density shipped at from batch 520 to batch 528, and batch
				// 529's 3.0 puts it below 1e-30 - still a number in a 32-bit float,
				// whose smallest subnormal is about 1.4e-45.)
				//
				// The core-to-edge gradient (batch 534): the light a column sends
				// is not spread evenly across its width. The density above is the one
				// thing this pass holds that says how far into a column a sample sits -
				// the pillar field in NetherPlumeDensity is read in the horizontal
				// plane only, so it peaks at a column's core and falls to nothing in
				// the gaps between columns - and it is already in hand, so the shape
				// costs one smoothstep and four mixes and no fetch and no step.
				//
				// coreness is 0 at the thin edge of a column and 1 from
				// NETHER_PLUME_CORE_DENSITY upwards, and that constant is the half
				// density the arithmetic in the options calls a column's core: the
				// field's own mean plume is 0.353 and a typical surviving pillar is
				// 0.51, so a typical pillar's middle comes out at one and everything
				// thinner than 0.5 lands somewhere on the ramp between.
				//
				// The four mixes are written around the constants the pass already
				// had, so that NETHER_PLUME_CORE_GRADIENT at 0.0 gives back exactly
				// the colour and the weight the emission had before the option
				// existed - mix(x, y, 0.0) is x, to the bit - and that is the null
				// case this pack asks of every shaping option. The slider is a
				// compile-time constant, so at 0.0 the whole gradient folds away.
				//
				// The absorbance the march is holding is deliberately NOT part of
				// this. It is the other half of a column's shape and it already has an
				// option of its own - NETHER_PLUME_SHADING weights the glow by it,
				// which is what puts the light on a column's near face - and folding
				// it in here as well would darken the same side twice and make the
				// gradient depend on what stands in front of a column rather than on
				// where the sample sits inside it.
				float coreness = smoothstep(
					0.0, NETHER_PLUME_CORE_DENSITY, plume);

				vec3 plumeColor = mix(NETHER_PLUME_COLOR,
					mix(NETHER_PLUME_EDGE_COLOR, NETHER_PLUME_CORE_COLOR, coreness),
					NETHER_PLUME_CORE_GRADIENT);

				// ⚠️ BATCH 825: THE TONE, which is saturation and not brightness.
				//
				// The three colours above are all authored with a red of exactly
				// 1.00, so the field's hue lives entirely in how far green and blue
				// sit below it. Pulling both towards the red therefore desaturates
				// the column without dimming it - a pale column and a white-hot one
				// are the same brightness, and that is the distinction this option
				// is for.
				//
				// ⚠️ It is applied to the COLOUR and not to the emission, so it
				// cannot be used as a second brightness dial: the luminance of the
				// result is unchanged, because the red channel is what carries it
				// and the red channel is not touched.
				//
				// 1.0 is the null case and gives back the authored colours exactly.
				plumeColor = mix(plumeColor, vec3(plumeColor.r), 1.0 - NETHER_PLUME_TONE);

				float plumeWeight = mix(1.0,
					mix(NETHER_PLUME_EDGE_GAIN, 1.0, coreness),
					NETHER_PLUME_CORE_GRADIENT);

				vec3 emission = plumeColor * plumeWeight
					* ((1.0 - exp(-NETHER_PLUME_ABSORPTION * plume)) * 0.25 * plume
						* NETHER_PLUME_OPTICAL * NETHER_PLUME_DENSITY)
					* pow(absorbance, NETHER_PLUME_SHADING);

				// The ceiling smoke goes in plainly instead. It has no inside and
				// outside to be brighter than - it is a flat layer under a roof.
				//
				// And it fades at half weight, by what the plumes have taken
				// rather than by a coefficient of its own: it is a sheet the ray
				// crosses briefly, not the column it spends its length in, so it
				// should not blot out as much. It adds no extinction of its own.
				emission += NETHER_CEILING_SMOKE_COLOR
					* (NetherCeilingSmokeDensity(worldPos)
						* NETHER_CEILING_SMOKE_OPTICAL)
					* (absorbance * 0.5 + 0.5);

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
				vec3 hazeColor = gl_Fog.color.rgb;

				if (length(hazeColor) < 1e-4) {
					hazeColor = vec3(0.35, 0.12, 0.10);
				}

				// The 0.25 scales the colour down: this is a tint over the air
				// rather than a light of its own.
				emission += normalize(hazeColor + 1e-6) * 0.25
					* (NetherHazeDensity(worldPos) * NETHER_HAZE_OPTICAL);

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
				absorbance *= exp(-plume * NETHER_PLUME_ABSORPTION
					* NETHER_PLUME_DENSITY * stepLength * NETHER_PLUME_EXTINCTION);


				continue;
			}
		#endif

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
		float density = VolumetricFogDensity(cameraPosition + samplePos, mistDensity, rainGate);

		if (density <= 0.0) {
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

		float sunVisibility = 1.0;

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

		// The light this step of the medium sends towards the eye: what the
		// medium is lit by, how much of it the sun reaches, and how much medium
		// there is. There is no transmittance term in the loop because this pass
		// adds light rather than replacing any - see the note at the top.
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
		vec3 stepLight = fogAmbientColor * 0.5
			+ mediumColor * (sunVisibility * lightPhase);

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
		float stepMid = (start + end) * 0.5;
		float farTaper = 1.0 - smoothstep(
			VOLUMETRIC_FOG_DISTANCE * (1.0 - VOLUMETRIC_FOG_FAR_TAPER),
			VOLUMETRIC_FOG_DISTANCE,
			stepMid);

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
		absorbance *= airTransmittance * mistTransmittance;
		mediumTransmittance *= airTransmittance * mistTransmittance;

		mediumTransmittance *= WaterAbsorption(
			isEyeInWaterFog == 1 ? stepLength * (1.0 / 16.0) : 0.0);

	}

	vec4 raw = vec4(scatter, absorbance);

	// ⚠️ A NON-FINITE STEP MUST NOT REACH THE HISTORY (batch 931). A lightning strike was putting an
	// inf/NaN through this march, and the temporal denoise then smeared it across the frame as the
	// black patches the author photographed. The idiom is the pack's own - `!(x < big)` is true for
	// both NaN and infinity, where `isnan`/`isinf` are not available in every profile this file is
	// built for - and the replacement is "no fog", which is the only answer that cannot be worse.
	if (!(dot(scatter, scatter) < 1.0e18) || !(absorbance < 1.0e6)) {
		scatter = vec3(0.0);
		absorbance = 1.0;
	}

	// TEMPORAL DENOISE BEGIN

	// What the march made, before the denoise touches it. Kept apart rather than
	// denoised in place so that the one path that cannot have a history is one
	// assignment rather than three, and so that a debug view of the noisy buffer
	// is a view of what the march actually produced.
	vec4 resolved = raw;

	#ifdef VOLUMETRIC_FOG_DENOISE
		// There is no history in the first frames of a buffer's life, and the
		// test is on the frame rather than on the buffer's contents because a
		// buffer that has never been written holds whatever the driver left in
		// it: this one is not cleared - see colortex1Clear in /composite.fsh,
		// without which there is nothing to accumulate onto - so its first
		// contents are undefined and may well be plausible-looking values. Three
		// frames is enough for the flip to have put a written frame on both sides,
		// which is the condition that makes the read below a read of the frame
		// before this one.
		//
		// ⚠️ BATCH 791: THE FRAME COUNT IS NOT ENOUGH ON ITS OWN, AND THE REASON
		// IS THE SAME ONE composite1.fsh CARRIES.
		//
		// `frameCounter >= 3` is correct only while the counter is reset when the
		// buffers are allocated. Iris pre-warms the pipeline at the title screen
		// (Iris.java:152), which caches the dimension AND resets the counter, and
		// the title screen then renders for as long as the player leaves it there
		// - each frame advancing the counter (MixinGameRenderer.java:473).
		// Entering the world calls preparePipeline for a dimension that is already
		// cached, so PipelineManager.java:27-29 does NOT reset it: the counter
		// arrives in the world already past 3, this test passes on the very first
		// frame, and the history is read while it is still uninitialised.
		//
		// A pack reload does not show it because destroyEverything() calls
		// destroyPipeline(), which clears `pipelinesPerDimension`
		// (PipelineManager.java:90) - so the next preparePipeline DOES reset the
		// counter. That asymmetry is the reported symptom exactly.
		//
		// So the read is also gated on the CONTENT. The alpha this pass writes is
		// the scattering's own, and a texel that was never written holds whatever
		// the driver left there - which is not a number this pass can produce. The
		// test is the pack's usual comparison form, because a NaN fails every
		// comparison and so is rejected by the negation.
		if (frameCounter >= 3) {
			// Where this texel was on the previous frame's screen.
			//
			// `rayDirection` is ALREADY A WORLD DIRECTION, and that is the one
			// thing this block has to get right: it was taken through the transpose
			// of the view matrix near the top of main() - see the note there, which
			// is also where batch 596 explains why the transpose and not the mod's
			// inverse - and it was never brought back. So neither branch below may
			// put it through a view matrix a second time. Doing so rotates it by the
			// camera's own rotation twice, and the point that comes out is not this
			// ray: at a yaw of ninety degrees it lands ninety degrees away, the
			// reprojection reads a texel with nothing to do with this one, and the
			// noise the stage removes comes and goes as the player turns - a defect
			// no still frame can show.
			//
			// The point that is reprojected is a choice, and it is the whole
			// difference between a denoise that follows the world and one that
			// slides across it. A ray through a pixel covers everything from the eye
			// to wherever it stops, and the history has to be looked up at ONE
			// point; which point is right depends on what stopped the ray:
			//
			// * it stopped on something solid - a hill, a wall, the ground - and
			// the fog on screen is what is in front of THAT SURFACE. The point
			// is the surface, at the distance the march stopped at, so the fog
			// and the history are anchored to the same place in the world and
			// both walk with the camera;
			// * it stopped at the far end of the medium, over a sky pixel - there
			// is no surface, and the fog on screen is the whole column. What
			// anchors it is the DIRECTION, and nothing about where the camera
			// is or has walked: the point is one block along the direction from
			// the PREVIOUS eye, which cancels the walk out of the difference
			// the reprojection takes. Using the current eye there instead would
			// carry the whole frame's movement into the history and slide the
			// fog sideways across a sky that is not moving.
			//
			// The split is on the OPAQUE surface being at the far plane, which is
			// the same test composite1.fsh makes to mean "nothing was drawn here" and
			// the same depthtex1 the march read - not on surfaceDistance reaching
			// VOLUMETRIC_FOG_DISTANCE, which is where the MARCH stops and not where
			// the surface is. The two are different questions: a hill two hundred
			// blocks away caps the march at 96 and is still a surface the fog
			// belongs to.
			//
			// Opaque, because that is the depth the march now stops at (batch 590).
			// A pixel showing only glass reads as "far plane" here and takes the sky's
			// branch of the reprojection, which is right: behind the glass there is
			// open air, and air is what the sky's anchor is for.
			//
			// The held item is not reprojected like the world, for the reason
			// composite1.fsh gives in full: it is attached to the camera, so it
			// stays put relative to the eye while the world slides past, and
			// reprojecting it with the camera's translation makes it drag its own
			// history along with the walking. Cancelling the translation the same
			// way - by adding back the difference - leaves the reprojection
			// rotation-only. The threshold is the game's own non-linear depth, so
			// it is Mellow Shader's empirical number, which is where the resolve
			// took it from; the fog over a held item is a small part of the frame
			// and getting the branch slightly wrong costs a small error in it.
			const float FOG_DENOISE_HAND_DEPTH = 0.56;

			// Whether the camera moved at all since the previous frame.
			//
			// This is not an optimisation and it is the fix for the defect that
			// made this whole stage a no-op in its first shipped build (b569, and
			// the user's report is what found it: "the denoise on and off look about
			// the same"). When the camera has not moved, the reprojection is an
			// identity and there is nothing to compute - but computing it anyway
			// costs accuracy, not just time: the point is rebuilt from the depth
			// buffer, the depth buffer is written by geometry drawn with the TAA's
			// sub-pixel jitter, and the projection inverse is the un-jittered one, so
			// the reprojected coordinate comes back a fraction of a pixel off. That
			// fraction is enough to give `velocity` a non-zero value, which lowers
			// the history weight - and, far worse, it is different for every texel
			// and every frame, so the weight itself becomes a per-frame noise field.
			// A stage whose blend factor flickers is a stage that does not average.
			//
			// With the camera still there is nothing to reproject and the history
			// is simply this texel: the buffer holds the previous frame at the same
			// index, so the read needs no coordinate at all. That is the case a
			// player is in whenever they stop to look at the fog, which is when the
			// marching noise and its flicker are visible in the first place.
			// "Still" means the camera has not MOVED and not TURNED, and until
			// batch 592 only the first half was tested (batch 592). Comparing
			// positions alone calls a camera that is spinning on the spot still, so a
			// player looking around took this path: the history was read from the
			// SAME SCREEN TEXEL, which after a rotation shows a completely different
			// part of the world. The denoise then averaged this frame's fog with fog
			// from somewhere else entirely, and the result was fog that appeared to
			// swim along with the view instead of sitting in the world - the author's
			// report, and the reason this is compared against the view matrix.
			//
			// The MODELVIEW and not the projection: the projection carries the
			// sub-pixel TAA jitter, which changes every frame even when nobody has
			// touched the mouse, so including it would mean this branch never ran.
			//
			// Matrix equality is four column comparisons because GLSL has no
			// equal() for matrices - equal() is the vector one, and a matrix is not a
			// vector to the language however much it looks like one.
			bool cameraStill =
				all(equal(gbufferModelView[0], gbufferPreviousModelView[0]))
				&& all(equal(gbufferModelView[1], gbufferPreviousModelView[1]))
				&& all(equal(gbufferModelView[2], gbufferPreviousModelView[2]))
				&& all(equal(gbufferModelView[3], gbufferPreviousModelView[3]));

			vec4 history = raw;

			// Whether the reprojection found anything, kept outside the branch
			// that computes it: the debug view at the end of this stage needs it, and
			// a diagnostic that reads a variable its own branch declared would not
			// compile. The camera-still path has no reprojection to have failed, so
			// it starts true.
			bool historyFromScreen = true;

			// And the same for the coordinate itself, and this one is a compile
			// error rather than a convention: the velocity below is worked out from
			// it and sits OUTSIDE this branch, so a `Reprojection` declared inside
			// would not be in scope where it is read. That is exactly what the first
			// build of this batch did, and the driver said so - "undefined variable
			// reprojection" at the velocity. The still path leaves it at zero, which
			// is what the velocity wants there anyway: with no reprojection there is
			// no movement to measure, and the branch that reads it knows that.
			vec2 reprojectedCoord = screenCoord;

			if (cameraStill) {
				history = texelFetch(colortex1, ivec2(gl_FragCoord.xy), 0);
			} else {
			// The anchor is placed on the RAY and not on the surface, and that
			// is the fix for the drag reported after batch 573. It took two
			// attempts; the first is worth keeping because the arithmetic killed
			// it.
			//
			// What was wrong: the anchor was the surface point, rebuilt from the
			// depth the march stopped at. That depth is point-sampled - which is
			// what fixed the mosaic, see where it is read - and a point-sampled
			// depth FLIPS at a silhouette, between the thing in front and the thing
			// behind. So the anchor jumped between two world points 30 blocks apart
			// every time the view turned a little, the history was read from the
			// wrong place on those frames, and the fog dragged.
			//
			// THE FIRST ATTEMPT WAS A MEDIAN FILTER over the 3x3 of depths, and
			// it does not work - not because it was written badly, but because the
			// geometry forbids it. At a silhouette the neighbourhood is roughly
			// half near samples and half far ones, so the middle of nine sits
			// exactly on the boundary between the two groups, and moving ONE
			// sample across that boundary moves the answer the whole way from one
			// surface to the other. Measured on synthetic neighbourhoods
			// (filter_choice.py): the true median of nine swings by the full 30
			// blocks, and so does any other order statistic. Only a mean is stable,
			// and a mean is precisely what caused the mosaic - it returns a
			// distance that no surface has.
			//
			// So the stable quantity is not a filtered depth; it is the
			// DIRECTION, which has no discontinuity anywhere. A point at a fixed
			// distance along the ray:
			//
			// * reprojects correctly under rotation, because the ray rotates with
			// the camera exactly as the world does;
			// * reprojects correctly under translation, because the point is
			// placed in the world, so the camera moving moves the point against
			// it exactly as it moves terrain;
			// * has NO dependence on any depth, so there is nothing in it to flip.
			//
			// What it gives up is anchoring at the surface, which is what a
			// reprojection prefers when it can be had: a texel whose fog belongs to
			// a wall right in front of it is now reprojected as though it belonged
			// to a point further along the same ray. What that costs is a small
			// reprojection error where the surface is much nearer than the anchor -
			// and what it buys is that the error is the SAME every frame instead of
			// alternating between two surfaces, which is the difference between a
			// history that can be averaged and one that cannot.
			//
			// The sky and the surface now take the same branch, which is the
			// other half of the simplification: there is no longer a test on the
			// depth here at all, so there is nothing for a flipping depth to
			// disturb. The held item keeps its branch, because it is the one case
			// where the answer is genuinely different - it is attached to the
			// camera and does not move like the world.
			// The anchor carries `eyeOffset` as well (batch 598), for the same
			// reason the march does: it is a WORLD point, and a point built from the
			// ray's direction alone starts at the view origin rather than at
			// `cameraPosition`. Leaving it out misplaces the probe by the bob's own
			// translation - half a block at 64 blocks is about 0.45 degrees, so the
			// history was read a few pixels from where that world point actually was.
			// That only blurred the history; it was never the sway. It is fixed here
			// so that the point this reprojects is the point the march sampled.
			vec3 anchorWorldPos = cameraPosition + eyeOffset
				+ rayDirection * FOG_DENOISE_ANCHOR_DISTANCE;

			if (depth <= FOG_DENOISE_HAND_DEPTH) {
				anchorWorldPos += previousCameraPosition - cameraPosition;
			}

			Reprojection reprojection =
				ReprojectWorldPosition(anchorWorldPos, screenCoord);

			// A pixel that was off the screen or behind the camera last frame
			// has no history at all.
			//
			// The fetch is behind the test rather than left to a clamped
			// coordinate. A clamp would make the read legal, but what it would
			// read is the fog at the edge of the screen - a texel with nothing to
			// do with this one - and the clamp would also put a NaN coordinate
			// into a fetch whose result would then have to be discarded anyway.
			historyFromScreen = !reprojection.offScreen
				&& !reprojection.behindCamera;

			reprojectedCoord = reprojection.previousCoord;

			if (historyFromScreen) {
				history = texture(colortex1, reprojection.previousCoord);
			}
		}

			// A history that is not a number, or is infinite, is replaced rather
			// than left to the mix below: a buffer that cannot hold a NaN turns one
			// into an ordinary zero, and a zero that reaches the history is a hole
			// in the fog rather than a dark fog. One bound asks the whole question,
			// and a NaN fails every comparison - which is why the negation is the
			// check.
			//
			// ⚠️ BATCH 793: THE BOUND WAS 1.0e18, AND FOR THIS BUFFER THAT IS NOT A
			// BOUND AT ALL. colortex1 is RGBA16F, whose largest finite value is
			// 65504 - so `dot(history, history)` tops out at 4 * 65504^2, about
			// 1.7e10. Against 1e18 that test is true for EVERY finite value the
			// buffer can hold, including every bit pattern uninitialised VRAM can
			// produce. The guard caught NaN and the infinities and nothing else,
			// which is exactly the case it was written to be more than.
			//
			// The file's own note further down already states this ceiling - it is
			// used there to argue that the FINAL guard is harmless. The same
			// arithmetic proves this one was blind.
			//
			// So the test is now on the values the pass can actually produce. The
			// fog's channels are a scattered radiance and a transmittance: the
			// radiance is a sum of non-negative terms and the transmittance is a
			// product of exp()s, so both are non-negative, and the transmittance is
			// additionally at most one. Anything outside that was not written by
			// this pass - which on the first frame after a world load is every
			// texel, because the buffer is not cleared.
			//
			// Written as comparisons rather than as a range test, because a NaN
			// fails every comparison and so is rejected by the negation. The upper
			// bound on the radiance is generous on purpose: it only has to be
			// larger than anything the march can produce and smaller than the
			// garbage, and the march's own ceiling is far below it.
			bool historyIsFog = history.a >= 0.0 && history.a <= 1.0
				&& history.r >= 0.0 && history.g >= 0.0 && history.b >= 0.0
				&& history.r <= 1.0e6 && history.g <= 1.0e6 && history.b <= 1.0e6;

			if (!historyIsFog) {
				history = raw;
			}

			// How far this texel moved since the previous frame, in pixels of the
			// FRAME.
			//
			// The frame's pixels and not this buffer's, which is the one thing
			// about this number that was got wrong here first. The weight below is
			// the temporal resolve's, and the resolve's velocity is measured on the
			// frame's grid (composite1.fsh); measuring this one on the fog's grid
			// makes a texel of motion mean a quarter of a pixel, so a slow pan that
			// moves the picture one pixel a frame scores a stillness of 0.94 and
			// keeps almost the whole history - which is exactly the movement the
			// weight exists to react to. A pixel is a pixel: the same number the
			// resolve uses, so the same number means the same thing in both.
			//
			// Zero when the camera is still, and it is zero because the history
			// is this texel - there is no reprojected coordinate to measure against,
			// which is the whole point of the branch above. Not a shortcut: the
			// measured coordinate at a standstill is a fraction of a pixel off (see
			// the note on cameraStill), and that fraction would come out here as a
			// per-frame noise field on the blend factor itself.
			vec2 velocity = cameraStill
				? vec2(0.0)
				: (screenCoord - reprojectedCoord) * vec2(viewWidth, viewHeight);

			// How much of the history this texel keeps.
			//
			// The shape is the temporal resolve's, in composite1.fsh: the option
			// is the weight for a texel that did not move, and exp(-|v|^2) takes it
			// towards seven tenths of itself as the texel starts to move. That is
			// what makes a long history usable at all - a long history is the only
			// thing that can average a per-frame sample out, and it is also what
			// smears anything that moves, so the two are split by motion.
			//
			// A whole pixel of motion already scores 0.37, so the floor is what
			// most of a moving frame actually gets. It is 0.7 of the option rather
			// than zero because zero would throw the history away outright on every
			// frame the camera moves at all, which is every frame a player is
			// walking - and the noise this exists to remove does not stop when they
			// do.
			float stillness = exp(-dot(velocity, velocity));
			float historyWeight = VOLUMETRIC_FOG_DENOISE_STRENGTH
				* mix(0.7, 1.0, stillness);

			// How much of the history this texel keeps, given how far the history
			// is from what is being drawn now.
			//
			// This scales the weight, and it does NOT throw the history away.
			// Its first version rejected outright - `historyWeight = 0.0` whenever
			// the two agreed to less than a quarter - and that is what made the
			// whole stage a no-op in the build the user first saw:
			//
			// `mix(raw, raw, w)` is `raw`.
			//
			// The arithmetic behind that is worth keeping, because the mistake is
			// easy to make again. `raw` is ONE sample of the estimator and
			// `history` is an average of about ten, so the difference between them
			// is dominated by raw's own per-frame error - its deviation is the
			// marching noise itself, not a fraction of it. At a relative noise of
			// 0.3, which a 24-step march over a mostly-empty medium reaches easily
			// (BATCH_LOG.md b569 measures this), a quarter threshold fired on about
			// **35% of all texels every frame**; at 0.5 it fired on 57%. A hard test
			// cannot sit above that noise and below a real scene change at the same
			// time, so it is the wrong instrument - it either discards the history
			// or it does nothing.
			//
			// What replaces it is the same measurement used as a weight, which has
			// no cliff in it:
			//
			// * a texel where nothing changed keeps the full weight, and the
			// history averages the dither away - which is the entire purpose;
			// * a texel where the fog really has changed keeps almost none of it,
			// and starts again from this frame;
			// * and a texel where the history is merely noisy is pulled *towards*
			// the current frame rather than being discarded, which is the case
			// the old test could not express at all.
			//
			// The relative form is kept for the reason it was introduced: the
			// scattered light's scale is set by the exposure in shaders.properties
			// and by the time of day, so an absolute difference would be a different
			// test at noon and at dusk. What the reference is matters, though, and
			// it is the LARGER of the two rather than the raw frame: on the raw
			// frame alone, a texel whose history is correctly bright and whose raw
			// sample happens to be dark - which is exactly what the marching noise
			// produces - would read as a large change and be rejected, which is the
			// same defect in a smaller costume.
			//
			// It cannot fire on noise, and that is arithmetic rather than hope:
			// the ratio is a difference over the larger of two positive numbers, so
			// it is bounded by one; and below the scale floor the difference is
			// tested against the floor rather than against nothing, which is what
			// stops two black pixels on a dark night from reading as a change.
			float rawLuma = dot(raw.rgb, vec3(0.2126, 0.7152, 0.0722));
			float historyLuma = dot(history.rgb, vec3(0.2126, 0.7152, 0.0722));

			// ⚠️ BATCH 793: THE TRANSMITTANCE IS PART OF THE DISAGREEMENT, AND IT
			// WAS NOT.
			//
			// The two lines above read `.rgb` only, so a history whose COLOUR agrees
			// with this frame keeps the full weight however wrong its alpha is. That
			// is the wrong channel to leave out: alpha is the transmittance, and the
			// picture multiplies the whole scene by it -
			// `shown = shown * volumetrics.a + volumetrics.rgb` in composite1.fsh.
			// A transmittance of zero blacks out everything behind the fog, so a
			// garbage alpha is a black region, and it was the one channel the
			// falloff could not see.
			//
			// The transmittance is folded in as a third term rather than as a
			// separate test, so that a texel whose alpha has changed is distrusted
			// by the same smooth falloff as one whose colour has - no cliff, which is
			// the whole point of this stage. It is on the same scale as the luma
			// difference because both are in [0, 1]: a transmittance is a fraction
			// and a luma of a normalised colour is too.
			float alphaDisagreement = abs(history.a - raw.a);

			// Floored, so that the ratio cannot be against zero.
			float lumaScale = max(max(rawLuma, historyLuma), 1.0e-4);

			float disagreement = clamp(
				max(abs(historyLuma - rawLuma) / lumaScale, alphaDisagreement)
					/ VOLUMETRIC_FOG_DENOISE_TOLERANCE,
				0.0, 1.0);

			// The floor on the falloff, and it is what makes a real change
			// recover. At 0.0 the history would keep nothing and a texel whose fog
			// had genuinely gone - a door closed over a lit room - would snap to the
			// current frame, which is the cliff this whole change is undoing; at
			// 0.25 a texel that disagrees completely still keeps a quarter of each
			// frame, so a ghost is down to a sixteenth in three frames and gone in
			// about five, while a texel that agrees keeps the full average.
			historyWeight *= mix(0.25, 1.0, 1.0 - disagreement);

			// The weight is checked before it is used, and it is the last place in
			// this pass where a value that is not a number can still get in:
			// previousCoord came out of a clip-space division by its own w, and
			// mix(raw, raw, NaN) is a NaN. Zero rather than anything else, because
			// zero takes this texel from the current frame, which is the one answer
			// that cannot be wrong about a frame already known to be finite.
			if (!(historyWeight >= 0.0 && historyWeight <= 1.0)) {
				historyWeight = 0.0;
			}

			resolved = mix(raw, history, historyWeight);

			// A transmittance outside nothing and everything is not a transmittance.
			// The mix cannot produce one - both of its arms are in range - but the
			// value goes into a buffer the next frame reads back as its history, and
			// the picture multiplies the scene by it, so it is clamped where it is
			// made. It also cannot drift: a value that came back out of range
			// would be mixed in again every frame, so this is what keeps a
			// transmittance a transmittance for as long as the buffer lives.
			//
			// Inside the #ifdef, with the stage it belongs to. Outside it, this
			// line would run on the path where the option is off as well - which is
			// a no-op for the march's own output, whose fourth channel is 1.0 or a
			// product of exp()s, but it is a no-op this batch should not be adding
			// to a path it claims not to touch. See the note on the guard below for
			// the one line that has to stay outside.
			resolved.a = clamp(resolved.a, 0.0, 1.0);

			#ifdef VOLUMETRIC_FOG_DENOISE_DEBUG
				// What the stage actually did with this texel, in colour.
				//
				// This exists because the first shipped version of the stage
				// (b569) was a no-op and NOTHING on this machine could see that: the
				// user's report - "the denoise on and off look about the same" - was
				// the only evidence, and it arrived after the build was delivered. A
				// filter whose whole job is to change what a moving picture looks
				// like cannot be checked by reading its source; it has to be looked
				// at. This is what to look at.
				//
				// The four colours are the four states the stage can be in, and they
				// are the whole diagnosis:
				//
				// * GREY  - `frameCounter < 3`: the buffer has no written history
				// yet, so nothing is being averaged. Should only ever be
				// seen for the first frames after a load or a resize.
				// * BLACK - the camera is still and the history IS this texel:
				// the ideal case, and the one a player is in whenever
				// they stop to look at the fog. **A frame that is not
				// black here while the player stands still is a bug in
				// the reprojection, not in the averaging.**
				// * GREEN - the camera is moving and the reprojection found a
				// texel on screen, so the history was read. Brightness
				// is how much of it was kept after the disagreement
				// falloff: a texel with no history use left is red.
				// * RED   - the reprojection went off screen or behind the camera,
				// so there is no history at all. Saturated red over the
				// whole frame is the signature of a reprojection that is
				// wrong, which is what the double rotation of b569 looked
				// like.
				if (frameCounter < 3) {
					resolved.rgb = vec3(0.5);
				} else if (cameraStill) {
					resolved.rgb = vec3(0.0);
				} else if (historyFromScreen) {
					resolved.rgb = vec3(0.0, historyWeight, 0.0);
				} else {
					resolved.rgb = vec3(1.0, 0.0, 0.0);
				}

				resolved.a = 1.0;
			#endif
		}
	#endif

	// Whatever this buffer holds, nothing that is not a number leaves the pass
	// that fills it - the guard postprocessing.fsh's own UpsampleVolumetrics ends
	// with, for the same reason. One bound asks the whole question, and the
	// fallback is no fog rather than a black speck: no scattered light and full
	// transmittance, which is the state the march above starts from.
	//
	// This one is deliberately OUTSIDE the #ifdef, and it is the only line
	// after the march that is. Both paths end here - the march's own output feeds
	// it when the option is off - so putting it inside would leave the off path
	// unguarded, and putting it inside would also make it dead code on the path
	// it is most likely to be needed on. It does not change any value the march
	// can produce: the buffer is RGBA16F, whose largest finite value is 65504, so
	// dot(x,x) tops out near 1.3e10 against a bound of 1e18.
	//
	// It follows the clamp rather than preceding it, because `clamp(NaN, 0.0,
	// 1.0)` is a NaN - on the denoised path the two are one guard split in two,
	// not two guards.
	if (!(dot(resolved, resolved) < 1.0e18)) {
		resolved = vec4(0.0, 0.0, 0.0, 1.0);
	}

	fogScatter = resolved;
}
