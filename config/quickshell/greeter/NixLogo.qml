pragma ComponentBehavior: Bound

import QtQuick

// Crisp NixOS snowflake + wordmark tinted to the active theme foreground
// (matches Omarchy's clean monochrome wordmark on a flat dark canvas).
Item {
    id: root

    required property color logoColor
    property real logoHeight: 72
    property bool _useRepoFallback: false

    implicitWidth: logoImg.status === Image.Ready && logoImg.implicitHeight > 0
        ? Math.round(logoHeight * (logoImg.implicitWidth / logoImg.implicitHeight))
        : Math.round(logoHeight * 3.37)
    implicitHeight: Math.round(logoHeight)
    width: implicitWidth
    height: implicitHeight

    function _maybeFallback(): void {
        if (logoImg.status === Image.Error && !_useRepoFallback) {
            _useRepoFallback = true
        }
    }

    Image {
        id: logoImg
        anchors.fill: parent
        source: root._useRepoFallback
            ? Qt.resolvedUrl("../rise/assets/nixos-logo.png")
            : Qt.resolvedUrl("nixos-logo.png")
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        sourceSize.height: Math.round(root.logoHeight * 2)
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
        layer.smooth: true
        layer.effect: ShaderEffect {
            property color tintColor: root.logoColor
            fragmentShader: root._useRepoFallback
                ? Qt.resolvedUrl("../rise/shaders/logo-tint.frag.qsb")
                : Qt.resolvedUrl("logo-tint.frag.qsb")
        }

        onStatusChanged: root._maybeFallback()
        Component.onCompleted: root._maybeFallback()
    }
}
