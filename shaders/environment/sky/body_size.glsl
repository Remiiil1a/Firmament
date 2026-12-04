// How large the sun and the moon are drawn - in the sky AND in the water's reflection.
//
// 1.0 is the size the pack has always drawn, so the defaults change nothing.
//
// ⚠️ One declaration, two translation units (batch 963). bodies.glsl draws the reflection's
// quads and program/world/unlit.vsh scales the game's own quads in the sky; those two files
// share no include chain, and an option declared in only one of them is a C1503 in the other.
// So it lives here and both include this file - unlit.vsh only under SKY_BODY_SIZE, because
// four other programs include that file as well and must not see the block.
#ifndef SKY_BODY_SIZE_OPTIONS
#define SKY_BODY_SIZE_OPTIONS
#define SUN_SIZE 1.0 // [0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00 1.05 1.10 1.15 1.20 1.25 1.30 1.35 1.40 1.45 1.50 1.55 1.60 1.65 1.70 1.75 1.80 1.85 1.90 1.95 2.00]
#define MOON_SIZE 1.0 // [0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00 1.05 1.10 1.15 1.20 1.25 1.30 1.35 1.40 1.45 1.50 1.55 1.60 1.65 1.70 1.75 1.80 1.85 1.90 1.95 2.00]
#endif
