// Style preset: which look the pack is in, independent of the performance tier.
//
// Copyright (C) 2026 Remiiil1a. Part of Firmament, an edit of coderbot's
// Steadfast; see NOTICE.md for the licence this is distributed under.

// WHY THIS FILE EXISTS (batch 990). Upstream binds the style INTO each performance
// profile - profile.FANTASY_HIGH assigns DAY_ATMOSPHERE:FANTASY, and so on - so picking
// a tier also picked a look. Mellow separates the two with one numeric option that the
// shaders read; this is the same idea. The loader has a single profile namespace, so a
// second profile dimension is not available, and this is what is left.
//
// ONE OPTION, AND THE OWNERS READ IT THEMSELVES. This file defines only STYLE_PROFILE
// and the four derived atmosphere/skylight names, which have exactly one owner each.
// Every other style value (tonemap, nebula, stars, bloom, water) belongs to a file that
// is included into several programs on its own terms, so THIS file does not redefine
// them: each owner writes its own default as a function of STYLE_PROFILE, right where it
// already declares the option. That keeps include order out of the contract and avoids a
// redefinition in whatever program happens to include both.
//
// THE FOUR DERIVED NAMES WERE DEFINED IN gradient.glsl AND diffuse.glsl BEFORE, and
// they cannot stay there: gradient.glsl is only included under
// `#if ATMOSPHERE_MODEL == GRADIENT` (sky.glsl), while the default model is MINISHITA.
// sky.glsl itself tests NIGHT_ATMOSPHERE at line 182, so under the default model the
// name has to exist anyway. This file is included by sky.glsl before its model includes
// and by diffuse.glsl, so both translation units see it.
//
// THE VALUES ARE NAMES, NOT NUMBERS (b965). `#if DAY_ATMOSPHERE == FANTASY` is what
// the rest of the pack writes, and it is only meaningful when both sides are the small
// integers defined below. They are duplicated in two files today; the guard here keeps
// this file from being a redefinition when it is included alongside them.
#ifndef FANTASY
	#define FANTASY 0
#endif
#ifndef SEMI_NATURAL
	#define SEMI_NATURAL 1
#endif
#ifndef RETRO
	#define RETRO 2
#endif

// 0 Fantasy, 1 Semi-Natural (the shipped look), 2 Retro.
//
// A list, not a boolean, because the three styles are three, and the loader writes the
// chosen number back as a string - which is why the comparison below is on integers and
// why every value has a lang label.
#define STYLE_PROFILE 1 // [0 1 2]

// The atmosphere and skylight a style asks for. Each of these used to be its own option
// with a value list; they are derived now, and the screens no longer list them.
#if STYLE_PROFILE == 0
	#define DAY_ATMOSPHERE FANTASY
	#define NIGHT_ATMOSPHERE FANTASY
	#define DAY_SKY_LIGHTING FANTASY
	#define NIGHT_SKY_LIGHTING FANTASY
#elif STYLE_PROFILE == 2
	#define DAY_ATMOSPHERE RETRO
	#define NIGHT_ATMOSPHERE RETRO
	#define DAY_SKY_LIGHTING RETRO
	#define NIGHT_SKY_LIGHTING RETRO
#else
	#define DAY_ATMOSPHERE SEMI_NATURAL
	#define NIGHT_ATMOSPHERE SEMI_NATURAL
	#define DAY_SKY_LIGHTING SEMI_NATURAL
	#define NIGHT_SKY_LIGHTING SEMI_NATURAL
#endif
