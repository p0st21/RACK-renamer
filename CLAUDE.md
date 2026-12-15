# CLAUDE.md — DCTModKit

Instructions for Claude Code and other coding agents working in this repository.
Read this file before changing the ModKit or its bundled examples.

**Baseline:** DCTModKit v0.6.1, upstream `main` at commit `5f3444190d47149d96e48f89b7d12cf5b907e07d` (2026-12-15). The source code is authoritative when this file or the README becomes stale. Treat instructions below as engineering guardrails, not a claim that every subsystem has been tested.

## 1. Project scope and non-negotiable rules

DCTModKit is an unofficial MIT-licensed runtime modding framework for the Windows Steam game DataCenter Tycoon (Unreal Engine 5.8, internal project name AITycoon). It uses UE4SS 4.0.0+ to interact with Unreal reflection and a small Win64 native helper where reflection is insufficient. It is not the game's source tree, a UE editor project, a launcher, or a standalone simulation.

- Prefer declarative JSON, then the existing `DCT` Lua API, then a targeted reflection extension. Native changes are a last resort.
- Never decrypt, unpack around protection, rewrite, or redistribute the game's encrypted/signed packages or shipping executable. Runtime modifications only.
- Assume engine object references can go stale on world transitions; never keep a UObject merely because it was valid earlier.
- Keep Unreal reads/writes, callbacks and native request dispatch on the game thread. Do not introduce concurrent access to the shared Lua state.
- Preserve all existing public JSON formats, Lua signatures, return semantics, and existing released identifiers unless an explicitly approved breaking change includes migration documentation.
- Never silently relax native patch authorization, validation or rollback. Never enable the developer MCP bridge or experimental example mods by default.
- Lua and native mods are trusted executable code, not sandboxed. Communicate that clearly; do not pretend path validation creates a security sandbox.
- Never perform a destructive live-game experiment against a player's real save without permission. Use disposable saves/backups; verify host authority for persistent gameplay changes.
- Make no claims of runtime or co-op verification unless actually reproduced. A successful compile, offline test, and in-game test are different evidence.
- Keep changes focused. Do not introduce a framework, dependency, broad rewrite, new public API or generated binary unrelated to the requested work.
- Preserve MIT attribution, especially `native/THIRD_PARTY_NOTICES.md` for the cable integration.

## 2. Source tree and ownership

Paths in this table are relative to the repository root unless abbreviated. **L** = `ue4ss/Mods/DCTModKit/Scripts/`; **M** = `L/dctmk/`.

| Path | Responsibility |
|---|---|
| `README.md`, `CHANGELOG.md` | Public contract, examples, compatibility, release notes |
| `docs/coop.md` | Authority, replication, world reconstruction and tested limitations |
| `docs/models.md` | OBJ/MTL visual model contract |
| `docs/ui.md` | Menu API and UE widget construction/focus pitfalls |
| `docs/mcp.md` | Optional Claude Code/live debugging bridge |
| `install.ps1` | Windows deployment, UE4SS validation, preservation of user mods |
| `L/main.lua` | Composition root, path resolution, startup barrier, keybinds, MCP enablement |
| `M/kit.lua` | Manifest discovery, dependency graph, load order, lifecycle, reapply, status |
| `M/api.lua` | Public per-mod `DCT` facade; `api.VERSION` |
| `M/ue.lua` | UE4SS compatibility layer, reflection, UObject validity, threading, hooks, constructors |
| `M/util.lua` | Filesystem, paths, logging, protected calls, version comparison |
| `M/json.lua` | Self-contained JSON codec and explicit array representation |
| `M/events.lua` | Owner-attributed event handlers and protected dispatch |
| `M/tweaks.lua` | Target resolution, operation validation, snapshots, rollback and spawn handling |
| `M/parts.lua` | Hardware catalog cloning, row insertion, rooting, text isolation |
| `M/buildables.lua` | Build definitions, catalog/unlock integration, placed actors, pictures, models and output restoration |
| `M/mesh.lua` | OBJ/MTL parser, procedural sections, materials, model look lifecycle |
| `M/ports.lua` | Clone and position outlet components, preserve total connections |
| `M/cables.lua` | Device-specific cable rule tags, authorization and native integration |
| `M/deliveries.lua` | Snapshot/poll supply orders and emit delivery events |
| `M/ui.lua` | Shared active menu state, game-styled widgets, focus, callbacks, input lifecycle |
| `M/inspector.lua` | Reflective traversal of tweakable settings and data assets; dumps |
| `M/values.lua` | Flatten, search and format live values; interactive value finder |
| `M/patches.lua` | Native adapter, approval set, patch groups, apply/revert/status |
| `M/dlls.lua` | User DLL loading, string-call bridge, loaded-library status |
| `M/mcp.lua` | In-game developer RPC dispatcher, object inspection, execution and test registry |
| `L/native/dctmk_native.dll` | Tracked built runtime helper; regenerate from source, never hand-edit |
| `ue4ss/Mods/DCTModKit/mcp/dctmk_mcp.exe` | Tracked built MCP stdio server |
| `native/dctmk_native.cpp` | Win32 helper implementation |
| `native/dctmk_mcp.cpp` | Standalone JSON-RPC/MCP stdio process |
| `native/build.ps1` | MSVC build, offline native tests, copies release binaries |
| `native/test_host.cpp`, `test_mod.cpp`, `test_cables.cpp` | Offline native integration and cable regression harnesses |
| `DCTMods/` | Bundled example mods and default load order, not a user's live mod folder |

Dependency direction: bootstrap → kit → subsystem modules/API → UE/native adapters. Keep engine-facing assumptions in the narrowest appropriate subsystem; use the existing UE wrapper where possible. Avoid new circular requires or duplicating low-level property conversion inside high-level mods.

## 3. Development environment and commands

### Prerequisites

- Windows x64; Steam DataCenter Tycoon installed.
- UE4SS >= 4.0.0 for UE 5.8. The 3.x layout/version is not supported for normal installations.
- Visual Studio 2022 C++ Build Tools, MSVC x64 and Windows SDK for native components.
- PowerShell; a Lua 5.3+ compatible interpreter/compiler is useful for engine-independent checks (the code uses integer operations, `math.type`, bitwise operators, and `loadfile(..., "t", env)`). Verify the actual target UE4SS Lua runtime instead of assuming desktop Lua reproduces it.

There is no npm, CMake, engine editor build, package lock, or CI workflow in the baseline checkout. Do not invent commands such as `npm test` or claim automated game integration tests exist.

### Install / update from checkout

Use the actual installation path, not a hardcoded contributor's drive:

```powershell
$Game = 'C:\Program Files (x86)\Steam\steamapps\common\DataCenter Tycoon'
$Exe = Join-Path $Game 'AITycoon\Binaries\Win64\AITycoon-Win64-Shipping.exe'
Test-Path $Exe

# First install (only if UE4SS is not already present)
.\install.ps1 -GamePath $Game -UE4SSZip "$HOME\Downloads\UE4SS_v4.0.0.zip"

# Subsequent ModKit installs/updates
.\install.ps1 -GamePath $Game

# Remove kit only (preserves player mods and UE4SS)
.\install.ps1 -GamePath $Game -Uninstall
```

Close the game and disable/close Claude's MCP server before installing or rebuilding deployed binaries. The installer refuses a running `dctmk_mcp.exe` under the target Win64 folder. Inspect `install.ps1` before changing installation behavior: validate shipping exe, UE4SS layout/version and ZIP contents before replacement; replace only ModKit's installed subtree; update existing `mods.txt` without disturbing UE4SS's built-in Keybinds entry; copy only missing example files. Fresh UE4SS is external and must not be added to this repository.

### Native build and tests

```powershell
.\native\build.ps1 -Game $Exe
# Optional bundled DLL mod:
.\DCTMods\ExampleDll\src\build.ps1
```

`native/build.ps1` locates VS with vswhere, invokes vcvars64.bat and compiles C++17 with /O2, /EHsc and static CRT (/MT). Runtime helper links bcrypt; its source also links user32. It builds and runs `test_host.exe` with the helper and sample TestMod.dll. It builds a separate `DCTMK_TEST` helper and invokes `test_cables.exe` against a private mapping of the specified game executable (never modifies the executable on disk; absent executable means cable test is skipped). Then builds the MCP executable. Only after success does it copy helper and MCP outputs into tracked release paths.

Do not ship the test helper or test-only commands. Do not confuse `native/build/` intermediates with the tracked release binaries. If behavior in C++ changes, regenerate the corresponding release artifact in Windows, review its diff and report which tests passed; if Windows/MSVC is unavailable, state that binaries remain unbuilt.

Optional static checks, if tools are available:

```sh
git diff --check
find ue4ss/Mods/DCTModKit/Scripts DCTMods -name '*.lua' -print0 | xargs -0 -n1 luac -p
```

Lint/syntax checks do not prove a reflected property or engine function exists. For JSON fixtures, use the project's codec or a comment-aware parser; examples may intentionally contain comments/trailing commas.

### Installed paths and controls

```text
<GameRoot>/
  DCTMods/
    load_order.txt
    <ModId>/mod.json
    <ModId>/main.lua, config.json, tweaks/, parts/, buildables/, patches/, dll/
    code_patches.txt       # per-mod native patch permissions
    mcp.txt                # optional developer bridge switch
    _dump/                 # reflective dumps, not source
    _mcp/                  # local RPC files, not source
  AITycoon/Binaries/Win64/
    AITycoon-Win64-Shipping.exe
    ue4ss/
      UE4SS.log
      Mods/DCTModKit/
        enabled.txt
        Scripts/main.lua
        Scripts/dctmk/
        Scripts/native/dctmk_native.dll
        mcp/dctmk_mcp.exe
```

`main.lua` derives the game root from its absolute script location, or uses `IterateGameDirectories` fallback. `DCT_MODS_DIR` can override the default mod directory. Keep source/installed paths distinct.

- Ctrl+F6: live value finder; copies a tweak line (fallback `_dump/tweak.txt` if native clipboard unavailable).
- Ctrl+F7: restore/reload/reapply tweak and patch JSON for already-loaded mods; emits `data_reloaded`.
- Ctrl+F8: dump tweakable settings/assets to `_dump/settings.json` and `assets.json`.
- Ctrl+F9: status of mods, patch groups, DLLs, parts, buildables and cables; helper self-test.
- Ctrl+F5: ModKitSelfTest report when that example is enabled.

ExampleHello also binds Ctrl+F6 in the baseline; test or avoid this collision when designing new bindings. Do not call F7 a general Lua/manifest/config/buildable/parts/DLL reload. A full game restart is the safest way to verify startup changes.

## 4. Startup, dependency ordering and lifecycle

`main.lua` extends package.path, calls `ue.hold()`, initializes `patches` (which provides `util.native`), calls `kit.load_all()`, wires engine lifecycle, optionally starts MCP and registers hotkeys, logs ready, **then** releases deferred game-thread work. Preserve this last-step barrier. Earlier versions could execute asynchronous work while mods were still loading.

`kit.discover` reads only non-hidden/non-underscore mod folders containing mod.json; detects duplicate IDs; respects explicit disablement. `kit.sort` performs DFS over required and present load-after dependencies; deterministic base order comes from load_order.txt rank then case-insensitive ID. Required dependencies must finish loaded and meet version floors; absent optional load-after targets are ignored. Cycles fail with a dependency path. Keep deterministic order and useful diagnostics.

Load each mod: validate requirements → read tweak files → create DCT facade and local environment if Lua file exists → execute Lua using protected calls → read patches, parts, buildables → mark loaded. Lua environment falls back to _G; its require checks the mod directory first and uses a per-mod cache. It is **not** a sandbox. Failures remove that owner's event subscriptions; do not assume every side effect from a failed mod (e.g. registered tweaks, hooks, timers or DLL loading) is automatically rolled back.

`mods_loaded` is emitted at the end of discovery/load, not when a save is ready.

Lifecycle events:

| Event | Meaning |
|---|---|
| `mods_loaded` | All mod load attempts completed |
| `map_loaded(world)` | Map transition (also synthesized from game_ready; deduplicated by world full name) |
| `game_ready(gs)` | New DCTGameState initialization, delayed ~1 second and validity checked |
| `tweaks_applied(n)` | Reapply complete; number of applied entries, not individual properties |
| `data_reloaded` | F7 data refresh completed |
| `spawn:<Class>(obj)` | New reflected object; includes subclasses and save-loading construction |
| `delivery_ordered(d)`, `delivery_arrived(d)` | Changes in supply order snapshots |
| `ports_restored(obj, id, at_load)` | Additional outputs restored by buildable integration |

On map changes reset deliveries/UI and reapply. At game_ready reapply, synthesize map event if required, seed orders, restore UI and build card monitoring, then emit game_ready. New parts/buildables must be ready before loading saves: `kit.wait_for_parts` polls the catalogs once per second (up to 120 attempts, starts after a controller is present). Do not defer initialization that is required for save deserialization until a late event.

`kit.reapply`: revert tweaks → ensure parts/buildables from untouched base definitions → reapply tweaks → synchronize approved patches and cable rules → emit event. Lua `DCT.tweak` calls coalesce via a 200 ms delay.

## 5. Mod manifest and data contracts

```json
{
  "id": "MyMod",
  "name": "My Mod",
  "version": "1.0.0",
  "author": "Contributor",
  "description": "What the mod changes",
  "min_modkit": "0.6.1",
  "requires": {},
  "load_after": [],
  "multiplayer": "host_only",
  "enabled": true
}
```

- Manifest required, most fields optional. ID defaults to folder, name to ID, version to 0.0.0, multiplayer to host_only. IDs accept letters/digits/underscore/hyphen. `main` defaults to main.lua relative to mod root.
- `requires` maps dependency ID to minimum version (empty means any version); `load_after` is optional ordering, not a hard dependency.
- load_order.txt uses one ID per line, # comments, -Id disables. Manifest enabled=false wins. Dependency order wins over explicit user order.
- Launcher-facing `descriptions` and `settings` are metadata rather than runtime behavior. Setting types bool/number/choice/key, localized label/help, valid default, min/max as necessary. Validate settings independently in Lua: manually edited JSON bypasses launcher constraints.
- `DCT.config(defaults)` shallow merges config.json over defaults; nested tables replace rather than merge. Provide complete defaults, tolerate older configs, validate ranges and types, avoid overwriting unknown keys. `DCT.save_config` persists per-mod config only.
- JSON codec accepts // comments and trailing commas; use `DCT.json.array({})` when an empty array, not an empty object, is required. Do not assume third-party standard JSON tooling accepts all fixtures.

### Tweaks

```json
{
  "tweaks": [
    {"target": "settings:DCTSupplySettings", "mul": {"FreightDeliverySeconds": 0.75}},
    {"target": "asset:/Game/DCT/Data/DA_Build_ServerRack*", "mul": {"Cost": 0.9}}
  ]
}
```

Targets: settings:Class → CDO; asset:full-path → asset (wildcard * over loaded data assets); all:Class → existing instances + future spawns. Properties use dot traversal and 1-based bracket indices. Resolve real paths using F8, value finder or MCP; never invent C++ offsets or reflected names.

Order is set → mul → add → clamp per entry; paths sorted within each operation, entries processed in loader order. mul/add require numbers, clamp requires two numeric bounds; integer arithmetic uses the implementation's rounding. Snapshot the first original per object full-name + path before mutation; rollback in reverse touch order, skip invalid objects, clear snapshot state. Preserve deterministic composition and non-accumulation across F7 and map loads. Missing targets are pending; invalid properties are errors isolated per operation. File parser validates each entry independently.

Important implementation review points (not assertions of fixes): the deferred all: spawn callback in the baseline does not recheck `tweaks.filter` and raw target resolution uses `ue.find_all`, not the current-world public helper. Test host→guest transition and stale objects before modifying this area. F7 clears every tweak entry, including previously registered Lua entries; do not document automatic re-registration unless implemented. Path parsing and clamp bounds should be regression-tested before strengthening validation.

## 6. Unreal reflection and concurrency

All engine assumptions must be tied to the target game version. The reflection package is /Script/AITycoon; normalize DCT class prefixes via `ue.normalize_class`. UE functions may be missing, nil or fail on a new build. Use `ue.is_valid`, protected calls and meaningful logging. `ue.find_current` and `ue.find_all_current` filter destroyed/other-world actors and retain worldless assets. Do not replace them with raw FindFirstOf for live gameplay.

- Get game state, player and world again after map load. Local player selection matters: host has multiple controllers. Authority alone is insufficient during menu/no-world (returns true); also require a live game state.
- Hook UFunctions by verified reflected path. Parameters can be RemoteUnrealParam/LocalUnrealParam wrappers; unwrap using :get(). Native C++ calls bypassing reflection do not trigger RegisterHook.
- Preserve safe FName/FText construction. Assigning the wrong type through UE4SS can crash the process, not merely throw Lua errors. Use `ue.from_lua` / `ue.set_path`; construct text/name types and resolve UObject paths as appropriate.
- StaticConstructObject must have unique name/outer; engine duplicate-name assertions can be fatal. Preserve rooting and lifetime management of catalog assets.
- Never move UObject work to LoopAsync worker callbacks. Use `ue.delay`, `ue.loop`, `ue.in_game_thread`, with held startup scheduling. Old UE4SS fallback paths dispatch back to game thread; prefer actual game-thread APIs. A repeating DCT.every stops only on true; on error it logs and stops. Keep callbacks short and never busy-wait in a game-thread callback.
- Do not cache engine object references in permanent Lua tables without validity and cleanup checks. Cache ordinary IDs/values where possible. Model/input/UI structures need explicit world cleanup.

## 7. Public Lua API reference

One DCT object per mod from `api.create(mod, kit)`. Read the implementation before adding a method. Use existing primitives:

| Family | Methods and semantics |
|---|---|
| Identity/log | DCT.version, DCT.mod, log(fmt,...), warn(fmt,...) |
| Events | on(event,fn), emit(event,...), on_spawn(class,fn), on_begin_play(fn), hook(path,pre,post) |
| Scheduling | every(ms,fn), after(ms,fn), key(key,modifiers,fn) (also key(key,fn)) |
| Reflection | find(class), find_all(class), settings(class), object(path), get(obj,path), set(obj,path,value), value(v) |
| World | game_state(), player(), world(), has_authority() |
| Data | tweak(entry), config(defaults), save_config(t), json.encode/decode/array |
| Catalogs | buildable(id), placed(id) |
| Devices | ports.add(actor,total,opts), ports.count(actor), cables.max_length(actor,metres), cables.max_length_of(actor), cables.describe(actor) |
| Visual | mesh.load(file,opts), mesh.apply(actor,model,opts), mesh.look_of(actor), ui.menu/text/box/style |
| Integration | deliveries(), dll(file), export(t), import(id), is_loaded(id), test(name,fn) |

Example of authority-aware work:

```lua
DCT.on("game_ready", function(gs)
  if not gs or not DCT.has_authority() then return end
  DCT.log("Current save is ready for %s", DCT.mod.id)
end)
```

Delivery snapshots contain id, items [{item,count}], destination, express, auto. Polling is ~1 second; saved pending orders are seeded, not reported as new. Arrival means the order left the open list, not necessarily every freight crate was unloaded. Without a save, deliveries() returns nil. Prefer events over frequent full-world scans.

## 8. Catalogs, persistence and visuals

### Hardware parts (>=0.3.0)

`parts/*.json` with parts list. Required id/base/name; optional description, short_name, integer price and allowlisted set fields (RAM, power, PSU, CPU, GPU, storage, reliability, tier etc.; see parts.lua). IDs lower-case/digits/underscore with same category prefix as base; preserve released IDs.

`parts.lua` clones definitions, copies hardware catalog entries, handles text isolation and keeps relevant objects alive. Do not modify the source definition when renaming a clone; keep definitions rooted and registered before saves load. RAM fallback without mod was observed in a single-player test; do not generalize to all hardware or guarantees of recovery.

### Buildables (>=0.6.0)

`buildables/*.json` with a nonempty buildables list. Required id, base and name; optional description/category/price/refund/unlock_level/picture/model/max_cable_m/outputs. ID and base start with a letter, contain letters/digits/underscore; duplicate custom IDs compare case-insensitively. Base corresponds to DA_Build_<base>. Price 0–1e12 integer, refund 0–1, unlock level 1–99, outputs 1–128, cable metres 1–1000; picture is a mod-relative PNG/JPEG, model a mod-relative OBJ.

Buildables clone the existing build definition and insert it after its base, use the same actor class/placement rules, and optionally adapt unlock progression. Key assets:
- /Game/DCT/Data/DA_DCT_BuildCatalog.DA_DCT_BuildCatalog
- /Game/DCT/Data/DA_DCT_Progression.DA_DCT_Progression
- /Game/DCT/Data/DA_Build_*

Review buildables.ensure, placed, watch_outputs, fix_names, fix_cards and fix_preview together when changing persistence or rendering. Engine UI cards and preview actors are rebuilt; never assume a one-off patch remains visible forever. Preserve asset identity, idempotent insertion, and separateness of definition from actual actors. DCT.placed returns instances for the custom definition, not every actor of the base class.

**Critical:** saves reference custom buildable IDs. Loading without the mod can remove placed objects and their cables; saving afterwards can permanently lose them. Warn users, do not rename released IDs, and test disposable saves through full restart and reload. Buildables/parts need startup registration; F7 does not rediscover them. Co-op not verified; category/refund options were not yet live-tested in baseline docs.

### Models

`mesh.lua` parses Wavefront OBJ/MTL from mod files. Default Y-up, scale 100 cm per source unit (metres), optional Z-up and winding flip. MTL Kd = material color; o/g determine visibility groups, glow-prefixed materials use available LED material color, not real emissive light. Triangle cap 60,000. Validate malformed indices, numeric values, degenerate faces and file size/triangle budgets. Keep all paths in the mod folder.

`mesh.apply` creates a procedural look, hides original visual components while retaining selected names and cable sockets. `look:groups()`, `look:show(group,on)`, `look:remove()` manage visibility/restoration. Preserve original collision, footprint and socket positions. No custom texture support. For Lua-applied looks restore after game_ready; buildable looks/ghosts are handled by integration. Avoid leaking components or dynamic material instances across repeated apply/remove and level transitions. Read docs/models.md and ExampleBuildables for the current model contract.

### Additional cable outputs

`ports.add` extends OutletPorts to a **total**, never removes existing outputs, copies the previous socket component's type/appearance, adds default 8 cm vertical spacing (or opts.at relative XYZ / opts.step), and updates MaxConnections where possible. Existing valid output is required as template. Returns count added; idempotent when called again with the same total.

Added outputs are not serialized by the game. Restore immediately after actor BeginPlay using DCT.on_begin_play or buildables.watch_outputs, before saved cables reconnect. game_ready/on_spawn/timers are too late and cables can move to the last vanilla output. Use stable persisted placement identity rather than transient actor names. Test output 14+ after restart, existing connection preservation, repeated restoration, and base devices unaffected.

### Cable rule integration

The per-device cable feature uses actor and input-route tags, with a checked native integration for the game's cable-length paths. Preserve the existing permission requirement (code_patches.txt + multiplayer policy), vanilla behavior for unmarked devices, and the invariant that custom limits only extend, not reduce, the base limit. Verify authorization isolation when multiple cable mods coexist, including revocation and host-to-guest transitions; the shared native feature state deserves explicit regression coverage. Treat unsupported game builds as failure/off; report it and never bypass verification or use guessed hooks. Extend regression coverage with native/test_cables.cpp and tests of the cable preview, plug-in, route and UI across approved/unapproved scenarios. Read native/THIRD_PARTY_NOTICES.md before modifying this area.

## 9. Native boundary and trusted mod execution

The native helper is Windows-only and deliberately does not link the Lua API. Lua loads its exported `dctmk_run` with package.loadlib. The adapter writes tab-separated commands to Scripts/native/request.txt, invokes the export and reads result.txt with one matching response per command. patch init exposes util.native for list/mkdir/clipboard and DLL services. Keep calls serialized, validate response counts and log meaningful errors; don't reenter the request transport from another thread.

When helper unavailable, directory listing falls back to cmd.exe with retry/failure reporting. Native patch/DLL features fail safely. Preserve Unicode/path handling and distinguish unreadable directories from empty ones; invalid folder names should be diagnosed.

Code patches use a per-file group and explicit per-mod opt-in. Preserve exact-match uniqueness, expected-original validation, size checks, supported-build checks and reversible all-or-nothing groups including rollback when a native response fails. Unapproved groups cannot mutate game code. Never alter game files or defeat anti-tamper/protection. Review test_host and cable fixtures whenever modifying relevant native behavior.

DLLs: DCT.dll(file) returns library handle or nil, reason. Library exports are C ABI functions taking UTF-8 const char* and returning UTF-8 const char* or nullptr; lib.call(name,text) yields text or nil/error. Use JSON for structured arguments. Input valid only during call, output copied immediately, 16 MB maximum answer, no embedded NUL. x64 /MT; dependencies beside the DLL or Windows; no nested dll subdirectories. Keep filename allowlist and checksum consistency checks. DLL remains loaded until game exits. Avoid per-frame calls (file IPC overhead) and long work on caller/game thread. Worker threads must not touch Unreal state; handle C++ exceptions inside DLL export.

Since 0.5.4 an enabled mod's DLL runs without separate consent; do not revive the obsolete dll_mods.txt mechanism accidentally. It is distinct from code_patches.txt and the developer MCP switch. DLL and Lua code are unrestricted, so only trusted mods should be enabled. Do not publish DLL mods to a community list that forbids them. Keep source available for review.

## 10. UI and live value discovery

Read docs/ui.md and ui.lua before extending the interface. Use game widget/style/font resources with fallbacks rather than brittle guessed styling. DCT.ui.menu takes title/build plus optional subtitle/width/height. menu:open/close/is_open/refresh; one mod menu globally active, do not steal input from game menus. Restore control/cursor/focus when closed, on map transition and failure. DCT.key suppresses mod keys while text input is active.

Builder methods section, toggle(label,get,set), stepper(label,get,change), button(label,kind,fn), input(hint,changed,initial), item(title,detail,value,fn) and text(value); inspect exact signatures in ui.lua/docs. For nonstandard widgets prefer low-level DCT.ui.text/box/style and the guide's Unreal widget techniques. Keep expensive UI operations out of per-frame callbacks. Test keyboard/mouse, Esc, menu conflict, repeated refresh, text entry, restart/level transition, missing local controller.

inspector.lua discovers actual reflected target fields and produces JSON dumps. values.lua converts those into searchable rows, matches text and formats tweak entries; finder should report current runtime values, not assumed vanilla defaults. Ctrl+F6 calls native clipboard if available; file fallback is logged. Preserve property paths/array indices and JSON quoting, limit expensive target scans, distinguish actual values from unsupported reflection structures.

## 11. Multiplayer authority and replication

See docs/coop.md. The framework does not synchronize mods/configs/exports, guarantee network compatibility or provide a custom RPC channel. Each PC runs its own Lua.

- host_only (default) gates tweak/patch application; any also applies on guests. Cable authorization uses the policy too. Build rules inspected by both host and guest may need any.
- Lua, parts, buildables and DLLs are not automatically gated by multiplayer; explicit authority checks for gameplay writes are required.
- The host decides and persists; every peer derives local visuals from authoritative replicated state. Do not send speculative guest-side economic or save mutations.
- A live game state plus DCT.has_authority() is required for host writes. Do not infer host from controller counts. DCT.player() is the local controller.
- XPMarks is documented as a potential replicated yes/no marker: namespace a stable identifier and add once on host; do not use as a counter or assume arbitrary game state is replicated. Use only if appropriate to design and validate against current game.
- For mod-created walkable surfaces, match geometry/collision and deterministic placement across peers; docs note stationary mobility after setup avoids relative-floor issues in the tested case.
- Use matching mod versions/settings on both sides. Test host/guest initial load, live changes, late join, placement/cables, world transition, save/reload and inspect logs on both. Baseline co-op evidence is limited; most systems are untested.

## 12. Claude Code MCP workflow (optional developer tooling)

The repository includes its own stdio MCP server, **off by default**. It is not a network service or an authentication boundary. Enable only with user permission on a local disposable development save. Any local program with access to _mcp can submit Lua to the game. Shut it off when finished.

On Windows, with kit installed:

```powershell
# Only with the user's explicit approval:
Set-Content -Path (Join-Path $Game 'DCTMods\mcp.txt') -Value 'on'
# Restart game, check UE4SS.log for MCP bridge on.
$McpExe = Join-Path $Game 'AITycoon\Binaries\Win64\ue4ss\Mods\DCTModKit\mcp\dctmk_mcp.exe'
& $McpExe --where
claude mcp add dctmk -- "$McpExe"
```

Alternatively configure a local .mcp.json with server name dctmk, type stdio and actual installed executable (JSON-escape Windows backslashes). Do not commit machine-specific MCP configuration or enable switches. Server also accepts --game or DCT_GAME_DIR and respects DCT_MODS_DIR; confirm client and game point to the same folder.

| MCP tool | Arguments |
|---|---|
| game_status | none; version, world, mods, runtime status and tests |
| find_objects | class, optional limit (50 default) |
| inspect_object | object full path / first:Class / Class#n, optional filter and limit |
| run_lua | code, optional timeout_seconds (10 default) |
| run_tests | optional mod, name substring |
| read_log | optional lines (80 default), filter; works offline |

Workflow: game_status → read_log → find_objects → inspect_object → short read-only Lua expression if needed → targeted source edit → install/restart as appropriate → run_tests → inspect logs and relevant game behavior. Never use live Lua to conceal an uncommitted source change. Ask before running mutating/destructive Lua. If a timeout occurred after request consumption, do not retry mutations blindly; the game may still have executed them.

Protocol internals: native/dctmk_mcp.cpp implements MCP JSON-RPC over stdout/stdin. It writes _mcp/request.tmp then renames to request.json, with numeric id/tool/args; mcp.lua polls every 100 ms on the game thread, consumes request, dispatches recognized operation and publishes response.json via temp/rename with id/ok/text. Native waits for matching ID and removes timed-out pending request; execution already started may not be cancelable. Keep one in-flight request per bridge directory; multiple independent clients can contend. Reserve stdout for protocol messages.

Example regression (development save with one or more matching devices):

```lua
DCT.test("fiber switch output count", function(check)
  local devices = DCT.placed("ExampleFiberSwitch")
  check.ok(#devices > 0, "test requires at least one placed switch")
  for _, actor in ipairs(devices) do
    check.equal(DCT.ports.count(actor), 14, "output count")
  end
end)
```

Use the test only with a fixture configured for 14 outputs; the shipped ExampleFiberSwitch does not add outputs by default. DCT.test(name, fn) registration uses a name and owning mod; same owner/name replaces function. check.ok/equal/note accumulate findings, thrown errors fail; tests run on demand, not automatically. Read the PASS/FAIL text: a successfully delivered MCP response may contain failing tests. Verify presence before asserting properties of a list to avoid vacuous passes.

To disable: change mcp.txt to off or remove it and restart game; disconnect server in Claude before uninstall/update. Never auto-enable the bridge or create new remote access methods.

## 13. Testing matrix and debugging

Use this matrix as applicable; distinguish not run, passed, failed and blocked. Prefer pure Lua tests with a mocked ue module for parser/load-order/tweak logic; no existing general Lua test runner in baseline, so add targeted scripts only when needed.

| Area | Minimum useful checks |
|---|---|
| Manifest/order | Missing file/invalid JSON, duplicates, disabled flags, missing/old dependency, optional order, cycle, stable ordering |
| JSON/util | Comments/trailing commas, empty arrays vs objects, Unicode, malformed paths/versions, error vs empty folder |
| Tweaks | set/mul/add/clamp order, repeated reload no stacking, two mods overlap, missing/late target, invalid property, integer/text conversions, all: spawn and client authority |
| Lifecycle | No save/menu, new game, save load, switch saves, repeated event, stale UObject, failed callback isolated, timers not active before release |
| Parts/buildables | Catalog creation before save load, base unchanged, unique IDs, valid fields, reapply idempotency, unlock/card/name/model, save/restart, missing-mod behavior on disposable copy |
| Model/UI | Invalid OBJ, group hiding/restoration, ghost and placed model, original collision, input focus, text entry/key suppression, menu close/refresh/map reset |
| Ports/cables | Add/repeat total, custom positions, saved cable retained after BeginPlay restoration, vanilla unchanged, permissions off/on, unsupported build safe |
| Native/DLL | test_host, test_cables with real game exe, DLL call errors, missing helper fallback, hash checks, rollback/failure behavior |
| MCP | --where, initialize/tools/list, read_log with game stopped, switch off, request/response matching, timeout/bad payload, actual game test PASS/FAIL |
| Installer | Fresh install, update with customized DCTMods preserved, unsupported UE4SS, bad ZIP, running MCP blocked, uninstall leaves user mods and UE4SS |
| Co-op | Solo, host, guest, join existing, live change, late join, both reload, logs on both PCs |

Bundled fixtures: ExampleHello enabled (events/config/key); ExampleTweaks disabled via load_order; ExampleParts, ExampleDll, ExampleMenu, ExampleBuildables disabled via manifest; ModKitSelfTest disabled via load_order. Enable only in isolated dev installation when needed, do not commit default changes. ExampleDll requires its own build step. Review self-test Lua before using it: Ctrl+F5 is a report, not proof every feature passes.

Debug in order: game/UE4SS version → installation path and enabled marker → log startup/ready → found/disabled/failed state and dependency reasons → current world/game state → reflection target/path → authorization → operation result and reapply timing → save/restart. Collect exact game build, kit version, mod IDs, sequence and relevant log excerpt. Redact personal paths and never submit entire private dumps or saves.

## 14. Style, releases and agent completion contract

- Lua: existing two-space indentation, local module tables returned from files, snake_case internals, DCT public API names stable. Use util.log/warn/err/try and per-owner context. Prefer explicit early returns and small protected engine interactions to broad silent suppression. Keep pure helpers independent of UE4SS where practical.
- C++: existing C++17/Win32 style, explicit bounds checks, RAII or unambiguous resource release, consistent result protocol. No new dependencies without justification. Preserve release/test compilation split and architecture checks.
- PowerShell: use Join-Path, literal user-selected paths, Stop on failures and preflight checks before destructive steps. Preserve user data.
- Follow actual file line endings and encoding; native/PowerShell/docs may have CRLF. Avoid formatting-only repo-wide diffs.
- Maintain README, relevant docs, examples and CHANGELOG for changes to public behavior. Only update api.VERSION and release references when asked for a release. If a mod uses a new API, set an accurate min_modkit (0.6.1 for new finder UI additions; 0.6.0 for buildables/models/cables/ports/MCP; 0.5.3 UI; 0.5.0 DLL; 0.4.0 deliveries; 0.3.0 parts; 0.2.0 patches).
- Do not commit generated dumps, user configs, MCP temporary files or switch, permissions files, native/build, dist or ExampleDll/dll. Review ignored and tracked files; .gitignore does not guarantee every private runtime file is excluded. The two tracked release binaries are intentional.
- Do not commit/push/tag/publish without authorization; do not overwrite unrelated user changes. Inspect git status/diff before and after.

For every task: inspect the applicable code and examples → identify lifecycle, compatibility and save implications → make the smallest coherent implementation → run relevant static/offline/live tests or document unavailable environment → review diff → report exact changed files, behavior, test results and limitations. If scope includes native release artifacts, say whether they were rebuilt. Never substitute plausible-looking Unreal API names or test outputs for verified evidence.

This document was prepared from the listed source snapshot. It intentionally adds recommended testing/engineering practices beyond the existing automation; it is not evidence that these proposed tests already exist.
