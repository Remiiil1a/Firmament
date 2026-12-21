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

// Added 2026-09-13 by Remiiil1a for Firmament - v0.1 (edit of coderbot's Steadfast).

// Temporal anti-aliasing.
//
// TAA renders each frame with a small sub-pixel offset from a fixed 8-frame
// Halton(2,3) cycle (shaders.properties), then averages consecutive frames
// together. Every frame
// therefore samples the scene from a slightly different position inside each
// pixel, and the average over several frames resolves detail that no single
// frame can - which is far cheaper than rendering at a higher resolution.
//
// The two halves of that live here and in composite2.fsh (the TAA resolve is
// composite2 since batch 1046; composite1.fsh is the volumetric fog's own
// temporal resolve, not this pass):
//
//  - TaaJitter() (below) is added to the clip position by the four world
//    vertex shaders - lit.vsh, unlit.vsh, sky.vsh and clouds.vsh, all with the
//    same `gl_Position.xy += TaaJitter() * gl_Position.w` - and that is what
//    offsets the sample position.
//  - The composite2 pass reprojects the previous frame's result onto the
//    current one and averages the two.
//
// The reprojection has no *object* motion in it - the shader mod hands a pack the
// previous camera and its matrices and nothing per entity or per vertex - so
// anything moving relative to the world is handled by rejecting history that
// does not match the current frame rather than by tracking it. What the pack does
// have is one shared, well-defined camera reprojection, in /lib/reproject.glsl,
// which the resolve and the motion blur take their movement from. (The
// reflection's own history took it from there too until batch 664 removed that
// history: since batch 1039 the reflection is applied to `current` by
// composite2 before the TAA resolve and is carried by the resolve's history,
// which is the only history it has. Batches 758-1034 had applied it after the
// resolve instead; batch 1035 took it back out of the history until 1039
// restored the accumulation.)

// What this pass does with the frames it is given. **On by default since v1.0.0** (see below).
//
// ON is the anti-aliasing: the gbuffer programs render with a sub-pixel offset
// that walks one step of a low-discrepancy sequence per frame, and the pass
// averages consecutive frames after reprojecting them onto the current one.
//
// OFF is close to a copy, so that the buffer flow through the pipeline does not
// change: composite2.fsh sets `resolved = currentUsable ? current : vec3(0.0)`
// and writes that resolved value to colortex3 (and, as `shown`, to colortex0;
// shown may then be changed by the water absorption / boundary fog / fog
// composite steps below), rather than doing the reprojection, the clamp and the
// history blend. "Close to", because a pixel the geometry left not-a-number
// still comes out black rather than as itself.
//
// **Why it was off by default for so long: a black blot.** Recorded here as the history
// of the decision, not as a diagnosis: it was reported, reproduced by the user,
// and chased through many batches before the chain that carries it was found -
// see BATCH_LOG.md 136 onwards, and the guards in composite2.fsh that came
// out of it. What is established is only the shape of the experiment: with this
// pass on, a small black region appears in the frame every now and then and
// grows; with it off, none appears at all, over versions of testing. That is a
// correlation and not a diagnosis, and the eight attempts recorded at the time
// failed to turn it into one - so the choice made then was to leave the pass
// available to whoever wants to look at it and take it out of the default path.
// It is not deleted because the write it owns is the pack's temporal history:
// colortex3 is what every frame of the resolve accumulates onto, and since batch
// 1039 it carries the environment reflection too - the reflection is applied by
// composite2 to `current` ahead of the resolve, because being in this history is
// what averages its dither. (Batch 664 had first put it there; batches
// 758-1034 applied it after the resolve, batch 1035 took it out of the history,
// batch 1038 froze the trace's frame phase, and b1039 restored the accumulation
// with the clamp bypass.) Removing the pass means
// keeping that write, and a mistake there breaks something else entirely.
//
// **Anti-aliasing does need it.** It is the pack's only anti-aliasing: the
// jitter is what turns an edge into a gradient over frames, so with this off
// nothing smooths an edge, and what is lost is the temporal averaging of the
// dither - the godrays and the sky's own dither keep their noise. See the
// recorded note at BATCH_LOG.md 163.
//
// The two numbers are frozen. The mode value was 1 before a second mode existed at all,
// and Iris keeps the value an option was set to, so renumbering it would silently
// change what an existing configuration means.
//
// On by default since the v1.0.0 presets: the factory default is the Medium
// tier, which is defined as this pack's own defaults with this on.
// See the profiles in shaders.properties.
#define TAA

// How much of the accumulated history each frame keeps, for a pixel that did not
// move since the previous frame.
//
// BATCH 778: THE OLD 0.125, AND THE COMPARISON THAT PUT IT HERE WAS ARITHMETICALLY
// BACKWARDS. (The value below is the later 0.85; this note keeps the 0.125 story
// because the lesson is in the comparison, not in the number.)
//
// 767 set this to 0.9 on the argument that Bliss's history is 1.1 frames and this
// pack's was 6.7, so a shorter history was the whole of why Bliss's reflection
// looked cleaner. That argument was wrong, and the error is worth recording
// because it is easy to make again:
//
//   Bliss  mix(tonemap(history), tonemap(current), blendingFactor)
//          the third argument is the CURRENT frame's weight, so 0.125 leaves
//          0.875 of the history - 1 / (1 - 0.875) = 8.0 frames.
//   Ours   mix(current, history, historyWeight)
//          the third argument is the HISTORY weight, so 0.125 leaves 0.125 of
//          it - 1 / (1 - 0.125) = 1.1 frames.
//
// The same number means opposite things in the two packs. 767 read Bliss's 0.125
// as a history weight, concluded Bliss ran a 1.1-frame history, and set this
// pack's history weight to 0.9 - which is 10 frames, LONGER than Bliss's 8, not
// 5.8 times shorter. A longer history averages more noise, so the number was
// never the reason the reflection was noisier. The reason was that the reflection
// was not being averaged at all (batch 777).
//
// ⚠️ SO THE OLD 0.125 HERE WAS NOT BLISS'S 0.125. It was the value the author arrived
// at by testing, and it was a 1.1-frame history - much shorter than Bliss's 8.
// The current 0.85 below is a 6.7-frame history, the same order as Bliss's 8.
//
// WHY IT WAS SHORT, AND WHAT IT BOUGHT. Batch 777 made the reflection accumulate for
// the first time, and that exposed a swing the author reports as the reflection
// going dark and bright as the camera moves. While the reflection was applied
// after the resolve (batches 758-1034), the mechanism was in the resolve:
// `current` carried no reflection and `history` did, so the previous frame's
// reflection entered the picture at exactly this weight. `stillness` then drops
// the weight when the camera moves - by up to 30% until batch 1018, and by up to
// 8% since, because that batch put a pixel scale in the term (the note beside
// the resolve in composite2.fsh has the arithmetic) - so the reflection's share
// of the picture drops by that much and comes back when the camera stops. Since
// batch 1039 the reflection is applied to `current` before the resolve and is
// carried by the history (with the clamp bypass), so the swing is no longer
// caused by a reflection present only in `history`.
//
// A short history shrinks that swing in proportion - at the old 0.125 the previous
// frame contributed an eighth. At the current 0.85 the swing is larger, which is
// why the stillness term (now with a pixel scale, batch 1018) carries more of
// the work. The mechanism itself was the
// reflection being composited after the resolve, which was batch 758's arrangement
// (batches 758-1034) and is what kept the reflection from trailing then; since
// batch 1039 it is inside the resolve and the history, guarded by the clamp
// bypass, and b1039 records that trade.
//
// What a short history costs is the averaging of everything else that dithers -
// the godrays most of all. That is the trade, and it is the author's to make.
#define TAA_STRENGTH 0.85 // [0.0 0.05 0.1 0.125 0.15 0.2 0.25 0.3 0.4 0.5 0.65 0.75 0.85 0.9 0.95]

// The radius of the sub-pixel jitter, in pixels.
//
// The sample is placed at `taaJitterX / viewWidth * TAA_JITTER` and the same in
// Y, and shaders.properties builds those from the fixed Halton cycle above.
// The pixel offset is therefore half this option
// times that range: 1.0 (the default) covers the whole pixel, and 0.5 puts the
// sample between the pixel centre and its edge. Lower values trade smoothing
// for less visible flicker, and 0 turns the jitter off entirely - the resolve
// then has no sub-pixel offset to average, so the anti-aliasing is effectively
// disabled without the pass being skipped (what is left of it is the temporal
// averaging of the dither, which does not need a spatial offset).
#define TAA_JITTER 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5]

// How many standard deviations of the current frame's neighbourhood the
// history is allowed to fall outside of.
//
// This is what stops a moving object from dragging its previous positions
// behind it, and it is also what keeps textures from being averaged into a
// smudge: a sample only survives if it looks like a plausible value for this
// pixel. Too tight and the image flickers, because legitimate history gets
// thrown away every frame; too loose and moving objects smear.
//
// BATCH 767: 1.25 IS BLISS'S NUMBER (dimensions/composite5.fsh:375, `float tuner =
// 1.25;`). It was 1.0 here. The two are close enough that this is not the change
// that removed the noise - TAA_STRENGTH is - but it is part of copying the settings
// the author asked for, and it leans the same way: a wider band keeps more of the
// history, which is the opposite of what a short history wants, so it is worth
// knowing that the two numbers pull against each other rather than together.
#define TAA_CLAMP 1.25 // [0.5 0.75 1.0 1.25 1.5 2.0 3.0]


// How much contrast-adaptive sharpening (CAS) to apply to the resolved image,
// to counter the softening that averaging frames together introduces.
#define TAA_CAS 0.0 // [0.0 0.1 0.25 0.4 0.6 0.8 1.0]

// Show the picture this pass was handed on the left of the screen, and the
// picture it produced on the right.
//
// It exists because three attempts at the black blot that appears at a long
// history have all been made by reading the code for somewhere a value could stop
// being a number, and all three found real holes without the blot going away. The
// question that has never been answered is the cheap one: is the black already in
// the frame the geometry drew, or does this pass put it there? Everything
// upstream of this pass is the geometry's problem and everything downstream is
// the resolve's, and the two are worth telling apart before another guard is
// written for either.
//
// Left half: colortex0 as the geometry left it, before anything here touches it -
// including before the repair below, so that a value that is not a number shows
// as the black it is rather than as the patch this pass would have applied.
// Right half: the resolved frame (the TAA result before the water absorption,
// boundary fog and volumetric fog composite steps that follow the debug split).
//
// Which side the blot is on is the whole reading: the left means the source is
// upstream, the right means it is this pass's history, and both means the source
// is upstream and the history is keeping it. See BATCH_LOG.md 133.
//
// Recorded: this is a #define in the file and not an option in the effect menu,
// so nothing in the GUI can turn it on - TAA_DEBUG appears under
// screen.DEBUG_VIEWS in shaders.properties so that the debug-view switch can
// reach it, but what actually enables it is editing this line back to an active
// #define and rebuilding. It is read with plain #ifdef in composite2.fsh rather
// than compared against a value, so leaving it commented out is the normal
// state and costs nothing.
//#define TAA_DEBUG

	// BATCH 777: GUARDED, BECAUSE THE REFLECTION NOISE NEEDS IT TOO.
	//
	// The reflection direction is drawn from a cone, and a draw that does
	// not move between frames is a draw a temporal resolve cannot average -
	// it converges to one sample instead of to the cone. So the noise needs
	// the frame number, and it is reached from three different include
	// graphs. A uniform may be declared once per translation unit, so the
	// three declarations share this marker and exactly one of them compiles.
	//
	// The form is `#if !defined(M)` rather than `#ifndef M` because
	// _check_uniform_dups.ps1 only recognises the first.
	#if !defined(FRAME_COUNTER_DECLARED)
	#define FRAME_COUNTER_DECLARED
	uniform int frameCounter;
	#endif
uniform float viewWidth;
uniform float viewHeight;

// This frame's sub-pixel offset, in normalized device coordinates, computed in
// shaders.properties rather than here.
//
// It is a custom uniform so that the very same number can reach geometry this
// file never sees. Voxy draws its own terrain from its own vertex shader, which
// cannot include this file, so a value computed here could only ever offset the
// geometry drawn by the shaders that do include it - and a frame whose geometry
// is jittered by two different amounts, or by one amount and not at all, is one
// that no reprojection can be correct for. shaders.properties hands it to Voxy
// through that pack's taaOffset field (see voxy.json) as well as declaring it
// as uniform.vec2.taaJitter; the TAA section there is the sequence it is built
// from. Declared here unconditionally, so the uniform exists whether or not
// TaaJitter() below ever returns it.
uniform vec2 taaJitter;

// The offset to add to the clip position.
//
// The caller scales it by the clip position's w, so that it survives the
// perspective divide, which is what makes it a constant offset in pixels rather
// than in world space.
//
// Note that this is deliberately never applied in the shadow pass: the shadow
// map is a lookup table indexed by world position rather than something
// rendered from the camera, so jittering it would only add noise.
//
// At this point in the file the value is in normalized device coordinates and
// already carries TAA_JITTER's scaling (shaders.properties divides by viewWidth
// and viewHeight on the way in), and the answer is zero whenever the mode is not
// TAA_ON. The four world vertex shaders call this and scale it by w, so with the
// mode off they all add nothing and the shadow pass, which never calls it, stays
// unjittered either way.
vec2 TaaJitter() {
	#ifdef TAA
		return taaJitter;
	#else
		// With the anti-aliasing off there is nothing left to jitter for.
		return vec2(0.0);
	#endif
}
