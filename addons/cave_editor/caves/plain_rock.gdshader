// The rock of a baked cave (CaveBaker) and plain green ground outside, with nothing of a game in it: what a
// project has that names no shader of its own (CaveSettings.ROCK_SHADER).
shader_type spatial;
// As the engine's own materials are lit, or ground of the same material would be darker here than on a terrain beside it.
render_mode diffuse_burley;

#include "res://addons/cave_editor/caves/cave_rock_base.gdshaderinc"
#include "res://addons/cave_editor/caves/cave_rock_look.gdshaderinc"
