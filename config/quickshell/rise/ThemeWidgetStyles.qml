pragma ComponentBehavior: Bound

import QtQuick

// Part of Theme: per-widget palette color styles & launcher logo options.
ThemeIndicators {
    id: theme

    property string widgetColorStylesJson: "{}"

    function _widgetStylesObj(): var {
        try { const p = JSON.parse(widgetColorStylesJson); return p && typeof p === "object" ? p : {} }
        catch (e) { return {} }
    }

    function widgetGidValid(gid: string): bool {
        const m = String(gid || "").match(/^G(\d{1,2})$/)
        if (!m) return false
        const n = Number(m[1])
        return n >= 1 && n <= 18
    }
    function widgetColorModeValid(mode: string): bool { return mode === "fill" || mode === "border" || mode === "both" }
    function normalizedWidgetColorMode(mode: string, colorId: string): string {
        if (mode !== "both" && mode !== "border") return "fill"
        return colorId === "inherit" ? "border" : "both"
    }
    function widgetToneValid(tone: string): bool { return tone === "auto" || tone === "background" || tone === "foreground" }

    function widgetColorStyle(gid: string): var {
        const raw = _widgetStylesObj()[gid]
        const colorId = raw && (raw.color === "inherit" || paletteColorValid(raw.color)) ? raw.color : "inherit"
        return {
            color: colorId,
            mode: raw && widgetColorModeValid(raw.mode) ? normalizedWidgetColorMode(raw.mode, colorId) : "fill",
            tone: raw && widgetToneValid(raw.tone) ? raw.tone : "auto"
        }
    }

    function setWidgetColorStyle(gid: string, colorId: string, mode: string, tone: string): void {
        if (!widgetGidValid(gid)) return
        const next = _widgetStylesObj()
        const storedColor = colorId === "inherit" ? "inherit" : (paletteColorValid(colorId) ? colorId : "color01")
        const storedMode = normalizedWidgetColorMode(mode, storedColor)
        if (storedColor === "inherit" && storedMode !== "border") delete next[gid]
        else next[gid] = { color: storedColor, mode: storedMode, tone: widgetToneValid(tone) ? tone : "auto" }
        widgetColorStylesJson = JSON.stringify(next)
        if (_settingsReady) saveWidgetColors()
    }

    function setWidgetPaletteColor(gid: string, colorId: string): void { const s = widgetColorStyle(gid); setWidgetColorStyle(gid, colorId, s.mode, s.tone) }
    function setWidgetColorMode(gid: string, mode: string): void { const s = widgetColorStyle(gid); setWidgetColorStyle(gid, s.color, mode, s.tone) }
    function setWidgetBorderEnabled(gid: string, enabled: bool): void {
        const s = widgetColorStyle(gid)
        setWidgetColorStyle(gid, s.color, enabled ? (s.color === "inherit" ? "border" : "both") : "fill", s.tone)
    }
    function setWidgetTone(gid: string, tone: string): void {
        const s = widgetColorStyle(gid)
        if (s.color !== "inherit") setWidgetColorStyle(gid, s.color, s.mode, tone)
    }
    function resetWidgetColor(gid: string): void {
        const s = widgetColorStyle(gid)
        setWidgetColorStyle(gid, "inherit", s.mode === "both" || s.mode === "border" ? "border" : "fill", "auto")
    }
    function resetAllWidgetColors(): void {
        widgetColorStylesJson = "{}"
        if (_settingsReady) saveWidgetColors()
    }

    function widgetPaletteId(gid: string): string { return widgetColorStyle(gid).color }
    function widgetColorMode(gid: string): string { return widgetColorStyle(gid).mode }
    function widgetTone(gid: string): string { return widgetColorStyle(gid).tone }
    function widgetHasFill(gid: string): bool { return widgetColorStyle(gid).color !== "inherit" }
    function widgetHasBorder(gid: string): bool { const m = widgetColorStyle(gid).mode; return m === "border" || m === "both" }
    function widgetAssignedColor(gid: string): color { const id = widgetPaletteId(gid); return id === "inherit" ? seal : paletteColor(id) }
    function widgetContrastColor(gid: string): color {
        const fill = widgetAssignedColor(gid), tone = widgetTone(gid)
        if (tone === "background") return paper
        if (tone === "foreground") return ink
        return _contrastRatio(fill, paper) >= _contrastRatio(fill, ink) ? paper : ink
    }
    function widgetContentColor(gid: string, fallback: color): color { return widgetHasFill(gid) ? widgetContrastColor(gid) : fallback }
    function widgetFillColor(gid: string): color { return widgetHasFill(gid) ? widgetAssignedColor(gid) : pill }
    function widgetBorderColor(gid: string): color { return widgetHasBorder(gid) ? panelBorder : pillBorder }
    function widgetBorderWidth(gid: string): int { return widgetHasBorder(gid) ? Math.max(1, pillBorderW) : pillBorderW }

    function applyWidgetColorsJson(obj: var): void {
        const out = {}
        for (const gid in obj) {
            const e = obj[gid]
            if (!widgetGidValid(gid) || !e || typeof e !== "object") continue
            const c = e.color === "inherit" || paletteColorValid(String(e.color)) ? String(e.color) : "inherit"
            const m = widgetColorModeValid(String(e.mode)) ? normalizedWidgetColorMode(String(e.mode), c) : "fill"
            const t = widgetToneValid(String(e.tone)) ? String(e.tone) : "auto"
            out[gid] = { color: c, mode: m, tone: t }
        }
        widgetColorStylesJson = JSON.stringify(out)
    }
    function widgetColorsSnapshot(): var { return _widgetStylesObj() }

    // Launcher logo options
    readonly property list<string> launcherLogoTextOptions: ["nixos", "hyprland"]
    readonly property list<string> launcherLogoIconOptions: ["dots", "hyprland", "arch", "grid", "spark", "power", "dragon", "mark", "nix", "branch", "rebel"]

    function launcherLogoTextIndex(id: string): int { const i = launcherLogoTextOptions.indexOf(id); return i >= 0 ? i : 0 }
    function launcherLogoIconIndex(id: string): int { const i = launcherLogoIconOptions.indexOf(id); return i >= 0 ? i : 0 }
    function launcherLogoTextValid(id: string): bool { return launcherLogoTextOptions.indexOf(id) >= 0 }
    function launcherLogoIconValid(id: string): bool { return launcherLogoIconOptions.indexOf(id) >= 0 }
    function nextLauncherLogoText(): void { launcherLogoText = launcherLogoTextOptions[(launcherLogoTextIndex(launcherLogoText) + 1) % launcherLogoTextOptions.length] }
    function nextLauncherLogoIcon(): void { launcherLogoIcon = launcherLogoIconOptions[(launcherLogoIconIndex(launcherLogoIcon) + 1) % launcherLogoIconOptions.length] }

    function applyLauncherConfig(config: var): void {
        if (!config) return
        const l = config.launcher || config.logo || config
        const mode = l.launcherLogoMode || l.logoMode || l.mode
        const text = l.launcherLogoText || l.textLogo || l.text
        const icon = l.launcherLogoIcon || l.iconLogo || l.icon
        if (mode === "text" || mode === "icon") launcherLogoMode = mode
        if (text !== undefined && launcherLogoTextValid(String(text))) launcherLogoText = String(text)
        if (icon !== undefined && launcherLogoIconValid(String(icon))) launcherLogoIcon = String(icon)
    }

    function launcherLogoLabel(id: string): string {
        const m = { dots: "NixOS", hyprland: "Hyprland", arch: "Arch", omacom: "Omacom", grid: "Grid",
            spark: "Spark", power: "Power", dragon: "Dragon", mark: "Mark", nix: "Nix", branch: "Branch", rebel: "Rebel" }
        return m[id] || "NixOS"
    }
    function launcherLogoIconGlyph(id: string): string {
        const m = { dots: String.fromCodePoint(0xE900), hyprland: "", arch: "", grid: "", spark: "",
            power: "", dragon: "⻯", mark: "", nix: String.fromCodePoint(0xF313), branch: "", rebel: "" }
        return m[id] || String.fromCodePoint(0xE900)
    }
    function launcherLogoIconFont(id: string): string { return id === "dots" ? "dots" : mono }
    function launcherLogoIconSize(id: string): int {
        const m = { dots: 15, arch: 17, dragon: 16, nix: 17 }
        return m[id] || 16
    }
    function launcherLogoIconXOffset(id: string): real {
        const m = { dots: 0.5, arch: 1, grid: -1, mark: 0.5 }
        return m[id] || 0
    }
    function launcherLogoIconYOffset(id: string): real { return id === "mark" ? 0.5 : 0 }
}
