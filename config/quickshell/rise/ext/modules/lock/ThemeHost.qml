pragma ComponentBehavior: Bound
// Ported from dhrruvsharma/shell (quickshell/modules/lock/ThemeHost.qml), GPL-3.0-or-later.
import QtQuick
import qs.ext.services as Services
// Themes are loaded by URL (services/LockScreen.qml), which Quickshell's
// module scanner never follows, so their folders would get no synthesized
// qmldir. Quickshell serves the config over a "network" scheme, and without
// a qmldir Qt fetches sibling types one by one, racing the synchronous load:
// a theme then fails at random with "X is not a type". These imports only
// make the scanner visit the folders; nothing from them is used here. (URL
// loading stays, so a broken theme falls back instead of breaking the lock.)
import qs.ext.modules.lock.themes.abyss as AbyssTheme
import qs.ext.modules.lock.themes.arcade as ArcadeTheme
import qs.ext.modules.lock.themes.artdeco as ArtdecoTheme
import qs.ext.modules.lock.themes.cosmos as CosmosTheme
import qs.ext.modules.lock.themes.cyberpunk as CyberpunkTheme
import qs.ext.modules.lock.themes.devaloka as DevalokaTheme
import qs.ext.modules.lock.themes.gothic as GothicTheme
import qs.ext.modules.lock.themes.newspaper as NewspaperTheme
import qs.ext.modules.lock.themes.observatory as ObservatoryTheme
import qs.ext.modules.lock.themes.siege as SiegeTheme
import qs.ext.modules.lock.themes.terminal as TerminalTheme
import qs.ext.modules.lock.themes.wabisabi as WabisabiTheme
import qs.ext.modules.lock.themes.wasteland as WastelandTheme
import qs.ext.modules.lock.themes.xianxia as XianxiaTheme
import qs.ext.modules.lock.themes.zen as ZenTheme

// Loads a lock theme's surface (see services/LockScreen.qml) and hands it the
// shared context. A theme that fails to load falls back to the default theme,
// then to FallbackSurface: whatever a theme file does, the lock always ends
// up with a way to type the password.
Item {
    id: host

    required property LockContext ctx
    property string themeId: Services.LockScreen.defaultTheme
    property url shot
    property bool shown: true
    // Thumbnail mode: fully assembled, no intro, no input.
    property bool still: false
    property real minScale: 0.7

    readonly property var theme: Services.LockScreen.theme(themeId)
    readonly property string loadedId: _loadedId
    readonly property bool failed: _failed

    property string _loadedId: ""
    property bool _failed: false
    property bool _completed: false

    function load() {
        const props = {
            ctx: host.ctx,
            shot: host.shot,
            shown: host.shown,
            still: host.still,
            minScale: host.minScale
        };
        // Resolve directly from host.themeId rather than the `theme` binding:
        // when load() is called from onThemeIdChanged, dependent property
        // bindings may still hold the previous theme.
        const candidates = [Services.LockScreen.theme(host.themeId), Services.LockScreen.theme(Services.LockScreen.defaultTheme)];
        for (let i = 0; i < candidates.length; i++) {
            const t = candidates[i];
            if (i > 0 && t.id === candidates[0].id)
                break;
            if (t.id === _loadedId && loader.status === Loader.Ready && loader.item !== null)
                return;
            loader.setSource(t.source, props);
            if (loader.status === Loader.Ready && loader.item !== null) {
                _loadedId = t.id;
                _failed = false;
                return;
            }
            console.warn("lock: theme", t.id, "failed to load");
        }
        loader.source = "";
        _loadedId = "";
        _failed = true;
    }

    onThemeIdChanged: if (_completed) load()
    Component.onCompleted: {
        _completed = true;
        load();
    }

    Loader {
        id: loader
        anchors.fill: parent
        asynchronous: false
    }

    Binding {
        target: loader.item
        property: "shown"
        value: host.shown
        when: loader.item !== null
    }

    Loader {
        anchors.fill: parent
        active: host._failed
        sourceComponent: FallbackSurface {
            ctx: host.ctx
            still: host.still
        }
    }
}
