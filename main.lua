local api = require("api")

local IluuInspired = {
    name    = "Iluu Inspired",
    author  = "iluuline",
    version = "2.1",
    desc    = "Watercolor brushstroke arcs for Inspired refresh. Addon Options or chat: insp"
}

if not iluuInspSession then iluuInspSession = 1 else iluuInspSession = iluuInspSession + 1 end
local SESSION = iluuInspSession

local C = {
    DATA_PATH   = "iluu_Inspired_settings.lua",
    LEGACY_PATH = "iluu_Inspired/settings.lua",
    CTRL_W      = 324,
    TOP_PAD     = 24,
    BASE_SIZE   = 320,
    POLL_MS     = 33, -- ~30 FPS для плавного дыхания
    LOST_MS     = 1200,
    WARN_MODES  = { 3, 5, 10, 15, 0 },
    ALPHA_MODES = { 0.40, 0.60, 0.85, 1.00 },
    MIN_SCALE   = 50,
    MAX_SCALE   = 200,
    SCALE_STEP  = 10,
    COLORS      = {
        { id = "teal",  label = "Teal",  tex = "/iluu_Inspired/arcs_teal.png",  btn = { 0.14, 0.44, 0.46, 0.98 } },
        { id = "lime",  label = "Lime",  tex = "/iluu_Inspired/arcs_lime.png",  btn = { 0.34, 0.46, 0.14, 0.98 } },
        { id = "pink",  label = "Pink",  tex = "/iluu_Inspired/arcs_pink.png",  btn = { 0.50, 0.16, 0.32, 0.98 } },
        { id = "coral", label = "Coral", tex = "/iluu_Inspired/arcs_coral.png", btn = { 0.54, 0.20, 0.14, 0.98 } },
    },
}

local S = {
    warnSec      = 5,
    scalePct     = 100,
    maxAlpha     = 0.85,
    colorIdx     = 1,
    posX         = nil,
    posY         = nil,
    editMode     = false,
    isDragging   = false,
    isShown      = false,
    clockMs      = 0,
    pollAcc      = 0,
    hadInspired  = false,
    lostUntilMs  = 0,
    playerName   = nil,
    inspIdCache  = {},
    menuRegDone  = false,
    menuRegTries = 0,
    menuRegAcc   = 0,
}

local UI = {}
local F  = {}

-- =====================================================================
-- HELPERS & SETTINGS
-- =====================================================================
function F.UIScale()
    local ok, s = pcall(function() return api.Interface:GetUIScale() end)
    if ok and type(s) == "number" and s > 0 then return s end
    return 1
end

function F.GetAnchorScale()
    if UI.driver then
        local ok, ox, oy = pcall(function() return UI.driver:GetOffset() end)
        if ok and type(ox) == "number" and type(oy) == "number" and ox > 40 and oy > 40 then
            return ox / 200, oy / 200
        end
    end
    local s = F.UIScale()
    return s, s
end

function F.TrimLower(s)
    s = tostring(s or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return string.lower(s)
end

function F.ArcSize()
    return math.floor(C.BASE_SIZE * (S.scalePct / 100) + 0.5)
end

function F.WinDims(arcSz)
    arcSz = arcSz or F.ArcSize()
    return math.max(arcSz, C.CTRL_W), C.TOP_PAD + arcSz
end

function F.WarnLabel()
    return (S.warnSec == 0) and "ALL" or (tostring(S.warnSec) .. "s")
end

function F.CurrentColor()
    return C.COLORS[S.colorIdx] or C.COLORS[1]
end

function F.FindColorIdx(id)
    for i = 1, #C.COLORS do
        if C.COLORS[i].id == id then return i end
    end
    return 1
end

function F.LoadSettings()
    local ok, d = pcall(function() return api.File:Read(C.DATA_PATH) end)
    local migrated = false
    if not ok or type(d) ~= "table" then
        local okL, old = pcall(function() return api.File:Read(C.LEGACY_PATH) end)
        if okL and type(old) == "table" then
            d = old
            migrated = true
        end
    end

    if type(d) == "table" then
        if type(d.x) == "number" and type(d.y) == "number" then S.posX, S.posY = d.x, d.y end
        if type(d.warnSec) == "number" then S.warnSec = d.warnSec end
        if type(d.scalePct) == "number" then
            S.scalePct = math.max(C.MIN_SCALE, math.min(C.MAX_SCALE, d.scalePct))
        end
        if type(d.maxAlpha) == "number" then
            S.maxAlpha = math.max(0.20, math.min(1.0, d.maxAlpha))
        end
        if type(d.colorId) == "string" then
            S.colorIdx = F.FindColorIdx(d.colorId)
        end
    end

    if migrated then F.SaveSettings() end
end

function F.SaveSettings()
    local col = F.CurrentColor()
    pcall(function()
        api.File:Write(C.DATA_PATH, {
            v        = 3,
            x        = S.posX,
            y        = S.posY,
            warnSec  = S.warnSec,
            scalePct = S.scalePct,
            maxAlpha = S.maxAlpha,
            colorId  = col.id,
        })
    end)
end

function F.CaptureCurrentPos()
    if not UI.root then return end
    local ok, x, y = pcall(function() return UI.root:GetOffset() end)
    if ok and type(x) == "number" and type(y) == "number" then
        local sx, sy = F.GetAnchorScale()
        S.posX = math.floor(x / sx + 0.5)
        S.posY = math.floor(y / sy + 0.5)
        F.SaveSettings()
    end
end

function F.CenterHorizontally()
    if not UI.root then return end
    F.CaptureCurrentPos()
    local sx = F.GetAnchorScale()
    local okW, scrW = pcall(function() return api.Interface:GetScreenWidth() end)
    local uiW = (okW and type(scrW) == "number" and scrW > 0) and (scrW / sx) or 1920
    local winW = F.WinDims()
    S.posX = math.floor((uiW - winW) / 2 + 0.5)
    if type(S.posY) ~= "number" then
        local okH, scrH = pcall(function() return api.Interface:GetScreenHeight() end)
        local uiH = (okH and type(scrH) == "number" and scrH > 0) and (scrH / sx) or 1080
        local _, winH = F.WinDims()
        S.posY = math.floor((uiH - winH) / 2 + 0.5)
    end
    F.SaveSettings()
    UI.root:RemoveAllAnchors()
    UI.root:AddAnchor("TOPLEFT", "UIParent", S.posX, S.posY)
end

-- =====================================================================
-- LAYOUT & CONTROLS
-- =====================================================================
function F.SetBtnText(btn, txt)
    if btn and btn._lbl then btn._lbl:SetText(txt) end
end

function F.MakeCtrlBtn(id, parent, text, x, w, onClick, col)
    local b = parent:CreateChildWidget("button", id, 0, true)
    b:SetExtent(w, 18)
    b:AddAnchor("TOPLEFT", parent, x, 2)
    b:SetText("")
    local c = col or { 0.22, 0.24, 0.28, 0.98 }
    local fill = b:CreateColorDrawable(c[1], c[2], c[3], c[4] or 0.98, "background")
    fill:AddAnchor("TOPLEFT", b, 0, 0)
    fill:AddAnchor("BOTTOMRIGHT", b, 0, 0)
    local lbl = b:CreateChildWidget("label", id .. "_l", 0, true)
    lbl:AddAnchor("TOPLEFT", b, 1, 0)
    lbl:AddAnchor("BOTTOMRIGHT", b, -1, 0)
    lbl.style:SetFontSize(10)
    lbl.style:SetAlign(ALIGN.CENTER)
    lbl.style:SetColor(1, 1, 1, 1)
    lbl:SetText(text)
    pcall(function() lbl:Clickable(false) end)
    pcall(function() lbl:EnablePick(false) end)
    pcall(function() b:RegisterForClicks("LeftButton") end)
    if onClick then b:SetHandler("OnClick", onClick) end
    b._fill = fill
    b._lbl  = lbl
    return b
end

function F.ApplyColorPreset()
    local col = F.CurrentColor()
    if UI.arcImg then
        pcall(function() UI.arcImg:SetTexture((api.baseDir or "") .. col.tex) end)
    end
    if UI.colorBtn then
        F.SetBtnText(UI.colorBtn, col.label)
        if UI.colorBtn._fill then
            UI.colorBtn._fill:SetColor(col.btn[1], col.btn[2], col.btn[3], col.btn[4])
        end
    end
end

function F.RefreshCtrlLabels()
    F.SetBtnText(UI.warnBtn,  "W:" .. F.WarnLabel())
    F.SetBtnText(UI.alphaBtn, "A:" .. tostring(math.floor(S.maxAlpha * 100 + 0.5)) .. "%")
    F.ApplyColorPreset()
end

function F.ApplyArcGeometry(preserveCenter)
    if not UI.root or not UI.arcImg then return end

    local oldW, oldH = UI.root:GetWidth(), UI.root:GetHeight()
    local oldArc = math.max(1, oldH - C.TOP_PAD)

    local arcSz = F.ArcSize()
    local winW, winH = F.WinDims(arcSz)
    local imgX = math.floor((winW - arcSz) / 2)

    if preserveCenter and type(S.posX) == "number" and type(S.posY) == "number" then
        local cx = S.posX + oldW / 2
        local cy = S.posY + C.TOP_PAD + oldArc / 2
        S.posX = math.floor(cx - winW / 2 + 0.5)
        S.posY = math.floor(cy - C.TOP_PAD - arcSz / 2 + 0.5)
        UI.root:RemoveAllAnchors()
        UI.root:AddAnchor("TOPLEFT", "UIParent", S.posX, S.posY)
    end

    UI.root:SetExtent(winW, winH)

    UI.arcImg:SetExtent(arcSz, arcSz)
    UI.arcImg:RemoveAllAnchors()
    UI.arcImg:AddAnchor("TOPLEFT", UI.root, imgX, C.TOP_PAD)

    if UI.editFrame then
        UI.editFrame:SetExtent(arcSz, arcSz)
        UI.editFrame:RemoveAllAnchors()
        UI.editFrame:AddAnchor("TOPLEFT", UI.root, imgX, C.TOP_PAD)
    end

    if UI.ctrlBar then
        local barX = math.floor((winW - C.CTRL_W) / 2)
        UI.ctrlBar:RemoveAllAnchors()
        UI.ctrlBar:AddAnchor("TOPLEFT", UI.root, barX, 0)
    end
end

function F.AdjustScale(delta)
    local nextS = math.max(C.MIN_SCALE, math.min(C.MAX_SCALE, S.scalePct + delta))
    if nextS == S.scalePct then return end
    F.CaptureCurrentPos()
    S.scalePct = nextS
    F.ApplyArcGeometry(true)
    F.SaveSettings()
    pcall(function() api.Log:Info("[IluuInspired] Size: " .. tostring(S.scalePct) .. "%") end)
end

-- =====================================================================
-- BUFF DETECTION & RENDER
-- =====================================================================
function F.IsInspiredBuff(buffId)
    if not buffId then return false end
    local cached = S.inspIdCache[buffId]
    if cached ~= nil then return cached end

    local matched = false
    if api.Ability and api.Ability.GetBuffTooltip then
        local ok, tip = pcall(api.Ability.GetBuffTooltip, api.Ability, buffId, 1)
        if not ok or type(tip) ~= "table" or not tip.name then
            ok, tip = pcall(api.Ability.GetBuffTooltip, api.Ability, buffId)
        end
        if ok and type(tip) == "table" and type(tip.name) == "string" then
            if F.TrimLower(tip.name) == "inspired" then
                matched = true
            end
        end
    end
    S.inspIdCache[buffId] = matched
    return matched
end

function F.FindInspired()
    local okBc, bc = pcall(api.Unit.UnitBuffCount, api.Unit, "player")
    bc = (okBc and type(bc) == "number") and bc or 0
    for i = 1, bc do
        local okB, b = pcall(api.Unit.UnitBuff, api.Unit, "player", i)
        if okB and type(b) == "table" and b.buff_id and F.IsInspiredBuff(b.buff_id) then
            return {
                stack    = tonumber(b.stack) or 1,
                timeLeft = tonumber(b.timeLeft) or 0,
            }
        end
    end
    return nil
end

function F.BreathWave(periodMs)
    local rad = ((S.clockMs % periodMs) / periodMs) * (math.pi * 2)
    return 0.5 + 0.5 * math.sin(rad)
end

function F.ShowArcs(alpha)
    UI.arcImg:SetColor(1.0, 1.0, 1.0, math.max(0, math.min(1, alpha)))
    UI.arcImg:Show(true)
    if not S.isShown then
        UI.root:Show(true)
        S.isShown = true
    end
end

function F.HideArcs()
    if S.isShown then
        UI.arcImg:Show(false)
        UI.root:Show(false)
        S.isShown = false
    end
end

function F.RefreshUI()
    if not UI.root or S.isDragging then return end

    if S.editMode then
        local w = F.BreathWave(1200)
        F.ShowArcs(S.maxAlpha * (0.55 + 0.45 * w))
        return
    end

    local buff = F.FindInspired()

    if buff then
        S.hadInspired = true
        S.lostUntilMs = 0

        local warnMs = S.warnSec * 1000
        local shouldShow = (S.warnSec == 0) or (buff.timeLeft <= warnMs)

        if not shouldShow then
            F.HideArcs()
            return
        end

        if buff.timeLeft <= 2500 then
            -- Критический остаток: быстрая заметная пульсация
            local w = F.BreathWave(360)
            F.ShowArcs(S.maxAlpha * (0.24 + 0.76 * w))
        elseif S.warnSec > 0 or buff.timeLeft <= 5000 then
            -- Окно напоминания: плавное дыхание
            local w = F.BreathWave(740)
            F.ShowArcs(S.maxAlpha * (0.28 + 0.72 * w))
        else
            -- Спокойный режим ALL (>5s)
            F.ShowArcs(S.maxAlpha * 0.65)
        end
        return
    end

    -- Бафф только что спал: 3.5 секунды частая вспышка, затем чистое скрытие
    if S.hadInspired then
        S.hadInspired = false
        S.lostUntilMs = S.clockMs + C.LOST_MS
    end

    if S.lostUntilMs > S.clockMs then
        local rem = (S.lostUntilMs - S.clockMs) / C.LOST_MS
        local w = F.BreathWave(260)
        F.ShowArcs(S.maxAlpha * rem * (0.25 + 0.75 * w))
    else
        F.HideArcs()
    end
end

-- =====================================================================
-- EDIT MODE & ADDON OPTIONS
-- =====================================================================
function F.SetEditMode(on)
    if S.editMode and not on then
        F.CaptureCurrentPos()
    end
    S.editMode   = (on == true)
    S.isDragging = false
    if not UI.root then return end

    UI.ctrlBar:Show(S.editMode)
    if UI.editFrame then UI.editFrame:Show(S.editMode) end
    pcall(function() UI.root:Clickable(S.editMode) end)
    pcall(function() UI.root:EnablePick(S.editMode) end)
    pcall(function() UI.root:EnableDrag(S.editMode) end)

    F.RefreshCtrlLabels()
    F.RefreshUI()
    if S.editMode then
        pcall(function() UI.root:Raise() end)
        pcall(function() api.Log:Info("[IluuInspired] UNLOCKED: drag arcs, pick color / size / threshold, then LOCK.") end)
    else
        local col = F.CurrentColor()
        pcall(function()
            api.Log:Info(string.format("[IluuInspired] LOCKED (color=%s, warn=%s, size=%d%%, alpha=%d%%).",
                col.label, F.WarnLabel(), S.scalePct, math.floor(S.maxAlpha * 100 + 0.5)))
        end)
    end
end

function F.TryRegisterAddonOption()
    local ok, done = pcall(function()
        if not ADDON or not ADDON.GetContent or not UIC or not UIC.SYSTEM_CONFIG_FRAME then return false end
        local cm = ADDON:GetContent(UIC.SYSTEM_CONFIG_FRAME)
        if not cm or not cm.michaelClient then return false end
        local mc = cm.michaelClient
        local cb = function() F.SetEditMode(not S.editMode) end
        if mc.addons and mc.addons["Iluu Inspired"] then
            mc.addons["Iluu Inspired"]:SetHandler("OnClick", cb)
            return true
        end
        if type(mc.AddAddon) == "function" then
            mc:AddAddon("Iluu Inspired", cb)
            return true
        end
        return false
    end)
    return ok and done == true
end

-- =====================================================================
-- UI BUILDER
-- =====================================================================
function F.BuildUI()
    local arcSz = F.ArcSize()
    local winW, winH = F.WinDims(arcSz)

    local w = api.Interface:CreateEmptyWindow("IluuInspiredRoot", "UIParent")
    pcall(function() w:SetUILayer("game") end)
    pcall(function() if w.SetZOrder then w:SetZOrder(95) end end)
    w:SetExtent(winW, winH)
    UI.root = w

    if type(S.posX) == "number" and type(S.posY) == "number" then
        w:AddAnchor("TOPLEFT", "UIParent", S.posX, S.posY)
    else
        w:AddAnchor("CENTER", "UIParent", 0, -20)
    end

    pcall(function() w:Clickable(false) end)
    pcall(function() w:EnablePick(false) end)
    pcall(function() w:RegisterForDrag("LeftButton") end)
    pcall(function() w:EnableDrag(false) end)

    local ef = w:CreateColorDrawable(1.0, 1.0, 1.0, 0.06, "background")
    ef:Show(false)
    UI.editFrame = ef

    local img = w:CreateImageDrawable("IluuInspArcImg", "artwork")
    img:Show(false)
    UI.arcImg = img

    -- Компактная студийная полоска настроек (видна только в Edit Mode)
    local cb = w:CreateChildWidget("emptywidget", "IluuInspCtrlBar", 0, true)
    cb:SetExtent(C.CTRL_W, 22)
    cb:Show(false)
    UI.ctrlBar = cb

    local cbBd = cb:CreateColorDrawable(0.05, 0.05, 0.06, 0.96, "background")
    cbBd:AddAnchor("TOPLEFT", cb, 0, 0)
    cbBd:AddAnchor("BOTTOMRIGHT", cb, 0, 0)

    local cbBg = cb:CreateColorDrawable(0.12, 0.12, 0.15, 0.96, "background")
    cbBg:AddAnchor("TOPLEFT", cb, 1, 1)
    cbBg:AddAnchor("BOTTOMRIGHT", cb, -1, -1)

    local dragTxt = cb:CreateChildWidget("label", "IluuInspDragTxt", 0, true)
    dragTxt:SetExtent(34, 18)
    dragTxt:AddAnchor("TOPLEFT", cb, 5, 2)
    dragTxt.style:SetFontSize(10)
    dragTxt.style:SetAlign(ALIGN.LEFT)
    dragTxt.style:SetColor(0.84, 0.88, 0.94, 1)
    dragTxt:SetText("INSP")
    pcall(function() dragTxt:Clickable(false) end)
    pcall(function() dragTxt:EnablePick(false) end)

    UI.warnBtn = F.MakeCtrlBtn("iiWarn", cb, "W:5s", 42, 44, function()
        local nxt = 1
        for i = 1, #C.WARN_MODES do
            if C.WARN_MODES[i] == S.warnSec then nxt = (i % #C.WARN_MODES) + 1 break end
        end
        S.warnSec = C.WARN_MODES[nxt]
        F.SaveSettings()
        F.RefreshCtrlLabels()
    end, { 0.18, 0.30, 0.42, 0.98 })

    F.MakeCtrlBtn("iiSzM", cb, "-", 89, 20, function() F.AdjustScale(-C.SCALE_STEP) end)
    F.MakeCtrlBtn("iiSzP", cb, "+", 111, 20, function() F.AdjustScale(C.SCALE_STEP) end)

    UI.alphaBtn = F.MakeCtrlBtn("iiAlp", cb, "A:85%", 134, 46, function()
        local nxt = 1
        for i = 1, #C.ALPHA_MODES do
            if math.abs(C.ALPHA_MODES[i] - S.maxAlpha) < 0.05 then nxt = (i % #C.ALPHA_MODES) + 1 break end
        end
        S.maxAlpha = C.ALPHA_MODES[nxt]
        F.SaveSettings()
        F.RefreshCtrlLabels()
    end)

    UI.colorBtn = F.MakeCtrlBtn("iiCol", cb, "Teal", 183, 50, function()
        S.colorIdx = (S.colorIdx % #C.COLORS) + 1
        F.SaveSettings()
        F.ApplyColorPreset()
    end)

    F.MakeCtrlBtn("iiCtr", cb, "CTR", 236, 34, function()
        F.CenterHorizontally()
    end, { 0.30, 0.26, 0.16, 0.98 })

    F.MakeCtrlBtn("iiLock", cb, "LOCK", 273, 46, function()
        F.SetEditMode(false)
    end, { 0.16, 0.42, 0.22, 0.98 })

    w:SetHandler("OnDragStart", function(self)
        if not S.editMode then return end
        S.isDragging = true
        pcall(function() self:StartMoving() end)
        pcall(function()
            api.Cursor:ClearCursor()
            api.Cursor:SetCursorImage(CURSOR_PATH.MOVE, 0, 0)
        end)
    end)
    w:SetHandler("OnDragStop", function(self)
        S.isDragging = false
        pcall(function() self:StopMovingOrSizing() end)
        pcall(function() api.Cursor:ClearCursor() end)
        if S.editMode then F.CaptureCurrentPos() end
    end)

    F.ApplyArcGeometry(false)
    F.RefreshCtrlLabels()
    w:Show(false)
    S.isShown = false
end

-- =====================================================================
-- EVENTS & LIFECYCLE
-- =====================================================================
function F.OnChatMessage(channel, unit, isHostile, name, message)
    if iluuInspSession ~= SESSION then return end
    if not S.playerName then
        pcall(function()
            local pid = api.Unit:GetUnitId("player")
            if pid then S.playerName = api.Unit:GetUnitNameById(pid) end
        end)
    end
    if S.playerName and name == S.playerName then
        local m = F.TrimLower(message)
        if m == "insp" or m == "/insp" then
            F.SetEditMode(not S.editMode)
        end
    end
end

function F.OnUpdate(dt)
    if iluuInspSession ~= SESSION then return end
    dt = tonumber(dt) or 16
    S.clockMs = S.clockMs + dt

    if not S.menuRegDone and S.menuRegTries < 15 then
        S.menuRegAcc = S.menuRegAcc + dt
        if S.menuRegAcc >= 300 then
            S.menuRegAcc = 0
            S.menuRegTries = S.menuRegTries + 1
            if F.TryRegisterAddonOption() then S.menuRegDone = true end
        end
    end

    S.pollAcc = S.pollAcc + dt
    if S.pollAcc < C.POLL_MS then return end
    S.pollAcc = 0
    pcall(F.RefreshUI)
end

function F.OnLoad()
    F.LoadSettings()
    S.editMode     = false
    S.isDragging   = false
    S.isShown      = false
    S.hadInspired  = false
    S.lostUntilMs  = 0
    S.clockMs      = 0
    S.pollAcc      = 0
    S.menuRegDone  = false
    S.menuRegTries = 0
    S.menuRegAcc   = 0

    UI.driver = api.Interface:CreateEmptyWindow("IluuInspiredDrv", "UIParent")
    if UI.driver then
        UI.driver:SetExtent(1, 1)
        UI.driver:AddAnchor("TOPLEFT", "UIParent", 200, 200)
        pcall(function() UI.driver:Clickable(false) end)
        pcall(function() UI.driver:EnablePick(false) end)
        UI.driver:SetHandler("OnUpdate", function(_, dt) F.OnUpdate(dt) end)
        UI.driver:Show(true)
    else
        api.On("UPDATE", F.OnUpdate)
    end

    F.BuildUI()
    api.On("CHAT_MESSAGE", F.OnChatMessage)
    if F.TryRegisterAddonOption() then S.menuRegDone = true end

    pcall(function()
        api.Log:Info("[IluuInspired v2.1] Ready. Addon Options -> Iluu Inspired or chat 'insp'.")
    end)
end

function F.OnUnload()
    S.editMode   = false
    S.isDragging = false
    S.isShown    = false
    api.On("CHAT_MESSAGE", function() end)
    if UI.driver then
        pcall(function() UI.driver:SetHandler("OnUpdate", function() end) end)
        pcall(function() UI.driver:Show(false) end)
        pcall(function() api.Interface:Free(UI.driver) end)
    end
    if UI.root then
        pcall(function() UI.root:Show(false) end)
        pcall(function() api.Interface:Free(UI.root) end)
    end
    UI = {}
end

IluuInspired.OnSettingToggle = function()
    F.SetEditMode(not S.editMode)
end

IluuInspired.OnLoad   = F.OnLoad
IluuInspired.OnUnload = F.OnUnload

return IluuInspired
