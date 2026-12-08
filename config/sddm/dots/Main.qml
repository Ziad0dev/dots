pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    width: 1920
    height: 1080

    property color cBg: config.background || "#161616"
    property color cFg: config.foreground || "#f2f4f8"
    property color cAccent: config.accent || "#ee5396"
    property color cError: config.error || "#ee5396"
    property color cWarn: config.warn || "#ffe97b"
    property string uiFont: config.font || "JetBrainsMono Nerd Font"
    property string wallpaper: config.wallpaper || ""
    property string logo: config.logo || ""

    readonly property color cDim: mix(cFg, cBg, 0.35)
    readonly property color cMuted: mix(cFg, cBg, 0.60)
    readonly property color cSurface: mix(cBg, cFg, 0.08)

    property date now: new Date()
    property bool busy: false
    property bool failed: false
    property string message: ""
    property int currentSession: sessionModel.lastIndex
    property int currentUser: 0
    property string sessionName: ""
    property string userName: ""

    function mix(a, b, w) {
        return Qt.rgba(a.r + (b.r - a.r) * w,
                       a.g + (b.g - a.g) * w,
                       a.b + (b.b - a.b) * w, 1)
    }

    function _hexOr(val, fallback) {
        const hex = /^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$/
        return (typeof val === "string" && hex.test(val)) ? val : fallback
    }

    function _applyOverride(raw) {
        try {
            const j = JSON.parse(raw)
            // the file is user-writable: hex colours only, and the one
            // wallpaper dots-set-wallpaper renders (never a remote URL)
            cBg = _hexOr(j.background, cBg)
            cFg = _hexOr(j.foreground, cFg)
            cAccent = _hexOr(j.accent, cAccent)
            cError = _hexOr(j.error, cError)
            cWarn = _hexOr(j.warn, cWarn)
            if (j.wallpaper === "file:///var/lib/dots-theme/wallpaper.jpg")
                wallpaper = j.wallpaper
        } catch (e) {
        }
    }

    function loadOverride() {
        try {
            const x = new XMLHttpRequest()
            x.onreadystatechange = function() {
                if (x.readyState === XMLHttpRequest.DONE && x.responseText)
                    _applyOverride(x.responseText)
            }
            x.open("GET", "file:///var/lib/dots-theme/sddm.json", true)
            x.send()
        } catch (e) {
        }
    }

    function refresh() {
        const s = sessions.itemAt(currentSession)
        sessionName = s ? s.sname : ""
        const u = users.itemAt(currentUser)
        userName = u ? u.uname : ""
    }

    function cycleSession() {
        if (sessions.count < 2)
            return
        currentSession = (currentSession + 1) % sessions.count
        refresh()
    }

    function cycleUser() {
        if (users.count < 2)
            return
        currentUser = (currentUser + 1) % users.count
        refresh()
        card.clearAndFocus()
    }

    function doLogin() {
        if (busy || card.passwordText.length === 0)
            return
        busy = true
        failed = false
        message = ""
        sddm.login(userName, card.passwordText, currentSession)
    }

    Component.onCompleted: {
        loadOverride()
        for (let i = 0; i < users.count; i++) {
            if (users.itemAt(i).uname === userModel.lastUser) {
                currentUser = i
                break
            }
        }
        refresh()
        card.focusPassword()
    }

    Repeater {
        id: sessions
        model: sessionModel
        Item {
            required property string name
            readonly property string sname: name
        }
    }

    Repeater {
        id: users
        model: userModel
        Item {
            required property string name
            readonly property string uname: name
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    Connections {
        target: sddm
        function onLoginSucceeded() {
            root.busy = false
        }
        function onLoginFailed() {
            root.busy = false
            root.failed = true
            root.message = "authentication failed"
            card.clearAndFocus()
        }
        function onInformationMessage(msg) {
            root.message = msg
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root.cBg
    }

    Image {
        anchors.fill: parent
        visible: root.wallpaper !== ""
        source: root.wallpaper
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
    }

    LoginCard {
        id: card
        anchors.centerIn: parent
        cBg: root.cBg
        cFg: root.cFg
        cAccent: root.cAccent
        cError: root.cError
        cWarn: root.cWarn
        cDim: root.cDim
        cMuted: root.cMuted
        cSurface: root.cSurface
        uiFont: root.uiFont
        logo: root.logo
        now: root.now
        busy: root.busy
        failed: root.failed
        message: root.message
        userName: root.userName
        onLoginRequested: root.doLogin()
        onPasswordEdited: root.failed = false
    }

    Row {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 26
        spacing: 16

        Text {
            text: root.userName
            color: users.count > 1 ? root.cDim : root.cMuted
            font.family: root.uiFont
            font.pixelSize: 12

            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                enabled: users.count > 1
                cursorShape: Qt.PointingHandCursor
                onClicked: root.cycleUser()
            }
        }

        Text {
            text: "\uf0a9  " + root.sessionName
            color: sessions.count > 1 ? root.cDim : root.cMuted
            font.family: root.uiFont
            font.pixelSize: 12

            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                enabled: sessions.count > 1
                cursorShape: Qt.PointingHandCursor
                onClicked: root.cycleSession()
            }
        }
    }

    component PowerAction: Text {
        id: actBtn
        required property string glyph
        signal triggered

        text: glyph
        color: hover.containsMouse ? root.cAccent : root.cMuted
        font.family: root.uiFont
        font.pixelSize: 17

        Behavior on color {
            ColorAnimation {
                duration: 120
            }
        }

        MouseArea {
            id: hover
            anchors.fill: parent
            anchors.margins: -8
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: actBtn.triggered()
        }
    }

    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 26
        spacing: 22

        PowerAction {
            visible: sddm.canSuspend
            glyph: "\uf186"
            onTriggered: sddm.suspend()
        }
        PowerAction {
            visible: sddm.canReboot
            glyph: "\uf021"
            onTriggered: sddm.reboot()
        }
        PowerAction {
            visible: sddm.canPowerOff
            glyph: "\uf011"
            onTriggered: sddm.powerOff()
        }
    }
}
