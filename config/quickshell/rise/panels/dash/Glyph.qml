pragma ComponentBehavior: Bound

import QtQuick

// Astrological / alchemical signs: Libertinus has the planets and the moon,
// fontconfig falls back to Noto Sans Symbols (alchemy) and Noto Serif (⸸).
Text {
    font.family: "Libertinus Serif Display"
    font.pointSize: 13
    color: "white"
    renderType: Text.NativeRendering
}
