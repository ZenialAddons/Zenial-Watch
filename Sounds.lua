local addonName,NS=...
local S={}; NS.Sounds=S
local tr=NS.Text
function S.NormalizeFile(value)
    if type(value)~="string" then return nil end
    value=value:match("^%s*(.-)%s*$"):gsub("/","\\")
    if value=="" or #value>160 or value:find("..",1,true) or value:find(":",1,true)
        or value:sub(1,1)=="\\" or value:find('[%c%*%?%"%<%>%|]') then return nil end
    local ext=value:match("%.([^.\\]+)$"); ext=ext and ext:lower()
    return (ext=="wav" or ext=="ogg" or ext=="mp3") and value or nil
end
function S.SanitizeCustom(raw)
    local out,seen={},{}
    if type(raw)=="table" then for i=1,math.min(#raw,50) do
        local e=raw[i]
        if type(e)=="table" and type(e.id)=="string" and e.id:match("^custom:%d+$") and not seen[e.id] then
            local file,name=S.NormalizeFile(e.file),NS.Logic.Clean(e.name,60)
            if file and name then out[#out+1]={id=e.id,name=name,file=file}; seen[e.id]=true end
        end
    end end
    return out
end
function S.Library()
    if not LibStub then return nil end
    local ok,lib=pcall(function()return LibStub("LibSharedMedia-3.0",true)end)
    return ok and lib or nil
end
function S.Catalog(db)
    local result={{"target",tr("Target · Doppelton","Target · double tone")},{"stealth",tr("Stealth · Dreiton","Stealth · triple tone")},
        {"rival",tr("Rivale · Fight","Rival · Fight")},
        {"guild",tr("Gilde · Signal","Guild · signal")},{"arrival",tr("Neuer Gegner · Ping","New enemy · ping")}}
    for _,e in ipairs(db.customSounds or {}) do result[#result+1]={e.id,e.name} end
    local lib=S.Library()
    if lib then
        local ok,list=pcall(lib.List,lib,"sound")
        if ok and type(list)=="table" then for _,name in ipairs(list) do
            if type(name)=="string" then result[#result+1]={"lsm:"..name,name.." (LSM)"} end
        end end
    end
    return result
end
function S.Path(db,id)
    if id=="target" or id=="stealth" or id=="guild" or id=="arrival" then return "Interface\\AddOns\\"..addonName.."\\Media\\"..id..".wav" end
    if id=="rival" then return "Interface\\AddOns\\"..addonName.."\\Media\\rival.mp3" end
    for _,e in ipairs(db.customSounds or {}) do if e.id==id then return "Interface\\ZenialSounds\\"..e.file end end
    if type(id)=="string" and id:sub(1,4)=="lsm:" then
        local lib=S.Library(); if lib then local ok,path=pcall(lib.Fetch,lib,"sound",id:sub(5),true); if ok and type(path)=="string" then return path end end
    end
end
function S.Play(db,kind,now,preview)
    if not preview and not db[kind.."Sound"] then return false end
    local priority=kind=="stealth" and 2 or kind=="target" and 1 or kind=="arrival" and -1 or 0
    if not preview and S.last and now-S.last<db.soundPause and priority<=(S.priority or 0) then return false end
    local path=S.Path(db,db[kind.."SoundID"])
    if not path then S.error=tr("Der gewählte Sound ist nicht verfügbar.","The selected sound is unavailable."); return false end
    if not preview and priority>(S.priority or 0) and S.handle and type(StopSound)=="function" then pcall(StopSound,S.handle,100) end
    if type(PlaySoundFile)~="function" then return false end
    local ok,played,handle=pcall(PlaySoundFile,path,db[kind.."Channel"])
    if ok and played then
        if not preview then S.last,S.priority,S.handle=now,priority,handle end
        S.error=nil; return true
    end
    S.error=tr("Sound konnte nicht abgespielt werden. Nach neuen Dateien WoW neu starten.","Sound could not play. Restart WoW after adding files.")
    return false
end
function S.Add(db,name,file)
    name,file=NS.Logic.Clean(name,60),S.NormalizeFile(file)
    if not name or not file or #db.customSounds>=50 then return false end
    local id="custom:"..db.customSoundNextID
    local used={}; for _,e in ipairs(db.customSounds) do used[e.id]=true end
    while used[id] do db.customSoundNextID=db.customSoundNextID+1; id="custom:"..db.customSoundNextID end
    db.customSounds[#db.customSounds+1]={id=id,name=name,file=file}; db.customSoundNextID=db.customSoundNextID+1
    return true
end
function S.Remove(db,id)
    for i,e in ipairs(db.customSounds) do if e.id==id then table.remove(db.customSounds,i); break end end
    for _,kind in ipairs({"target","stealth","rival","guild","arrival"}) do if db[kind.."SoundID"]==id then db[kind.."SoundID"]=kind end end
end
