// The volumetric fog's options, in ONE shared header - the only place this pack
// defines any of them.
//
// This header holds the medium's master switch (VOLUMETRIC_FOG, on by default)
// and its two temporal options (VOLUMETRIC_FOG_DENOISE and
// VOLUMETRIC_FOG_DENOISE_STRENGTH). Three programs include it directly:
//
//  * environment/effects/volumetric_fog.glsl - the raw march's density and
//    option file, included by program/post/volumetric_fog.fsh; the final pass
//    (program/post/postprocessing.fsh) gets these options through this include
//    chain as well;
//  * composite1.fsh - the fog's own quarter-resolution temporal resolve;
//  * composite2.fsh - the TAA resolve and the volumetric fog upsample/composite.
//
// Iris discovers options from every connected source file; defining them in one
// header keeps the option set unambiguous (duplicate same-name booleans with
// different annotations can be ignored as ambiguous by Iris's OptionSet) while
// every program reads the same value. Do not redefine these in another file.

// Whether the volumetric fog is drawn at all: the master switch for the medium.
//
// Off, the raw march (program.composite) and its temporal resolve
// (program.composite1) are disabled in shaders.properties. This header is still
// included by composite2.fsh, whose switch guards the fog-only colortex1 sampler,
// the upscale and the final composite so that all of them are compiled out.
// postprocessing.fsh reads the same switch for its DEBUG_GODRAYS_* views. On by
// default.
#define VOLUMETRIC_FOG

// Whether the fog is denoised over time.
//
// The march through the medium is a single-sample estimator per fog texel: one
// ray per texel with step boundaries offset by a per-frame dither, so a raw
// frame is visibly noisy. The temporal resolve lives in composite1.fsh: it
// reads the current raw frame from colortex1, takes the min/max of its 3x3 fog-
// texel neighbourhood (the centre plus its eight neighbours) and clamps the
// independently stored previous frame's resolved history image between those
// bounds, then mixes 10% current raw with 90% of that bounded history. With the
// option off no resolve is compiled and the raw frame is passed through unchanged.
#define VOLUMETRIC_FOG_DENOISE

// How much of the average each new frame keeps: 0.9 is the shipped value, so
// 10% of the current raw replaces the bounded history each frame. Raising it
// lengthens the history and smooths further; 1.0 would freeze it forever and is
// deliberately not in the allowed list. The top of the list is 0.95.
#define VOLUMETRIC_FOG_DENOISE_STRENGTH 0.9 // [0.0 0.5 0.65 0.75 0.85 0.9 0.95]
