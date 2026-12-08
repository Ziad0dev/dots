var activeXhr = null
var tagsXhr = null
var streamOffset = 0

function abortTags() {
    if (tagsXhr) {
        try { tagsXhr.abort() } catch (e) {}
        tagsXhr = null
    }
}

function stopStream(ai) {
    if (activeXhr) {
        try { activeXhr.abort() } catch (e) {}
        activeXhr = null
    }
    ai.busy = false
}

function pickModel(list, current) {
    if (list.indexOf(current) >= 0) return current
    var pref = list.find(function (m) {
        return m.indexOf("qwen3.5:9b") === 0 || m.indexOf("inkling-2-mini") === 0
    })
    return pref || list[0]
}

function fetchModels(ai) {
    abortTags()
    var xhr = new XMLHttpRequest()
    tagsXhr = xhr
    xhr.open("GET", ai.apiBase + "/api/tags")
    xhr.onreadystatechange = function () {
        if (xhr.readyState !== XMLHttpRequest.DONE || tagsXhr !== xhr) return
        tagsXhr = null
        if (xhr.status !== 200) {
            ai.statusNote = "Ollama offline (127.0.0.1:11434)"
            return
        }
        ai.statusNote = ""
        try {
            var data = JSON.parse(xhr.responseText)
            var list = (data.models || []).map(function (m) { return String(m.name || "") }).filter(Boolean)
            if (list.length > 0) {
                ai.models = list
                ai.selectedModel = pickModel(list, ai.selectedModel)
            }
        } catch (e) {
            ai.statusNote = "Could not parse Ollama models"
        }
    }
    xhr.send()
}

function parseStreamLines(ai, toParse) {
    var lines = toParse.split("\n")
    var appended = ""
    for (var j = 0; j < lines.length; j++) {
        var line = lines[j].trim()
        if (!line) continue
        try {
            var obj = JSON.parse(line)
            if (obj.message && obj.message.content) appended += obj.message.content
            if (obj.error) ai.statusNote = String(obj.error)
        } catch (e) {}
    }
    return appended
}

function handleStreamChunk(ai, messages, chatView, replyIdx, xhr) {
    var resp = String(xhr.responseText || "")
    var chunk = resp.slice(streamOffset)
    var lastNl = chunk.lastIndexOf("\n")
    if (lastNl < 0 && xhr.readyState !== XMLHttpRequest.DONE) return
    var toParse = lastNl >= 0 ? chunk.slice(0, lastNl + 1) : chunk
    streamOffset += toParse.length
    var appended = parseStreamLines(ai, toParse)
    if (appended !== "" && replyIdx < messages.count) {
        var cur = messages.get(replyIdx).content
        messages.setProperty(replyIdx, "content", cur + appended)
        chatView.scrollToEnd()
    }
}

function handleStreamDone(ai, xhr) {
    if (xhr.status !== 200 && xhr.status !== 0)
        ai.statusNote = "Ollama error (HTTP " + xhr.status + ")"
    else if (xhr.status === 0 && ai.busy)
        ai.statusNote = "Could not reach Ollama on 127.0.0.1:11434"
    ai.busy = false
    activeXhr = null
}

function sendPrompt(ai, messages, chatView, text) {
    ai.statusNote = ""
    messages.append({ role: "user", content: text })
    messages.append({ role: "assistant", content: "" })
    var replyIdx = messages.count - 1
    chatView.scrollToEnd()

    var history = []
    for (var i = 0; i < replyIdx; i++) {
        var m = messages.get(i)
        history.push({ role: m.role, content: m.content })
    }

    ai.busy = true
    streamOffset = 0
    var xhr = new XMLHttpRequest()
    activeXhr = xhr
    xhr.open("POST", ai.apiBase + "/api/chat")
    xhr.setRequestHeader("Content-Type", "application/json")
    xhr.onreadystatechange = function () {
        if (xhr !== activeXhr) return
        if (xhr.readyState === XMLHttpRequest.LOADING || xhr.readyState === XMLHttpRequest.DONE)
            handleStreamChunk(ai, messages, chatView, replyIdx, xhr)
        if (xhr.readyState === XMLHttpRequest.DONE)
            handleStreamDone(ai, xhr)
    }
    xhr.send(JSON.stringify({ model: ai.selectedModel, messages: history, stream: true }))
}
