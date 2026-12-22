local _, ns = ...
local CrossIgnore = ns.Addon

local ChatFilter = CrossIgnore.ChatFilter or {}
CrossIgnore.ChatFilter = ChatFilter

local AddMessageEventFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
local RemoveMessageEventFilter = (ChatFrameUtil and ChatFrameUtil.RemoveMessageEventFilter) or ChatFrame_RemoveMessageEventFilter

local CHAT_EVENTS = {
    Say          = { "CHAT_MSG_SAY" },
    Yell         = { "CHAT_MSG_YELL" },
    Whisper      = { "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM" },
    Guild        = { "CHAT_MSG_GUILD" },
    Officer      = { "CHAT_MSG_OFFICER" },
    Party        = { "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER" },
    Raid         = { "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING" },
    Instance     = { "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" },
    Battleground = { "CHAT_MSG_BATTLEGROUND", "CHAT_MSG_BATTLEGROUND_LEADER" },
    Emote        = { "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE" },
    Channel      = { "CHAT_MSG_CHANNEL" },
}

local channelCache = {}

function ChatFilter:GetTrustedPlayers()
    self:GetFilters()
    local filters = CrossIgnore.globalDB.global.filters
    if type(filters.trustedPlayers) ~= "table" then filters.trustedPlayers = {} end
    return filters.trustedPlayers
end

local function TrustedPlayerName(name)
    if type(name) ~= "string" or (canaccessvalue and not canaccessvalue(name)) then return nil end
    name = strtrim(name)
    if name == "" then return nil end
    local fullName, base, realm = CrossIgnore:NormalizePlayerName(name)
    if not fullName then return nil end
    if not CrossIgnore.isForever and (base:find("%s") or realm == "" or realm:find("-", 1, true)) then return nil end
    return fullName:gsub("%s+", CrossIgnore.isForever and " " or "")
end

function ChatFilter:IsPlayerTrusted(name)
    local fullName = TrustedPlayerName(name)
    return fullName ~= nil and type(self:GetTrustedPlayers()[fullName:lower()]) == "string"
end

function ChatFilter:SetPlayerTrusted(name, trusted)
    local fullName = TrustedPlayerName(name)
    if not fullName then return false end
    self:GetTrustedPlayers()[fullName:lower()] = trusted and fullName or nil
    if self.OnTrustedPlayersChanged then self.OnTrustedPlayersChanged() end
    return true
end

function ChatFilter:GetTrustedPlayerList()
    local list = {}
    for _, name in pairs(self:GetTrustedPlayers()) do
        if type(name) == "string" then list[#list + 1] = name end
    end
    table.sort(list, function(a, b) return a:lower() < b:lower() end)
    return list
end

local function SafeString(value)
    return type(value) == "string" and value or ""
end

local function SafeLower(value)
    local text = SafeString(value)
    if text == "" then
        return ""
    end
    return text:lower()
end

local function RefreshChannelCache()
    wipe(channelCache)
    local chList = { GetChannelList() }
    for i = 1, #chList, 3 do
        local num = chList[i]
        local name = SafeString(chList[i + 1])
        if name ~= "" then
            local cleanName = SafeLower(name)
            if type(num) == "number" then
                channelCache[tostring(num)] = cleanName
            end
            channelCache[cleanName] = cleanName
            channelCache[name] = cleanName
        end
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("CHANNEL_UI_UPDATE")
f:RegisterEvent("CHANNEL_COUNT_UPDATE")
f:RegisterEvent("CHANNEL_ROSTER_UPDATE")
f:SetScript("OnEvent", RefreshChannelCache)
RefreshChannelCache()

local function NormalizeChannelKey(channel)
    local key
    if type(channel) == "number" then
        key = tostring(channel)
    else
        key = SafeString(channel)
    end
    if key == "" then
        return "all channels"
    end
    local normalized = channelCache[SafeLower(key)] or key
    return SafeLower(normalized)
end
function ChatFilter:NormalizeChannelKey(ch)
    return NormalizeChannelKey(ch)
end

local function GetChannelCategory(event, ...)
    if event == "CHAT_MSG_CHANNEL" then
        for i = 1, select("#", ...) do
            local a = select(i, ...)
            if type(a) == "string" and a ~= "" then
                local clean = SafeLower(a:gsub("^%d+%.%s*", ""))
                return channelCache[clean] or clean
            end
        end
        return nil
    end

    for channelName, events in pairs(CHAT_EVENTS) do
        for _, ev in ipairs(events) do
            if ev == event then
                return channelName:lower()
            end
        end
    end

    return nil
end

function ChatFilter:GetFilters()
    if not CrossIgnore.globalDB then return {} end
    CrossIgnore.globalDB.global = CrossIgnore.globalDB.global or {}
    CrossIgnore.globalDB.global.filters = CrossIgnore.globalDB.global.filters or {}
    CrossIgnore.globalDB.global.filters.words = CrossIgnore.globalDB.global.filters.words or {}
    CrossIgnore.globalDB.global.filters.words["all channels"] =
        CrossIgnore.globalDB.global.filters.words["all channels"] or {}

    for key, list in pairs(CrossIgnore.globalDB.global.filters.words) do
        if type(list) ~= "table" then
            CrossIgnore.globalDB.global.filters.words[key] = {}
        end
    end

    return CrossIgnore.globalDB.global.filters.words
end

local function EscapeForPattern(text)
    return (text:gsub("(%W)", "%%%1"))
end

local function BuildStrictCore(wordLower)
    local chars = {}
    for c in wordLower:gmatch(".") do
        chars[#chars+1] = EscapeForPattern(c)
    end
    if #chars == 0 then return nil end
    if #chars == 1 then
        return "%f[%z\1-\255]" .. chars[1] .. "%f[%z\1-\255]"
    end
    return table.concat(chars, "[%s%p]*")
end

local function BuildNonStrictList(wordLower)
    local out = {}
    local exact = EscapeForPattern(wordLower)
    local chars = {}
    for c in wordLower:gmatch(".") do
        chars[#chars+1] = EscapeForPattern(c)
    end
    local spaced
    if #chars >= 2 then
        spaced = chars[1]
        for i = 2, #chars do
            spaced = spaced .. "%s+" .. chars[i]
        end
    end

    local function pushBoundaryVariants(core)
        out[#out+1] = "^" .. core .. "%s+"
        out[#out+1] = "^" .. core .. "$"
        out[#out+1] = "%s+" .. core .. "%s+"
        out[#out+1] = "%s+" .. core .. "$"
    end

    pushBoundaryVariants(exact)
    if spaced then
        pushBoundaryVariants(spaced)
    end
    return out
end

local compiledMatchers = {}
local reusableBuckets = {}

local function GetEnabledWord(entry)
    if type(entry) == "table" then
        if entry.enabled ~= false then return entry.normalized end
    elseif type(entry) == "string" then
        return entry:lower()
    end
end

local function BuildMatcherForChannel(channelKey, patterns)
    if not patterns or #patterns == 0 then
        compiledMatchers[channelKey] = nil
        return
    end

    local bucket = reusableBuckets[channelKey] or {}
    reusableBuckets[channelKey] = bucket
    wipe(bucket)

    for i = 1, #patterns do
        bucket[#bucket+1] = patterns[i]
    end
    compiledMatchers[channelKey] = bucket
end

local function CompilePatternsForChannel(channelKey)
    local filters = ChatFilter:GetFilters()
    local list = filters[channelKey]

    if type(list) ~= "table" or #list == 0 then
        compiledMatchers[channelKey] = nil
        return
    end

    local bucket = reusableBuckets[channelKey] or {}
    reusableBuckets[channelKey] = bucket
    wipe(bucket)

    for _, entry in ipairs(list) do
        if type(entry) == "table" or type(entry) == "string" then
            local wordLower = GetEnabledWord(entry)
            if wordLower and wordLower ~= "" then
                if type(entry) == "table" and entry.strict then
                    local core = BuildStrictCore(wordLower)
                    if core then bucket[#bucket+1] = core end
                else
                    local plist = BuildNonStrictList(wordLower)
                    for i = 1, #plist do
                        bucket[#bucket+1] = plist[i]
                    end
                end
            end
        end
    end

    compiledMatchers[channelKey] = #bucket > 0 and bucket or nil
end

local function CompilePatterns()
    wipe(compiledMatchers)
    for channelKey, _ in pairs(ChatFilter:GetFilters()) do
        CompilePatternsForChannel(channelKey)
    end
end

local function IsFilteredMessage(msg, sender, event, ...)
    if ChatFilter:IsPlayerTrusted(sender) then return false end
    msg = SafeString(msg)
    sender = SafeString(sender)
    local msgLower = SafeLower(msg)
    local senderLower = SafeLower(sender)

    local preset = ChatFilter:MatchPreset(msg)
    if preset then return true, preset, false end

    local filters = ChatFilter:GetFilters()

    local function findMatchedWord(key)
        local patterns = compiledMatchers[key] or {}

        for _, pattern in ipairs(patterns) do
            if msgLower:find(pattern) or senderLower:find(pattern) then
                return pattern, false
            end
        end

        local list = filters[key] or {}
        for _, entry in ipairs(list) do
            local word = GetEnabledWord(entry)
            local strict = type(entry) == "table" and entry.strict or false
            if word then
                if strict then
                    local strippedMsg = msgLower:gsub("[%s%p]", "")
                    local strippedWord = word:gsub("[%s%p]", "")
                    if strippedMsg:find(strippedWord, 1, true) then
                        return word, true
                    end
                else
                    if msgLower:find(word, 1, true) or senderLower:find(word, 1, true) then
                        return word, false
                    end
                end
            end
        end

        return nil, false
    end

    local allMatchedWord, allIsStrict = findMatchedWord("all channels")
    if allMatchedWord then
        return true, allMatchedWord, allIsStrict
    end

    local channelKey = GetChannelCategory(event, ...)
    if channelKey then
        channelKey = NormalizeChannelKey(channelKey)
        local channelMatchedWord, channelIsStrict = findMatchedWord(channelKey)
        if channelMatchedWord then
            return true, channelMatchedWord, channelIsStrict
        end
    end

    return false, nil, false
end

local MAX_LOG_ENTRIES = 500
local logIndex = 1
local sessionFilteredMessages = 0
local countedMessages = {}
local countedMessageOrder = {}
local countedMessageIndex = 1
local lastUnidentifiedMessage

function ChatFilter:GetFilteredMessageCounts()
    local filters = CrossIgnore.globalDB and CrossIgnore.globalDB.global and CrossIgnore.globalDB.global.filters
    return sessionFilteredMessages, filters and filters.totalFilteredMessages or 0
end

local function CountFilteredMessage(chatFrame, event, msg, sender, lineID, channel)
    if not CrossIgnore.globalDB then return end

    if (type(lineID) == "number" and lineID > 0) or (type(lineID) == "string" and lineID ~= "") then
        local key = event .. ":" .. tostring(lineID)
        if countedMessages[key] then return end
        local previousKey = countedMessageOrder[countedMessageIndex]
        if previousKey then countedMessages[previousKey] = nil end
        countedMessages[key] = true
        countedMessageOrder[countedMessageIndex] = key
        countedMessageIndex = countedMessageIndex % MAX_LOG_ENTRIES + 1
    else
        local now = GetTime()
        local previous = lastUnidentifiedMessage
        local frameKey = chatFrame or ChatFilter
        if previous and previous.time == now and previous.event == event
            and previous.message == msg and previous.sender == sender and previous.channel == channel
            and not previous.frames[frameKey] then
            previous.frames[frameKey] = true
            return
        end
        lastUnidentifiedMessage = {
            time = now, event = event, message = msg, sender = sender, channel = channel,
            frames = { [frameKey] = true },
        }
    end

    ChatFilter:GetFilters()
    local filters = CrossIgnore.globalDB.global.filters
    filters.totalFilteredMessages = (filters.totalFilteredMessages or 0) + 1
    sessionFilteredMessages = sessionFilteredMessages + 1
    if ChatFilter.OnFilteredMessageCountChanged then
        ChatFilter.OnFilteredMessageCountChanged()
    end
    return true
end

local function AddLog(entry)
    CrossIgnore.ChatFilter.blockedMessages = CrossIgnore.ChatFilter.blockedMessages or {}
    local logs = CrossIgnore.ChatFilter.blockedMessages

    logs[logIndex] = entry
    logIndex = logIndex + 1
    if logIndex > MAX_LOG_ENTRIES then
        logIndex = 1
    end
end

local recentMessages = {}
local DUPLICATE_EXPIRY = 60

local function IsDuplicate(msg, sender)
    msg = SafeString(msg)
    sender = SafeString(sender)
    local now = time()
    recentMessages[sender] = recentMessages[sender] or {}
    local senderMessages = recentMessages[sender]

    if senderMessages[msg] and now - senderMessages[msg] < DUPLICATE_EXPIRY then
        return true
    end

    senderMessages[msg] = now
    return false
end

local cleanupFrame = CreateFrame("Frame")
cleanupFrame.elapsed = 0
cleanupFrame:SetScript("OnUpdate", function(self, elapsed)
    self.elapsed = self.elapsed + elapsed
    if self.elapsed < 30 then return end
    self.elapsed = 0

    local now = time()
    for sender, messages in pairs(recentMessages) do
        for msg, ts in pairs(messages) do
            if now - ts >= DUPLICATE_EXPIRY then
                messages[msg] = nil
            end
        end
        if not next(messages) then
            recentMessages[sender] = nil
        end
    end
end)

local function IsFilteredForChannel(msg, sender, channelKey)
    msg = SafeString(msg)
    sender = SafeString(sender)
    local msgLower = SafeLower(msg)
    local senderLower = SafeLower(sender)

    local filters = CrossIgnore.ChatFilter:GetFilters()
    local list = filters[channelKey] or {}

    for _, entry in ipairs(list) do
        local word = GetEnabledWord(entry)
        local strict = type(entry) == "table" and entry.strict or false
        if word then
            if strict then
                if (msgLower:gsub("[%s%p]", "")):find(word:gsub("[%s%p]", ""), 1, true) then
                    return word, true
                end
            else
                if msgLower:find(word, 1, true) or senderLower:find(word, 1, true) then
                    return word, false
                end
            end
        end
    end

    return nil, false
end

function ChatFilter:SetDebugActive(state)
    self.debugActive = state and true or false
end

function ChatFilter:IsDebugActive()
    return self.debugActive == true
end

function ChatFilter:ClearLog()
    if not self.blockedMessages then
        self.blockedMessages = {}
        return
    end

    for i = #self.blockedMessages, 1, -1 do
        table.remove(self.blockedMessages, i)
    end

    if self.RefreshRightPanel then
        self:RefreshRightPanel()
    end
end

local function ChatEventFilter(chatFrame, event, msg, sender, ...)
    if ChatFilter:IsPlayerTrusted(sender) then return false end
    local blocked, matchedWord, isStrict, matchedKey = false, nil, false, nil
    local matchedRuleID, matchedExpression

    matchedWord, matchedRuleID, matchedExpression = ChatFilter:MatchPreset(msg)
    if matchedWord then
        blocked = true
        matchedKey = "all channels"
    end

    local keysToCheck = { "all channels" }
    local channelKey = GetChannelCategory(event, ...)
    if channelKey then
        table.insert(keysToCheck, CrossIgnore.ChatFilter:NormalizeChannelKey(channelKey))
    end

    for _, key in ipairs(keysToCheck) do
        if blocked then break end
        local word, strict = IsFilteredForChannel(msg, sender, key)
        if word then
            matchedKey = key
            matchedWord = word
            isStrict = strict
            blocked = true
            break
        end
    end

    if blocked then
        local counted = CountFilteredMessage(chatFrame, event, msg, sender, select(9, ...), channelKey)
        local now = time()
        local entry = {
            message   = msg,
            sender    = sender,
            channel   = matchedKey,
            word      = matchedWord,
            strict    = isStrict,
            event     = event,
            time      = date("%Y-%m-%d %H:%M:%S", GetServerTime()),
            timestamp = now,
            chatChannel = channelKey,
            expression = matchedExpression or matchedWord,
        }
        if counted then ChatFilter:RecordBlockedMessage(entry, matchedRuleID) end

    if ChatFilter.debugActive then
        AddLog(entry)
        if not IsDuplicate(msg, sender) and CrossIgnore.ChatFilter.OnBlockedMessageAdded then
                for _, callback in ipairs(CrossIgnore.ChatFilter.OnBlockedMessageAdded) do
                    callback(entry)
                end
            end
        end
    end

    return blocked
end

function ChatFilter:UpdateEventRegistration()
    for _, events in pairs(CHAT_EVENTS) do
        for _, ev in ipairs(events) do
            if RemoveMessageEventFilter then
                pcall(RemoveMessageEventFilter, ev, ChatEventFilter)
            end
        end
    end

    CompilePatterns()

    local havePresets = self:HasEnabledPresets()
    local haveAny = next(compiledMatchers) ~= nil or havePresets
    if not haveAny then return end

    for channelName, events in pairs(CHAT_EVENTS) do
        local shouldHook = false
        local keyLower = channelName:lower()

        if compiledMatchers["all channels"] or havePresets then
            shouldHook = true
        end

        if not shouldHook and compiledMatchers[keyLower] then
            shouldHook = true
        end

        if not shouldHook and channelName == "Channel" then
            for key, _ in pairs(compiledMatchers) do
                if key ~= "all channels" and not CHAT_EVENTS[key] then
                    shouldHook = true
                    break
                end
            end
        end

        if shouldHook then
            for _, ev in ipairs(events) do
                if AddMessageEventFilter then
                    pcall(AddMessageEventFilter, ev, ChatEventFilter)
                end
            end
        end
    end
end

function ChatFilter:AddWord(word, channel, strict)
    if not word or word == "" then return end
    local filters = self:GetFilters()
    local key = NormalizeChannelKey(channel or "all channels")
    filters[key] = filters[key] or {}
    local normWord = word:lower()

    for _, v in ipairs(filters[key]) do
        local existing = (type(v) == "table" and v.normalized) or (type(v) == "string" and v:lower())
        if existing == normWord then
            if type(v) == "table" then
                v.strict = not not strict
            else
                for i, e in ipairs(filters[key]) do
                    if e == v then
                        filters[key][i] = { word = v, normalized = existing, strict = not not strict }
                        break
                    end
                end
            end
            self:UpdateEventRegistration()
            return
        end
    end

    table.insert(filters[key], { word = word, normalized = normWord, strict = not not strict })
    self:UpdateEventRegistration()
end

function ChatFilter:RemoveWord(word, channel)
    if not word or word == "" then return end
    local filters = self:GetFilters()
    local key = NormalizeChannelKey(channel or "all channels")
    local list = filters[key]
    if type(list) ~= "table" then return end

    local lowered = word:lower()
    for i = #list, 1, -1 do
        local entry = list[i]
        local normalized = (type(entry) == "table" and entry.normalized) or (type(entry) == "string" and entry:lower()) or ""
        if normalized == lowered then
            table.remove(list, i)
            break
        end
    end

    self:UpdateEventRegistration()
end

function ChatFilter:SetWordStrict(word, channel, strict)
    if not word or word == "" then return end
    local filters = self:GetFilters()
    local key = filters[channel] and channel or NormalizeChannelKey(channel or "all channels")
    filters[key] = filters[key] or {}

    for idx, entry in ipairs(filters[key]) do
        if (type(entry) == "table" and entry.word and entry.word:lower() == word:lower())
        or (type(entry) == "string" and entry:lower() == word:lower()) then
            if type(entry) == "table" then
                entry.strict = not not strict
            else
                local normalized = entry:lower()
                filters[key][idx] = { word = entry, normalized = normalized, strict = not not strict }
            end
            break
        end
    end

    self:UpdateEventRegistration()
end

function ChatFilter:SetWordEnabled(word, channel, enabled)
    if not word or word == "" then return end
    local filters = self:GetFilters()
    local list = filters[channel] or filters[NormalizeChannelKey(channel or "all channels")]
    if type(list) ~= "table" then return end

    local lowered = word:lower()
    for idx, entry in ipairs(list) do
        if type(entry) == "table" and entry.word and entry.word:lower() == lowered then
            entry.enabled = not not enabled
            break
        elseif type(entry) == "string" and entry:lower() == lowered then
            list[idx] = { word = entry, normalized = lowered, strict = false, enabled = not not enabled }
            break
        end
    end

    self:UpdateEventRegistration()
end

function ChatFilter:Initialize()
    self:UpdateEventRegistration()
end

function ChatFilter:CompilePatterns()
    CompilePatterns()
end

function ChatFilter:IsFilteredMessage(msg, sender, event, ...)
    return IsFilteredMessage(msg, sender, event, ...)
end

return ChatFilter
