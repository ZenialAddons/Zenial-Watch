local _, NS = ...
function NS.Text(de, en)
    return type(GetLocale) == "function" and GetLocale() == "deDE" and de or en
end
local tr = NS.Text
NS.Labels = {
    target = tr("Visiert dich an", "Targeting you"),
    notTarget = tr("Visiert dich nicht an", "Not targeting you"),
    stealth = tr("Verstohlenheit aktiviert", "Entered stealth"),
    vanish = tr("Verschwinden aktiviert", "Used Vanish"),
    prowl = tr("Schleichen aktiviert", "Used Prowl"),
    shadowmeld = tr("Schattenmimik aktiviert", "Used Shadowmeld"),
    seen = tr("Getarnt gesehen", "Seen in stealth"),
    hidden = tr("Vermutlich getarnt", "Probably stealthed"),
    preview = tr("VORSCHAU", "PREVIEW"),
    lastSeen = tr("Zuletzt gesehen", "Last seen"),
    outOfSight = tr("Außer Sicht", "Out of sight"),
    shared = tr("Von der Gruppe gemeldet", "Reported by the group"),
    unknown = tr("Ziel unbekannt", "Target unknown"),
}
function NS.EventText(event)
    local label = NS.Labels[event.spell or event.kind] or NS.Labels.stealth
    return (event.preview and NS.Labels.preview .. " · " or "") .. event.name .. " · " .. label
end
