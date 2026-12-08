pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Pam

Scope {
    id: root
    signal unlocked()

    property string currentText: ""
    property bool unlockInProgress: false
    property bool showFailure: false

    onCurrentTextChanged: showFailure = false

    property string errorText: ""
    property bool _responded: false

    function tryUnlock(): void {
        if (currentText === "" || unlockInProgress) return
        unlockInProgress = true
        _responded = false
        if (!pam.start()) {
            unlockInProgress = false
            showFailure = true
            errorText = "PAM unavailable — press Ctrl+Alt+F2"
        }
    }

    PamContext {
        id: pam

        // security.pam.services.quickshell-lock in modules/lockscreen.nix
        config: "quickshell-lock"

        onPamMessage: {
            if (!this.responseRequired) return
            if (!root._responded) {
                root._responded = true
                this.respond(root.currentText)
            } else {
                // Avoid resending the password blindly on secondary PAM prompts.
                this.respond("")
            }
        }

        onCompleted: result => {
            root._responded = false
            if (result === PamResult.Success) {
                root.currentText = ""
                root.unlocked()
            } else {
                root.currentText = ""
                root.showFailure = true
                root.errorText = result === PamResult.Error
                    ? "PAM error — press Ctrl+Alt+F2"
                    : "incorrect password"
            }
            root.unlockInProgress = false
        }
    }
}
