local _, NS=...
local H={}; NS.History=H
function H.Prune(db,now)
    db.schema=1; db.characters=type(db.characters)=="table" and db.characters or {}
    if now<=0 then return end
    for key,rows in pairs(db.characters) do
        local clean={}
        if type(rows)=="table" then
            for _,event in ipairs(rows) do
                if type(event)=="table" and NS.Logic.Finite(event.time) and event.time>=now-7*86400 and event.time<=now+60
                    and (event.kind=="target" or event.kind=="stealth") and NS.Logic.Clean(event.name) then
                    clean[#clean+1]={time=event.time,kind=event.kind,spell=event.spell,name=NS.Logic.Clean(event.name),
                        class=NS.Logic.Clean(event.class,20),level=NS.Logic.Finite(event.level) and event.level or nil,
                        zone=NS.Logic.Clean(event.zone,100) or "",combat=event.combat==true}
                end
            end
        end
        table.sort(clean,function(a,b)return a.time>b.time end)
        while #clean>1000 do table.remove(clean) end
        db.characters[key]=clean
    end
end
function H.Record(db,scope,event,now)
    if not scope or event.preview then return end
    db.characters=db.characters or {}; local rows=db.characters[scope] or {}; db.characters[scope]=rows
    table.insert(rows,1,{time=now,kind=event.kind,spell=event.spell,name=event.name,class=event.class,
        level=event.level,zone=event.zone,combat=event.combat==true})
    while #rows>1000 do table.remove(rows) end
end
function H.Filter(db,scope,query,kind)
    query=(query or ""):lower(); local out={}
    for _,event in ipairs(db.characters and db.characters[scope] or {}) do
        if (not kind or kind=="all" or event.kind==kind) and event.name:lower():find(query,1,true) then out[#out+1]=event end
    end
    return out
end
