local _, Grabber = ...
local Bank = {}
Grabber.Bank = Bank

local names = { [0] = "Extended Bank", [1] = "Warband Bank", [2] = "Personal Bank" }
local backpackBags = NUM_BAG_SLOTS or 4
local firstBankBag = backpackBags + 1
local lastBankBag = backpackBags + (NUM_BANKBAGSLOTS or 7)
local personalOpen, snapshot, switchingTo
local hookedPacket, hookedMove

local function shown(frame)
    return frame and frame:IsVisible()
end

function Bank.ItemID(link)
    return tonumber(link and link:match("item:(%d+)"))
end

local function bagItem(bag, slot)
    local link = GetContainerItemLink(bag, slot)
    local texture, count, locked = GetContainerItemInfo(bag, slot)
    return Bank.ItemID(link), count or (link and 1 or 0), locked, link, texture
end

function Bank.InventoryCount(itemID)
    return GetItemCount(itemID, false) or 0
end

-- Read the same bank snapshot as the built-in UI. Its scrolling buttons
-- represent only a portion of the storage and can be recycled on every redraw.
local function readUpdate(hex)
    if type(hex) ~= "string" or #hex < 10 or #hex % 2 ~= 0 then return end
    local position = 1
    local function read(bytes)
        local value = 0
        for offset = 0, bytes - 1 do
            local byte = assert(tonumber(hex:sub(position, position + 1), 16))
            value = value + byte * 256 ^ offset
            position = position + 2
        end
        return value
    end

    local kind, _, bags = read(1), read(1), read(1)
    if kind == 0 then
        position = position + bags * 20
    end

    local updates = {}
    local size = read(2)
    if position + size * 46 - 1 > #hex then return end
    for _ = 1, size do
        local bag, slot, id, count = read(1), read(1), read(4), read(4)
        local guid = read(4)
        position = position + 18
        if bag >= 20 and bag < 240 then
            local key = bag * 256 + slot
            updates[key] = { bag = bag, slot = slot, id = id, count = count, guid = guid }
        end
    end

    local store, unlocked = 0, false
    if position <= #hex then store = read(1) end
    if position + 17 <= #hex then
        position = position + 16
        unlocked = read(1) == 1
    end
    if not names[store] or store == 2 then return end
    if kind == 0 then
        snapshot = { store = store, unlocked = unlocked, slots = {} }
        if switchingTo == store then switchingTo = nil end
    elseif not snapshot or snapshot.store ~= store then
        return
    end
    for key, item in pairs(updates) do
        snapshot.slots[key] = item.id > 0 and item or nil
    end
end

function Bank.Hook()
    if not hookedPacket and type(ExtBank_OnPacket) == "function" then
        hooksecurefunc("ExtBank_OnPacket", function(hex)
            local ok = pcall(readUpdate, hex)
            if not ok then snapshot = nil end
        end)
        hookedPacket = true
    end
    if not hookedMove and type(ExtBankMove) == "function" then
        hooksecurefunc("ExtBankMove", function(bag, slot)
            if bag == 240 then switchingTo = slot end
        end)
        hookedMove = true
    end
end

function Bank.SetPersonalOpen(open)
    personalOpen = open
    if not open then snapshot, switchingTo = nil, nil end
end

function Bank.Session()
    return personalOpen or shown(ExtBankFrame)
end

function Bank.TryToolbelt()
    local service = ProjectEbonhold and ProjectEbonhold.ToolbeltService
    local state = service and service.GetState()
    if state and state.received and state.owned.bank then
        service.OpenBank()
        return true
    end
end

function Bank.VisibleExtendedStore()
    if shown(ExtBankFrame) and snapshot and not switchingTo then return snapshot.store end
end

local function extendedReady(store)
    if not hookedPacket or not hookedMove then return nil, "Ebonhold bank API unavailable." end
    if switchingTo or not snapshot or snapshot.store ~= store then
        return nil, "Waiting for bank contents.", true
    end
    if store == 1 and not snapshot.unlocked then return nil, "Warband Bank is locked." end
    if shown(ExtBankFrame) and ExtBankSortButton then
        local enabled = ExtBankSortButton:IsEnabled()
        if not enabled or enabled == 0 then return nil, "Wait for bank sorting to finish.", true end
    end
    if ExtBank and ExtBank.pickSrc then return nil, "Clear the item picked up in the bank." end
    return store, names[store]
end

function Bank.Active()
    if shown(ExtBankFrame) then
        return extendedReady(snapshot and snapshot.store)
    end
    if personalOpen then return 2, names[2] end
    return nil, "Open a bank tab to pull materials."
end

function Bank.AutoReady(store)
    if store == 2 then
        if personalOpen then return store, names[store] end
        return nil, "Personal bank is closed."
    end
    return extendedReady(store)
end

function Bank.Select(store)
    if store == 2 or not Bank.Session() or not hookedPacket or not hookedMove then return end
    if switchingTo == store or (not switchingTo and snapshot and snapshot.store == store) then return end
    if shown(ExtBankFrame) and ExtBankSortButton then
        local enabled = ExtBankSortButton:IsEnabled()
        if (not enabled or enabled == 0) and snapshot and (snapshot.store ~= 1 or snapshot.unlocked) then return end
    end
    if ExtBank and ExtBank.pickSrc then return end
    ExtBankMove(240, store, 0, 0, 0)
end

function Bank.ButtonParent()
    if shown(ExtBankFrame) then return ExtBankFrame end
    if personalOpen then
        if shown(ExtBankBankTab1) then return ExtBankBankTab1:GetParent() end
        if shown(BankFrame) then return BankFrame end
    end
end

local function nativeSource(id)
    local function scan(bag, slots)
        local lockedMatch
        for slot = 1, slots do
            local itemID, count, locked, link = bagItem(bag, slot)
            if itemID == id then
                if not locked then return { bag = bag, slot = slot, id = id, count = count, link = link } end
                lockedMatch = true
            end
        end
        return nil, lockedMatch
    end
    local bank = BANK_CONTAINER or -1
    local item, locked = scan(bank, NUM_BANKGENERIC_SLOTS or 28)
    if item then return item end
    for bag = firstBankBag, lastBankBag do
        local stack, busy = scan(bag, GetContainerNumSlots(bag))
        if stack then return stack end
        locked = locked or busy
    end
    return nil, locked
end

local function extendedSource(id, limit, oversized)
    local best, bestKey, larger, largerKey
    for key, item in pairs(snapshot.slots) do
        if item.id == id and item.count > 0 then
            if item.count <= limit and
                (not best or item.count > best.count or (item.count == best.count and key < bestKey)) then
                best, bestKey = item, key
            elseif item.count > limit and item.count <= oversized and
                (not larger or item.count < larger.count or (item.count == larger.count and key < largerKey)) then
                larger, largerKey = item, key
            end
        end
    end
    return best or larger
end

local function destination(source, totalCapacity)
    local maxStack = select(8, GetItemInfo(source.link or source.id)) or 1
    local family = GetItemFamily(source.link or source.id) or 0
    local itemString = source.link and source.link:match("|H(item:[^|]+)|h")
    local free, lockedMatch, capacity, empty = nil, nil, 0, 0
    for bag = 0, backpackBags do
        local _, bagFamily = GetContainerNumFreeSlots(bag)
        local fits = bag == 0 or bagFamily == 0 or
            (bagFamily and family > 0 and bit.band(family, bagFamily) ~= 0)
        if fits then
            for slot = 1, GetContainerNumSlots(bag) do
                local id, count, locked, link, texture = bagItem(bag, slot)
                if id == source.id and (not itemString or (link and link:match("|H(item:[^|]+)|h") == itemString))
                    and count < maxStack then
                    if locked then
                        lockedMatch = true
                    elseif totalCapacity then
                        capacity = capacity + maxStack - count
                    else
                        return { bag = bag, slot = slot, room = maxStack - count }
                    end
                elseif not id and not texture and not locked then
                    empty = empty + 1
                    free = free or { bag = bag, slot = slot, room = maxStack }
                    if totalCapacity then
                        capacity = capacity + maxStack
                    end
                end
            end
        end
    end
    return free, lockedMatch, capacity, math.max(0, empty - 1) * maxStack
end

local function inventoryStacks(itemID)
    local stacks = {}
    for bag = 0, backpackBags do
        for slot = 1, GetContainerNumSlots(bag) do
            local id, count, locked = bagItem(bag, slot)
            if id == itemID then
                local key = bag * 256 + slot
                stacks[key] = { bag = bag, slot = slot, count = count, locked = locked }
            end
        end
    end
    return stacks
end

function Bank.Plan(store, itemID, quantity)
    if store ~= 2 then
        local _, busy, capacity, temporaryCapacity = destination({ id = itemID }, true)
        local source = extendedSource(itemID, math.min(quantity, capacity), temporaryCapacity)
        if not source then
            if not extendedSource(itemID, math.huge, 0) then return nil, "Unavailable in this bank." end
            return nil, busy and "Waiting for a locked inventory stack." or "Not enough temporary bag space.", busy
        end
        local move = {
            store = store, source = source, count = source.count,
            before = Bank.InventoryCount(itemID),
        }
        if source.count > quantity then
            move.beforeStacks = inventoryStacks(itemID)
            move.surplus, move.returned = source.count - quantity, 0
        end
        return move
    end

    local source, locked = nativeSource(itemID)
    if not source then
        return nil, locked and "Waiting for a locked bank stack." or "Unavailable in this bank.", locked
    end
    local target, busy = destination(source)
    if not target then
        return nil, busy and "Waiting for a locked inventory stack." or "No room in inventory.", busy
    end
    return {
        store = store, source = source, target = target,
        count = math.min(source.count, target.room, quantity),
        before = Bank.InventoryCount(itemID),
    }
end

function Bank.Move(move)
    local source, target = move.source, move.target
    if move.store ~= 2 then
        -- Ebonhold auto-withdraws the full stack. An oversized move is planned
        -- only with room to isolate its surplus for the return.
        if move.count ~= source.count then return false end
        ExtBankMove(source.bag, source.slot, 254, 0, 0)
        return true
    end

    if move.count == source.count then PickupContainerItem(source.bag, source.slot)
    else SplitContainerItem(source.bag, source.slot, move.count) end
    if not CursorHasItem() then return false end
    PickupContainerItem(target.bag, target.slot)
    if GetCursorInfo() then
        ClearCursor()
        return false
    end
    return true
end

local function splitReturn(stack, free, count)
    SplitContainerItem(stack.bag, stack.slot, count)
    if not CursorHasItem() then return false end
    PickupContainerItem(free.bag, free.slot)
    if GetCursorInfo() then
        ClearCursor()
        return false
    end
    return true
end

function Bank.ReturnPortion(move)
    local id = move.source.id
    local remaining = move.surplus - move.returned
    local split, splitCount
    for key, stack in pairs(inventoryStacks(id)) do
        local original = move.beforeStacks[key]
        local received = stack.count - (original and original.count or 0)
        if not stack.locked and received > 0 then
            if received == stack.count and received <= remaining then
                return { bag = stack.bag, slot = stack.slot, count = received }
            end
            local amount = math.min(received, remaining)
            if not splitCount or amount > splitCount then split, splitCount = stack, amount end
        end
    end
    if not split then return end
    local free = destination({ id = id }, true)
    if not free then return end
    if not splitReturn(split, free, splitCount) then return end
    return { bag = free.bag, slot = free.slot, count = splitCount }
end

local function bankSlot(move)
    local source = move.source
    return snapshot.slots[source.bag * 256 + source.slot]
end

function Bank.SendReturn(move, portion)
    if not Bank.Session() or Bank.AutoReady(move.store) ~= move.store then return end
    local item = bankSlot(move)
    if (item and item.id ~= move.source.id) or (item and item.count or 0) ~= move.returned then return end
    local id, count, locked = bagItem(portion.bag, portion.slot)
    if id ~= move.source.id or count ~= portion.count or locked then return end
    portion.before = Bank.InventoryCount(id)
    ExtBankMove(portion.bag, portion.slot, move.source.bag, move.source.slot, 0)
    return true
end

function Bank.ReturnResult(move, portion)
    if not snapshot or snapshot.store ~= move.store then return end
    local item = bankSlot(move)
    if item and item.id == move.source.id and item.count == move.returned + portion.count and
        portion.before - Bank.InventoryCount(item.id) == portion.count then
        return true
    end
end

function Bank.Result(move)
    local source = move.source
    local gained = Bank.InventoryCount(source.id) - move.before
    if gained <= 0 then return end

    local left
    if move.store == 2 then
        local id, count = bagItem(source.bag, source.slot)
        left = id == source.id and count or 0
    elseif snapshot and snapshot.store == move.store then
        local current = snapshot.slots[source.bag * 256 + source.slot]
        left = current and current.guid == source.guid and current.id == source.id and current.count or 0
    end
    if left and source.count - left == gained then return gained end
end
