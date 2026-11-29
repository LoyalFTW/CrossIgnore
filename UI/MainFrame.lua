local _, ns = ...
local CrossIgnore = ns.Addon
local L = ns.L

local UI = ns.UI
local W = UI.Widgets

local Theme = UI.Theme

function UI:BuildMainFrame(CrossIgnore, CrossIgnoreDB)
    if UI.Frames.main then return UI.Frames.main end

    self:BuildPopups(CrossIgnore, CrossIgnoreDB)

    local width, height = Theme.frame.width, Theme.frame.height
    local screenScale = math.min(UIParent:GetWidth() / width, UIParent:GetHeight() / height)
    local minScale = math.min(0.75, screenScale)
    local savedScale = tonumber(CrossIgnoreDB.mainWindowScale) or 1

    local f = CreateFrame("Frame", "CrossIgnoreUI", UIParent, "BackdropTemplate")
    f:SetSize(width, height)
    f:SetScale(math.max(minScale, math.min(screenScale, savedScale)))
    f:SetPoint("CENTER")
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 }
    })
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:HookScript("OnHide", function(self)
        self:StopMovingOrSizing()
        UI:HideAddPlayerPopup()
    end)

    W:CreateLabel(f, L["TITLE_HEADER"], "TOP", 0, -12, "GameFontHighlightLarge")
    W:CreateButton(f, L["CLOSE_BUTTON"], "TOPRIGHT", -10, -10, 70, 25, function() f:Hide() end)

    tinsert(UISpecialFrames, "CrossIgnoreUI")

    local leftPanel = CreateFrame("Frame", nil, f, "BackdropTemplate")
    leftPanel:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 }
    })
    leftPanel:SetPoint("TOPLEFT", 10, -40)
    leftPanel:SetWidth(140)
    leftPanel:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 20)

    local rightPanel = CreateFrame("Frame", nil, f, "BackdropTemplate")
    rightPanel:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    rightPanel:SetPoint("TOPLEFT", leftPanel, "TOPRIGHT", 10, 0)
    rightPanel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 20)

    local resizeHandle = CreateFrame("Button", nil, f)
    resizeHandle:SetSize(16, 16)
    resizeHandle:SetPoint("BOTTOMRIGHT", -4, 4)
    resizeHandle:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    resizeHandle:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    resizeHandle:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    resizeHandle:SetScript("OnMouseDown", function(handle, button)
        if button ~= "LeftButton" then return end

        local left, top = f:GetLeft(), f:GetTop()
        if not left or not top then return end

        local parentScale = UIParent:GetEffectiveScale()
        local startScale = f:GetScale()
        local startX, startY = GetCursorPosition()
        left, top = left * startScale, top * startScale

        local maxScale = math.max(startScale, math.min(
            (UIParent:GetWidth() - left) / width,
            top / height
        ))
        local minScale = math.min(0.75, startScale)

        handle:SetScript("OnUpdate", function(self)
            if not IsMouseButtonDown("LeftButton") then
                self:SetScript("OnUpdate", nil)
                return
            end

            local x, y = GetCursorPosition()
            local delta = ((x - startX) * width - (y - startY) * height)
                / (parentScale * (width * width + height * height))
            local scale = math.max(minScale, math.min(maxScale, startScale + delta))
            if scale == f:GetScale() then return end

            f:ClearAllPoints()
            f:SetScale(scale)
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
            CrossIgnoreDB.mainWindowScale = scale
        end)
    end)
    resizeHandle:SetScript("OnMouseUp", function(handle, button)
        if button == "LeftButton" then handle:SetScript("OnUpdate", nil) end
    end)
    resizeHandle:SetScript("OnHide", function(handle)
        handle:SetScript("OnUpdate", nil)
    end)

    local panels = {
        ignoreList   = CreateFrame("Frame", nil, rightPanel),
        guildIgnore = CreateFrame("Frame", nil, rightPanel),
        chatFilter   = CreateFrame("Frame", nil, rightPanel),
        optionsMain  = CreateFrame("Frame", nil, rightPanel),
        optionsIgnore= CreateFrame("Frame", nil, rightPanel),
        optionsEI    = CreateFrame("Frame", nil, rightPanel),
        chatFilterDebug = CreateFrame("Frame", nil, rightPanel),
    }
    for _, p in pairs(panels) do p:SetAllPoints(); p:Hide() end
    panels.ignoreList:Show()

    UI.Frames.main = f
    UI.Frames.leftPanel = leftPanel
    UI.Frames.rightPanel = rightPanel
    UI.Frames.panels = panels

    UI.Frames.navigation = self:BuildNavigation(leftPanel, panels, CrossIgnore)

    return f
end

return UI
