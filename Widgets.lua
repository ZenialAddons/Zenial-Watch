local _,NS=...
local T,tr=NS.Theme,NS.Text
local W={}; NS.Widgets=W
-- GameTooltip hint for icon-only buttons. `de`/`en` pick the text at hover time.
function W.Tip(control,de,en)
    control.tip=tr(de,en)
    control:HookScript("OnEnter",function(self)
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:SetText(self.tip); GameTooltip:Show()
        end
    end)
    control:HookScript("OnLeave",function() if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end end)
    return control
end
-- Native close button when the template exists on this client; otherwise the themed "×" button.
-- Both run `action`; ESC handling stays with the caller's UISpecialFrames entry.
function W.CloseButton(parent,action)
    local ok,native=pcall(CreateFrame,"Button",nil,parent,"UIPanelCloseButton")
    local close
    if ok and type(native)=="table" and native.SetPoint and native.SetScript then
        close=native; close.zenialNative=true; close:SetPoint("TOPRIGHT",-6,-6); close:SetScript("OnClick",action)
    else
        close=T.Button(parent,"×",28,26,action); close:SetPoint("TOPRIGHT",-16,-14)
    end
    return W.Tip(close,"Schließen","Close")
end
