-- Rack Renamer: rename many server racks at once.
--
-- Step 1: pick racks (filter by typing, click to pick). Step 2: type a name pattern, check the preview, apply.
-- Renaming goes through the game's own DCTPlayerController:ServerRenameRack, like a rename in the game's UI:
-- it sets the rack's CustomRackName, is saved with the game, and the rack shows it everywhere.
local R = require("renamer")

local cfg = DCT.config({ key = "R", ctrl = true, start = 1, max_length = 64 })
if type(cfg.key) ~= "string" or cfg.key == "" then cfg.key = "R" end
cfg.ctrl = cfg.ctrl ~= false
cfg.start = math.tointeger(tonumber(cfg.start)) or 1
if cfg.start < 0 then cfg.start = 0 end
cfg.max_length = math.tointeger(tonumber(cfg.max_length)) or 64
cfg.max_length = math.max(8, math.min(256, cfg.max_length))

local LIMIT = 80          -- rows shown at most; picking "all matching" still covers every match
local HINTS = {
  select = "Filter racks, e.g. rack 1 or group B",
  name = "New name, e.g. Row A-{n:02} or Rack=>Server",
}

local mode = "select"                       -- "select" or "name"
local texts = { select = "", name = "" }    -- text of the field in each mode
local picked = {}                           -- full object name -> true (only valid within one loaded world)
local show_storage = false
local note = nil                            -- one line of feedback for the player
local last = nil                            -- last change, for undo: { { key, before }, ... }
local menu

-- Game side ----------------------------------------------------------------------------------------

local function read_rack(r)
  local ok, info = pcall(function()
    return {
      obj = r,
      key = r:GetFullName(),
      auto = DCT.value(r.RackName) or "",
      custom = DCT.value(r.CustomRackName) or "",
      shown = r:GetRackName():ToString(),
      group = r.RackGroup,
      storage = r:GetClass():GetFName():ToString():lower():find("storage", 1, true) ~= nil,
    }
  end)
  return ok and info or nil
end

-- Every rack of the current world, sorted by its automatic name. Read fresh every time: racks are new
-- objects after each load.
local function racks()
  local out = {}
  for _, r in ipairs(DCT.find_all("DCTServerRack")) do
    local info = read_rack(r)
    if info then out[#out + 1] = info end
  end
  table.sort(out, function(a, b)
    if a.auto ~= b.auto then return R.natural_less(a.auto, b.auto) end
    return a.key < b.key
  end)
  return out
end

local function can_write()
  if not DCT.game_state() then return false, "No save is loaded." end
  if not DCT.has_authority() then return false, "Only the host can rename racks in co-op." end
  local pc = DCT.player()
  if not pc or not pc:IsValid() then return false, "No local player found." end
  return true, pc
end

-- Renames racks: list of { info, name }. Returns how many changed, a list of problems, and the undo list.
local function rename_all(changes)
  local ok, pc = can_write()
  if not ok then return 0, { pc }, {} end
  local done, problems, undo = 0, {}, {}
  for _, c in ipairs(changes) do
    local r = c.info
    if not r.obj:IsValid() then
      problems[#problems + 1] = r.shown .. ": the rack is gone"
    else
      local called, err = pcall(function() pc:ServerRenameRack(r.obj, c.name) end)
      local now = called and (DCT.value(r.obj.CustomRackName) or "") or nil
      if not called then
        problems[#problems + 1] = r.shown .. ": " .. tostring(err)
      elseif now ~= c.name then
        problems[#problems + 1] = string.format("%s: the game kept %q", r.shown, now)
      else
        done = done + 1
        undo[#undo + 1] = { key = r.key, before = r.custom }
      end
    end
  end
  if #problems > 0 then DCT.warn("%d racks not renamed: %s", #problems, table.concat(problems, "; ")) end
  DCT.log("renamed %d rack%s", done, done == 1 and "" or "s")
  return done, problems, undo
end

local function result_note(verb, done, problems)
  local s = string.format("%s %d rack%s.", verb, done, done == 1 and "" or "s")
  if #problems > 0 then s = s .. string.format(" %d failed: %s", #problems, problems[1]) end
  return s
end

-- The game's own toast in the corner of the screen (DCTPlayerController:ClientShowToast).
local TOAST_OK, TOAST_WARN = 1, 2          -- EDCTUIState
local function toast(kind, text)
  local ok = pcall(function() DCT.player():ClientShowToast(kind, FName("None"), FText(text), 0, 0) end)
  if not ok then DCT.log("%s", text) end
end

-- A change waiting for the player to confirm: { question, verb, changes = { { info, name } }, undo = bool }
local confirm = nil

-- Menu -----------------------------------------------------------------------------------------------

-- Puts the stored text of the current mode into the field without firing its change callback.
local function sync_field()
  local f = menu and menu.field
  if not f then return end
  pcall(function()
    f.edit:SetText(FText(texts[mode]))
    f.edit:SetHintText(FText(HINTS[mode]))
    f.text, f.typed = texts[mode], nil
  end)
end

local function switch(to)
  mode, note = to, nil
  sync_field()
  menu:refresh()
end

local function ask(question, verb, changes, is_undo)
  confirm = { question = question, verb = verb, changes = changes, undo = is_undo }
  note = nil
  menu:refresh()
end

-- Runs the confirmed change. Success: closes the menu and shows the game's toast. Problems: stays open with them.
local function run_confirmed()
  local c = confirm
  confirm = nil
  local done, problems, undo = rename_all(c.changes)
  if c.undo then
    if #problems == 0 then last = nil end
  elseif done > 0 then
    last = undo
  end
  local text = result_note(c.verb, done, problems)
  if #problems == 0 then
    picked, mode = {}, "select"
    menu:close()
    toast(TOAST_OK, text)
  else
    note = text
    toast(TOAST_WARN, text)
    menu:refresh()
  end
end

local function build_confirm(m)
  local c = confirm
  m:text(c.question)
  m:text("Names are saved with the game. Undo last can put them back until you load another save.")
  for i = 1, math.min(#c.changes, LIMIT) do
    local x = c.changes[i]
    m:item(x.name ~= "" and x.name or x.info.auto, "was " .. x.info.shown, nil)
  end
  if #c.changes > LIMIT then m:text(string.format("... and %d more.", #c.changes - LIMIT)) end
  m:button("Cancel", "Secondary", function() confirm = nil; menu:refresh() end)
  m:button("Confirm", "Primary", run_confirmed)
end

local function plural(n) return n == 1 and "" or "s" end

local function picked_list(list)
  local out = {}
  for _, r in ipairs(list) do if picked[r.key] then out[#out + 1] = r end end
  return out
end

local function build_select(m, list)
  local visible, has_storage = {}, false
  for _, r in ipairs(list) do
    has_storage = has_storage or r.storage
    if (show_storage or not r.storage)
      and R.rack_matches(texts.select, r) then
      visible[#visible + 1] = r
    end
  end
  m:text(string.format("Step 1 of 2: pick racks. %d racks, %d match, %d picked. Click a rack to pick it.",
    #list, #visible, #picked_list(list)))
  if note then m:text(note) end
  if has_storage then
    m:toggle("Show storage racks", function() return show_storage end,
      function(v) show_storage = v; menu:refresh() end)
  end
  if #visible > LIMIT then m:text(string.format("The first %d are shown. Type to narrow the list.", LIMIT)) end
  for i = 1, math.min(#visible, LIMIT) do
    local r = visible[i]
    local detail = r.custom == "" and "Automatic name" or ("Automatic name: " .. r.auto)
    local g = R.group_label(r.group)
    detail = detail .. (g == R.NO_GROUP and ", no group" or (", group " .. g))
    m:item(r.shown, detail, picked[r.key] and "Picked" or nil, function()
      picked[r.key] = not picked[r.key] or nil
      note = nil
      menu:refresh()
    end)
  end

  m:button("Pick all matching", "Secondary", function()
    for _, r in ipairs(visible) do picked[r.key] = true end
    menu:refresh()
  end)
  m:button("Clear", "Secondary", function() picked = {}; note = nil; menu:refresh() end)
  if last then
    m:button("Undo last", "Secondary", function()
      local by_key = {}
      for _, r in ipairs(racks()) do by_key[r.key] = r end
      local changes = {}
      for _, u in ipairs(last) do
        if by_key[u.key] then changes[#changes + 1] = { info = by_key[u.key], name = u.before } end
      end
      if #changes == 0 then last = nil; note = "The racks of the last change are gone."; menu:refresh(); return end
      ask(string.format("Undo the last change for %d rack%s?", #changes, plural(#changes)), "Undone for", changes, true)
    end)
  end
  m:button("Next", "Primary", function()
    if #picked_list(racks()) == 0 then note = "Pick at least one rack first."; menu:refresh(); return end
    switch("name")
  end)
end

local function build_name(m, list)
  local chosen = picked_list(list)
  local writable, why = can_write()
  m:text(string.format("Step 2 of 2: name %d picked rack%s. Placeholders: {n} number, {n:02} two digits, "
    .. "{old} current name, {auto} automatic name, {group} group letter. Or find=>replace.",
    #chosen, #chosen == 1 and "" or "s"))
  if not writable then m:text(why) end
  if note then m:text(note) end

  local spec, err = nil, nil
  if texts.name:match("%S") then spec, err = R.parse(texts.name) end
  if err then m:text(err) end

  local changes = {}
  if spec then
    local final, changed = {}, 0
    for _, r in ipairs(list) do final[r.key] = r.shown end
    for i, r in ipairs(chosen) do
      local name = R.render(spec, r, i, cfg)
      changes[i] = { info = r, name = name }
      final[r.key] = name
      if name ~= r.shown then changed = changed + 1 end
    end
    local seen, dups = {}, 0
    for _, name in pairs(final) do
      seen[name] = (seen[name] or 0) + 1
      if seen[name] == 2 then dups = dups + 1 end
    end
    local empty = 0
    for _, c in ipairs(changes) do if c.name == "" then empty = empty + 1 end end
    m:text(string.format("%d will change, %d stay the same.%s%s", changed, #chosen - changed,
      dups > 0 and string.format(" %d name%s will be used by more than one rack.", dups, dups == 1 and "" or "s") or "",
      empty > 0 and " Empty results go back to the automatic name." or ""))
    for i = 1, math.min(#changes, LIMIT) do
      local c = changes[i]
      m:item(c.name ~= "" and c.name or c.info.auto, "was " .. c.info.shown, c.name ~= c.info.shown and "new" or nil)
    end
  else
    for i = 1, math.min(#chosen, LIMIT) do m:item(chosen[i].shown, "automatic name " .. chosen[i].auto) end
  end

  m:button("Back", "Secondary", function() switch("select") end)
  m:button("Reset to automatic", "Danger", function()
    local todo = {}
    for _, r in ipairs(chosen) do if r.custom ~= "" then todo[#todo + 1] = { info = r, name = "" } end end
    if #todo == 0 then note = "The picked racks already use their automatic names."; menu:refresh(); return end
    ask(string.format("Reset %d rack%s to the automatic name?", #todo, plural(#todo)), "Reset", todo)
  end)
  m:button("Apply", "Primary", function()
    if not spec then note = err or "Type a name pattern first."; menu:refresh(); return end
    local todo = {}
    for _, c in ipairs(changes) do if c.name ~= c.info.shown then todo[#todo + 1] = c end end
    if #todo == 0 then note = "Nothing would change."; menu:refresh(); return end
    ask(string.format("Rename %d rack%s?", #todo, plural(#todo)), "Renamed", todo)
  end)
end

menu = DCT.ui.menu({
  title = "Rack Renamer",
  subtitle = "Rename many racks at once",
  width = 820, height = 640,
  build = function(m)
    m:input(HINTS[mode], function(text)
      texts[mode] = text
      note, confirm = nil, nil              -- the question was about the old text
      menu:refresh()
    end, texts[mode])
    if confirm then build_confirm(m); return end
    local list = racks()
    if mode == "name" then build_name(m, list) else build_select(m, list) end
  end,
})

local function toggle()
  if menu:is_open() then menu:close(); return end
  if not DCT.game_state() then DCT.log("load a save first"); return end
  note, confirm = nil, nil
  if not menu:open() then DCT.log("menu not opened: close the game's own menu first") end
end

local ok, e = pcall(DCT.key, cfg.key, cfg.ctrl and { "CONTROL" } or nil, toggle)
if not ok then
  DCT.warn("key '%s' can't be used (%s), using Ctrl+R", tostring(cfg.key), tostring(e))
  DCT.key("R", { "CONTROL" }, toggle)
end

-- Racks are new objects after every load: picks and undo of the old world mean nothing there.
DCT.on("map_loaded", function()
  picked, last, note, mode, confirm = {}, nil, nil, "select", nil
end)

-- Tests for the MCP bridge (run_tests). They change nothing in the game.
DCT.test("pattern rendering", function(check)
  local rack = { shown = "Rack 02", auto = "Rack 02", group = 3 }
  local function render(p, i, opts)
    local spec, err = R.parse(p)
    if not spec then return "ERR " .. err end
    return R.render(spec, rack, i or 1, opts or { start = 1, max_length = 64 })
  end
  check.equal(render("Row A-{n:02}", 3), "Row A-03", "padded number")
  check.equal(render("{n}", 1, { start = 10 }), "10", "start number")
  check.equal(render("{old} / {auto} / g{group}"), "Rack 02 / Rack 02 / gC", "all placeholders")
  check.equal(R.group_label(0), "NOGROUP", "group 0 is NOGROUP")
  check.equal(R.group_label(1), "A", "group 1 is A")
  check.ok(R.rack_matches("group c", rack), "filter by group letter")
  check.ok(not R.rack_matches("group a", rack), "group filter is exact")
  check.ok(R.rack_matches("group none", { shown = "x", auto = "x", group = 0 }), "filter racks without a group")
  check.ok(R.rack_matches("group nogroup", { shown = "x", auto = "x", group = 0 }), "filter NOGROUP")
  check.ok(R.rack_matches("rack group c", rack), "group and name words together")
  check.equal(render("Rack=>Server"), "Server 02", "find and replace")
  check.equal(render("z=>b"), "Rack 02", "replace without match")
  check.equal(render("{{x}}"), "{x}", "literal braces")
  check.ok(render("{bad}"):find("^ERR"), "unknown placeholder refused")
  check.ok(render("{n"):find("^ERR"), "unclosed brace refused")
  check.ok(render("=>x"):find("^ERR"), "empty find refused")
  check.equal(render("  {n}  "), "1", "trimmed")
  check.equal(render("abcdefghij", 1, { max_length = 4 }), "abcd", "cut to max length")
  check.ok(R.natural_less("Rack 2", "Rack 10"), "natural sort 2 < 10")
  check.ok(not R.natural_less("Rack 10", "Rack 2"), "natural sort 10 > 2")
  check.ok(not R.natural_less("Rack 1", "Rack 1"), "natural sort equal")
  check.ok(R.matches("rack 1", "Rack 10", "Rack 10"), "filter words")
  check.ok(not R.matches("rack 3", "Rack 10"), "filter excludes")
end)

DCT.test("racks are readable", function(check)
  local list = racks()
  check.ok(#list > 0, "needs a save with at least one rack")
  for _, r in ipairs(list) do
    check.ok(r.auto ~= "", "automatic name of " .. r.key)
    check.ok(r.shown == (r.custom ~= "" and r.custom or r.auto), "shown name rule for " .. r.shown)
  end
end)
