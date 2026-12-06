// The day and night atmosphere and sky-lighting presets.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THESE LIVE HERE (batch 992). They used to be declared in sky/gradient.glsl and
// lighting/diffuse.glsl. The gradient one is only included under
// `#if ATMOSPHERE_MODEL == GRADIENT` (sky.glsl), and the default model is MINISHITA - so
// under the shipped configuration DAY_ATMOSPHERE and NIGHT_ATMOSPHERE were not declared
// at all. The loader builds its option set from the declarations it can see, so a
// profile assigning DAY_ATMOSPHERE:FANTASY had nothing to assign, the assignment was
// dropped, and the look never changed. sky.glsl also tests NIGHT_ATMOSPHERE itself, in
// SkyDither, outside the model include.
//
// The fix is to declare them somewhere every program that can ask the question includes,
// which is this file: sky.glsl includes it before its model include, and diffuse.glsl
// includes it as well.

// Which atmosphere colours the day is drawn with.
#define DAY_ATMOSPHERE SEMI_NATURAL // [FANTASY SEMI_NATURAL RETRO]

// The same for the night.
#define NIGHT_ATMOSPHERE SEMI_NATURAL // [FANTASY SEMI_NATURAL RETRO]

// How the sky lights the world by day.
#define DAY_SKY_LIGHTING SEMI_NATURAL // [FANTASY SEMI_NATURAL RETRO]

// And by night.
#define NIGHT_SKY_LIGHTING SEMI_NATURAL // [FANTASY SEMI_NATURAL RETRO]
