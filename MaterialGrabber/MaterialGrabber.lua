local _, Grabber = ...
local Bank = Grabber.Bank
local driver = CreateFrame("Frame")
local buttons = {}
local job, pending

StaticPopupDialogs.MATERIALGRABBER_RESULT = {
    text = "Material Grabber\n\n%s",
    button1 = OKAY,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function popup(message)
    StaticPopup_Hide("MATERIALGRABBER_RESULT")
    if not StaticPopup_Show("MATERIALGRABBER_RESULT", message) then
        DEFAULT_CHAT_FRAME:AddMessage("|cff8ddde4Material Grabber|r " .. message)
    end
end

local function integer(text)
    local n = tonumber(text)
    if n and n >= 1 and n <= 999999 and n == math.floor(n) then return n end
end

local function shown(frame)
    return frame and frame:IsVisible()
end

local function recipeSelection()
    if shown(TradeSkillFrame) then
        local index = GetTradeSkillSelectionIndex()
        if not index or index < 1 then return end
        local name, category = GetTradeSkillInfo(index)
        if name and category ~= "header" and category ~= "subheader" then
            return name, index, GetTradeSkillNumReagents, GetTradeSkillReagentInfo, GetTradeSkillReagentItemLink
        end
    elseif shown(CraftFrame) and GetCraftSelectionIndex and GetCraftReagentItemLink then
        local index = GetCraftSelectionIndex()
        if not index or index < 1 then return end
        local name, _, category = GetCraftInfo(index)
        if name and category ~= "header" and category ~= "subheader" then
            return name, index, GetCraftNumReagents, GetCraftReagentInfo, GetCraftReagentItemLink
        end
    end
end

local function recipeRequests(index, crafts, countReagents, reagentInfo, reagentLink)
    local requests, byID, unresolved = {}, {}, {}
    for i = 1, countReagents(index) or 0 do
        local name, _, amount, available = reagentInfo(index, i)
        local id = Bank.ItemID(reagentLink(index, i))
        if id and amount and amount > 0 then
            local request = byID[id]
            if not request then
                request = { id = id, name = name or GetItemInfo(id) or ("Item " .. id), target = 0 }
                byID[id] = request
                requests[#requests + 1] = request
            end
            request.target = request.target + amount * crafts
        elseif not amount or not available or available < amount * crafts then
            local shortage = amount and math.max(0, amount * crafts - (available or 0))
            unresolved[#unresolved + 1] = (name or ("Reagent " .. i)) ..
                (shortage and (" x" .. shortage) or "") .. " (item data unavailable)"
        end
    end
    return requests, unresolved
end

local function missing(request)
    return request.remaining or math.max(0, request.target - Bank.InventoryCount(request.id))
end

local function shortages()
    local lines = {}
    for _, request in ipairs(job.requests) do
        local amount = missing(request)
        if amount > 0 then
            local note = request.note and (" (" .. request.note .. ")") or ""
            lines[#lines + 1] = ("%s x%d%s"):format(request.name, amount, note)
        end
    end
    for _, reagent in ipairs(job.unresolved) do lines[#lines + 1] = reagent end
    return lines
end

local function hasKnownShortage()
    for _, request in ipairs(job.requests) do
        if not request.skip and missing(request) > 0 then return true end
    end
    return false
end

local function stop(reason)
    local lines = shortages()
    local message
    if #lines > 0 then
        message = ("%s\n\nMoved %d. Still missing:\n%s")
            :format(job.title, job.moved, table.concat(lines, "\n"))
    elseif job.warning then
        message = ("%s\n\nMoved %d."):format(job.title, job.moved)
    elseif job.moved == 0 then
        message = job.title .. "\n\nAll required materials are already in your bags."
    else
        message = ("%s\n\nAll requested materials were pulled (%d items)."):format(job.title, job.moved)
    end
    if reason then message = message .. "\n\n" .. reason end
    if job.warning then message = message .. "\n\n" .. job.warning end
    if job.restoreStore ~= nil and Bank.VisibleExtendedStore() ~= nil then Bank.Select(job.restoreStore) end
    job, pending = nil, nil
    popup(message)
end

local function start(title, requests, unresolved)
    if job then return end
    if GetCursorInfo() then popup("Clear your cursor before grabbing materials."); return end
    if InCombatLockdown() then popup("Leave combat before grabbing materials."); return end
    Bank.Hook()
    job = {
        title = title, requests = requests, unresolved = unresolved or {}, moved = 0,
        stores = { 2, 0, 1 }, storeIndex = 0, index = 1,
        restoreStore = Bank.VisibleExtendedStore(),
    }
    if not hasKnownShortage() then stop(); return end
    if not Bank.Session() then
        if Bank.TryToolbelt() then job.bankDeadline = GetTime() + 6
        else stop("Open your bank and try again."); return end
    end
end

local function craftCount()
    if shown(TradeSkillFrame) and shown(TradeSkillInputBox) then
        return integer(TradeSkillInputBox:GetText())
    end
    return 1
end

local function grabRecipe(crafts)
    local name, index, countReagents, reagentInfo, reagentLink = recipeSelection()
    if not name then popup("Select a profession recipe first."); return end
    crafts = crafts or craftCount()
    if not crafts then popup("Enter a positive whole number of crafts."); return end
    local requests, unresolved = recipeRequests(index, crafts, countReagents, reagentInfo, reagentLink)
    local title = crafts > 1 and (name .. " x" .. crafts) or name
    start(title, requests, unresolved)
end

local function nextStore()
    job.storeIndex = job.storeIndex + 1
    job.store = job.stores[job.storeIndex]
    job.index, job.storeDeadline, job.lockDeadline = 1, nil, nil
end

local function skipTransfer(request, note, warning)
    request.skip, request.note = true, note
    if job.warning then job.warning = job.warning .. "\n" .. warning else job.warning = warning end
    pending = nil
end

local function advanceReturn(request, now)
    local move = pending
    local portion = move.portion
    if portion and portion.before and Bank.ReturnResult(move, portion) then
        move.returned = move.returned + portion.count
        job.moved = job.moved - portion.count
        if move.returned == move.surplus then
            pending = nil
            return
        end
        move.portion, move.deadline = nil, now + 6
        portion = nil
    end
    if now >= move.deadline or not Bank.Session() then
        local outstanding = move.surplus - move.returned
        skipTransfer(request, "surplus return unconfirmed",
            ("Check your bags and the source bank for up to %d surplus %s. The return was not confirmed.")
                :format(outstanding, request.name))
        return
    end
    if InCombatLockdown() or GetCursorInfo() or Bank.AutoReady(move.store) ~= move.store then return end
    if not portion then
        portion = Bank.ReturnPortion(move)
        if not portion then return end
        move.portion = portion
    end
    if not portion.before and Bank.SendReturn(move, portion) then move.deadline = now + 6 end
end

local function advance()
    if not job then return end
    local now = GetTime()
    local request = job.requests[job.index]

    if pending then
        if pending.returning then
            advanceReturn(request, now)
            return
        end
        local gained = Bank.Result(pending)
        if gained then
            job.moved = job.moved + gained
            if request.remaining then
                request.remaining = math.max(0, request.remaining - gained + (pending.surplus or 0))
            end
            local expected = pending.count
            if gained > expected then
                skipTransfer(request, "bank moved more than requested",
                    request.name .. ": the bank moved more than requested.")
            elseif pending.surplus and gained == expected then
                pending.returning, pending.deadline = true, now + 6
                return
            elseif pending.surplus then
                skipTransfer(request, "bank moved an unexpected quantity",
                    request.name .. ": check the moved stack before trying again.")
            else
                pending = nil
            end
        elseif now >= pending.deadline then
            skipTransfer(request, "transfer unconfirmed", "Check your bags before retrying any unconfirmed transfer.")
        else
            return
        end
    end

    if not hasKnownShortage() then stop(); return end
    if GetCursorInfo() or InCombatLockdown() then stop("The cursor is occupied or combat started."); return end
    if not Bank.Session() then
        if job.bankDeadline and now < job.bankDeadline then return end
        stop(job.bankDeadline and "Toolbelt Bank did not open." or "The bank closed.")
        return
    end
    job.bankDeadline = nil

    if job.storeIndex == 0 then nextStore(); return end
    if not job.store then stop(job.blocked); return end
    if not request then nextStore(); return end
    if not job.storeDeadline then
        Bank.Select(job.store)
        job.storeDeadline = now + 5
    end
    local ready, reason, wait = Bank.AutoReady(job.store)
    if not ready then
        if not wait or now >= job.storeDeadline then
            if wait then
                job.blocked = (job.store == 0 and "Extended Bank" or "Warband Bank") .. " could not be read."
            elseif reason == "Warband Bank is locked." and not job.blocked then
                job.blocked = reason
            end
            nextStore()
        end
        return
    end

    local amount = missing(request)
    if amount == 0 or request.skip then
        job.index = job.index + 1
        return
    end
    local move, blocked, locked = Bank.Plan(job.store, request.id, amount)
    if not move then
        if locked then
            job.lockDeadline = job.lockDeadline or now + 3
            if now < job.lockDeadline then return end
        end
        if blocked ~= "Unavailable in this bank." then
            request.note = blocked:gsub("%.$", "")
        end
        job.index, job.lockDeadline = job.index + 1, nil
        return
    end
    job.lockDeadline = nil
    pending = move
    pending.deadline = now + 5
    if not Bank.Move(move) then
        skipTransfer(request, "transfer rejected", "Check your bags before retrying any rejected transfer.")
    end
end

local function attach(frame)
    if not frame or buttons[frame] then return end
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetWidth(116)
    button:SetHeight(22)
    button:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -22, 53)
    button:SetText("Grab materials")
    button:SetScript("OnClick", function() grabRecipe() end)
    buttons[frame] = button
end

local function updateButtons()
    attach(TradeSkillFrame)
    attach(CraftFrame)
    local hasRecipe = recipeSelection()
    local crafts = craftCount()
    local caption = crafts and crafts > 1 and ("Grab for %d crafts"):format(crafts) or "Grab materials"
    for _, button in pairs(buttons) do
        button:SetText(job and "Grabbing..." or caption)
        if job or not hasRecipe then button:Disable() else button:Enable() end
    end
end

driver:RegisterEvent("PLAYER_LOGIN")
driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("TRADE_SKILL_SHOW")
driver:RegisterEvent("TRADE_SKILL_UPDATE")
driver:RegisterEvent("BANKFRAME_OPENED")
driver:RegisterEvent("BANKFRAME_CLOSED")
driver:SetScript("OnEvent", function(_, event)
    if event == "BANKFRAME_OPENED" then
        Bank.Hook()
        Bank.SetPersonalOpen(true)
    elseif event == "BANKFRAME_CLOSED" then
        Bank.SetPersonalOpen(false)
    elseif event == "ADDON_LOADED" or event == "PLAYER_LOGIN" then
        Bank.Hook()
    end
    updateButtons()
end)

local elapsed = 0
driver:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + delta
    if elapsed < 0.12 then return end
    elapsed = 0
    advance()
    if job or shown(TradeSkillFrame) or shown(CraftFrame) then updateButtons() end
end)

SLASH_MATERIALGRABBER1 = "/materialgrabber"
SLASH_MATERIALGRABBER2 = "/mg"
SlashCmdList.MATERIALGRABBER = function(text)
    if not text or text:match("^%s*$") then grabRecipe(); return end
    local crafts = integer(text:match("^%s*crafts%s+(%d+)%s*$"))
    if crafts then grabRecipe(crafts); return end
    local item, quantity = text:match("^%s*(.-)%s+(%d+)%s*$")
    local id = item and (Bank.ItemID(item) or integer(item))
    local amount = integer(quantity)
    if not id or not amount then popup("Usage: /mg crafts amount or /mg itemID amount"); return end
    local name = GetItemInfo(id) or ("Item " .. id)
    start(name, { { id = id, name = name, remaining = amount } })
end
