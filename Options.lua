--------------------------------------------------------------------------------
-- nugsBuffAlert
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsBuffAlert  -  Options.lua
-- The settings window: the alerts down the left, the chosen one's settings in the
-- middle, and what it looks like on the right.
--
-- The one thing this window has to do that a settings window normally does not is
-- tell you whether an alert will actually fire in a raid. A spell the client will
-- not answer about fails silently and looks exactly like a spell that never procs,
-- so every alert carries a readability mark, and the side panel says in a sentence
-- what will happen on a pull. That is also why the spell picker exists in this shape:
-- you choose from what is genuinely on you rather than typing an id off a website and
-- finding out during the fight.
--
-- This file says WHAT the settings are. How a row, a switch or a slider looks and works
-- is nugsUI.lua's business, shared with the rest of the nugs addons.
--------------------------------------------------------------------------------
local ADDON_NAME, NBA = ...
local Kit = NBA.Kit

-- The family's own colours, for the few things drawn here by hand.
local C = {
    accent = { 0.35, 0.72, 1.00, 1.00 },
    text   = { 0.82, 0.82, 0.82 },
    faint  = { 0.50, 0.50, 0.50 },
    gold   = { 1.00, 0.84, 0.42 },
    good   = { 0.45, 0.85, 0.45 },
    warn   = { 0.95, 0.70, 0.30 },
    bad    = { 0.90, 0.40, 0.40 },
}
local WARN = "|cffe0b040"

local WIDTH, HEIGHT, RAIL_W, SIDE_W = 1024, 650, 254, 272

local window, moveBar
local selectedID
local RefreshPicker, ShowPicker

--------------------------------------------------------------------------------
-- What is being edited
--------------------------------------------------------------------------------
local DEFAULTS = NBA.NewAlertTable()

-- Stands in while there are no alerts at all. The rows that would write to it are
-- hidden then, but they are still read.
local blank = NBA.NewAlertTable()

-- The selected alert. A selection that outlived a delete or a profile load points at
-- nothing, and falls back to the first one.
local function A()
    local db = NBA.db
    if not db.alerts[selectedID or -1] then selectedID = db.order[1] end
    return db.alerts[selectedID or -1] or blank
end

local function Has() return A() ~= blank end
local function Gains() return A().trigger == "gain" end
local function ShowsText() return A().show ~= "icon" end
local function ShowsIcon() return A().show ~= "text" end
local function ShowsBoth() return A().show == "both" end

local function SpellName(spellID)
    return (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)) or ("spell " .. spellID)
end

-- "Alert 3" is a placeholder, not a decision, so the spell's name does better.
local function IsPlaceholder(name)
    return not name or name == "" or name:match("^Alert %d+$") ~= nil
end

local function AlertName(a)
    if a.spellID and IsPlaceholder(a.name) then return SpellName(a.spellID) end
    return a.name
end

-- Typing belongs to the alert it was typed for, so it is settled before another one is
-- selected or this one is deleted.
local function SettleTyping()
    local box = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    local parent = box
    while parent and parent ~= window do parent = parent:GetParent() end
    if parent then box:ClearFocus() end
end

-- When the alert fires, in one sentence.
local WHOM = { player = "you", target = "your target", focus = "your focus", pet = "your pet" }
local function Sentence(a)
    if not a.spellID then return "No spell chosen yet, so it never fires." end
    local name, whom = SpellName(a.spellID), WHOM[a.unit] or a.unit
    local n = a.minStacks or 0
    local out
    if a.trigger == "missing" then
        out = n > 1 and ("Shows while %s is below %d stacks on %s."):format(name, n, whom)
            or ("Shows while %s is missing from %s."):format(name, whom)
    elseif a.trigger == "loss" then
        out = n > 1 and ("Flashes when %s falls below %d stacks on %s."):format(name, n, whom)
            or ("Flashes when %s drops off %s."):format(name, whom)
    elseif a.mode == "hold" then
        out = n > 1 and ("Stays up while %s has %d stacks or more on %s."):format(name, n, whom)
            or ("Stays up while %s is on %s."):format(name, whom)
    else
        out = n > 1 and ("Flashes when %s reaches %d stacks on %s."):format(name, n, whom)
            or ("Flashes when %s comes up on %s."):format(name, whom)
    end
    if not a.enabled then return "Switched off. " .. out end
    if (a.specID or 0) ~= 0 then out = out .. " " .. NBA.SpecName(a.specID) .. " only." end
    return out
end

--------------------------------------------------------------------------------
-- Will it work in a fight
--
-- The one thing this window knows that the player cannot find out any other way.
-- Phrased as what will happen on a pull, not as an API fact, because that is the
-- question actually being asked.
--------------------------------------------------------------------------------
local STATUS = {
    always         = { C.good,  "Works everywhere" },
    bridge         = { C.good,  "Works, via Cooldown Manager" },
    ["bridge-add"] = { C.warn,  "Add to Cooldown Manager" },
    ["bridge-off"] = { C.warn,  "Turn on Cooldown Manager" },
    sometimes      = { C.warn,  "Out of combat only" },
    never          = { C.bad,   "Never in combat" },
    collides       = { C.bad,   "Shares its name" },
    none           = { C.faint, "No spell chosen" },
}

local function StatusFor(spellID)
    local key, why = NBA.SpellStatus(spellID)
    local s = STATUS[key] or { C.faint, key }
    return s[1], s[2], why
end

local function Paint(color, text)
    return ("|cff%02x%02x%02x%s|r"):format(color[1] * 255, color[2] * 255, color[3] * 255, text)
end

--------------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------------

-- Short ways to say "this setting of the alert" and "this setting for all of them".
local function Alert(key, row)
    row.get = function() return A()[key] end
    row.set = function(v) A()[key] = v end
    row.default = function() return DEFAULTS[key] end
    return row
end

-- `after` runs once the setting is stored.
local function General(key, row, after)
    row.get = function() return NBA.db[key] end
    row.set = function(v)
        NBA.db[key] = v
        if after then after() end
    end
    row.default = function() return NBA.defaults[key] end
    return row
end

-- A card about the selected alert: gone while there is none.
local function AlertCard(page, title, show)
    return page:Card(title, function() return Has() and (not show or show()) end)
end

-- An (i) after a row's name, for what is worth knowing but not worth reading every time.
local function Info(row, lines)
    local b = CreateFrame("Button", nil, row)
    b:SetSize(18, 18)
    local glyph = Kit.Glyph(b, "info", 12, Kit.C.faint)
    glyph:SetPoint("CENTER")
    b:SetScript("OnEnter", function(self)
        glyph:SetVertexColor(1, 1, 1)
        Kit.ShowTip(self, row.opts.label, lines)
    end)
    b:SetScript("OnLeave", function()
        glyph:SetVertexColor(unpack(Kit.C.faint))
        GameTooltip:Hide()
    end)
    row:Watch(b)
    local fit = row.Fit
    function row:Fit(width)
        local h = fit(self, width)
        b:ClearAllPoints()
        b:SetPoint("LEFT", self.label, "LEFT", (self.label:GetStringWidth() or 0) + 4, 0)
        return h
    end
    return row
end

-- A short field at the end of its row, where Card:Input takes a line of its own.
local function FieldRow(card, width, o)
    local row = card:Row(o, width, 28)
    local box = Kit.Field(row, setmetatable({ set = function(text)
        o.set(text)
        window:Changed()
    end }, { __index = o }))
    box:SetWidth(width)
    row.control, row.box = box, box
    row:Watch(box)
    function row:Update() box:Sync() end
    return row
end

-- A dropdown over a list of { key, label }.
local function Pick(row, options)
    row.text = function()
        for _, o in ipairs(options()) do if o.key == row.get() then return o.label end end
        return tostring(row.get())
    end
    row.items = function()
        local out = {}
        for _, o in ipairs(options()) do
            out[#out + 1] = { text = o.label, icon = o.icon, checked = o.key == row.get(), func = function()
                row.set(o.key)
                window:Changed()
            end }
        end
        return out
    end
    return row
end

--------------------------------------------------------------------------------
-- The alerts, in the rail
--
-- Grouped by the spec each alert is pinned to, because an alert list is spec-specific in
-- practice and a flat one stops being readable at about a dozen entries. Order within a
-- group is still the order you put them in.
--
-- Groups come out: Any spec, the spec you are in, the rest of your class, then other
-- classes. That puts everything that can fire today at the top and everything that
-- belongs to a character you are not playing at the bottom.
--------------------------------------------------------------------------------
local ROW_H, HEAD_H = 42, 26
local list, rows, heads, tools = nil, {}, {}, {}

local function AlertGroups()
    local db = NBA.db
    local byID, order = {}, {}
    for _, id in ipairs(db.order) do
        local a = db.alerts[id]
        if a then
            local key = a.specID or 0
            if not byID[key] then
                byID[key] = { specID = key, ids = {} }
                order[#order + 1] = byID[key]
            end
            byID[key].ids[#byID[key].ids + 1] = id
        end
    end

    local current = NBA.CurrentSpecID()
    for _, g in ipairs(order) do
        g.name, g.icon = NBA.SpecInfo(g.specID)
        g.standing = NBA.SpecStanding(g.specID)
        g.rank = g.specID == 0 and 0 or g.specID == current and 1 or g.standing ~= "other" and 2 or 3
    end
    table.sort(order, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return (a.name or "") < (b.name or "")
    end)
    return order
end

local ShowSelected
local function SelectAlert(id)
    SettleTyping()
    selectedID = id
    NBA.RefreshOptions()
    ShowSelected()
end

local function SetEnabled(id, on)
    NBA.db.alerts[id].enabled = on
    if not on then NBA.Display:Stop(id) end
    NBA.RefreshOptions()
end

local function NewRow(i)
    local row = Kit.ListRow(list.content, { toggle = true, height = ROW_H - 2 })
    -- The readability mark sits on the icon's corner, with a rim to lift it off the art.
    local rim = Kit.Glyph(row, "disc", 12, Kit.C.rail, "OVERLAY", 1)
    rim:SetPoint("CENTER", row.icon, "BOTTOMRIGHT", -1, 1)
    row.dot = Kit.Glyph(row, "disc", 8, C.faint, "OVERLAY", 2)
    row.dot:SetPoint("CENTER", rim)
    row.onClick = function(self, button)
        if button == "RightButton" then
            SetEnabled(self.alertID, not NBA.db.alerts[self.alertID].enabled)
        end
        SelectAlert(self.alertID)
    end
    row.onToggle = function(self, on) SetEnabled(self.alertID, on) end
    row:HookScript("OnEnter", function(self)
        local a = NBA.db.alerts[self.alertID]
        if not a then return end
        local color, short = StatusFor(a.spellID)
        Kit.ShowTip(self, AlertName(a), { Sentence(a), Paint(color, short) }, "ANCHOR_RIGHT")
    end)
    row:HookScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = row
    return row
end

local function NewHead(i)
    local head = Kit.ListHead(list.content)
    head.icon = head:CreateTexture(nil, "ARTWORK")
    head.icon:SetSize(14, 14)
    head.icon:SetPoint("LEFT", 21, 0)
    head.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    head.onClick = function(self)
        local folded = NBA.db.collapsed
        folded[self.specID] = not folded[self.specID]
        NBA.RefreshOptions()
    end
    heads[i] = head
    return head
end

local function RowSub(a)
    local when = a.trigger == "loss" and "on drop" or a.trigger == "missing" and "when missing"
        or a.mode == "hold" and "on gain, held" or "on gain, flash"
    if a.unit ~= "player" then return NBA.UnitLabel(a.unit) .. ", " .. when end
    return (when:gsub("^%l", string.upper))
end

local function RefreshList()
    local db = NBA.db
    A()
    local y, usedRows, usedHeads = 0, 0, 0
    local canUp, canDown = false, false
    for _, group in ipairs(AlertGroups()) do
        usedHeads = usedHeads + 1
        local head = heads[usedHeads] or NewHead(usedHeads)
        local open = not db.collapsed[group.specID]
        head.specID = group.specID
        head:SetPoint("TOPLEFT", 0, -y)
        head:SetPoint("TOPRIGHT", 0, -y)
        -- Another class's alerts are not broken, they are simply not yours today, and the
        -- list says which by colour rather than by hiding them.
        head:Set({ title = group.name, count = tostring(#group.ids), open = open,
                   color = group.standing == "other" and Kit.C.faint or nil })
        head.icon:SetShown(group.icon ~= nil)
        head.icon:SetTexture(group.icon)
        head.title:SetPoint("LEFT", group.icon and 42 or 21, 0)
        head:Show()
        y = y + HEAD_H

        for i, id in ipairs(group.ids) do
            if id == selectedID then canUp, canDown = i > 1, i < #group.ids end
            if open then
                local a = db.alerts[id]
                usedRows = usedRows + 1
                local row = rows[usedRows] or NewRow(usedRows)
                row.alertID, row.at = id, y
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("TOPRIGHT", 0, -y)
                local dim = group.standing == "other" or not a.enabled
                row:Set({ title = AlertName(a), sub = RowSub(a), icon = NBA.AlertIcon(a),
                          selected = id == selectedID, on = a.enabled, dim = dim })
                local color = StatusFor(a.spellID)
                row.dot:SetVertexColor(color[1], color[2], color[3], dim and 0.5 or 1)
                row:Show()
                y = y + ROW_H
            end
        end
        y = y + 6
    end
    for i = usedHeads + 1, #heads do heads[i]:Hide() end
    for i = usedRows + 1, #rows do rows[i]:Hide() end
    list.content:SetHeight(math.max(1, y))
    list:UpdateBar()

    tools.up:SetGrey(not canUp)
    tools.down:SetGrey(not canDown)
    tools.delete:SetGrey(not Has())
end

-- Scrolls to the selected alert if it is out of view.
function ShowSelected()
    for _, row in ipairs(rows) do
        if row:IsShown() and row.alertID == selectedID then
            local top, view = list:GetVerticalScroll() or 0, list:GetHeight() or 0
            if row.at < top then list:Go(row.at)
            elseif row.at + ROW_H > top + view then list:Go(row.at + ROW_H - view) end
        end
    end
end

local function NewAlert()
    local id = NBA.CreateAlert()
    -- It lands in the "Any spec" group; opening that if it was folded up stops the
    -- button looking like it did nothing.
    NBA.db.collapsed[0] = nil
    SelectAlert(id)
    ShowSelected()
end

local function BuildList()
    local body = window:RailBody()

    local new = Kit.Button(body, "New alert", 116, 28, NewAlert, "primary")
    new:SetIcon("plus", 11)
    new:SetPoint("BOTTOMLEFT")

    local function Tool(name, tip, x, kind, func)
        local b = Kit.Button(body, "", 32, 28, func, kind)
        b:SetIcon(name, 12)
        b:SetPoint("BOTTOMRIGHT", x, 0)
        b.tip = tip
        tools[name == "trash" and "delete" or name] = b
    end
    local function Move(by)
        NBA.MoveAlert(selectedID, by)
        NBA.RefreshOptions()
        ShowSelected()
    end
    Tool("up", "Move the selected alert up", -72, nil, function() Move(-1) end)
    Tool("down", "Move the selected alert down", -36, nil, function() Move(1) end)
    Tool("trash", "Delete the selected alert", 0, "danger", function()
        if not Has() then return end
        SettleTyping()
        NBA.Display:Forget(selectedID)
        NBA.DeleteAlert(selectedID)
        NBA.RefreshOptions()
    end)

    list = Kit.Scroll(body, RAIL_W - 30)
    list:SetPoint("TOPLEFT")
    list:SetPoint("BOTTOMRIGHT", -10, 38)
    Kit.Fade(list, Kit.C.rail)
end

--------------------------------------------------------------------------------
-- The spell picker
--
-- The Cooldown Manager's own list comes first because it is not a guess about what your
-- spec procs - it is the game's list, every entry on it is readable in combat through the
-- bridge, and it is therefore the answer for nearly every proc anyone would build an alert
-- on. Live auras come second because they are authoritative about the *id* - the number
-- printed on a website is as often the ability as the aura it applies - but say nothing
-- about whether it will read in a raid. What this character has had before is last: only a
-- convenience, for a city with no buffs up.
--------------------------------------------------------------------------------
local PICK_W, PICK_H, PICK_LEFT, PICK_ROW = 660, 560, 176, 40
local picker
local source = "cdm"        -- cdm | seen | a unit

local function PickerEntries(filter)
    local out, note = {}, nil
    local told      -- the note already says why the list is empty

    if source == "cdm" then
        for _, e in ipairs(NBA.CooldownManagerList()) do
            out[#out + 1] = { spellID = e.spellID, name = e.name, icon = e.icon,
                              kind = e.category, rank = e.isBuff and 0 or 1 }
        end
        if #out == 0 then
            told = true
            note = WARN .. "The Cooldown Manager has nothing tracked for this spec.|r Turn it on in "
                .. "Blizzard's options and choose which buffs it watches."
        else
            note = "Blizzard's own list for the spec you are in. A spell here only works in a fight while "
                .. "the Cooldown Manager is set to show it."
        end

    elseif source == "seen" then
        for spellID, e in pairs(NBA.char and NBA.char.catalog or {}) do
            out[#out + 1] = { spellID = spellID, name = e.name or ("spell " .. spellID), icon = e.icon,
                              kind = e.harmful and "Debuff" or nil, rank = 0 }
        end
        note = "Everything this character has had, for finding one that is not up right now."

    else
        local live, skipped, why = NBA.ScanAuras(source)
        for _, e in ipairs(live or {}) do
            out[#out + 1] = { spellID = e.spellID, name = e.name, icon = e.icon,
                              kind = e.harmful and "Debuff" or nil, rank = e.mine and 0 or 1 }
        end
        told = NBA.AurasAreSecret() or not live
        if NBA.AurasAreSecret() then
            note = WARN .. "In combat the game will not list what is on a unit.|r Come back after the fight, "
                .. "or use the Cooldown Manager's list."
        elseif not live then
            note = "Nothing to list: " .. why
        else
            note = "What is there right now, each with the exact id an alert needs."
            if skipped > 0 then note = note .. (" %d more could not be read."):format(skipped) end
        end
    end

    if filter ~= "" then
        local needle, kept = filter:lower(), {}
        for _, e in ipairs(out) do
            if e.name:lower():find(needle, 1, true) or tostring(e.spellID):find(needle, 1, true) then
                kept[#kept + 1] = e
            end
        end
        out = kept
    end
    table.sort(out, function(x, y)
        if x.rank ~= y.rank then return x.rank < y.rank end
        if x.name ~= y.name then return x.name < y.name end
        return x.spellID < y.spellID
    end)
    return out, note, told
end

local function ChooseSpell(spellID)
    if not Has() then return end
    local a = A()
    a.spellID = spellID
    -- The alert takes the spell's name unless the player has already named it something.
    if IsPlaceholder(a.name) or a.name == "My first alert" then a.name = SpellName(spellID) end
    picker:Hide()
    window:Changed()
end

-- Only the rows in view exist. The remembered list grows for as long as the character is
-- played, and a row for every aura it ever had would be thousands of textures.
local function DrawPickerRows()
    local scroll, entries = picker.scroll, picker.entries
    local first = math.floor((scroll:GetVerticalScroll() or 0) / PICK_ROW)
    for i, row in ipairs(picker.rows) do
        local e = entries[first + i]
        row:SetShown(e ~= nil)
        if e then
            local color, short = StatusFor(e.spellID)
            row.spellID = e.spellID
            row:SetPoint("TOPLEFT", 0, -(first + i - 1) * PICK_ROW)
            row:SetPoint("TOPRIGHT", 0, -(first + i - 1) * PICK_ROW)
            row:Set({ title = e.name, sub = (e.kind and e.kind .. ", " or "") .. "id " .. e.spellID,
                      icon = e.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
                      note = Paint(color, short), selected = e.spellID == A().spellID })
        end
    end
end

RefreshPicker = function(toTop)
    if not (picker and picker:IsShown()) then return end
    if not Has() then picker:Hide() return end
    picker.sub:SetText("For the alert " .. Paint(C.gold, AlertName(A())))
    for _, row in ipairs(picker.sources) do
        row:Set({ title = row.label, sub = row.about, glyph = row.glyphName, selected = row.key == source })
    end
    local searching = (picker.search:GetText() or "") ~= ""
    local entries, note, told = PickerEntries(picker.search:GetText() or "")
    picker.entries = entries
    picker.note:SetText(note)
    picker.empty:SetShown(#entries == 0 and not told)
    picker.empty:SetText(searching and "Nothing here matches that." or "Nothing here yet.")
    picker.scroll.content:SetHeight(math.max(1, #entries * PICK_ROW))
    if toTop then picker.scroll:Go(0, true) end
    picker.scroll:UpdateBar()      -- which draws the rows
    picker.ids:SetOn(NBA.db.tooltipIDs)
end

local function BuildPicker()
    picker = Kit.Popup({ title = "Choose a spell", subtitle = " ", width = PICK_W, height = PICK_H, owner = window })
    local body = picker.body

    -- Where to look
    picker.sources = {}
    local y = 0
    local function Source(key, label, about, glyph, height)
        local row = Kit.ListRow(body, { height = height })
        row.key, row.label, row.about, row.glyphName, row.kitLabel = key, label, about, glyph, label
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetWidth(PICK_LEFT)
        row.onClick = function(self)
            source = self.key
            RefreshPicker(true)
        end
        picker.sources[#picker.sources + 1] = row
        y = y + height + 2
    end
    Source("cdm", "Cooldown Manager", "This spec's own list", "star", 44)
    local on = Kit.Text(body, "On a unit right now", 11, Kit.C.sub)
    on:SetPoint("TOPLEFT", 12, -(y + 12))
    y = y + 32
    for _, u in ipairs(NBA.UNITS) do
        Source(u.key, u.label, nil, u.key == "player" and "user" or u.key == "pet" and "users" or
            u.key == "focus" and "eye" or "target", 32)
    end
    y = y + 12
    Source("seen", "Seen before", "What you have had", "clock", 44)

    -- What is there
    local left, width = PICK_LEFT + 18, PICK_W - 36 - PICK_LEFT - 18
    picker.search = Kit.Field(body, { placeholder = "Search by name or id", icon = "search",
                                      live = function() RefreshPicker(true) end })
    picker.search:SetPoint("TOPLEFT", left, 0)
    picker.search:SetWidth(width)
    picker.note = Kit.Text(body, "", 11, Kit.C.sub)
    picker.note:SetPoint("TOPLEFT", left + 2, -38)
    picker.note:SetWidth(width - 4)
    picker.note:SetSpacing(2)
    picker.note:SetWordWrap(true)

    local top, bottom = 76, 50
    local scroll = Kit.Scroll(body, width - 14)
    scroll:SetPoint("TOPLEFT", left, -top)
    scroll:SetPoint("BOTTOMRIGHT", -14, bottom)
    picker.scroll, picker.rows, picker.entries = scroll, {}, {}
    -- Counted from the window's own size: the scroll area has not been laid out yet.
    local view = PICK_H - 62 - 18 - top - bottom
    for i = 1, math.ceil(view / PICK_ROW) + 1 do
        local row = Kit.ListRow(scroll.content, { height = PICK_ROW - 2 })
        row.onClick = function(self) ChooseSpell(self.spellID) end
        picker.rows[i] = row
    end
    Kit.Fade(scroll, Kit.C.window)
    local fade = scroll.onPlace
    scroll.onPlace = function(...)
        if fade then fade(...) end
        DrawPickerRows()
    end
    picker.empty = Kit.Text(body, "", 12, Kit.C.faint)
    picker.empty:SetPoint("TOP", scroll, "TOP", 0, -60)

    -- By hand, for a buff you cannot put on yourself: a raid cooldown somebody else
    -- presses has no other way in.
    local line = body:CreateTexture(nil, "ARTWORK")
    line:SetPoint("BOTTOMLEFT", 0, 40)
    line:SetPoint("BOTTOMRIGHT", 0, 40)
    line:SetHeight(1)
    line:SetColorTexture(unpack(Kit.C.line))
    local byId = Kit.Field(body, { placeholder = "Or type a spell id", numeric = true, maxLetters = 9 })
    byId:SetPoint("BOTTOMLEFT")
    byId:SetWidth(PICK_LEFT)
    local problem = Kit.Text(body, "", 11, Kit.C.danger)
    local function Use()
        local id = tonumber(byId:GetText())
        if not id then
            problem:SetText("Type a number first.")
        elseif not (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)) then
            problem:SetText("There is no spell " .. id .. ".")
        else
            ChooseSpell(id)
        end
    end
    byId:HookScript("OnEnterPressed", Use)
    byId:HookScript("OnTextChanged", function() problem:SetText("") end)
    local use = Kit.Button(body, "Use it", 64, 28, Use)
    use:SetPoint("LEFT", byId, "RIGHT", 8, 0)
    problem:SetPoint("LEFT", use, "RIGHT", 10, 0)

    -- Here as well as on the General page: this is where somebody finds out that spells
    -- have ids, and which one they need.
    picker.ids = Kit.Toggle(body, function()
        NBA.db.tooltipIDs = not NBA.db.tooltipIDs
        window:Changed()
    end, 16)
    picker.ids:SetPoint("BOTTOMRIGHT", 0, 6)
    local words = Kit.Text(body, "Show ids on tooltips", 11.5, Kit.C.sub)
    words:SetPoint("RIGHT", picker.ids, "LEFT", -8, 0)

    picker:HookScript("OnShow", function()
        picker.search:SetText("")
        byId:SetText("")
        RefreshPicker(true)
    end)
end

ShowPicker = function()
    SettleTyping()
    if not picker then BuildPicker() end
    picker:Show()
    picker:Raise()
end

--------------------------------------------------------------------------------
-- Alert page
--------------------------------------------------------------------------------

-- With no alerts the page about them has one thing to say.
local function EmptyCard(page)
    local card = page:Card(nil, function() return not Has() end)
    card:Button({ label = "Nothing to set up yet", desc = "One alert is one buff or proc you want to be told about.",
                  button = "New alert", icon = "plus", kind = "primary", func = NewAlert })
end

local function SpellRow(card)
    local spell = CreateFrame("Button")
    local icon = spell:CreateTexture(nil, "ARTWORK")
    icon:SetSize(38, 38)
    icon:SetPoint("LEFT")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local choose = Kit.Button(spell, "Choose a spell", 124, 28, ShowPicker, "primary")
    local change = Kit.Button(spell, "Change", 76, 28, ShowPicker)
    choose:SetPoint("RIGHT")
    change:SetPoint("RIGHT")
    local name = Kit.Text(spell, "", 14)
    name:SetWordWrap(false)
    local sub = Kit.Text(spell, "", 11, Kit.C.sub)
    sub:SetWordWrap(false)
    spell:SetScript("OnClick", ShowPicker)
    spell:SetScript("OnEnter", function() name:SetTextColor(1, 1, 1) end)
    spell:SetScript("OnLeave", function() name:SetTextColor(unpack(Kit.C.text)) end)
    spell.Refresh = function()
        local a = A()
        local there = a.spellID ~= nil
        icon:SetTexture(NBA.AlertIcon(a))
        choose:SetShown(not there)
        change:SetShown(there)
        name:SetText(there and SpellName(a.spellID) or "No spell yet")
        if there then
            local color, short = StatusFor(a.spellID)
            sub:SetText("id " .. a.spellID .. "   " .. Paint(color, short))
        else
            sub:SetText("Pick the buff to watch")
        end
        name:SetPoint("LEFT", 50, 8)
        name:SetPoint("RIGHT", there and change or choose, "LEFT", -8, 8)
        sub:SetPoint("LEFT", 50, -10)
        sub:SetPoint("RIGHT", there and change or choose, "LEFT", -8, -10)
    end
    return card:Custom(spell, 40)
end

local function BuildAlertPage()
    local page = window:Page({ key = "alert", label = "Alert", icon = "bell" })
    EmptyCard(page)

    local card = AlertCard(page, "What to watch")
    SpellRow(card)
    card:Segment(Alert("unit", { label = "Watch it on", options = NBA.UNITS }))
    card:Note("In a fight the game only answers about others for some spells: raid buffs, healer HoTs and "
        .. "what the Cooldown Manager tracks on your target.",
        function() return A().unit ~= "player" end)
    Info(card:Switch(Alert("mineOnly", { label = "Only when I caused it",
        desc = "Ignores the same buff from somebody else." })),
        "Whether the game will say who cast it in combat depends on the spell. When it will not, the alert "
        .. "stays quiet rather than guessing.")
    FieldRow(card, 84, {
        label = "Stacks needed", desc = "With fewer than this, the buff counts as not being up.",
        placeholder = "Any", numeric = true, maxLetters = 4,
        get = function() return (A().minStacks or 0) > 0 and tostring(A().minStacks) or "" end,
        set = function(text) A().minStacks = math.max(0, math.floor(tonumber(text) or 0)) end,
    })
    -- The predictable case, called out rather than left to be discovered in a fight: a
    -- spell reached only through the Cooldown Manager gives us an aura to point at but
    -- nothing readable about it, so a number on one can never be met in combat.
    card:Note(WARN .. "This buff's stacks cannot be read during a fight,|r so with a number here the alert stays "
        .. "quiet in combat. Clear it and the alert fires. It can still show the count.",
        function() return (A().minStacks or 0) > 1 and NBA.SpellIsReadable(A().spellID) == false end)
    card:Note("Not every buff lets its stacks be read. With it up, |cff8cd2ff/nba stacks|r tells you.",
        function() return (A().minStacks or 0) > 1 and NBA.SpellIsReadable(A().spellID) ~= false end)

    card = AlertCard(page, "When it fires")
    card:Segment(Alert("trigger", { label = "Fire", below = true, options = NBA.TRIGGERS }))
    card:Segment(Alert("mode", { label = "Then", below = true, options = NBA.MODES, show = Gains }))
    card:Note("It stays up until the buff is back.", function() return A().trigger == "missing" end)
    card:Note("It always flashes. The buff is gone, so there is nothing left to stay up for.",
        function() return A().trigger == "loss" end)
    Info(card:Switch(Alert("refire", { label = "Fire again when it changes", show = Gains,
        desc = "For a buff that changes without ever dropping off." })),
        "Some buffs have their stacks spent and refilled without going away, like Collapsing Star through "
        .. "Metamorphosis. An alert waiting for one to come back would wait forever; this fires on any change.")
    card:Slider(Alert("rearm", { label = "Quiet time", min = 0, max = 3, step = 0.1, format = "%.1f s",
        desc = "Stops a proc that keeps refreshing from strobing." }))

    card = AlertCard(page, "Coming and going")
    card:Slider(Alert("hold", { label = "Stay for", min = 0.2, max = 6, step = 0.1, format = "%.1f s",
        show = function() return A().trigger == "loss" or (Gains() and A().mode == "flash") end }))
    card:Slider(Alert("fadeIn", { label = "Fade in", min = 0, max = 1, step = 0.05, format = "%.2f s" }))
    card:Slider(Alert("fadeOut", { label = "Fade out", min = 0.05, max = 2, step = 0.05, format = "%.2f s" }))
    card:Switch(Alert("pop", { label = "Pop as it appears", desc = "Starts a little too big, to catch your eye." }))

    card = AlertCard(page, "In your list")
    FieldRow(card, 200, {
        label = "Name", placeholder = "Alert",
        get = function() return A().name or "" end,
        set = function(text) A().name = text ~= "" and text or "Alert" end,
    })
    card:Dropdown(Pick(Alert("specID", { label = "Spec", width = 200,
        desc = "Pinned to one, it only fires there." }), function()
        local here, pin = NBA.CurrentSpecID(), A().specID or 0
        local out = { { key = 0, label = "Any spec" } }
        local function Add(id)
            local name, icon = NBA.SpecInfo(id)
            out[#out + 1] = { key = id, label = name, icon = icon }
        end
        -- No spec yet: a character too low for one, or no talent points spent.
        if here ~= 0 then Add(here) end
        -- An alert pinned to a spec you are not in still has to show its own pin.
        if pin ~= 0 and pin ~= here then Add(pin) end
        return out
    end))
end

--------------------------------------------------------------------------------
-- Look page
--------------------------------------------------------------------------------

-- Where the words go, as four small pictures.
local TILE_H, TILE_GAP = 72, 8
local SIDES = {
    below = { "Below", 0, -13, 0, 9 }, above = { "Above", 0, 13, 0, -7 },
    right = { "Right", 15, 0, -13, 0 }, left = { "Left", -15, 0, 13, 0 },
}

local function LayoutTile(holder, option, width)
    local label, tx, ty, ix, iy = unpack(SIDES[option.key])
    local tile = CreateFrame("Button", nil, holder)
    tile.kitLabel = option.label
    tile:SetSize(width, TILE_H)
    local box = Kit.Panel(tile, 8, Kit.C.well, Kit.C.cardRim)
    local icon = tile:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", ix, iy + 11)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local words = Kit.Text(tile, "Abc", 10)
    words:SetPoint("CENTER", tx, ty + 11)
    local name = Kit.Text(tile, label, 11, Kit.C.sub)
    name:SetPoint("BOTTOM", 0, 7)
    local function Dress()
        box:SetRim(unpack(tile.chosen and C.accent or tile.over and Kit.C.hover or Kit.C.cardRim))
        name:SetTextColor(unpack((tile.chosen or tile.over) and Kit.C.text or Kit.C.sub))
    end
    tile:SetScript("OnClick", function()
        A().layout = option.key
        window:Changed()
    end)
    tile:SetScript("OnEnter", function(self) self.over = true; Dress() end)
    tile:SetScript("OnLeave", function(self) self.over = false; Dress() end)
    function tile.Refresh()
        local a = A()
        tile.chosen = a.layout == option.key
        icon:SetTexture(NBA.AlertIcon(a))
        words:SetTextColor(a.color[1], a.color[2], a.color[3])
        Dress()
    end
    return tile
end

local function BuildLookPage()
    local page = window:Page({ key = "look", label = "Look", icon = "eye" })
    EmptyCard(page)

    local card = AlertCard(page, "What to draw")
    card:Segment(Alert("show", { label = "Show", below = true, options = NBA.SHOW_MODES }))
    local holder, tiles = CreateFrame("Frame"), {}
    local tileW = (page.width - 32 - TILE_GAP * (#NBA.LAYOUTS - 1)) / #NBA.LAYOUTS
    for i, option in ipairs(NBA.LAYOUTS) do
        tiles[i] = LayoutTile(holder, option, tileW)
        tiles[i]:SetPoint("TOPLEFT", (i - 1) * (tileW + TILE_GAP), 0)
    end
    holder.Refresh = function() for _, t in ipairs(tiles) do t.Refresh() end end
    card:Custom(holder, TILE_H, { label = "Where the text goes", show = ShowsBoth })
    card:Slider(Alert("gap", { label = "Space between", min = 0, max = 30, step = 1, show = ShowsBoth }))

    card = AlertCard(page, "Text", ShowsText)
    card:Input({
        label = "Words", placeholder = "The spell's name",
        get = function() return A().text or "" end,
        set = function(text) A().text = text end,
    })
    card:Dropdown(Alert("font", { label = "Font",
        text = function() return A().font end,
        font = function() return NBA.FontPath(A().font) end,
        items = function()
            local out = {}
            for _, e in ipairs(NBA.FontList()) do
                out[#out + 1] = { text = e.name, font = e.path, checked = e.name == A().font, func = function()
                    A().font = e.name
                    window:Changed()
                end }
            end
            return out
        end,
    }))
    card:Slider(Alert("fontSize", { label = "Size", min = 8, max = 72, step = 1 }))
    card:Segment(Alert("fontOutline", { label = "Outline", options = NBA.OUTLINES }))
    card:Color(Alert("color", { label = "Colour" }))
    card:Switch(Alert("shadow", { label = "Drop shadow" }))
    card:Switch(Alert("uppercase", { label = "All capitals" }))

    card = AlertCard(page, "Icon", ShowsIcon)
    card:Slider(Alert("iconSize", { label = "Size", min = 16, max = 128, step = 1 }))
    card:Switch(Alert("zoom", { label = "Trim the edge", desc = "Cuts off the dull rim every game icon has." }))
    card:Switch(Alert("border", { label = "Dark outline" }))
    -- The sweep and the count are both values this addon is never allowed to read, handed
    -- straight to a widget that is. That is why they keep working inside an encounter.
    Info(card:Switch(Alert("swipe", { label = "Countdown sweep",
        desc = "Darkens the icon as the buff runs out. For alerts that stay up." })),
        "Only as good as what the game will show. On a buff it will not talk about, the alert still fires, "
        .. "just without the sweep.")

    card = AlertCard(page, "The whole alert")
    Info(card:Switch(Alert("showStacks", { label = "Stack count", desc = "Shown from two stacks up." })),
        "Only as good as what the game will show. On a buff it will not talk about, the alert still fires, "
        .. "just without the count.")
    card:Slider(Alert("alpha", { label = "Opacity", min = 0.1, max = 1, step = 0.05, percent = true }))
    card:Slider(Alert("scale", { label = "Scale", min = 0.3, max = 3, step = 0.05, percent = true }))

    card = AlertCard(page, "Share this look")
    card:Button({
        label = "Copy to every other alert",
        desc = "Look, timing and sound. Not the spell, words or place.",
        button = "Copy", icon = "copy",
        grey = function() return #NBA.db.order < 2 end,
        func = function()
            local from, n = A(), 0
            for id, a in pairs(NBA.db.alerts) do
                if id ~= selectedID then
                    NBA.CopyAlertLook(from, a)
                    n = n + 1
                end
            end
            window:Changed()
            NBA.Print(("copied that look onto %d other alert%s."):format(n, n == 1 and "" or "s"))
        end,
    })
end

--------------------------------------------------------------------------------
-- Sound page
--
-- Everything you can hear, in one place: the alert's own sound and words, and the voice
-- they all share, because setting up one alert's speech needs both.
--------------------------------------------------------------------------------

-- The last file that would not play, so its box can say so.
local silentFile

local function Hear(value)
    if not value or value == "" then return end
    silentFile = NBA.PlayAlertSound(value, A().soundChan) == false and value or nil
    NBA.RefreshOptions()
end

local function Say(text, voiceID)
    local said, why = NBA.Speak(text, voiceID)
    if said == false then
        NBA.Print("nothing was said - " .. tostring(why) .. ". Run |cff6fc2ff/nba tts|r for the whole picture.")
    end
end

-- Whether a sound is one from the list rather than a file of the player's own. Looked up
-- once per value: it walks every sound LibSharedMedia knows, and this is asked on every
-- step of a slider.
local listedValue, listed
local function IsListed(value)
    if value ~= listedValue then
        listedValue, listed = value, false
        for _, e in ipairs(NBA.SoundList()) do if e.name == value then listed = true break end end
    end
    return listed
end

local function OwnFile()
    local sound = A().sound or ""
    return sound ~= "" and not IsListed(sound) and sound or ""
end

local function BuildSoundPage()
    local page = window:Page({ key = "sound", label = "Sound", icon = "sound" })
    EmptyCard(page)

    local card = AlertCard(page, "Sound")
    card:Dropdown(Alert("sound", { label = "Play",
        text = function()
            return A().sound == "" and "No sound" or OwnFile() ~= "" and "Your own file" or A().sound
        end,
        items = function()
            local function Choose(name)
                A().sound = name
                window:Changed()
                Hear(name)
            end
            local out = { { text = "No sound", checked = A().sound == "", func = function() Choose("") end } }
            local sounds = NBA.SoundList()
            for _, e in ipairs(sounds) do
                out[#out + 1] = { text = e.name, checked = e.name == A().sound, func = function() Choose(e.name) end,
                                  aside = { icon = "play", tip = "Hear it", func = function() Hear(e.name) end } }
            end
            if #sounds == 0 then out[2] = { text = "LibSharedMedia is not loaded", disabled = true } end
            return out
        end,
    }))
    local own = card:Input({
        label = "Or a file of your own", placeholder = "Interface\\AddOns\\MySounds\\ding.ogg",
        get = OwnFile,
        set = function(text)
            silentFile = nil
            A().sound = text
        end,
        status = function()
            if silentFile and silentFile == A().sound then return "That did not play. Check the path.", true end
            return "Press Enter to hear it."
        end,
    })
    -- Clicking away only keeps what was typed; Enter plays it too.
    own.box:HookScript("OnEnterPressed", function() Hear(A().sound) end)

    card = AlertCard(page, "Speech")
    card:Switch(Alert("speak", { label = "Say it out loud",
        desc = "You know which alert it was without looking." }))
    local function Speaks() return A().speak end
    local words = card:Input({
        label = "What to say", placeholder = "What the alert says", show = Speaks,
        get = function() return A().speakText or "" end,
        set = function(text) A().speakText = text end,
        status = function() return "Short and unlike your other alerts works best. Press Enter to hear it." end,
    })
    words.box:HookScript("OnEnterPressed", function() Say(NBA.SpokenText(A())) end)
    -- The one thing that makes speech silently useless, said where it is switched on.
    -- Speech goes out through voice chat, so being deafened or having that volume at
    -- zero silences it while every reading the addon can take says it worked.
    card:Note(function()
        return WARN .. "Nothing will be heard: " .. (NBA.SpeechBlocked() or "") .. ".|r See the "
            .. "output volume in the game's Voice Chat settings."
    end, function() return A().speak and NBA.SpeechBlocked() ~= nil end)

    card = page:Card("The voice, for every alert")
    card:Dropdown({ label = "Voice",
        -- Until one is chosen it is whichever the game lists first.
        text = function()
            local first = NBA.TtsVoices()[1]
            return NBA.TtsVoiceName(NBA.db.ttsVoice) or (first and first.name) or "None installed"
        end,
        items = function()
            local out = {}
            for i, e in ipairs(NBA.TtsVoices()) do
                local chosen = NBA.db.ttsVoice
                out[#out + 1] = {
                    text = e.name, checked = e.voiceID == chosen or (chosen == nil and i == 1),
                    func = function()
                        NBA.db.ttsVoice = e.voiceID
                        window:Changed()
                        Say(e.name)
                    end,
                    aside = { icon = "play", tip = "Hear it", func = function() Say(e.name, e.voiceID) end },
                }
            end
            if #out == 0 then out[1] = { text = "No voices on this computer", disabled = true } end
            return out
        end,
    })
    card:Slider(General("ttsRate", { label = "Speed", min = -10, max = 10, step = 1 }))
    card:Slider(General("ttsVolume", { label = "Volume", min = 0, max = 100, step = 5, format = "%d%%" }))
    card:Button({ label = "Try it", desc = "Hear nothing? |cff8cd2ff/nba tts|r says why.",
        button = "Say something", icon = "play", func = function() Say("Text to speech is working") end })
end

--------------------------------------------------------------------------------
-- Place page
--------------------------------------------------------------------------------

-- The screen in small: nine points to measure from, and where the alert is.
local MAP_W, MAP_H = 200, 113
local AT = { LEFT = { 0, 0.5 }, RIGHT = { 1, 0.5 }, TOP = { 0.5, 1 }, BOTTOM = { 0.5, 0 }, CENTER = { 0.5, 0.5 },
             TOPLEFT = { 0, 1 }, TOPRIGHT = { 1, 1 }, BOTTOMLEFT = { 0, 0 }, BOTTOMRIGHT = { 1, 0 } }

local function ScreenMap()
    local holder = CreateFrame("Frame")
    local map = CreateFrame("Frame", nil, holder)
    map:SetPoint("LEFT", 0, 0)
    Kit.Panel(map, 6, Kit.C.well, Kit.C.rim)
    local points = {}
    for i, option in ipairs(NBA.ANCHORS) do
        local b = CreateFrame("Button", nil, map)
        b.kitLabel = option.label
        b:SetSize(26, 26)
        b.dot = Kit.Glyph(b, "disc", 8, Kit.C.faint)
        b.dot:SetPoint("CENTER")
        b:SetScript("OnClick", function()
            A().anchor = option.key
            window:Changed()
        end)
        b:SetScript("OnEnter", function(self)
            self.dot:SetVertexColor(1, 1, 1)
            Kit.ShowTip(self, nil, option.label)
        end)
        b:SetScript("OnLeave", function()
            GameTooltip:Hide()
            holder.Refresh()
        end)
        points[i] = b
    end
    local here = CreateFrame("Frame", nil, map)
    here:SetSize(14, 9)
    here:SetFrameLevel(map:GetFrameLevel() + 5)
    Kit.Round(here, 2, C.gold)
    local name = Kit.Text(holder, "", 12.5)
    name:SetPoint("TOPLEFT", MAP_W + 18, -20)
    local about = Kit.Text(holder, "The numbers below count from here. A corner or an edge keeps the alert put "
        .. "when the game window changes size.", 11, Kit.C.sub)
    about:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -6)
    -- A width of its own. Given its words before anything told it how wide it was, the game
    -- kept it at the one line they made then, and cut the rest off.
    about:SetWidth(176)
    about:SetWordWrap(true)
    about:SetSpacing(2)

    holder.Refresh = function()
        local a = A()
        local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
        local s = math.min(MAP_W / sw, MAP_H / sh)
        local w, h = sw * s, sh * s
        map:SetSize(w, h)
        for i, option in ipairs(NBA.ANCHORS) do
            local at, chosen = AT[option.key], a.anchor == option.key
            points[i]:SetPoint("CENTER", map, "BOTTOMLEFT", 11 + (w - 22) * at[1], 11 + (h - 22) * at[2])
            points[i].dot:SetVertexColor(unpack(chosen and C.accent or Kit.C.faint))
            if chosen then name:SetText(option.label) end
        end
        local at = AT[a.anchor] or AT.CENTER
        local x, y = at[1] * w + (a.x or 0) * s, at[2] * h + (a.y or 0) * s
        here:SetPoint("CENTER", map, "BOTTOMLEFT", math.max(9, math.min(w - 9, x)), math.max(7, math.min(h - 7, y)))
    end
    return holder
end

local function BuildPlacePage()
    local page = window:Page({ key = "place", label = "Place", icon = "move" })
    EmptyCard(page)

    local card = AlertCard(page, "Drag it")
    card:Button({ label = "Move it on the screen", desc = "This window steps aside until you lock the alerts again.",
        button = "Unlock", icon = "unlock", func = function() NBA.Display:ToggleLock(false) end })

    card = AlertCard(page, "Set it exactly")
    card:Custom(ScreenMap(), MAP_H, { label = "Measured from" })
    card:Slider(Alert("x", { label = "Across", min = -1200, max = 1200, step = 1 }))
    card:Slider(Alert("y", { label = "Up and down", min = -900, max = 900, step = 1 }))
    card:Segment(Alert("strata", { label = "Layer", desc = "Raise it if it gets covered.",
        options = NBA.STRATAS }))
end

--------------------------------------------------------------------------------
-- General page
--------------------------------------------------------------------------------
local function BuildGeneralPage()
    local page = window:Page({ key = "general", label = "General", icon = "tune" })

    -- Placing and the Test buttons still show them, or nothing could be set up on a
    -- flying mount.
    local card = page:Card("Hide every alert")
    for _, opt in ipairs(NBA.HIDE_OPTIONS) do
        local key = opt.key
        card:Switch({
            label = opt.label, desc = opt.tip,
            get = function() return NBA.db.hideWhen[key] end,
            set = function(v)
                NBA.db.hideWhen[key] = v
                if NBA.RecheckHide then NBA.RecheckHide() end
                NBA.Display:UpdateHidden()
            end,
            default = function() return NBA.defaults.hideWhen[key] end,
        })
    end
    card:Note("Only what is on the screen. Sounds and speech still play.")

    card = page:Card("Blizzard's Cooldown Manager")
    card:Switch(General("fadeCooldownManager", { label = "Fade it out but keep it running",
        desc = "Procs can still be read through it in a fight, but nothing of it is drawn." },
        NBA.ApplyCooldownManagerFade))
    card:Note(function()
        if NBA.Watch.BridgeIsLive() then
            return Paint(C.good, "It is on.") .. " It only helps with the spells it is set to track."
        end
        return Paint(C.warn, "All its displays are off.") .. " Many procs cannot be seen in a fight without one. Turn on "
            .. "its tracked buffs in Blizzard's options and add the spells you want."
    end)

    card = page:Card("Spell ids")
    Info(card:Switch(General("tooltipIDs", { label = "Show ids on tooltips",
        desc = "On spells, buffs and items, to find the number an alert needs." })),
        "Hovering a buff on your own frame gives the buff's own id, which is often not the one a website prints for "
        .. "the ability. During a fight the game holds ids back, and the line says so.")

    card = page:Card("This window")
    card:Switch(General("closeInCombat", { label = "Close when a fight starts" }))
end

--------------------------------------------------------------------------------
-- Side panel: the alert as it looks, and what will happen on a pull
--------------------------------------------------------------------------------
local STAGE_H = 226
local side

local function BuildSide(panel)
    side = {}
    local title = Kit.Text(panel, "Preview", 12.5)
    title:SetPoint("TOPLEFT", 15, -14)
    side.size = Kit.Text(panel, "", 11, Kit.C.sub)
    side.size:SetPoint("RIGHT", panel, "TOPRIGHT", -15, -20)
    side.size:SetJustifyH("RIGHT")

    local stage = CreateFrame("Frame", nil, panel)
    stage:SetPoint("TOPLEFT", 12, -38)
    stage:SetSize(SIDE_W - 24, STAGE_H)
    stage:SetClipsChildren(true)        -- a big alert pops past the edge
    Kit.Round(stage, 8, { 0.15, 0.17, 0.20, 1 })
    side.stage = stage
    side.picture = NBA.Display:CreatePreview(stage)

    side.sample = Kit.Text(panel, "", 10.5, Kit.C.faint)
    side.sample:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 3, -7)

    side.dot = Kit.Glyph(panel, "disc", 8, C.faint)
    side.dot:SetPoint("TOPLEFT", stage, "BOTTOMLEFT", 4, -36)
    side.short = Kit.Text(panel, "", 12.5)
    side.short:SetPoint("LEFT", side.dot, "RIGHT", 8, 0)
    side.why = Kit.Text(panel, "", 11, Kit.C.sub)
    side.why:SetPoint("TOPLEFT", side.dot, "BOTTOMLEFT", 0, -9)
    side.why:SetWidth(SIDE_W - 32)
    side.why:SetSpacing(2)
    side.why:SetWordWrap(true)

    side.test = Kit.Button(panel, "Test this alert", SIDE_W - 24, 30, function()
        if not Has() then return end
        NBA.Display:Test(selectedID)
        NBA.Display:DrawPreview(side.picture, selectedID, SIDE_W - 48, STAGE_H - 24, true)
    end)
    side.test:SetIcon("play", 12)
    side.test:SetPoint("BOTTOM", 0, 12)
    side.test.tip = "Plays it here and where it sits on your screen."
end

local function RefreshSide()
    local a, has = A(), Has()
    NBA.Display:DrawPreview(side.picture, selectedID, SIDE_W - 48, STAGE_H - 24)
    local fit = side.picture.fit
    side.size:SetText(not has and "" or fit < 0.995 and ("Shown at %d%%"):format(fit * 100) or "Actual size")
    side.sample:SetText(has and a.showStacks and "The 3 stands in for a stack count." or "")
    local color, short, why = StatusFor(a.spellID)
    side.dot:SetVertexColor(unpack(color))
    side.short:SetText(has and short or "No alert chosen")
    side.why:SetText(has and a.spellID and why or "")
    side.test:SetGrey(not has)
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------
local function Heading(page)
    if page.key == "general" then return "General", "These apply to every alert." end
    if not Has() then return "No alerts yet", "Make one, and it shows up in the list on the left." end
    return AlertName(A()), Sentence(A())
end

local function Unlocked() return NBA.Display:IsUnlocked() end

-- The window and the move bar take turns. Opening the settings while unlocked should not
-- leave two lock buttons on screen, and closing them while unlocked puts the bar back,
-- or that state would have no way out of it.
local function BuildWindow()
    window = Kit.Window({
        name = "nugsBuffAlertOptions", title = "nugsBuffAlert", version = NBA.version,
        icon = "Interface\\AddOns\\nugsBuffAlert\\icon",
        width = WIDTH, height = HEIGHT, railWidth = RAIL_W, sideWidth = SIDE_W, tabs = true,
        heading = Heading,
        changed = function() NBA.Display:Refresh() end,
        refreshed = function()
            RefreshList()
            RefreshSide()
            RefreshPicker()
        end,
    })
    -- Alerts are drawn in the same strata, and one that came up after this window opened
    -- would show through between its layers.
    window:SetFrameLevel(100)
    window:Signature("/nba")
    window:FootButton("Test every alert", "play", function() NBA.Display:TestAll() end)
    window:FootButton(function() return Unlocked() and "Lock the alerts" or "Unlock to move them" end,
        function() return Unlocked() and "lock" or "unlock" end,
        function() NBA.Display:ToggleLock(Unlocked()) end)

    BuildList()
    BuildSide(window.side)
    BuildAlertPage()
    BuildLookPage()
    BuildSoundPage()
    BuildPlacePage()
    BuildGeneralPage()

    window:HookScript("OnShow", function()
        if moveBar then moveBar:Hide() end
    end)
    window:HookScript("OnHide", function()
        if not NBA.db.locked then NBA.OnLockChanged(false) end
    end)
    window:Open("alert")
end

function NBA.RefreshOptions()
    if window then window:Refresh() end
end

local function OpenWindow()
    if not window then BuildWindow() end
    window:Show()
    window:Raise()
end

function NBA.ToggleOptions()
    if window and window:IsShown() then window:Hide() else OpenWindow() end
end

--------------------------------------------------------------------------------
-- Move bar
--
-- Placing alerts means dragging boxes that this window is usually sitting on top of,
-- so it gets out of the way on its own: unlocking hides it and puts up a small bar
-- instead, and locking brings it back exactly where it was.
--------------------------------------------------------------------------------
local windowWasOpen = false

-- Called by Display whenever the lock changes, from any source: this window, the
-- minimap button's right click, or the slash command.
--
-- The guard is load-bearing, not defensive. Unlocking hides the settings window, and
-- the window's own OnHide hook calls straight back in here - so without it the second
-- pass re-read `window:IsShown()` from inside the Hide that was still running, found
-- false, and overwrote the `true` the first pass had just recorded. Locking then had
-- nothing telling it the window had been open, and never brought it back.
local inLockChange = false

function NBA.OnLockChanged(locked, inCombat)
    if inLockChange then return end
    inLockChange = true

    if not locked then
        windowWasOpen = window and window:IsShown()
        if window then window:Hide() end
        if not moveBar then
            moveBar = Kit.MoveBar({
                name = "nugsBuffAlertMoveBar", title = "Placing your alerts",
                hint = "Drag each one where you want it, then lock them.",
                lock = "Lock the alerts", onLock = function() NBA.Display:ToggleLock(true) end,
            })
        end
        moveBar:Show()
    else
        if moveBar then moveBar:Hide() end
        -- Only reopened if it was open to begin with. Unlocking from the slash command
        -- should not conjure a settings window on locking, and neither should a pull.
        if windowWasOpen and window and not inCombat then window:Show() end
        windowWasOpen = false
        NBA.RefreshOptions()
    end

    inLockChange = false
end

--------------------------------------------------------------------------------

function NBA.InitOptions()
    Kit.GameSettings("nugsBuffAlert", "Text and icon alerts when a buff or proc comes up.", "/nba", OpenWindow)
end

local combat = CreateFrame("Frame")
combat:RegisterEvent("PLAYER_REGEN_DISABLED")
combat:SetScript("OnEvent", function()
    -- Not because anything here would be blocked - none of these frames are secure -
    -- but because the window puts test alerts on the screen, and a fake alert during a
    -- real pull cannot be told apart from the real thing.
    if NBA.db and NBA.db.closeInCombat and window and window:IsShown() then
        window:Hide()
    end
end)
