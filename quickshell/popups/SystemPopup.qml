pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs
import qs.ui

// Battery, brightness, power profile, session actions and the paired phone (HyprLink bridge).
ColumnLayout {
    id: root
    spacing: 12
    property bool showAdbPair: false
    property var adbServices: []
    readonly property bool wantsKeyboard: root.showAdbPair

    readonly property var battery: UPower.displayDevice
    property int brightness: Theme.cachedBrightness
    property var phone: Theme.cachedPhoneStatus
    property var bgApps: []
    property string bgMessage: ""
    property int stubbornPid: -1
    readonly property var link: phone.bridge ?? ({})
    // hyprlink-desktop listening on 0.0.0.0 is reachable from every network (incl. public Wi-Fi).
    readonly property bool linkExposed: !!link.running && ["", "0.0.0.0", "::", "*"].indexOf(String(link.host ?? "0.0.0.0").trim()) >= 0

    function timeLabel(seconds: real): string {
        if (!seconds || seconds <= 0) return "";
        const h = Math.floor(seconds / 3600), m = Math.round((seconds % 3600) / 60);
        return h > 0 ? h + " h " + m + " min" : m + " min";
    }

    Component.onCompleted: {
        phoneCmd.exec(Theme.bridge(["--phone-status"]));
        bgCmd.exec(["python3", Theme.script("background-apps.py"), "list"]);
    }
    readonly property var pairRequests: phone.pair_requests ?? []
    readonly property var devices: phone.devices ?? []

    function ago(ts: real): string {
        if (!ts) return "never used";
        const d = Date.now() / 1000 - ts;
        if (d < 120) return "just now";
        if (d < 3600) return Math.floor(d / 60) + " min ago";
        if (d < 86400) return Math.floor(d / 3600) + " h ago";
        return Math.floor(d / 86400) + " d ago";
    }

    Timer {  // pairing requests arrive while the menu is open
        interval: 2000
        running: true
        repeat: true
        onTriggered: phoneCmd.exec(Theme.bridge(["--phone-status"]))
    }

    // ---- brightness ---------------------------------------------------------
    Process {
        id: brightnessRead
        command: [Theme.script("brightness.sh"), "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = parseInt(text);
                if (!isNaN(v) && !brightnessApply.running && brightnessDebounce.pending < 0) {
                    root.brightness = v;
                    Theme.cachedBrightness = v;
                }
            }
        }
    }
    Process { id: brightnessApply }
    Timer {
        id: brightnessDebounce
        property int pending: -1
        interval: 40
        onTriggered: {
            if (pending < 0) return;
            if (brightnessApply.running) { restart(); return; }
            brightnessApply.command = [Theme.script("brightness.sh"), "set", String(pending)];
            brightnessApply.running = true;
            pending = -1;
        }
    }
    Timer {  // follows Fn+F5/F6 while the popup is open
        interval: 700
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!brightnessRead.running) brightnessRead.running = true
    }

    // ---- phone ----------------------------------------------------------------
    JsonCommand {
        id: phoneCmd
        onResult: (data) => {
            root.phone = data;
            Theme.cachedPhoneStatus = data;
        }
    }
    function openAdbPair() {
        root.showAdbPair = true;
        adbDiscoverCmd.exec(Theme.bridge(["--adb-pair-services"]));
    }

    JsonCommand {  // user actions get their own process so the 2 s poll never swallows a click
        id: pairCmd
        onResult: (data) => {
            root.phone = data;
            Theme.cachedPhoneStatus = data;
            if (data.scrcpy_ok) {
                Theme.closePopup();
            } else if (data.adb_missing) {
                root.openAdbPair();
            } else if (data.adb_paired) {
                root.showAdbPair = false;
                adbCodeField.text = "";
            }
        }
    }
    JsonCommand {
        id: adbDiscoverCmd
        onResult: (data) => {
            const list = Theme.list(data.services) || [];
            root.adbServices = list;
            if (list.length > 0 && !adbAddrField.text.trim()) {
                adbAddrField.text = list[0].address || "";
            }
        }
    }
    JsonCommand {
        id: bgCmd
        onResult: (data) => {
            const apps = data.apps ?? [];
            root.bgApps = apps;
            root.bgMessage = data.message ?? "";
            if (root.stubbornPid > 0 && !apps.some(a => a.pid === root.stubbornPid)) {
                root.stubbornPid = -1;
            }
        }
    }

    // ---- battery, brightness, profile ------------------------------------------
    Card {
        SectionHeader {
            Layout.fillWidth: true
            readonly property var b: root.battery
            readonly property int percent: b && b.isPresent ? Math.round(b.percentage * 100) : -1
            readonly property bool charging: b && (b.state === UPowerDeviceState.Charging || b.state === UPowerDeviceState.FullyCharged)
            icon: percent < 0 ? "󰚥" : charging ? "󰂄" : percent >= 60 ? "󰁹" : percent >= 25 ? "󰁾" : "󰂎"
            tint: percent >= 0 && percent <= 20 && !charging ? Theme.danger : (charging ? Theme.success : Theme.accent)
            title: percent >= 0 ? percent + " %" : "AC Power"
            subtitle: {
                if (!b || !b.isPresent) return "";
                if (b.state === UPowerDeviceState.Charging) return "charging · full in " + root.timeLabel(b.timeToFull);
                if (b.state === UPowerDeviceState.FullyCharged) return "fully charged";
                const t = root.timeLabel(b.timeToEmpty);
                return t ? t + " left" : "Battery";
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            visible: root.brightness >= 0
            Icon { icon: root.brightness > 66 ? "󰃠" : root.brightness > 33 ? "󰃟" : "󰃞"; Layout.preferredWidth: 30 }
            Slider {
                Layout.fillWidth: true
                value: root.brightness / 100
                onMoved: (v) => {
                    root.brightness = Math.max(1, Math.round(v * 100));
                    brightnessDebounce.pending = root.brightness;
                    brightnessDebounce.restart();
                }
            }
            UiText {
                Layout.preferredWidth: 36
                horizontalAlignment: Text.AlignRight
                text: root.brightness + "%"
                muted: true
                mono: true
                small: true
            }
        }

        // ---- power profile --------------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: [
                    { label: "Saver", profile: PowerProfile.PowerSaver },
                    { label: "Balanced", profile: PowerProfile.Balanced },
                    { label: "Performance", profile: PowerProfile.Performance }
                ]
                delegate: Rectangle {
                    id: seg
                    required property var modelData
                    readonly property bool current: PowerProfiles.profile === modelData.profile
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: Theme.radiusSmall
                    color: current ? Theme.alpha(Theme.accent, 0.18) : (segMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.bgElevated, 0.6))
                    UiText {
                        anchors.centerIn: parent
                        text: seg.modelData.label
                        strong: seg.current
                        color: seg.current ? Theme.accent : Theme.textSecondary
                    }
                    MouseArea {
                        id: segMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: PowerProfiles.profile = seg.modelData.profile
                    }
                }
            }
        }
    }

    // ---- session --------------------------------------------------------------
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: [
                { label: "Lock", icon: "󰌾", cmd: ["hyprlock"] },
                { label: "Log out", icon: "󰍃", cmd: ["wlogout", "--protocol", "layer-shell"] },
                { label: "Reboot", icon: "󰜉", cmd: ["systemctl", "reboot"] },
                { label: "Power off", icon: "󰐥", cmd: ["systemctl", "poweroff"] }
            ]
            delegate: Rectangle {
                id: act
                required property var modelData
                Layout.fillWidth: true
                readonly property bool dangerous: modelData.label === "Power off" || modelData.label === "Reboot"
                implicitHeight: 58
                radius: Theme.radiusMedium
                color: actMa.containsMouse ? (dangerous ? Theme.alpha(Theme.danger, 0.16) : Theme.bgHover) : Theme.alpha(Theme.bgSurface, 0.85)
                border.width: 1
                border.color: Theme.alpha(Theme.borderSubtle, 0.6)
                Behavior on color { ColorAnimation { duration: 120 } }
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 2
                    Icon {
                        Layout.alignment: Qt.AlignHCenter
                        icon: act.modelData.icon
                        size: 17
                        color: actMa.containsMouse ? (act.dangerous ? Theme.danger : Theme.accent) : Theme.textSecondary
                    }
                    UiText { Layout.alignment: Qt.AlignHCenter; text: act.modelData.label; small: true; muted: true }
                }
                MouseArea {
                    id: actMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Theme.closePopup();
                        Quickshell.execDetached(act.modelData.cmd);
                    }
                }
            }
        }
    }

    Card {
        // ---- phone ----------------------------------------------------------------
        SectionHeader {
            Layout.fillWidth: true
            title: "Phone"
            icon: "󰄜"
            tint: root.linkExposed ? Theme.warning : root.link.running ? Theme.accent : Theme.textMuted
            subtitle: root.phone.bridge === undefined ? "Loading status…"
                : root.link.running ? ("Bridge active" + (root.link.version ? " · v" + root.link.version : "") + (root.linkExposed ? " · all networks (restrict in ⚙)" : ""))
                : "Bridge off"
            IconButton {
                size: 26
                iconSize: 13
                icon: "󰒓"
                onClicked: {
                    Theme.closePopup();
                    Quickshell.execDetached(Theme.bridge(["gui"]));
                }
            }
            Toggle {
                checked: !!root.link.running
                onToggled: phoneCmd.exec(["sh", "-c", "HL=\"$(command -v hyprlink || echo \"$HOME/.local/bin/hyprlink\")\"; \"$HL\" --toggle >/dev/null; \"$HL\" --phone-status"])
            }
        }

        ListItem {
            visible: root.devices.length > 0 || root.phone.adb_connected === true
            Layout.fillWidth: true
            interactive: false
            icon: root.phone.connected ? "󰄜" : "󰥐"
            iconColor: root.devices.length === 0 ? Theme.warning : (root.phone.connected ? Theme.accent : Theme.textMuted)
            title: root.phone.name || "Smartphone"
            subtitle: {
                if (root.phone.bridge === undefined) return "";
                if (root.devices.length === 0 && root.phone.adb_connected === true) return "ADB only · Pairing required";
                if (!root.phone.connected) return "Not connected";
                const parts = [root.phone.connection_type];
                if (root.phone.ip) parts.push(root.phone.ip);
                if (root.phone.adb_connected === false) parts.push("ADB off");
                return parts.join(" · ");
            }

            UiText {
                visible: (root.phone.battery ?? -1) >= 0
                text: (root.phone.charging ? "󰂄 " : "") + root.phone.battery + "%"
                mono: true
                muted: true
            }
        }

        // ---- unpaired compact prompt (no ghost device / no dead buttons) ----
        RowLayout {
            visible: root.devices.length === 0 && root.phone.adb_connected !== true && root.pairRequests.length === 0
            Layout.fillWidth: true
            spacing: 8
            UiText {
                Layout.fillWidth: true
                text: "No phone paired"
                muted: true
                small: true
            }
            Button {
                text: "Pair Phone"
                icon: "󰐲"
                primary: true
                implicitHeight: 28
                onClicked: {
                    Theme.closePopup();
                    Quickshell.execDetached(Theme.bridge(["gui"]));
                }
            }
        }

        // ---- missing /dev/uinput warning ----
        Rectangle {
            visible: root.phone.uinput_ready === false
            Layout.fillWidth: true
            implicitHeight: uinputRow.implicitHeight + 16
            radius: Theme.radiusSmall
            color: Theme.alpha(Theme.warning, 0.12)
            border.width: 1
            border.color: Theme.alpha(Theme.warning, 0.45)

            RowLayout {
                id: uinputRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 8 }
                spacing: 8
                Icon { icon: "󰌌"; size: 14; color: Theme.warning }
                UiText {
                    Layout.fillWidth: true
                    text: "Virtual input needs /dev/uinput permission"
                    small: true
                    wrapMode: Text.WordWrap
                }
                Button {
                    text: "Enable"
                    primary: true
                    implicitHeight: 26
                    onClicked: pairCmd.exec(Theme.bridge(["--setup-uinput"]))
                }
            }
        }

        // ---- pairing requests: approve only if the code matches the app ----
        Repeater {
            model: root.pairRequests
            delegate: Rectangle {
                id: req
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: reqCol.implicitHeight + 24
                radius: Theme.radiusMedium
                color: Theme.alpha(Theme.warning, 0.1)
                border.width: 1
                border.color: Theme.alpha(Theme.warning, 0.45)

                ColumnLayout {
                    id: reqCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Icon { icon: "󰌷"; size: 16; color: Theme.warning }
                        UiText { Layout.fillWidth: true; text: req.modelData.name + " wants to pair"; strong: true }
                    }
                    UiText {
                        Layout.alignment: Qt.AlignHCenter
                        text: req.modelData.code
                        mono: true
                        font.pixelSize: 24
                        font.letterSpacing: 2
                        strong: true
                        color: Theme.textPrimary
                    }
                    UiText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: "Approve only if the same code is shown in the app."
                        muted: true
                        small: true
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Button { Layout.fillWidth: true; text: "Deny"; icon: "󰅖"; onClicked: pairCmd.exec(Theme.bridge(["--pair-deny", req.modelData.id])) }
                        Button { Layout.fillWidth: true; text: "Approve"; icon: "󰄬"; primary: true; onClicked: pairCmd.exec(Theme.bridge(["--pair-approve", req.modelData.id])) }
                    }
                }
            }
        }

        // ---- paired devices ----
        Repeater {
            model: root.devices
            delegate: ListItem {
                id: dev
                required property var modelData
                Layout.fillWidth: true
                interactive: false
                icon: "󰒃"
                iconColor: Theme.success
                title: modelData.name
                subtitle: "Paired · " + root.ago(modelData.last_used)
                IconButton {
                    size: 26
                    iconSize: 13
                    icon: "󰆴"
                    danger: true
                    onClicked: pairCmd.exec(["sh", "-c", "HL=\"$(command -v hyprlink || echo \"$HOME/.local/bin/hyprlink\")\"; \"$HL\" --vault-revoke \"$1\" >/dev/null; \"$HL\" --phone-status", "_", dev.modelData.device_id])
                }
            }
        }

        RowLayout {
            visible: root.devices.length > 0
            Layout.fillWidth: true
            spacing: 4
            Button { Layout.fillWidth: true; text: "Clipboard"; icon: "󰅍"; onClicked: pairCmd.exec(Theme.bridge(["--phone-send-clipboard"])) }
            Button { Layout.fillWidth: true; text: "Send File"; icon: "󰈙"; onClicked: pairCmd.exec(Theme.bridge(["--phone-share-file"])) }
        }
        RowLayout {
            visible: root.devices.length > 0 || root.phone.adb_connected === true
            Layout.fillWidth: true
            spacing: 4
            Button {
                Layout.fillWidth: true
                text: root.phone.adb_connected === false ? "Phone Screen (ADB)" : "Phone Screen"
                icon: "󰹑"
                onClicked: pairCmd.exec(Theme.bridge(["--phone-scrcpy"]))
            }
            Button {
                visible: root.devices.length > 0
                Layout.fillWidth: true
                text: "Ring"
                icon: "󰂞"
                onClicked: pairCmd.exec(Theme.bridge(["--phone-ping"]))
            }
            Button {
                visible: root.devices.length === 0
                Layout.fillWidth: true
                text: "Pair Phone"
                icon: "󰐲"
                primary: true
                onClicked: {
                    Theme.closePopup();
                    Quickshell.execDetached(Theme.bridge(["gui"]));
                }
            }
        }

        // ---- inline Wireless ADB pairing (opened if ADB isn't connected) ----
        Rectangle {
            visible: root.showAdbPair
            Layout.fillWidth: true
            implicitHeight: adbPairCol.implicitHeight + 18
            radius: Theme.radiusSmall
            color: Theme.bgElevated
            border.width: 1
            border.color: Theme.alpha(Theme.accent, 0.45)

            ColumnLayout {
                id: adbPairCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Icon { icon: "󰌷"; size: 13; color: Theme.accent }
                    UiText { Layout.fillWidth: true; text: "Pair Wireless ADB"; strong: true; small: true }
                    IconButton {
                        icon: adbDiscoverCmd.running ? "󰔟" : "󰑐"
                        size: 22; iconSize: 11
                        onClicked: adbDiscoverCmd.exec(Theme.bridge(["--adb-pair-services"]))
                    }
                    IconButton {
                        icon: "󰅖"
                        size: 22; iconSize: 11
                        onClicked: root.showAdbPair = false
                    }
                }

                UiText {
                    Layout.fillWidth: true
                    text: "Android: Developer options → Wireless debugging → Pair with code (or connect once via USB)."
                    muted: true
                    small: true
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: root.adbServices.length > 0
                    Repeater {
                        model: root.adbServices
                        delegate: OptionChip {
                            required property var modelData
                            icon: "󰄜"
                            label: modelData.address || ""
                            on: adbAddrField.text.trim() === (modelData.address || "")
                            onToggled: adbAddrField.text = modelData.address || ""
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    TextField {
                        id: adbAddrField
                        Layout.fillWidth: true
                        placeholder: "IP:Port"
                        mono: true
                    }
                    TextField {
                        id: adbCodeField
                        Layout.preferredWidth: 84
                        placeholder: "Code"
                        mono: true
                    }
                    Button {
                        text: "Pair"
                        primary: true
                        implicitHeight: 28
                        enabled: adbAddrField.text.trim().length > 0 && adbCodeField.text.trim().length >= 6
                        onClicked: pairCmd.exec(Theme.bridge(["--adb-pair", adbAddrField.text.trim(), adbCodeField.text.trim()]))
                    }
                }
            }
        }

        UiText {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.phone.action_message ?? ""
            color: root.phone.adb_missing || root.phone.ok === false ? Theme.warning : Theme.textMuted
            small: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }

        UiText {
            Layout.fillWidth: true
            visible: !!root.link.running
            text: (root.link.base_url ?? "") + "\nCertificate " + (root.link.cert_sha256 ?? "").substring(0, 23) + "…"
            muted: true
            small: true
            mono: true
            wrapMode: Text.WrapAnywhere
            elide: Text.ElideNone
        }
    }

    // ---- active background & tray apps ----------------------------------------
    Card {
        SectionHeader {
            Layout.fillWidth: true
            title: "Background Apps"
            icon: "󰣖"
            tint: root.bgApps.length > 0 ? Theme.accent : Theme.textMuted
            subtitle: root.bgApps.length > 0 ? (root.bgApps.length + " active") : "No active background apps"
            IconButton {
                icon: "󰑐"
                size: 26
                iconSize: 13
                onClicked: {
                    root.bgMessage = "";
                    bgCmd.exec(["python3", Theme.script("background-apps.py"), "list"]);
                }
            }
        }

        Repeater {
            model: root.bgApps
            delegate: ListItem {
                id: bgItem
                required property var modelData
                readonly property bool isStubborn: root.stubbornPid === modelData.pid
                Layout.fillWidth: true
                interactive: false
                icon: modelData.kind === "tray" ? "󰀻" : "󰖲"
                iconColor: isStubborn ? Theme.danger : Theme.textSecondary
                title: modelData.name
                subtitle: (modelData.kind === "tray" ? "Tray" : "Background")
                    + (modelData.rss_mb > 0 ? " · " + Math.round(modelData.rss_mb) + " MB" : "")

                IconButton {
                    size: 26
                    iconSize: 13
                    icon: bgItem.isStubborn ? "󰯈" : "󰅖"
                    danger: true
                    active: bgItem.isStubborn
                    onClicked: {
                        if (bgItem.isStubborn) {
                            root.stubbornPid = -1;
                            bgCmd.exec(["python3", Theme.script("background-apps.py"), "kill", String(bgItem.modelData.pid)]);
                        } else {
                            root.stubbornPid = bgItem.modelData.pid;
                            bgCmd.exec(["python3", Theme.script("background-apps.py"), "stop", String(bgItem.modelData.pid)]);
                        }
                    }
                }
            }
        }

        UiText {
            Layout.fillWidth: true
            visible: root.bgMessage !== ""
            text: root.bgMessage
            muted: true
            small: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
    }
}
