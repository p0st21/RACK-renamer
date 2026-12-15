-- Pure naming logic for Rack Renamer. No game objects in here, so it can be tested on its own.
--
-- A pattern is either
--   find=>replace   replaces every "find" in the current name (case-sensitive, plain text)
--   a template      text with placeholders:
--     {n}           running number: 1, 2, 3 ...
--     {n:3}         running number padded to 3 digits: 001, 002 ... ({n:02} works too)
--     {old}         the name the rack shows now
--     {auto}        the game's automatic name, e.g. "Rack 01"
--     {group}       the rack's group letter as the game shows it (A, B, ...), NOGROUP without a group
--     {{ and }}     a literal { or }
local M = {}

local TOKENS = { n = true, old = true, auto = true, group = true }

M.NO_GROUP = "NOGROUP"

-- The game stores a rack's group as a number: 0 is no group, 1 is A, 2 is B, ... Returns NOGROUP for no group.
function M.group_label(g)
  g = math.tointeger(tonumber(g)) or 0
  if g <= 0 then return M.NO_GROUP end
  if g <= 26 then return string.char(64 + g) end
  return tostring(g)
end

-- Returns a spec table, or nil and a message for the player.
function M.parse(text)
  if type(text) ~= "string" or not text:match("%S") then return nil, "Type a name pattern first." end
  local find, with = text:match("^(.-)=>(.*)$")
  if find then
    if find == "" then return nil, "Find and replace needs text before =>." end
    return { kind = "replace", find = find, with = with }
  end
  local parts, i, n = {}, 1, #text
  local literal = {}
  local function flush()
    if #literal > 0 then parts[#parts + 1] = table.concat(literal); literal = {} end
  end
  while i <= n do
    local c = text:sub(i, i)
    if c == "{" and text:sub(i + 1, i + 1) == "{" then
      literal[#literal + 1] = "{"; i = i + 2
    elseif c == "}" and text:sub(i + 1, i + 1) == "}" then
      literal[#literal + 1] = "}"; i = i + 2
    elseif c == "{" then
      local close = text:find("}", i + 1, true)
      if not close then return nil, "A { has no matching }." end
      local body = text:sub(i + 1, close - 1)
      local name, width = body:match("^(%a+):(%d+)$")
      name = name or body
      if not TOKENS[name] then return nil, "Unknown placeholder {" .. body .. "}." end
      if width and name ~= "n" then return nil, "Only {n} can have a width, e.g. {n:3}." end
      flush()
      parts[#parts + 1] = { token = name, width = width and math.min(tonumber(width), 9) or nil }
      i = close + 1
    elseif c == "}" then
      return nil, "A } has no matching {. Use }} for a literal }."
    else
      literal[#literal + 1] = c; i = i + 1
    end
  end
  flush()
  return { kind = "template", parts = parts }
end

-- Removes control characters and spaces at the ends, and cuts to max characters (UTF-8 aware).
function M.clean(name, max)
  name = tostring(name):gsub("%c", ""):gsub("^%s+", ""):gsub("%s+$", "")
  max = max or 64
  local ok, len = pcall(utf8.len, name)
  if ok and len and len > max then
    name = name:sub(1, utf8.offset(name, max + 1) - 1):gsub("%s+$", "")
  elseif not ok or not len then
    name = name:sub(1, max)
  end
  return name
end

-- rack: { shown, auto, group }; index: 1-based position among the selected racks.
-- opts: { start = 1, max_length = 64 }
function M.render(spec, rack, index, opts)
  opts = opts or {}
  local out
  if spec.kind == "replace" then
    local old = rack.shown or ""
    local pieces, pos = {}, 1
    while true do
      local s, e = old:find(spec.find, pos, true)
      if not s then break end
      pieces[#pieces + 1] = old:sub(pos, s - 1)
      pieces[#pieces + 1] = spec.with
      pos = e + 1
    end
    pieces[#pieces + 1] = old:sub(pos)
    out = table.concat(pieces)
  else
    local buf = {}
    for _, p in ipairs(spec.parts) do
      if type(p) == "string" then
        buf[#buf + 1] = p
      elseif p.token == "n" then
        local n = (opts.start or 1) + index - 1
        buf[#buf + 1] = p.width and string.format("%0" .. p.width .. "d", n) or tostring(n)
      elseif p.token == "old" then
        buf[#buf + 1] = rack.shown or ""
      elseif p.token == "auto" then
        buf[#buf + 1] = rack.auto or ""
      elseif p.token == "group" then
        buf[#buf + 1] = M.group_label(rack.group)
      end
    end
    out = table.concat(buf)
  end
  return M.clean(out, opts.max_length)
end

-- "Rack 2" before "Rack 10": numbers in names compare by value.
function M.natural_less(a, b)
  a, b = tostring(a):lower(), tostring(b):lower()
  local ia, ib = 1, 1
  while ia <= #a and ib <= #b do
    local na, nb = a:match("^%d+", ia), b:match("^%d+", ib)
    if na and nb then
      local va, vb = tonumber(na), tonumber(nb)
      if va ~= vb then return va < vb end
      if #na ~= #nb then return #na < #nb end
      ia, ib = ia + #na, ib + #nb
    else
      local ca, cb = a:sub(ia, ia), b:sub(ib, ib)
      if ca ~= cb then return ca < cb end
      ia, ib = ia + 1, ib + 1
    end
  end
  return #a - ia < #b - ib
end

-- Lower-case "contains every word" filter over the texts of a rack.
function M.matches(query, ...)
  local hay = table.concat({ ... }, " "):lower()
  for w in tostring(query or ""):lower():gmatch("%S+") do
    if not hay:find(w, 1, true) then return false end
  end
  return true
end

-- The rack filter. "group B" (or "group none" / "group nogroup") picks racks of that group exactly; the other words
-- must appear in the rack's name or automatic name. rack: { shown, auto, group }.
function M.rack_matches(query, rack)
  local want
  local rest = tostring(query or ""):lower():gsub("group%s+(%S+)", function(x) want = x; return " " end)
  local label = M.group_label(rack.group):lower()
  if want == "none" then want = M.NO_GROUP:lower() end
  if want and want ~= label then return false end
  return M.matches(rest, rack.shown or "", rack.auto or "", "group " .. label)
end

return M
