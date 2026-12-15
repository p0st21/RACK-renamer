# Rack Renamer

A mod for **DataCenter Tycoon** that renames many server racks at once. Pick the racks, type a name pattern
such as `Row A-{n:02}`, check the preview, confirm.

> Unofficial community mod. Not affiliated with or endorsed by the developer of DataCenter Tycoon.

It uses the game's own rename (the same one as renaming a rack by hand), so new names are saved with your game and
show everywhere the game shows rack names.

## Requirements

- DataCenter Tycoon (Windows, Steam)
- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases) 4.0.0 or newer
- [DCT ModKit](https://github.com/MajinBarx/DCTModKit) 0.6.1 or newer

The [DCT Launcher](https://github.com/MajinBarx/DCT-Launcher) can install UE4SS and the DCT ModKit for you.

## Installation

### With the DCT Launcher (easiest)

1. Download `DCT-Launcher.exe` from the [DCT Launcher releases](https://github.com/MajinBarx/DCT-Launcher/releases)
   and start it. It needs no installation.
2. Choose **Install mod support**. This installs UE4SS and the DCT ModKit.
3. Download `RackRenamer-<version>.zip` from this repository's [releases](https://github.com/p0st21/RACK-renamer/releases)
   and drop the ZIP into the launcher's window.
4. Start the game.

The launcher can also turn the mod off or remove it again; to update, drop the newer ZIP in. It is a separate
community project; see its README for details.

### By hand

1. Install UE4SS and DCT ModKit (see the [DCT ModKit README](https://github.com/MajinBarx/DCTModKit#installation)).
2. Copy the `RackRenamer` folder (unzip the release ZIP) into the `DCTMods` folder of the game:
   ```
   DataCenter Tycoon/
     DCTMods/
       RackRenamer/
         mod.json
         main.lua
         renamer.lua
   ```
   Or, from a copy of this repository, run `.\deploy.ps1` (pass `-GamePath "..."` if the game is not in the default
   Steam folder).
3. Start the game. `UE4SS.log` shows `loaded RackRenamer`.

Mods load when the game starts: after installing or updating, restart the game, not just the save.

## Usage

Load a save and press **Ctrl+R**.

**Step 1: pick racks.** The racks are shown on a map of your hall, seen from above. The map is turned to the way you
face (to the nearest quarter turn), so the racks in front of you are at the top. Click a rack to pick it; hover over it
to see its name. **Range** picks every rack between two you click. **-**/**+** zoom, the arrows pan, **Fit** shows all
racks again, **Rotate** turns the map a quarter turn and **My view**/**Fixed** switches between turning with you and a
fixed map. **List** shows the racks as a list instead, sorted by automatic name (Rack 2 before Rack 10).

Type in the field to filter by name, automatic name or group (`group B`, or `group none` for racks without one): the
map dims the other racks, the list hides them. **Pick all matching** picks every match. Then press **Next**.

**Step 2: name them.** Type a pattern. The preview shows every new name next to the old one, how many racks change,
and warns when a name would be used by more than one rack. With **Number in map order** on (the default), `{n}` counts
the racks as you read the map: rows from the top, left to right in each row. Off, it counts them by automatic name.
Then:

- **Apply**: rename the picked racks.
- **Reset to automatic**: give the picked racks their automatic names back (`Rack 01`, ...).
- **Back**: return to step 1.

Every change asks for confirmation first. After it, the menu closes and the game shows a message with the result.
**Undo last** (step 1) puts the previous names back, until you load another save.

### Patterns

| Pattern | Means | Example result |
|---|---|---|
| `{n}` | Running number, in map order or by automatic name | `1`, `2`, `3` |
| `{n:02}` or `{n:3}` | Running number with leading zeros | `01`, `02` / `001`, `002` |
| `{old}` | The name the rack has now | `Rack 01` |
| `{auto}` | The game's automatic name | `Rack 01` |
| `{group}` | The rack's group letter, `NOGROUP` without a group | `A` |
| `{{` and `}}` | A literal `{` or `}` | |
| `find=>replace` | Replaces every `find` in the current name (case-sensitive) | `Rack=>Server`: `Rack 01` → `Server 01` |

Examples: `Row A-{n:02}` → `Row A-01`, `Row A-02`, ...; `{auto} ({group})` → `Rack 01 (A)`.

## Settings

`DCTMods/RackRenamer/config.json` (created by the [DCT Launcher](https://github.com/MajinBarx/DCT-Launcher), or by
hand):

```json
{ "key": "R", "ctrl": true, "start": 1, "max_length": 64 }
```

| Setting | Default | Meaning |
|---|---|---|
| `key` | `R` | Key that opens the menu (a UE4SS key name, e.g. `F10`, `HOME`) |
| `ctrl` | `true` | Hold Ctrl with the key |
| `start` | `1` | First number for `{n}` |
| `max_length` | `64` | Longer names are cut off (8 to 256) |

**UE4SS hot reload** also uses Ctrl+R. It is off by default (`EnableHotReloadSystem = 0` in `UE4SS-settings.ini`).
If you turn it on, choose another key for Rack Renamer.

## Good to know

- **Saves:** names are stored in your save like names you type by hand. They are the game's own rack names, so they
  should stay if you remove the mod (not tested yet).
- **Co-op:** only the host can rename. Guests see the menu but cannot apply. Co-op has not been tested yet.
- **Storage racks** are hidden on the map and in the list unless you turn on *Show storage racks*.
- The list shows up to 80 racks at once and the map up to 800; type to narrow the list, or zoom in on the map.
  *Pick all matching* picks every match, also the ones not shown.

## Development

- `RackRenamer/renamer.lua` holds the pattern, filter and sorting logic, with no game objects, so it can be tested
  on its own.
- `RackRenamer/main.lua` holds the menu and the renaming through `DCTPlayerController:ServerRenameRack`.
- The mod registers tests with `DCT.test`. With DCT ModKit's developer bridge
  ([docs/mcp.md](https://github.com/MajinBarx/DCTModKit/blob/main/docs/mcp.md)) an AI assistant such as Claude Code
  can run them in the game (`run_tests`).

Tested in single player with DataCenter Tycoon, UE4SS 4.0.0 and DCT ModKit 0.6.1.

## License

MIT, see [LICENSE](LICENSE).
