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

#version 150 compatibility
#define COLORWHEEL
#define HAS_BLOCK_ATTRIBUTES
#define NORMALS_ARE_IN_WORLD_SPACE
#define TRANSLUCENT_LIGHTING
// The fragment program defines this too, and the vertex stage needs the same
// answer: a program drawn after the temporal resolve skips the TAA jitter on its
// geometry, because the resolve never sees its pixels. See lit.vsh.
#define AFTER_DEFERRED
#include "/program/world/lit.vsh"
