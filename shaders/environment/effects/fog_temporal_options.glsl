// The volumetric fog's temporal options (b1046) — ONE definition shared by the
// raw march's density file (environment/effects/volumetric_fog.glsl) and the
// temporal resolve pass (composite1.fsh). Iris discovers options from every
// connected source file; defining them in one header keeps the option set
// unambiguous (duplicate same-name booleans with different annotations can be
// ignored as ambiguous by Iris's OptionSet) while both programs read the same
// value. Do not redefine these in another file.

// Whether the fog is denoised over time.
//
// The march through the medium is a single-sample estimator per fog texel: one
// ray per texel with step boundaries offset by a per-frame dither, so a raw
// frame is visibly noisy. The temporal resolve lives in composite1.fsh: it
// reads the current raw frame from colortex1, takes the min/max of its 3x3 fog-
// texel neighbourhood and clamps the independently stored previous frame's
// resolved history image between those bounds, then mixes 10% current raw with
// 90% of that bounded history. With the option off no resolve is compiled and
// the raw frame is passed through unchanged.
#define VOLUMETRIC_FOG_DENOISE

// How much of the average each new frame keeps: 0.9 is the shipped value, so
// 10% of the current raw replaces the bounded history each frame. Raising it
// lengthens the history and smooths further; 1.0 would freeze it forever and is
// deliberately not in the allowed list. The top of the list is 0.95.
#define VOLUMETRIC_FOG_DENOISE_STRENGTH 0.9 // [0.0 0.5 0.65 0.75 0.85 0.9 0.95]
