.pragma library

var CATEGORY_DEFS = [
    { id: "All",         label: "All",         glyph: "apps",           match: [] },
    { id: "Internet",    label: "Internet",    glyph: "public",         match: ["Network", "WebBrowser", "Email", "Chat", "InstantMessaging", "FileTransfer"] },
    { id: "Development", label: "Dev",         glyph: "code",           match: ["Development", "IDE", "TextEditor", "RevisionControl", "Building", "Debugger"] },
    { id: "Media",       label: "Media",       glyph: "play_circle",    match: ["AudioVideo", "Audio", "Video", "Music", "Player", "Recorder", "Mixer"] },
    { id: "Graphics",    label: "Graphics",    glyph: "palette",        match: ["Graphics", "2DGraphics", "3DGraphics", "Photography", "RasterGraphics", "VectorGraphics"] },
    { id: "Office",      label: "Office",      glyph: "description",    match: ["Office", "WordProcessor", "Spreadsheet", "Presentation", "Viewer", "Publishing", "Calendar"] },
    { id: "Games",       label: "Games",       glyph: "sports_esports", match: ["Game", "Emulator", "ArcadeGame", "ActionGame", "RolePlaying", "StrategyGame"] },
    { id: "System",      label: "System",      glyph: "settings",       match: ["System", "Settings", "HardwareSettings", "DesktopSettings", "PackageManager", "Monitor", "TerminalEmulator", "FileManager"] },
    { id: "Utilities",   label: "Utilities",   glyph: "build",          match: ["Utility", "Accessories", "Archiving", "Calculator", "Clock", "Compression", "FileTools"] }
];

function categoryDef(catId) {
    for (var i = 0; i < CATEGORY_DEFS.length; i++) {
        if (CATEGORY_DEFS[i].id === catId)
            return CATEGORY_DEFS[i];
    }
    return CATEGORY_DEFS[0];
}

function entryMatchesCategory(entry, catId) {
    if (catId === "All")
        return true;
    var cats = entry && entry.categories ? entry.categories : [];
    var def = categoryDef(catId);
    for (var i = 0; i < cats.length; i++) {
        if (def.match.indexOf(cats[i]) >= 0)
            return true;
    }
    return false;
}

function availableCategories(entries) {
    var out = [{ catId: "All", label: "All", glyph: "apps", count: entries.length }];
    for (var c = 1; c < CATEGORY_DEFS.length; c++) {
        var def = CATEGORY_DEFS[c];
        var cnt = 0;
        for (var i = 0; i < entries.length; i++) {
            if (entryMatchesCategory(entries[i], def.id))
                cnt++;
        }
        if (cnt > 0)
            out.push({ catId: def.id, label: def.label, glyph: def.glyph, count: cnt });
    }
    return out;
}

function matchScore(entry, q) {
    var name = String(entry.name || "").toLowerCase();
    var generic = String(entry.genericName || "").toLowerCase();
    var comment = String(entry.comment || "").toLowerCase();
    if (name === q) return 0;
    if (name.indexOf(q) === 0) return 1;
    if (name.indexOf(q) >= 0) return 2;
    if (generic.indexOf(q) >= 0) return 3;
    if (comment.indexOf(q) >= 0) return 4;
    var kws = entry.keywords || [];
    for (var i = 0; i < kws.length; i++) {
        if (String(kws[i] || "").toLowerCase().indexOf(q) >= 0)
            return 5;
    }
    return -1;
}

function sortedEntries(rawValues) {
    var seen = {};
    var list = [];
    for (var i = 0; i < rawValues.length; i++) {
        var e = rawValues[i];
        if (!e || !e.name)
            continue;
        var key = String(e.id || e.name).toLowerCase();
        if (seen[key])
            continue;
        seen[key] = true;
        list.push(e);
    }
    list.sort(function (a, b) {
        return String(a.name || "").localeCompare(String(b.name || ""));
    });
    return list;
}

function filterEntries(entries, catId, rawQuery) {
    var q = String(rawQuery || "").trim().toLowerCase();
    var scored = [];
    for (var i = 0; i < entries.length; i++) {
        var e = entries[i];
        if (q === "" && !entryMatchesCategory(e, catId))
            continue;
        if (q !== "") {
            var sc = matchScore(e, q);
            if (sc < 0)
                continue;
            scored.push({ entry: e, score: sc });
        } else {
            scored.push({ entry: e, score: 0 });
        }
    }
    if (q !== "") {
        scored.sort(function (a, b) {
            if (a.score !== b.score)
                return a.score - b.score;
            return String(a.entry.name || "").localeCompare(String(b.entry.name || ""));
        });
    }
    var out = [];
    for (var j = 0; j < scored.length; j++)
        out.push(scored[j].entry);
    return out;
}
