// The volumetric fog's options, in ONE shared header - the only place this pack
// defines any of them.
//
// This header holds the medium's master switch (VOLUMETRIC_FOG, on by default),
// its two temporal options (VOLUMETRIC_FOG_DENOISE and
// VOLUMETRIC_FOG_DENOISE_STRENGTH), and the one depth gate the fog upscale and
// the fog resolve share (FOG_UPSAMPLE_DEPTH_GATE, a constant, not an option).
// Three programs include it directly:
//
//  * environment/effects/volumetric_fog.glsl - the raw march's density and
//    option file, included by program/post/volumetric_fog.fsh; the final pass
//    (program/post/postprocessing.fsh) gets these options through this include
//    chain as well;
//  * composite1.fsh - the fog's own quarter-resolution temporal resolve. As of
//    b1055 P1 it anchors its reprojection on this frame's depth at its pixel
//    (depthtex0, linearised by FogViewDistance) and gates its 3x3 raw envelope
//    with the same FOG_UPSAMPLE_DEPTH_GATE constant the upscale uses;
//  * composite2.fsh - the TAA resolve and the volumetric fog upsample/composite.
//    As of b1055 P1 the fog is composited into `current` BEFORE the TAA
//    resolve, so the TAA neighbourhood and the history it writes carry fog.
//
// Iris discovers options from every connected source file; defining them in one
// header keeps the option set unambiguous (duplicate same-name booleans with
// different annotations can be ignored as ambiguous by Iris's OptionSet) while
// every program reads the same value. Do not redefine these in another file.

// Whether the volumetric air fog itself is drawn: the near-field air medium's
// own switch. Since b1064 it is no longer a master switch for every fog: the
// analytic tail and translucent takeover follow ATMOSPHERE_FOG, the rain/media
// sources below have their own switches, and the pass keeps running while any
// volumetric fog source is on (FOG_VOLUME_PASS at the bottom of this header).
//
// Off, the raw march (program.composite) and its temporal resolve
// (program.composite1) are disabled in shaders.properties. This header is still
// included by composite2.fsh, whose switch guards the fog-only colortex1 sampler,
// the upscale and the final composite so that all of them are compiled out.
// postprocessing.fsh reads the same switch for its DEBUG_GODRAYS_* views. On by
// default.
#define VOLUMETRIC_FOG

// The ONE definition of ATMOSPHERE_FOG, the unified Air fog switch (b1064: only
// the unified Overworld/End air path - raw unifiedAir classification, analytic
// tail and the native translucent / DH takeover). It no longer owns the legacy
// cubic: FOG_LEGACY_ATMOSPHERE below is its own switch.
//
// It is included by environment/fog.glsl (the deferred compatible FogV2 and all
// old Fog / FogV2 callers) and by environment/effects/volumetric_fog.glsl (the raw
// march and its options), so the old cubic and the new analytic tail read one value.
// It is a plain #define with no value token and is deliberately NOT a token in any
// profile: the source default is on, and turning it off in the screen is not written
// back when a preset is applied.
//
// On: for native dry Overworld/End air (batch 1060: ordinary opaque backgrounds AND
// native translucent foregrounds - water, ice/glass/stained glass, native translucent
// entities/clrwl - while the hand, DH, Voxy and the special eyes do not take part),
// the volumetric march and its analytic tail are one medium; the old cubic and old
// closed-form rain haze are skipped there. The native translucent programs skip their
// old FogV2 and fog their terrain reflection border-only instead. A thin pane with
// only sky behind it is not an air endpoint: raw marches on to the depthtex1 sky far
// end, and unifiedAir still owns the pixel through translucentForeground (b1061).
// Off: the tail is not compiled, the old cubic is compiled out, and every pixel falls
// back to the border band and the marched volume with the old farTaper window; native
// translucents keep their old FogV2.
// BORDER_FOG is separate and stays in environment/fog.glsl. The compatible FogV2 keeps
// its cubic under this macro with the noon share fixed at 0.5 (the retired
// noon-strength option is gone).
#define ATMOSPHERE_FOG

// The legacy cubic distance haze: FogCore's atmosphereFog = pow(reach, 3.0) *
// atmosphereFogCoefficient on compatibility/fallback paths. b1064 split this out
// of ATMOSPHERE_FOG so the unified tail and the old cubic are two different
// switches. On by default: compatibility paths keep their old look. It is a
// plain default-ON boolean, like ATMOSPHERE_FOG, and is not a profile token.
#define FOG_LEGACY_ATMOSPHERE

// The volumetric rain fog (VolumetricFogDensity's rainTerm: RAIN_FOG_DENSITY *
// (1 - handover) * weatherStrength, gated by rainGate). On by default, but
// RAIN_FOG_DENSITY ships at 0.0 so the default picture has no rain fog. Off:
// rainTerm is not compiled and the near field and analytic tail get no rain fog.
#define FOG_VOLUME_RAIN

// The volumetric ground rain mist (RainMistDensity: RAIN_MIST wisps on the
// ground while it rains, with their own brightness and extinction). On by
// default. Off: RainMistDensity returns 0 and the rain fog no longer hands its
// density over to the mist, so the rain fog keeps its own rainTerm instead of
// the handover zeroing it.
#define FOG_VOLUME_MIST

// The legacy closed-form rain haze in FogCore (atmosphereFog += (1 - exp(-reach
// / 55)) * rainFogAmount * rainOpen * rainInside) on compatibility paths. Split
// out of the old RAIN_FOG_DENSITY dual role (b1064). On by default; again
// RAIN_FOG_DENSITY ships at 0.0 so the default picture has none.
#define FOG_LEGACY_RAIN

// The Nether's two non-column media (b1064 split out of NETHER_PLUMES, which
// now owns only the baked plume columns). Both default on.
#define FOG_NETHER_CEILING
#define FOG_NETHER_HAZE

// The Nether's thin air (FOG_DENSITY_NETHER through the shared raw air branch
// with NETHER_FOG_LIGHT, no Overworld shadow). Default OFF: before b1064 the
// Nether's plume branch owned every Nether pixel while NETHER_PLUMES was on, so
// the default picture had no Nether air medium; turning the plumes off used to
// expose it. It is now an explicit switch, default off.
//#define FOG_NETHER_AIR

// The underwater boundary fog applied on `shown` after the TAA resolve in
// composite2.fsh (waterBoundaryFog around the post-resolve mix). Default on.
// The water absorption (WaterAttenuation) follows the water colour settings and
// is not under this switch.
#define FOG_UNDERWATER_BOUNDARY

// The internal volumetric-pass availability macro (b1064). It is DERIVED from
// the enabled fog sources so any single one keeps the raw march and its resolve
// compiled in. Test it with `#if defined(FOG_VOLUME_PASS)` / `#if !defined(...)`
// only - never `#ifdef`: Iris's option scanner treats every #ifdef/#ifndef as a
// user-facing boolean option, and this is not one. The properties' enabled
// lines mirror this exact list (shaders.properties program.composite*.enabled).
#if defined(VOLUMETRIC_FOG) || defined(ATMOSPHERE_FOG) || defined(FOG_VOLUME_RAIN) || defined(FOG_VOLUME_MIST) || defined(NETHER_PLUMES) || defined(FOG_NETHER_CEILING) || defined(FOG_NETHER_HAZE) || defined(FOG_NETHER_AIR)
#define FOG_VOLUME_PASS
#endif

// Whether the fog is denoised over time.
//
// The march through the medium is a single-sample estimator per fog texel: one
// ray per texel with step boundaries offset by a per-frame dither, so a raw
// frame is visibly noisy. The temporal resolve lives in composite1.fsh: it
// reads the current raw frame from colortex1, takes the min/max of its 3x3 fog-
// texel neighbourhood (the centre plus its eight neighbours, each admitted only
// when its depth is within FOG_UPSAMPLE_DEPTH_GATE of the centre's) and clamps
// the independently stored previous frame's resolved history image between those
// bounds, then mixes 10% current raw with 90% of that bounded history. With the
// option off no resolve is compiled and the raw frame is passed through unchanged.
#define VOLUMETRIC_FOG_DENOISE

// How much of the average each new frame keeps: 0.9 is the shipped value, so
// 10% of the current raw replaces the bounded history each frame. Raising it
// lengthens the history and smooths further; 1.0 would freeze it forever and is
// deliberately not in the allowed list. The top of the list is 0.95.
#define VOLUMETRIC_FOG_DENOISE_STRENGTH 0.9 // [0.0 0.5 0.65 0.75 0.85 0.9 0.95]

// How far apart in distance two points have to be before the fog stops sharing
// between them, in blocks. A constant, not an option: the upscale's tap weight
// and the temporal resolve's neighbourhood envelope both read this one value, so
// a tap the upscale drops and a tap the envelope leaves out are the same taps.
//
// Absolute rather than a fraction of the distance, and that is geometric: a
// fence rail one block in front of a wall is one block in front of it whether the
// player is standing next to it or two hundred blocks away, and a threshold that
// grew with distance would keep the two blended together in the far field, which
// is where a soft edge is most visible.
//
// Its cost is the far field and it is a real one: a slope crossed by one fog
// texel changes depth by more than a block, so on distant terrain the gate rejects
// taps that are legitimately on the same surface. The taps on the pixel's own texel
// survive - their gap is zero by construction - so the result degrades to the plain
// read rather than to nothing.
//
// composite2.fsh uses it in UpsampleVolumetrics for the upscale (b1055 P1 moved
// the definition here from that file); composite1.fsh uses it, in force since
// b1055 P1, as the hard gate on its 3x3 depth-gated neighbourhood envelope.
const float FOG_UPSAMPLE_DEPTH_GATE = 1.0;
