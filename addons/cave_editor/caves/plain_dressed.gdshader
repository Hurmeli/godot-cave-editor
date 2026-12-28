// plain_rock.gdshader where a room or passage has materials of its own (CaveDressing).
shader_type spatial;
// As the engine's own materials are lit, or ground of the same material would be darker here than on a terrain beside it.
render_mode diffuse_burley;

#define DRESSED
#include "res://addons/cave_editor/caves/cave_rock_base.gdshaderinc"
#include "res://addons/cave_editor/caves/cave_rock_look.gdshaderinc"
