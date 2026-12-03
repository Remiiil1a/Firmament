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

#version 150 compatibility
// Unconditional, so that the sprite bounds varying exists whether or not
// PBR_ENTITIES is on in gbuffers_entities.fsh. See the note there; writing a
// varying the fragment stage does not read is free, whereas the other way
// round does not link at all.
//
// ⚠️ AND IT IS THE SAME ROUTE THE FRAGMENT STAGE TAKES SINCE BATCH 954 (PBR_ATLAS until then). Both
// halves are on PBR_MATERIALS_ANY_TEXTURE now, which is what writes a zero half-extent here: an entity
// has no sprite to measure, so there is nothing for the parallax march to stay inside of. Defining
// PBR_ATLAS on this side while the fragment stage read the other route would have kept measuring one.
#define PBR_MATERIALS_ANY_TEXTURE
#include "/program/world/lit.vsh"
