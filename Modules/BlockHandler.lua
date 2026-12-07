local _, ns = ...
local CrossIgnore = ns.Addon

local BlockHandler = {}

local AddMessageEventFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter

local BLOCK_CHAT_EVENTS = {
    "CHAT_MSG_SAY",
    "CHAT_MSG_YELL",
    "CHAT_MSG_AFK",
    "CHAT_MSG_DND",
    "CHAT_MSG_WHISPER",
    "CHAT_MSG_WHISPER_INFORM",
    "CHAT_MSG_GUILD",
    "CHAT_MSG_OFFICER",
    "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_RAID_WARNING",
    "CHAT_MSG_INSTANCE_CHAT",
    "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_BATTLEGROUND",
    "CHAT_MSG_BATTLEGROUND_LEADER",
    "CHAT_MSG_EMOTE",
    "CHAT_MSG_TEXT_EMOTE",
    "CHAT_MSG_CHANNEL",
    "CHAT_MSG_COMMUNITIES_CHANNEL",
    "CHAT_MSG_BN_WHISPER",
    "CHAT_MSG_BN_WHISPER_INFORM",
}

local BLOCK_MISC_EVENTS = {
    "TRADE_SHOW",
    "DUEL_REQUESTED",
    "PARTY_INVITE_REQUEST",
}

BlockHandler.blizzardMessageCategories = {
    { key = "system", label = "HIDE_BLIZZ_SYSTEM", events = { "CHAT_MSG_SYSTEM" } },
    { key = "loot", label = "HIDE_BLIZZ_LOOT", showByDefault = true, events = { "CHAT_MSG_LOOT" } },
    { key = "money", label = "HIDE_BLIZZ_MONEY", showByDefault = true, events = { "CHAT_MSG_MONEY" } },
    { key = "currency", label = "HIDE_BLIZZ_CURRENCY", showByDefault = true, events = { "CHAT_MSG_CURRENCY" } },
    {
        key = "battleground", label = "HIDE_BLIZZ_BATTLEGROUND",
        events = { "CHAT_MSG_BG_SYSTEM_ALLIANCE", "CHAT_MSG_BG_SYSTEM_HORDE", "CHAT_MSG_BG_SYSTEM_NEUTRAL" },
    },
    {
        key = "progression", label = "HIDE_BLIZZ_PROGRESSION",
        events = { "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_COMBAT_HONOR_GAIN", "CHAT_MSG_COMBAT_FACTION_CHANGE" },
    },
    { key = "professions", label = "HIDE_BLIZZ_PROFESSIONS", events = { "CHAT_MSG_SKILL", "CHAT_MSG_TRADESKILLS" } },
    { key = "pets", label = "HIDE_BLIZZ_PETS", events = { "CHAT_MSG_PET_INFO" } },
    { key = "achievements", label = "HIDE_BLIZZ_ACHIEVEMENTS", events = { "CHAT_MSG_ACHIEVEMENT", "CHAT_MSG_GUILD_ACHIEVEMENT" } },
    { key = "opening", label = "HIDE_BLIZZ_OPENING", events = { "CHAT_MSG_OPENING" } },
    { key = "channels", label = "HIDE_BLIZZ_CHANNELS", events = { "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER" } },
    {
        key = "npc", label = "HIDE_BLIZZ_NPC",
        events = {
            "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_EMOTE", "CHAT_MSG_MONSTER_WHISPER",
            "CHAT_MSG_RAID_BOSS_EMOTE", "CHAT_MSG_RAID_BOSS_WHISPER",
        },
    },
}

local blizzardCategoriesByEvent = {}
for _, category in ipairs(BlockHandler.blizzardMessageCategories) do
    for _, event in ipairs(category.events) do
        blizzardCategoriesByEvent[event] = category
    end
end

local function IsBlizzardCategoryHidden(settings, category)
    local categories = settings.hiddenBlizzardCategories
    if categories and categories[category.key] ~= nil then
        return categories[category.key]
    end
    return not category.showByDefault
end

function BlockHandler:IsBlizzardCategoryHidden(category)
    return IsBlizzardCategoryHidden(CrossIgnore.db.profile.settings, category)
end

function BlockHandler:ToggleBlizzardCategory(category)
    local settings = CrossIgnore.db.profile.settings
    settings.hiddenBlizzardCategories = settings.hiddenBlizzardCategories or {}
    settings.hiddenBlizzardCategories[category.key] = not IsBlizzardCategoryHidden(settings, category)
end

local function IsBlockedPlayer(sender)
    if not sender then return false end
    local fullName = CrossIgnore:NormalizePlayerName(sender)
    return CrossIgnore:IsPlayerBlocked(fullName or sender)
end

local function IsIgnoredGuildMember(sender)
    local guildIgnore = CrossIgnore.GuildIgnore
    if not sender or not guildIgnore then return false end
    local guild = guildIgnore:KnownGuild(sender)
    return guild and guildIgnore:IsGuildBlocked(guild) or false
end

local function GetUnitFullName(unit)
    local name, realm = CrossIgnore:GetUnitPlayerName(unit)
    if not name then return nil end
    return realm and realm ~= "" and name .. "-" .. realm or name
end

local function ChatEventFilter(_, event, msg, sender, ...)
    if IsBlockedPlayer(sender) then
        return true
    end
    return false
end

local function BlizzardEventFilter(_, event, msg, sender, ...)
    local settings = CrossIgnore and CrossIgnore.db and CrossIgnore.db.profile and CrossIgnore.db.profile.settings
    if not settings or not settings.hideBlizzardMessages then
        return false
    end

    if not IsBlizzardCategoryHidden(settings, blizzardCategoriesByEvent[event]) then
        return false
    end

    if event == "CHAT_MSG_CHANNEL_NOTICE" then
        local noticeType = msg
        if noticeType == "YOU_CHANGED" or noticeType == "YOU_JOINED" or noticeType == "YOU_LEFT" then
            return true
        end
        return false
    end

    return true
end

local function BlockEventFrameHandler(self, event, ...)
    if event == "TRADE_SHOW" and CrossIgnore.GuildIgnore then CrossIgnore.GuildIgnore:ObserveUnit("npc") end
    local sender = ...
    local name = event == "TRADE_SHOW" and GetUnitFullName("npc") or sender
    local blockedPlayer = name and IsBlockedPlayer(name)
    local blockedGuildMember = name and CrossIgnore.globalDB.global.guildAutoDeclineInvites ~= false and IsIgnoredGuildMember(name)
    if blockedPlayer or blockedGuildMember then
        CrossIgnore:Print("Blocked " .. event .. " from: " .. name)

        if event == "TRADE_SHOW" then CancelTrade() end
        if event == "DUEL_REQUESTED" then CancelDuel() end
        if event == "PARTY_INVITE_REQUEST" then
            DeclineGroup()
            StaticPopup_Hide("PARTY_INVITE")
            C_Timer.After(0, function() StaticPopup_Hide("PARTY_INVITE") end)
        end
    end
end

function BlockHandler:Register()
    if AddMessageEventFilter then
        for _, event in ipairs(BLOCK_CHAT_EVENTS) do
            pcall(AddMessageEventFilter, event, ChatEventFilter)
        end

        for event in pairs(blizzardCategoriesByEvent) do
            pcall(AddMessageEventFilter, event, BlizzardEventFilter)
        end
    end

    local frame = CreateFrame("Frame")
    for _, event in ipairs(BLOCK_MISC_EVENTS) do
        frame:RegisterEvent(event)
    end
    frame:SetScript("OnEvent", BlockEventFrameHandler)

local whisperFrame = CreateFrame("Frame")
whisperFrame:RegisterEvent("CHAT_MSG_WHISPER")
whisperFrame:RegisterEvent("CHAT_MSG_BN_WHISPER")
whisperFrame:SetScript("OnEvent", function(_, event, msg, sender, ...)
    if CrossIgnore.charDB.profile.settings.autoReplyEnabled and (IsBlockedPlayer(sender) or IsIgnoredGuildMember(sender)) then
        local replyMsg = CrossIgnore.charDB.profile.settings.autoReplyMessage

        if event == "CHAT_MSG_WHISPER" then
            C_ChatInfo.SendChatMessage(replyMsg, "WHISPER", nil, sender)
        elseif event == "CHAT_MSG_BN_WHISPER" then
            local bnetIDAccount = select(13, ...)
            if bnetIDAccount then
                local sendWhisper = (C_BattleNet and C_BattleNet.SendWhisper) or _G["BNSendWhisper"]
                sendWhisper(bnetIDAccount, replyMsg)
            end
        end
    end
end)

end

function BlockHandler:Initialize()
    local settings = CrossIgnore.db.profile.settings
    if settings.forceBlockAllWhispers == nil then
        settings.forceBlockAllWhispers = true
    end
    if settings.hideBlizzardMessages == nil then
        settings.hideBlizzardMessages = false
    end
end

CrossIgnore.BlockHandler = BlockHandler
