// Firmament — screen-space vertex stage for the fog temporal resolve (batch 1046).
// Same trivial full-screen transform as /composite.vsh; its own top-level vertex
// shader so Iris finds composite1 as a complete program in every dimension.

#version 150 compatibility

void main() {
	gl_Position = ftransform();
}
