--[[
Lamplighter v0.1.0
Einherjar lamp helper for the party leader.

UNTESTED IN GAME: only tested outside of the game, in a simulation with
stubbed Windower functions and fake packets.

  //lamp make [n]   Use the Glowing Lamp to make copies. With no number it makes
                    enough for every party member who doesn't have one yet.
  //lamp auto       Toggle auto-answering party trades (accept, add 1 lamp, confirm).
  //lamp status     Lamps held, reservation, who has a lamp and who still needs one.
  //lamp reset      Forget who has been given a lamp.
  //lamp debug      Toggle logging of each trade step.

Reserving the chamber and entering are left to you (or another addon).
]]

_addon.name = 'Lamplighter'
_addon.author = 'Taink'
_addon.version = '0.1.0'
_addon.commands = {'lamp', 'lamplighter'}

local config = require('config')
local packets = require('packets')
local extdata = require('extdata')

local LAMP_ID = 5414          -- Glowing Lamp
local ZONE_ID = 78            -- Hazhalm Testing Grounds

local defaults = {
    auto = true,
    debug = true,             -- on while this is untested in game
    timeout = 30,             -- seconds before an unfinished trade is cancelled
}
local settings = config.load(defaults)

-- trade = { id, name, stage, started, count, foreign }
-- stages: 'waiting' (making a lamp first), 'accepting', 'open', 'offered', 'confirmed', 'manual'
local trade = nil
local making = false
local given = {}              -- [name] = true for the current reservation
local given_key = nil

local function msg(text) windower.add_to_chat(207, 'Lamplighter: ' .. text) end
local function dbg(text) if settings.debug then windower.add_to_chat(160, '[lamp] ' .. text) end end

local function in_zone()
    local info = windower.ffxi.get_info()
    return info and info.zone == ZONE_ID
end

-- All Glowing Lamps in the main inventory, plus free slot count.
local function lamps()
    local inv = windower.ffxi.get_items(0)
    local list = {}
    if not inv then return list, 0 end
    for i = 1, inv.max or 80 do
        local it = inv[i]
        if type(it) == 'table' and it.id == LAMP_ID then
            local ok, ex = pcall(extdata.decode, it)
            list[#list + 1] = { index = i, info = ok and ex or nil }
        end
    end
    return list, (inv.max or 0) - (inv.count or 0)
end

local function lamp_count() return #(lamps()) end

-- Reservation key from the first active lamp; resets the given list when it changes.
local function reservation()
    for _, l in ipairs(lamps()) do
        if l.info and l.info.status == 'Active' then
            local key = tostring(l.info.chamber) .. ':' .. tostring(l.info.exit_time)
            if key ~= given_key then given_key = key; given = {} end
            return l.info
        end
    end
    return nil
end

local function party_members()
    local party = windower.ffxi.get_party() or {}
    local out = {}
    for _, k in ipairs({'p1', 'p2', 'p3', 'p4', 'p5'}) do
        local m = party[k]
        if m and m.name then out[#out + 1] = { name = m.name, id = m.mob and m.mob.id } end
    end
    return out
end

local function party_name(id)
    for _, m in ipairs(party_members()) do
        if m.id == id then return m.name end
    end
    local mob = windower.ffxi.get_mob_by_id(id)
    if mob then
        for _, m in ipairs(party_members()) do
            if m.name == mob.name then return m.name end
        end
    end
    return nil
end

local function needing()
    reservation()
    local out = {}
    for _, m in ipairs(party_members()) do
        if not given[m.name] then out[#out + 1] = m.name end
    end
    return out
end

---------------------------------------------------------------- making copies

local function make(n, done)
    if making then msg('Already making lamps.'); return end
    if not in_zone() then msg('Not in Hazhalm Testing Grounds.'); return end
    local list, free = lamps()
    if #list == 0 then msg('You have no Glowing Lamp.'); return end
    if trade and trade.stage ~= 'waiting' then msg('Finish the current trade first.'); return end
    if free < n then
        msg(('Only %d free inventory slot(s); making %d instead of %d.'):format(free, free, n))
        n = free
    end
    if n <= 0 then if done then done(false) end; return end

    making = true
    coroutine.schedule(function()
        local made = 0
        for _ = 1, n do
            local before = lamp_count()
            local ok = false
            for try = 1, 2 do                                  -- one retry
                windower.send_command('input /item "Glowing Lamp" <me>')
                for _ = 1, 24 do                               -- up to 6 s
                    coroutine.sleep(0.25)
                    if lamp_count() > before then ok = true; break end
                end
                if ok then break end
                if try == 1 then dbg('No new lamp yet, trying again.') end
            end
            if not ok then msg('Using the lamp did not make a copy; stopping.'); break end
            made = made + 1
            coroutine.sleep(1.5)
        end
        making = false
        msg(('Made %d lamp(s); holding %d.'):format(made, lamp_count()))
        if done then done(made > 0) end
    end, 0)
end

---------------------------------------------------------------- trading

local function send_33(kind, count)
    packets.inject(packets.new('outgoing', 0x033, { ['Type'] = kind, ['Trade Count'] = count or 0 }))
end

local function finish(note)
    if note then msg(note) end
    trade = nil
end

local function accept()
    if not trade then return end
    if lamp_count() < 2 then finish('No spare lamp; trade left for you.'); return end
    trade.stage = 'accepting'
    trade.started = os.clock()
    dbg('Accepting trade from ' .. trade.name)
    send_33(0)
end

local function offer()
    if not trade or trade.stage ~= 'open' then return end
    local list = lamps()
    if #list < 2 then trade.stage = 'manual'; msg('No spare lamp; finish this trade yourself.'); return end
    local pick = list[#list]
    for i = #list, 1, -1 do
        if list[i].info and list[i].info.status == 'Active' then pick = list[i]; break end
    end
    trade.stage = 'offered'
    dbg(('Offering lamp from inventory slot %d'):format(pick.index))
    packets.inject(packets.new('outgoing', 0x034, {
        ['Count'] = 1, ['Item'] = LAMP_ID, ['Inventory Index'] = pick.index, ['Slot'] = 1,
    }))
end

local function confirm()
    if not trade or trade.stage ~= 'offered' or trade.foreign then return end
    trade.stage = 'confirmed'
    dbg('Confirming trade (count ' .. tostring(trade.count) .. ')')
    send_33(2, trade.count)
end

local function on_request(id)
    if not settings.auto then return end
    if not in_zone() then return end
    local name = party_name(id)
    if not name then dbg('Trade from a non-party player ignored.'); return end
    if trade or making then dbg('Busy; trade from ' .. name .. ' left for you.'); return end
    local list = lamps()
    if #list == 0 then return end

    local res = reservation()
    if not res then msg('Your lamp is not active; trade from ' .. name .. ' left for you.'); return end

    trade = { id = id, name = name, stage = 'waiting', started = os.clock(), count = 0 }
    if #list >= 2 then
        accept()
    else
        dbg('No spare lamp; making one before accepting.')
        make(1, function(ok)
            if ok then accept() else finish('Could not make a lamp; trade left for you.') end
        end)
    end
end

windower.register_event('incoming chunk', function(id, data)
    if id == 0x021 then
        local p = packets.parse('incoming', data)
        on_request(p['Player'])

    elseif not trade then
        return

    elseif id == 0x022 then
        local p = packets.parse('incoming', data)
        local kind = p['Type']
        dbg('Trade state ' .. tostring(kind))
        if kind == 0 then
            if trade.stage == 'accepting' then
                trade.stage = 'open'
                coroutine.schedule(offer, 0.4)
            end
        elseif kind == 1 then
            finish(trade.name .. ' cancelled the trade.')
        elseif kind == 2 then
            if trade.stage == 'offered' then coroutine.schedule(confirm, 0.3) end
        elseif kind == 9 then
            if trade.stage ~= 'manual' then
                given[trade.name] = true
                finish(('Gave a lamp to %s (%d left).'):format(trade.name, lamp_count() - 1))
            else
                finish()
            end
        end

    elseif id == 0x023 then
        local p = packets.parse('incoming', data)
        trade.count = p['Trade Count'] or trade.count
        if (p['Count'] or 0) > 0 and trade.stage ~= 'manual' then
            trade.foreign = true
            trade.stage = 'manual'
            msg(trade.name .. ' added something to the trade; finish it yourself.')
        end

    elseif id == 0x025 then
        local p = packets.parse('incoming', data)
        dbg(('Our side: item %s x%s in slot %s'):format(tostring(p['Item']), tostring(p['Count']), tostring(p['Slot'])))
        if p['Item'] == LAMP_ID and p['Count'] == 1 and trade.stage == 'offered' then
            coroutine.schedule(confirm, 0.3)
        end
    end
end)

windower.register_event('prerender', function()
    if trade and trade.stage ~= 'manual' and trade.stage ~= 'waiting'
        and os.clock() - trade.started > settings.timeout then
        dbg('Timed out; cancelling.')
        send_33(1)
        finish('Trade with ' .. trade.name .. ' timed out and was cancelled.')
    end
end)

windower.register_event('zone change', function()
    trade = nil
end)

---------------------------------------------------------------- commands

local function status()
    local list, free = lamps()
    local res = reservation()
    msg(('Holding %d lamp(s), %d spare, %d free slot(s). Auto: %s.'):format(
        #list, math.max(#list - 1, 0), free, settings.auto and 'on' or 'off'))
    if res then
        msg(('Reservation: %s Chamber (%s).'):format(tostring(res.chamber), tostring(res.status)))
    elseif #list > 0 then
        msg('Your lamp is not active.')
    end
    local have = {}
    for name in pairs(given) do have[#have + 1] = name end
    table.sort(have)
    msg('Given: ' .. (#have > 0 and table.concat(have, ', ') or 'nobody yet'))
    local need = needing()
    msg('Still need: ' .. (#need > 0 and table.concat(need, ', ') or 'nobody'))
end

windower.register_event('addon command', function(cmd, arg)
    cmd = (cmd or 'status'):lower()
    if cmd == 'make' then
        local n = tonumber(arg)
        if not n then
            n = #needing() - math.max(lamp_count() - 1, 0)
            if n <= 0 then msg('You already have a lamp for everyone in the party.'); return end
        end
        make(math.floor(n))
    elseif cmd == 'auto' then
        settings.auto = not settings.auto
        settings:save()
        msg('Auto-answer trades: ' .. (settings.auto and 'on' or 'off'))
    elseif cmd == 'debug' then
        settings.debug = not settings.debug
        settings:save()
        msg('Debug: ' .. (settings.debug and 'on' or 'off'))
    elseif cmd == 'reset' then
        given = {}
        msg('Cleared the given list.')
    elseif cmd == 'status' then
        status()
    else
        msg('Commands: make [n], auto, status, reset, debug')
    end
end)
