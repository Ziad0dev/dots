pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland

QtObject {
    id: layoutRoot

    readonly property ListModel windowModel: ListModel {}
    readonly property ListModel cardModel: ListModel {}

    function toplevelFor(address) {
        const toplevels = Hyprland.toplevels.values
        if (!toplevels) return null
        for (const w of toplevels) {
            if (w && String(w.address) === address)
                return w
        }
        return null
    }

    function _matchesQuery(w, ci, q) {
        if (q.length === 0) return true
        const title = (w.title || ci.title || "").toLowerCase()
        const clazz = (ci["class"] || "").toLowerCase()
        const ic = (ci.initialClass || "").toLowerCase()
        return title.indexOf(q) !== -1 || clazz.indexOf(q) !== -1 || ic.indexOf(q) !== -1
    }

    function _extractWindow(w, q, idx) {
        const ci = (w && w.lastIpcObject) ? w.lastIpcObject : {}
        const ws = ci.workspace
        if (!ws || ws.id === undefined || ws.id === null) return null
        const size = ci.size || [0, 0]
        const at = ci.at || [-1000, -1000]
        if (at[1] + size[1] <= 0) return null
        if (!_matchesQuery(w, ci, q)) return null
        return {
            winAddress: String(w.address),
            winTitle: String(w.title || ci.title || ""),
            workspaceId: ws.id,
            width: size[0],
            height: size[1],
            originalIndex: idx
        }
    }

    function _collectWindows(isActive, searchText) {
        if (!isActive) return []
        const toplevels = Hyprland.toplevels.values
        if (!toplevels) return []
        const q = (searchText || "").toLowerCase()
        const list = []
        let idx = 0
        for (const w of toplevels) {
            const entry = _extractWindow(w, q, idx)
            if (entry) {
                list.push(entry)
                idx++
            }
        }
        list.sort((a, b) => a.workspaceId !== b.workspaceId
            ? a.workspaceId - b.workspaceId
            : a.originalIndex - b.originalIndex)
        return list
    }

    function _groupByWorkspace(rawList) {
        const groups = {}
        const order = []
        for (let i = 0; i < rawList.length; i++) {
            const item = rawList[i]
            const wid = item.workspaceId
            if (!groups[wid]) {
                groups[wid] = []
                order.push(wid)
            }
            groups[wid].push(item)
        }
        return { groups: groups, order: order }
    }

    function _layoutGroup(members, wid, g, cardX, cardY, cardW, cardH, layoutMap) {
        const innerPad = 10
        const winGap = 8
        const innerW = cardW - innerPad * 2
        const innerH = cardH - innerPad * 2
        const count = members.length
        const subCols = Math.ceil(Math.sqrt(count))
        const subRows = Math.ceil(count / subCols)
        const cellW = (innerW - winGap * (subCols - 1)) / subCols
        const cellH = (innerH - winGap * (subRows - 1)) / subRows

        for (let m = 0; m < count; m++) {
            const mem = members[m]
            const subCol = m % subCols
            const subRow = Math.floor(m / subCols)
            const winW = mem.width > 0 ? mem.width : cellW
            const winH = mem.height > 0 ? mem.height : cellH
            const scale = Math.min(cellW / winW, cellH / winH)
            const scaledW = winW * scale
            const scaledH = winH * scale
            const cellOriginX = cardX + innerPad + subCol * (cellW + winGap)
            const cellOriginY = cardY + innerPad + subRow * (cellH + winGap)

            layoutMap[mem.originalIndex] = {
                winAddress: mem.winAddress,
                winTitle: mem.winTitle,
                workspaceId: wid,
                workspaceGroup: g,
                posX: cellOriginX + (cellW - scaledW) / 2,
                posY: cellOriginY + (cellH - scaledH) / 2,
                winWidth: scaledW,
                winHeight: scaledH,
                winZ: 0,
                winRotation: 0
            }
        }
    }

    function rebuild(isActive, searchText, areaW, areaH) {
        windowModel.clear()
        cardModel.clear()
        if (!isActive || areaW <= 0 || areaH <= 0) return

        const rawList = _collectWindows(isActive, searchText)
        if (rawList.length === 0) return

        const grouped = _groupByWorkspace(rawList)
        const numGroups = grouped.order.length
        const cardCols = Math.ceil(Math.sqrt(numGroups))
        const cardRows = Math.ceil(numGroups / cardCols)
        const outerPad = 24
        const cardGap = 28
        const cardW = (areaW - outerPad * 2 - cardGap * (cardCols - 1)) / cardCols
        const cardH = (areaH - outerPad * 2 - cardGap * (cardRows - 1)) / cardRows

        const layoutMap = {}
        for (let g = 0; g < numGroups; g++) {
            const wid = grouped.order[g]
            const cardX = outerPad + (g % cardCols) * (cardW + cardGap)
            const cardY = outerPad + Math.floor(g / cardCols) * (cardH + cardGap)
            cardModel.append({ workspaceId: wid, cardX: cardX, cardY: cardY, cardW: cardW, cardH: cardH })
            _layoutGroup(grouped.groups[wid], wid, g, cardX, cardY, cardW, cardH, layoutMap)
        }

        for (let j = 0; j < rawList.length; j++) {
            windowModel.append(layoutMap[rawList[j].originalIndex])
        }
    }

    function cardIndexAt(cx, cy) {
        for (let ci = 0; ci < cardModel.count; ci++) {
            const c = cardModel.get(ci)
            if (cx >= c.cardX && cx <= c.cardX + c.cardW &&
                cy >= c.cardY && cy <= c.cardY + c.cardH) {
                return ci
            }
        }
        return -1
    }
}
