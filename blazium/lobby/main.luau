-- Deep Claim: Blazium Scripted Lobby (up to 4 human clans, vacant seats filled by AI).
-- Strict privacy: no player ID, peer ID, or free-text string ever enters broadcasts.
-- Follows Blazium Games Scripted Lobby callbacks verified in moth.

local SIZE, PAGE, LIMIT = 4, 128, 4096
local CLAN_NAMES = { "Lantern Hold", "Copper Deep", "Basalt Ring", "Cinder Hall" }
local ALLOWED_TYPES = {
    bid_pass = true, bid_claim = true, pick_seam = true, bury_vault = true,
    play_card = true, meld = true, layoff = true, fish_belt = true,
    sound_horn = true, blast_bomb = true, snatch_pong = true, snatch_kong = true,
    snatch_skip = true, bet_gold = true, bet_euchre = true, bet_collapse = true,
    bet_none = true, assay_next = true, next_expedition = true, emote = true,
}

local t0, seed, log, seats, checkAt
local clock = system.get_time_since_epoch

local function integer(n)
    return type(n) == "number" and n >= 0 and n < 2147483648 and n == math.floor(n)
end

local function human_seats()
    local out = {}
    for i = 1, SIZE do
        if seats[i] then out[#out + 1] = i - 1 end
    end
    return out
end

local function names()
    local out = {}
    for i = 1, SIZE do
        out[i] = seats[i] and CLAN_NAMES[i] or (CLAN_NAMES[i] .. " (AI)")
    end
    return out
end

local function find(id)
    for i = 1, SIZE do
        if seats[i] and seats[i].id == id then return i end
    end
end

local function full()
    return #log >= LIMIT - SIZE
end

local function presence(lobby, i, kind)
    log[#log + 1] = { t = "presence", i = i - 1, kind = kind }
    lobby:broadcast("deep_claim", {
        seq = #log, t = "presence", r = 1, i = i - 1, kind = kind,
        names = names(), humans = human_seats(),
    })
end

local function join(peer, lobby)
    local id = peer:get_id()
    if find(id) then return true end
    if full() then return false end
    for i = 1, SIZE do
        if not seats[i] then
            seats[i] = { id = id, seen = clock(), q = 0 }
            presence(lobby, i, "join")
            return true
        end
    end
    return false
end

function _on_lobby_created(peer, lobby)
    t0 = clock()
    seed = math.floor(t0) % 2147483647
    if seed <= 0 then seed = 20261215 end
    log, seats, checkAt = {}, {}, 0
    lobby:set_state("in_game")
    return join(peer, lobby)
end

function _can_peer_join(peer, lobby)
    if full() or #log >= 256 or find(peer:get_id()) then return false end
    for i = 1, SIZE do if not seats[i] then return true end end
    return false
end

function _on_peer_joined(peer, lobby)
    if not join(peer, lobby) then lobby:kick(peer:get_id(), "Table full") end
end

function _on_peer_leave(peer, lobby)
    local i = find(peer:get_id())
    if not i then return end
    seats[i] = nil
    presence(lobby, i, "leave")
end

function _on_lobby_tick(lobby, _dt_ms)
    local now = clock()
    if now < checkAt then return end
    checkAt = now + 1000
    local endRoom = full()
    for i = 1, SIZE do
        local seat = seats[i]
        if seat and (endRoom or now - seat.seen > 20000) then
            lobby:kick(seat.id, endRoom and "Match ended" or "Disconnected")
        end
    end
end

function _can_peer_action(_peer, _lobby, action)
    return action == "sync" or action == "history" or action == "ping" or action == "act"
end

local function sanitize_payload(raw)
    if type(raw) ~= "table" then return {} end
    local out = {}
    if integer(raw.uid) then out.uid = raw.uid end
    if integer(raw.bid) and raw.bid <= 4 then out.bid = raw.bid end
    if type(raw.alone) == "boolean" then out.alone = raw.alone end
    if integer(raw.belt_index) and raw.belt_index <= 8 then out.belt_index = raw.belt_index end
    if integer(raw.card_uid) then out.card_uid = raw.card_uid end
    if integer(raw.target_seat) and raw.target_seat < SIZE then out.target_seat = raw.target_seat end
    if integer(raw.rail_index) and raw.rail_index <= 16 then out.rail_index = raw.rail_index end
    if raw.seam == "gold" or raw.seam == "mithril" or raw.seam == "obsidian" or raw.seam == "crystal" then
        out.seam = raw.seam
    end
    if raw.stamp == "mug" or raw.stamp == "crack" or raw.stamp == "sweat" or raw.stamp == "gem" then
        out.stamp = raw.stamp
    end
    if type(raw.uids) == "table" and #raw.uids <= 4 then
        local clean = {}
        for k = 1, #raw.uids do
            if integer(raw.uids[k]) then clean[#clean + 1] = raw.uids[k] end
        end
        out.uids = clean
    end
    return out
end

function on_action(peer, lobby, args)
    local i = find(peer:get_id())
    if not i or full() then return { error = "Table ended", code = "ended" } end
    local seat, action, p = seats[i], args.action_id, args.params or {}
    seat.seen = clock()

    if action == "ping" then
        return { now = seat.seen, count = #log }
    end

    if action == "sync" then
        return {
            seat = i - 1, seed = seed, t0 = t0, count = #log,
            names = names(), humans = human_seats(), now = seat.seen,
        }
    end

    if action == "history" and integer(p.start) and integer(p.count)
        and p.start < p.count and p.count <= #log then
        local page = {}
        for j = p.start + 1, math.min(p.count, p.start + PAGE) do
            page[#page + 1] = log[j]
        end
        return { events = page }
    end

    if action == "act" and type(p.type) == "string" and ALLOWED_TYPES[p.type]
        and integer(p.q) and p.q > seat.q then
        seat.q = p.q
        local clean_payload = sanitize_payload(p.payload)
        log[#log + 1] = { t = "act", i = i - 1, action_type = p.type, payload = clean_payload }
        lobby:broadcast("deep_claim", {
            seq = #log, t = "act", r = 1, i = i - 1,
            action_type = p.type, payload = clean_payload,
        })
        return { accepted = true, seq = #log }
    end

    return { error = "Invalid action", code = "invalid" }
end
