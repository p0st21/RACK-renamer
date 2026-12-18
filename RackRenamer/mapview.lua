-- Top-down map of the racks for Rack Renamer.
--
-- Draws every rack as a box at its place in the hall, inside a DCT.ui menu. By default the map turns with the
-- player: the direction the player looks at is up. Click a rack to pick it; with "Range" on, click two racks to
-- pick every rack in the rectangle between them.
--
-- It adds its own widgets to the menu's list and registers them as clickable controls of the menu
-- (m.tree, m.list, m.controls, m:button_at). Those are internals of DCT.ui (checked against DCT ModKit 0.8.4), not its public API:
-- check them again when the ModKit changes.
local Map = {}

Map.MAX_DRAWN = 800        -- racks drawn at most; more would make the menu slow
local VISIBLE, NO_MOUSE = 0, 3            -- ESlateVisibility
local CLIP = 1                            -- EWidgetClipping::ClipToBounds
local CENTER = 2

-- Geometry (pure: plain numbers and tables) ----------------------------------------------------------------------
-- World: Unreal X/Y in cm, yaw in degrees (0 = +X, 90 = +Y). Map units: cm, u to the right, v down.

-- World point -> map units for a map whose "up" is world yaw `angle`.
function Map.to_map(angle, x, y)
  local t = math.rad(angle or 0)
  local c, s = math.cos(t), math.sin(t)
  return -x * s + y * c, -(x * c + y * s)
end

-- The map angle: when following the player, their yaw rounded to the nearest 90 degrees (so the map stays square:
-- up is the side of the hall they look at most); plus 90 degrees per "Rotate".
function Map.angle(state, player)
  local base = 0
  if state.follow ~= false and player and player.yaw then base = math.floor(player.yaw / 90 + 0.5) * 90 end
  return (base + 90 * (state.rot or 0)) % 360
end

-- A rack's footprint from its world bounds (origin, extent: world-aligned box) and its yaw. Racks stand at
-- multiples of 90 degrees; then the box of the rack itself is the bounds, with X and Y swapped at 90 and 270.
-- At other angles the bounds are used as they are (a bit too large).
function Map.footprint(ox, oy, ex, ey, yaw)
  local q = ((yaw or 0) % 360 + 360) % 360
  local nearest = math.floor(q / 90 + 0.5) % 4
  if math.abs(q - math.floor(q / 90 + 0.5) * 90) > 1 then return { cx = ox, cy = oy, hx = ex, hy = ey, yaw = 0 } end
  if nearest % 2 == 1 then ex, ey = ey, ex end
  return { cx = ox, cy = oy, hx = ex, hy = ey, yaw = q }
end

-- Footprint -> the rack on the map: centre u, v; size w x h; angle a (degrees, clockwise, -45 < a <= 45, so the
-- text on it stays upright and mostly level); and its bounding box u1, v1, u2, v2.
function Map.place(angle, f)
  local u, v = Map.to_map(angle, f.cx, f.cy)
  local t = math.rad(f.yaw or 0)
  local du, dv = Map.to_map(angle, math.cos(t), math.sin(t))   -- direction of the rack's own X axis
  local a = math.deg(math.atan(dv, du))
  local w, h = 2 * f.hx, 2 * f.hy
  while a > 45 do a = a - 90; w, h = h, w end
  while a <= -45 do a = a + 90; w, h = h, w end
  local r = math.rad(a)
  local bw = math.abs(w / 2 * math.cos(r)) + math.abs(h / 2 * math.sin(r))
  local bh = math.abs(w / 2 * math.sin(r)) + math.abs(h / 2 * math.cos(r))
  return { u = u, v = v, w = w, h = h, a = a, u1 = u - bw, v1 = v - bh, u2 = u + bw, v2 = v + bh }
end

-- Scale and centre so that every placed rack fits into w x h pixels (with a margin), then zoom and pan.
-- state: { zoom, pan_u, pan_v }. Returns a view { scale, cu, cv, w, h } or nil without racks.
function Map.fit(placed, w, h, state)
  if #placed == 0 then return nil end
  local u1, v1, u2, v2 = math.huge, math.huge, -math.huge, -math.huge
  for _, r in ipairs(placed) do
    u1, v1 = math.min(u1, r.u1), math.min(v1, r.v1)
    u2, v2 = math.max(u2, r.u2), math.max(v2, r.v2)
  end
  local bw, bh = math.max(u2 - u1, 300), math.max(v2 - v1, 300)
  local margin = 24
  local scale = math.min((w - 2 * margin) / bw, (h - 2 * margin) / bh) * (state.zoom or 1)
  return { scale = scale, cu = (u1 + u2) / 2 + (state.pan_u or 0), cv = (v1 + v2) / 2 + (state.pan_v or 0), w = w, h = h }
end

-- Map units -> pixels in the map area.
function Map.to_px(view, u, v)
  return (u - view.cu) * view.scale + view.w / 2, (v - view.cv) * view.scale + view.h / 2
end

-- Racks whose centres lie in the rectangle (on the map) spanned by the centres of racks a and b.
function Map.in_range(angle, items, a, b)
  local pa, pb = Map.place(angle, a.foot), Map.place(angle, b.foot)
  local lo_u, hi_u = math.min(pa.u, pb.u) - 1, math.max(pa.u, pb.u) + 1
  local lo_v, hi_v = math.min(pa.v, pb.v) - 1, math.max(pa.v, pb.v) + 1
  local out = {}
  for _, it in ipairs(items) do
    local p = Map.place(angle, it.foot)
    if p.u >= lo_u and p.u <= hi_u and p.v >= lo_v and p.v <= hi_v then out[#out + 1] = it end
  end
  return out
end

-- Reading order on the map: rows from top to bottom, left to right in a row. Racks whose centres are closer
-- than half a rack apart (up/down) count as one row. Returns a new list.
function Map.reading_order(angle, items)
  local rows = {}
  for _, it in ipairs(items) do
    local p = Map.place(angle, it.foot)
    rows[#rows + 1] = { it = it, u = p.u, v = p.v, depth = p.v2 - p.v1 }
  end
  table.sort(rows, function(a, b) return a.v < b.v end)
  local band, band_v, band_tol = 0, nil, 0
  for _, x in ipairs(rows) do
    if not band_v or x.v - band_v > band_tol then
      band, band_v, band_tol = band + 1, x.v, math.max(x.depth / 2, 20)
    end
    x.band = band
  end
  table.sort(rows, function(a, b)
    if a.band ~= b.band then return a.band < b.band end
    if a.u ~= b.u then return a.u < b.u end
    return a.v < b.v
  end)
  local out = {}
  for i, x in ipairs(rows) do out[i] = x.it end
  return out
end

-- Widgets ---------------------------------------------------------------------------------------------------------

local count = 0
local function new(class, outer)
  count = count + 1
  local o = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer, FName("RackRenamer_Map_" .. class .. count))
  if not DCT.valid(o) then error("could not create " .. class, 0) end
  return o
end

local function rgba(r, g, b, a) return { R = r, G = g, B = b, A = a or 1 } end

-- Draws the toolbar and the map into menu m.
-- opts: { UI, items = { { key, shown, detail, foot, picked, match } }, state, width, height,
--         player = { x, y, yaw } or nil, on_pick(item), on_range(items), on_list_view(), refresh() }
function Map.draw(m, opts)
  local UI, state, tree = opts.UI, opts.state, m.tree
  local s = UI.style()
  local W, H = opts.width, opts.height
  local angle = Map.angle(state, opts.player)

  -- Toolbar ------------------------------------------------------------------------------------------------------
  local bar = new("HorizontalBox", tree)
  local function at(w)
    local slot = bar:AddChildToHorizontalBox(w)
    slot:SetPadding({ Left = 0, Top = 0, Right = 6, Bottom = 0 })
    slot:SetVerticalAlignment(CENTER)
  end
  local function button(label, kind, fn) m:button_at(at, label, kind, fn, s.ControlHeightSmall) end
  local function redraw(f) return function() f(); opts.refresh() end end
  local function step() return (W / 4) / math.max(state.view_scale or 1, 1e-6) end
  if opts.on_list_view then button("List", "Secondary", opts.on_list_view) end
  button("-", "Secondary", redraw(function() state.zoom = math.max(0.25, (state.zoom or 1) / 1.5) end))
  button("+", "Secondary", redraw(function() state.zoom = math.min(40, (state.zoom or 1) * 1.5) end))
  button("<", "Secondary", redraw(function() state.pan_u = (state.pan_u or 0) - step() end))
  button(">", "Secondary", redraw(function() state.pan_u = (state.pan_u or 0) + step() end))
  button("^", "Secondary", redraw(function() state.pan_v = (state.pan_v or 0) - step() end))
  button("v", "Secondary", redraw(function() state.pan_v = (state.pan_v or 0) + step() end))
  button("Fit", "Secondary", redraw(function() state.zoom, state.pan_u, state.pan_v = 1, 0, 0 end))
  button("Rotate", "Secondary", redraw(function() state.rot = ((state.rot or 0) + 1) % 4; state.pan_u, state.pan_v = 0, 0 end))
  button(state.follow ~= false and "My view" or "Fixed", state.follow ~= false and "Primary" or "Secondary",
    redraw(function() state.follow = state.follow == false; state.rot, state.pan_u, state.pan_v = 0, 0, 0 end))
  button(state.range and "Range: on" or "Range: off", state.range and "Primary" or "Secondary",
    redraw(function() state.range = not state.range; state.anchor = nil end))
  m.list:AddChild(bar)

  -- Line under the toolbar: what the mouse is over, or what range selection waits for.
  local hint = UI.text(tree, "", s.SmallSize, s.TextSubtle, "Regular")
  local base_hint
  if state.range then
    base_hint = state.anchor and "Range: now click the rack at the other corner." or "Range: click the rack at one corner."
  else
    base_hint = "Click a rack to pick it. Hover to see its name."
  end
  if state.follow ~= false and (state.rot or 0) == 0 then base_hint = base_hint .. " Up is the way you face." end
  hint:SetText(FText(base_hint))
  local pad = new("Border", tree)
  pad:SetBrushColor(rgba(0, 0, 0, 0))
  pad:SetPadding({ Left = 0, Top = 6, Right = 0, Bottom = 6 })
  pad:SetContent(hint)
  m.list:AddChild(pad)

  -- Map area -----------------------------------------------------------------------------------------------------
  -- The game's panel colours (DA_DCT_UIStyle.Panels): the map is an Inset, racks that match are Cards, the others
  -- Window, hover shows the next brighter panel. The values after "or" are used if the style can't be read.
  local function panel(kind, fill, outline)
    local p = s.panels and s.panels[kind]
    return { fill = p and p.fill or fill, outline = p and p.outline or outline }
  end
  local WINDOW, CARD, INSET, HIGHLIGHT = 0, 1, 2, 3
  local inset = panel(INSET, rgba(0.001, 0.003, 0.008, 0.95), s.InputOutline)
  local card = panel(CARD, rgba(0.02, 0.06, 0.16), s.InputOutline)
  local window = panel(WINDOW, rgba(0.008, 0.012, 0.02), rgba(0.02, 0.03, 0.05))
  local highlight = panel(HIGHLIGHT, rgba(0.05, 0.14, 0.34), s.InputOutline)

  local frame = UI.box(tree, inset.fill, inset.outline, s.SmallCornerRadius, 1,
    { Left = 0, Top = 0, Right = 0, Bottom = 0 })
  frame:SetClipping(CLIP)
  local canvas = new("CanvasPanel", tree)
  frame:SetContent(canvas)
  local size = new("SizeBox", tree)
  size:SetWidthOverride(W)
  size:SetHeightOverride(H)
  size:SetContent(frame)
  m.list:AddChild(size)

  local placed = {}
  for i, it in ipairs(opts.items) do placed[i] = Map.place(angle, it.foot) end
  local view = Map.fit(placed, W, H, state)
  if not view then
    hint:SetText(FText("No racks to show."))
    return
  end
  state.view_scale = view.scale

  local function put(widget, cx, cy, w, h)
    local slot = canvas:AddChildToCanvas(widget)
    slot:SetPosition({ X = cx - w / 2, Y = cy - h / 2 })
    slot:SetSize({ X = w, Y = h })
  end

  local colors = {
    picked = s.Accent, pickedh = s.AccentBright,
    match = card.fill, matchh = highlight.fill,
    other = window.fill, otherh = card.fill,
  }
  local boxes, drawn = {}, 0
  for i, it in ipairs(opts.items) do
    local p = placed[i]
    local cx, cy = Map.to_px(view, p.u, p.v)
    local w, h = math.max(p.w * view.scale, 4), math.max(p.h * view.scale, 4)
    local reach = math.max(w, h)
    if cx + reach >= 0 and cy + reach >= 0 and cx - reach <= W and cy - reach <= H and drawn < Map.MAX_DRAWN then
      drawn = drawn + 1
      local kind = it.picked and "picked" or (it.match and "match" or "other")
      local anchor = state.anchor == it.key
      local outline = anchor and s.Warning or (it.match and card.outline or window.outline)
      local b = UI.box(tree, colors[kind], outline, math.min(4, w / 4, h / 4), anchor and 2 or 1,
        { Left = 2, Top = 0, Right = 2, Bottom = 0 })
      b:SetClipping(CLIP)
      b:SetVisibility(VISIBLE)
      b:SetHorizontalAlignment(CENTER)
      b:SetVerticalAlignment(CENTER)
      if math.abs(p.a) > 0.5 then b:SetRenderTransformAngle(p.a) end
      if w >= 30 and h >= 14 then
        local size_px = math.max(8, math.min(s.CaptionSize, h * 0.6))
        b:SetContent(UI.text(tree, it.shown, size_px, it.picked and s.TextOnBright or s.Text, "SemiBold"))
      end
      put(b, cx, cy, w, h)
      local item = it
      m.controls[#m.controls + 1] = {
        box = b,
        fn = function()
          if not state.range then opts.on_pick(item); return end
          if not state.anchor then state.anchor = item.key; opts.refresh(); return end
          local first
          for _, x in ipairs(opts.items) do if x.key == state.anchor then first = x end end
          state.anchor = nil
          opts.on_range(first and Map.in_range(angle, opts.items, first, item) or { item })
        end,
      }
      boxes[#boxes + 1] = { box = b, item = item, fill = colors[kind], hover = colors[kind .. "h"] }
    end
  end

  -- The player: a dot with a short line towards where they look.
  if opts.player then
    local u, v = Map.to_map(angle, opts.player.x, opts.player.y)
    local px, py = Map.to_px(view, u, v)
    if px >= 0 and py >= 0 and px <= W and py <= H then
      local look = math.rad(opts.player.yaw)
      local fu, fv = Map.to_map(angle, math.cos(look), math.sin(look))
      local line = UI.box(tree, s.Warning, s.Warning, 1, 0, { Left = 0, Top = 0, Right = 0, Bottom = 0 })
      line:SetVisibility(NO_MOUSE)
      line:SetRenderTransformAngle(math.deg(math.atan(fv, fu)))
      put(line, px + fu * 9, py + fv * 9, 18, 3)
      local dot = UI.box(tree, s.Warning, s.Warning, 6, 0, { Left = 0, Top = 0, Right = 0, Bottom = 0 })
      dot:SetVisibility(NO_MOUSE)
      put(dot, px, py, 12, 12)
      local you = UI.text(tree, "You", s.CaptionSize, s.Warning, "SemiBold")
      put(you, px + 28, py, 36, 18)
    end
  end

  if drawn < #opts.items then
    base_hint = base_hint .. string.format(" %d of %d racks are in view: zoom out or pan to see the rest.", drawn, #opts.items)
    hint:SetText(FText(base_hint))
  end

  -- Hover: the name in the line above and a lighter colour on the rack. A few times a second, not every frame:
  -- looking at hundreds of racks 20 times a second would slow the game down.
  local ticks, last_hover, shown_text = 0, nil, base_hint
  m.controls[#m.controls + 1] = {
    update = function()
      ticks = ticks + 1
      if ticks % 4 ~= 0 then return end
      local now
      for _, x in ipairs(boxes) do
        if x.box:IsHovered() then now = x; break end
      end
      if now == last_hover then return end
      if last_hover and DCT.valid(last_hover.box) then last_hover.box:SetBrushColor(last_hover.fill) end
      if now then now.box:SetBrushColor(now.hover) end
      last_hover = now
      local text = now and (now.item.shown .. (now.item.detail and ("  -  " .. now.item.detail) or "")) or base_hint
      if text ~= shown_text then shown_text = text; hint:SetText(FText(text)) end
    end,
  }
end

return Map
