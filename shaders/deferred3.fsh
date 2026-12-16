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

// Added 2026-12-16 by Remiiil1a for Firmament - batch 1043.
//
// THE FOURTH ENTRY OF THE DEFERRED ARRAY: the writer of the half-resolution SSR
// depth source in colortex12. It runs at half size (size.buffer.colortex12=0.5 0.5,
// i.e. floor(W/2) x floor(H/2)) after the solid hand and before the translucent
// geometry and composite1, unconditionally; there is no program.deferred3.enabled
// key. That is the same place deferred, deferred1 and deferred2 run, so every
// vanilla SSR reader after deferred3 sees this frame's buffer through Iris's
// read/write flip.
//
// THE BODY IS /program/post/ssr_depth_source.fsh, a library rather than a program,
// the way deferred2.fsh includes cloud_composite.fsh. What it writes is native
// non-linear depth, not distance; see the body for why.
#version 150 compatibility
#include "/program/post/ssr_depth_source.fsh"
