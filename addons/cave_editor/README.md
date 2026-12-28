# Cave editor for Godot 4.7 and 4.8

Draw a cave in the 3D view as rooms and passages, press Bake, and walk in it. The bake makes the rock, its collision, a navmesh, and pours water and lava. It is made for natural caves; rooms can be built ones too (straight walls, sharp corners, bricks), but see "Built rooms" below.

It needs Godot 4.7 or 4.8 and the Forward+ renderer. A cave saved in 4.8 opens in 4.7 as well. MIT licence (`LICENSE`); the sounds have credits of their own (`sounds/CREDITS.md`).

## Put it in a project

1. Copy the folder `cave_editor` into your project's `addons` folder.
2. Project, Project Settings, Plugins: tick **Cave editor**.

## Try an example

1. Open `addons/cave_editor/examples/example_natural.tscn`. `example_cavern.tscn` is one large room with more in it, `example_built.tscn` a built place, `example_terrain.tscn` a cave in some hills (there click `Cave`, not the top node, and bake that).
2. Click the top node of the scene, and press **Bake** at the top of the inspector. The editor stands still meanwhile, for a minute or two.
3. Save (Ctrl+S) and press **F6**. You are at the way in.

W A S D walks, Shift runs, Space jumps, L is the lamp, F flies through everything, R starts again, Esc frees the mouse. F8 stops.

## Make a cave of your own

1. **New scene.** Scene, New Scene, Other Node, `CaveRock`. Save it in `world/caves/` under a name no other cave has. Height 0 is the ground; the cave is what you carve under it.
2. **A room.** Look from above (7 on the number pad) and from further off (the mouse wheel), press **Room** in the 3D view's toolbar and click where it goes. The first one is 10 m under the ground, a later one as deep as the room selected; the move tool takes it up or down. Pull its outline's points where you want them; Godot's **Add Point** tool puts in more.
3. **A passage.** Press **Passage** and click along it: first beside the rooms, for a way in from the ground, and last in the room, which ends it. It goes down as you draw, by a slope that is good to walk (up to 1 in 3 is). Between two rooms: click in the one, along the way if it is to bend, and in the other. **Esc** ends one that goes nowhere yet.
4. **Bake**, save, F6.

A click on a room or a passage in the 3D view selects it. Then:

| What | How |
| --- | --- |
| Size | Pull the dots: a room's sides, height and wall height; a passage's width and height at each point |
| One point of it | Click the point; its own values are under **Point** in the inspector |
| Natural or built | **Form** in the inspector |
| What it is made of | **Materials** in the inspector: any StandardMaterial3D. There are bricks, blocks and flagstones in `materials/masonry/`. Bake to see them. The materials of the whole cave are on its top node and are seen at once |
| Doorways, and pillars along a passage | **Frames** in a passage's inspector: a doorway in the wall of each room it goes into, pillars every so many metres, flat or arched, of a material of their own. For one at a point, click the point and tick **Frame** under Point |
| Water or lava in a room | The button **Water**: press on the room's floor, pull up, let go. The 3D view shows at once how far it reaches; press on it again to pull it higher or lower. Tick **Lava** in its inspector for lava |
| A river | The button **River** with a passage selected: it runs down the passage from its higher end, and stays in it when you change the passage. If a room at its end has water, the two become one |
| Pillars, a stream's bed, a shaft up from the roof | The buttons **Pillars**, **Channel** and **Shaft** at the top of a room's inspector, then click on the room's floor. In a built room the pillars are built ones: **Section** makes them square, eight-sided or round, **Plinth** is their foot and head |
| A tunnel that crosses a room as a bridge | **Bridge** in a passage's inspector |

Two switches in the 3D view's toolbar make things meet neatly:

- **Fit ends** (on at first): a passage's end that you drag into a room goes to its wall, with the floors level; between two built ones squarely too. For what is drawn already there is a button at the top of a passage's inspector.
- **Grid**: what you draw, move or pull goes by steps of so many metres.

A room that is moved takes the passages that end in it along. Shapes are applied from the top of the scene tree down: what is lower in the tree cuts through, or fills up, what is higher.

**The layout check** in the 3D view's toolbar looks at the cave while you draw, and says where it is too steep, too narrow or not connected, or a wall too thin. Click it to have it all in the Output panel.

**After a bake** the finished rock is shown over the drawing, and the ground with it. To see the drawing and the water from above again, click the top node and turn off **Show Bake**.

## Built rooms

**Form** Built gives a room or a passage straight walls and sharp corners, and its pillars and doorways can be of brick or blocks. This side is newer, a bit of an afterthought for now, and tested far less than the natural caves. It works, but a built place needs more work by hand to look really good, and not all of that can be done here yet: a pillar is of one material from its foot to its head, and textures cannot be lined up by hand (only their size changes, by **UV1 Scale** of the material).

## Other things to put in

All of these go under the top node:

- `CaveWater`: what the **Water** button makes. Its height is the water's, and the bake pours it until rock stops it. A red line round it in the 3D view: it runs out. With **Lava** on it is lava; **Shore Material** is what the rock round it is of (a metal edge for a canal, say), and without **Changes Shore** it stays as it is.
- `CaveRiver`: what the **River** button makes. **Depth** is how deep it runs, and the steeper its passage, the faster it runs. To say yourself how much water comes down it, set **Carries**: it then runs fast where it is narrow or shallow, whatever the slope. To set its height at each of the passage's points yourself, press **Write its levels out** and change **Levels**.
- `CaveCrystal`: glowing crystals. They grow on the first rock below the node; turn the node to have them on a wall or a roof.
- `CavePaint`: caves painted in blocks, with **Paint** in the 3D view's toolbar. `cave_editor.gd` lists its keys.
- A `Marker3D` named `Start`: where one begins in a cave with no way in from the ground.

## Use a cave in your game

Put the cave's scene into your level: it shows its rock at the ground's height, with flat ground round it. In hills, see the next section. Bakes are saved in `world/generated/caves/`. They need not be kept in version control, as they can be baked again, but the game needs them when it runs.

- **Players** have to be in the group `players`. Water, lava and steam look for them there, and so do large caves baked in cells.
- **Lava** calls `burn(seconds)` on whoever is in it, if they have it; water boiling beside lava calls `scald(health)` on players in the same way.
- **Large caves:** turn on **Cells** on the top node. The rock is then baked in cubes of 32 m, which are loaded round the players, and only what has changed is baked again.

Project, Project Settings, **Cave Editor** sets the folders, who the navmesh is for (how wide and tall), the level F6 opens a cave in, and shaders of your own for the rock. `play/play_level.tscn` is the one used at first; `play/walker.gd` shows how little a player needs.

From a command line (all of them say at their top how to use them):

```
godot --headless --path . -s res://addons/cave_editor/caves/bake_caves.gd -- my_cave
godot --headless --path . -s res://addons/cave_editor/caves/check_caves.gd -- my_cave
```

## Put a cave in your terrain

There are two ways: have the cave baked onto your terrain, or bake it by itself and hide where the two meet. Either way you cut the hole in the terrain yourself, as every terrain does that differently.

### Baked onto the terrain

1. Put the cave's scene into your level, and move it until its way in runs into a slope. Wherever a passage breaks the surface there will be an opening. It can be turned round the vertical, but not tilted or scaled. Save the level.
2. Click the cave in the level. Set **Terrain** to your terrain's node, and **Ground Material** to what the ground is of there.
3. Press **Bake**. The rock now starts from the terrain's ground. If the cave does not come out anywhere, Output says so, and how deep its way in lies.
4. An orange line round each opening shows where the terrain is in the way. Cut the hole along it with your terrain's tool, in what it collides with too. A little past the line does no harm: the cave has ground of its own for some metres round an opening, 5 cm under the terrain.
5. If creatures are to find their way in, bake the terrain's navmesh with the hole in it. The cave brings links from its own navmesh to the terrain's.

Bake again when you have moved the cave or changed the terrain near it; a hole that is there already does no harm. This bake belongs to the level; the cave's own scene keeps its own.

The heights are read from the first of these that your terrain has:

- `data.get_height(position)`, as Terrain3D has it. This follows its documentation, and has not been tried with Terrain3D itself yet.
- `get_height(position)`, a function in your terrain's own script.
- the meshes in it.
- its collision.

A terrain made by a script can cut the hole itself: `leaves_out(position)` on the cave says whether a place is in it, and the cave's signal `loaded` tells when there is a new bake. `examples/hills.gd` does both.

Where the ground is steeper than about 40 degrees, the cave's part of it shows as rock.

From a command line, name the level instead of the cave: `... bake_caves.gd -- res://my_level.tscn` bakes every cave in it that has a **Terrain**.

### By hand

If the terrain is nearly flat at the way in, or you want an outcrop of rock there anyway:

1. Give the way in a rock to come out of: a room that stands on the ground, with **Fill** on, above the passage in the scene's tree. It should reach back to where the passage is about 2 m under the ground.
2. Set **Ground Extent** on the cave's top node to 1, and bake.
3. Put the cave into the level about 5 cm lower than the terrain is at the way in.
4. Make the terrain level before the way in. Over the rest of the cave it has to be as high as there or higher, never lower.
5. Cut the hole where the passage runs through the rock, in what the terrain collides with too, so that its edges are inside the rock.
6. Set **Ground Material** to what the terrain is of, and cover the seam with stones or plants.

## Good to know

- Walls want to be 2 m thick or more. The bake lists thinner places: light leaks through them.
- Light from the sky fades in a cave by how far in one is. It works with SDFGI on in your environment, as in `play/play_level.tscn`.
- The plugin adds settings under Shader Globals. Leave them there while the project has any baked cave in it.
