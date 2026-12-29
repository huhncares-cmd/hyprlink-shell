pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs
import qs.ui

// Battery, brightness, power profile, session actions and the paired phone (HyprLink bridge).
GridLayout {
    id: root
    columns: 1
    rowSpacing: 10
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
        return h > 0 ? I18n.tr("{h} h {m} min", { h: h, m: m }) : I18n.tr("{n} min", { n: m });
    }

    Component.onCompleted: {
        phoneCmd.exec(Theme.bridge(["--phone-status"]));
        bgCmd.exec(["python3", Theme.script("background-apps.py"), "list"]);
    }
    readonly property var pairRequests: phone.pair_requests ?? []
    readonly property var devices: phone.devices ?? []

    function ago(ts: real): string {
        if (!ts) return I18n.tr("never used");
        const d = Date.now() / 1000 - ts;
        if (d < 120) return I18n.tr("just now");
        if (d < 3600) return I18n.tr("{n} min ago", { n: Math.floor(d / 60) });
        if (d < 86400) return I18n.tr("{n} h ago", { n: Math.floor(d / 3600) });
        return I18n.tr("{n} d ago", { n: Math.floor(d / 86400) });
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

    // ---- battery and power profile ---------------------------------------------
    MenuSection {
        menu: "power"
        name: "battery"

        RowLayout {
            id: batteryRow
            readonly property var b: root.battery
            readonly property int percent: b && b.isPresent ? Math.round(b.percentage * 100) : -1
            readonly property bool charging: b && (b.state === UPowerDeviceState.Charging || b.state === UPowerDeviceState.FullyCharged)
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            spacing: 12

            UiText {
                text: batteryRow.percent >= 0 ? I18n.percent(batteryRow.percent) : I18n.tr("AC power")
                title: true
                size: 28
                color: batteryRow.percent >= 0 && batteryRow.percent <= 20 && !batteryRow.charging ? Theme.error : Theme.text
            }
            UiText {
                Layout.fillWidth: true
                muted: true
                text: {
                    const b = batteryRow.b;
                    if (!b || !b.isPresent) return "";
                    if (b.state === UPowerDeviceState.Charging) {
                        const full = root.timeLabel(b.timeToFull);
                        return full ? I18n.tr("Full in {time}", { time: full }) : I18n.tr("Charging");
                    }
                    if (b.state === UPowerDeviceState.FullyCharged) return I18n.tr("Fully charged");
                    const t = root.timeLabel(b.timeToEmpty);
                    return t ? I18n.tr("{time} left", { time: t }) : I18n.tr("On battery");
                }
            }
            Icon { icon: batteryRow.charging || batteryRow.percent < 0 ? "power" : Theme.batteryIcon(batteryRow.percent, false); size: 24 }
        }

        Segmented {
            options: [
                { label: I18n.tr("Saver"), value: PowerProfile.PowerSaver },
                { label: I18n.tr("Balanced"), value: PowerProfile.Balanced },
                { label: I18n.tr("Performance"), value: PowerProfile.Performance }
            ]
            current: PowerProfiles.profile
            onPicked: (v) => PowerProfiles.profile = v
        }
    }

    // ---- brightness ------------------------------------------------------------------
    MenuSection {
        menu: "power"
        name: "brightness"

        Level {
            Layout.fillWidth: true
            visible: root.brightness >= 0
            icon: "light_mode"
            label: I18n.percent(root.brightness)
            value: root.brightness / 100
            onMoved: (v) => {
                root.brightness = Math.max(1, Math.round(v * 100));
                brightnessDebounce.pending = root.brightness;
                brightnessDebounce.restart();
            }
        }
    }

    // ---- session --------------------------------------------------------------
    MenuSection {
        menu: "power"
        name: "session"

        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: Session.actions
                delegate: ActionTile {
                    required property var modelData
                    label: I18n.tr(modelData.name)
                    icon: modelData.icon
                    danger: modelData.id === "reboot" || modelData.id === "poweroff"
                    menu: "power"
                    part: modelData.id
                    // Logging out closes every window, so it asks
                    onClicked: modelData.id === "logout" ? Session.ask("logout", Theme.activeScreen) : Session.run(modelData.id)
                }
            }
        }
    }

    // ---- phone ------------------------------------------------------------------
    MenuSection {
        menu: "power"
        name: "phone"

        Heading {
            title: root.phone.name || I18n.tr("Phone")
            UiText {
                visible: text !== ""
                text: {
                    if (root.phone.bridge === undefined) return I18n.tr("Loading…");
                    if (!root.link.running) return "";
                    if (root.devices.length === 0) return root.phone.adb_connected === true ? I18n.tr("ADB only") : "";
                    if (!root.phone.connected) return I18n.tr("Not connected");
                    return (root.phone.battery ?? -1) >= 0 ? (root.phone.charging ? I18n.tr("{percent}, charging", { percent: I18n.percent(root.phone.battery) }) : I18n.percent(root.phone.battery)) : I18n.tr("Connected");
                }
                strong: !!root.phone.connected
                muted: !root.phone.connected
            }
            IconButton {
                icon: "settings"
                size: 32
                onClicked: {
                    Theme.closePopup();
                    Quickshell.execDetached(Theme.bridge(["gui"]));
                }
            }
        }

        // ---- pairing requests: approve only if the code matches the app ----
        Repeater {
            model: root.pairRequests
            delegate: GroupBox {
                id: req
                required property var modelData
                first: true
                last: true
                base: Theme.primaryContainer
                spacing: 6
                UiText { Layout.fillWidth: true; text: I18n.tr("{name} wants to pair", { name: req.modelData.name }); strong: true; color: Theme.textOnPrimaryContainer }
                UiText {
                    text: req.modelData.code
                    title: true
                    size: 34
                    font.letterSpacing: 3
                    color: Theme.textOnPrimaryContainer
                }
                UiText {
                    Layout.fillWidth: true
                    text: I18n.tr("Approve only if the app shows the same code.")
                    color: Theme.textOnPrimaryContainer
                    wrapMode: Text.WordWrap
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 6
                    Button { Layout.fillWidth: true; text: I18n.tr("Deny"); base: Theme.surface; ink: Theme.text; onClicked: pairCmd.exec(Theme.bridge(["--pair-deny", req.modelData.id])) }
                    Button { Layout.fillWidth: true; text: I18n.tr("Approve"); primary: true; onClicked: pairCmd.exec(Theme.bridge(["--pair-approve", req.modelData.id])) }
                }
            }
        }

        RowLayout {
            visible: QsWindow.window?.previews === true || root.devices.length > 0 || root.phone.adb_connected === true
            Layout.fillWidth: true
            spacing: 4
            ActionTile { menu: "power"; part: "phone_file"; available: root.devices.length > 0; label: I18n.tr("Send file"); icon: "upload_file"; onClicked: pairCmd.exec(Theme.bridge(["--phone-share-file"])) }
            ActionTile { menu: "power"; part: "phone_clipboard"; available: root.devices.length > 0; label: I18n.tr("Clipboard"); icon: "content_paste_go"; onClicked: pairCmd.exec(Theme.bridge(["--phone-send-clipboard"])) }
            ActionTile { menu: "power"; part: "phone_screen"; label: I18n.tr("Screen"); icon: "mobile_screen_share"; onClicked: pairCmd.exec(Theme.bridge(["--phone-scrcpy"])) }
            ActionTile { menu: "power"; part: "phone_ring"; available: root.devices.length > 0; label: I18n.tr("Ring"); icon: "notifications_active"; onClicked: pairCmd.exec(Theme.bridge(["--phone-ping"])) }
        }
        Button {
            Layout.fillWidth: true
            visible: root.phone.bridge !== undefined && root.devices.length === 0 && root.pairRequests.length === 0
            implicitHeight: 46
            text: I18n.tr("Pair a phone")
            icon: "qr_code"
            primary: true
            onClicked: {
                Theme.closePopup();
                Quickshell.execDetached(Theme.bridge(["gui"]));
            }
        }

        Group {
            ListItem {
                title: I18n.tr("Phone connection")
                subtitle: root.linkExposed ? I18n.tr("Reachable from every network") : root.phone.bridge !== undefined && !root.link.running ? I18n.tr("Off") : ""
                interactive: false
                Toggle {
                    checked: !!root.link.running
                    onToggled: phoneCmd.exec(["sh", "-c", "HL=\"$(command -v hyprlink || echo \"$HOME/.local/bin/hyprlink\")\"; \"$HL\" --toggle >/dev/null; \"$HL\" --phone-status"])
                }
            }
            ListItem {
                visible: root.phone.uinput_ready === false
                title: I18n.tr("Mouse and keyboard are blocked")
                subtitle: I18n.tr("HyprLink may not use /dev/uinput yet")
                interactive: false
                base: Theme.tertiaryContainer
                Button { text: I18n.tr("Allow"); primary: true; onClicked: pairCmd.exec(Theme.bridge(["--setup-uinput"])) }
            }
            Repeater {
                model: root.devices
                delegate: ListItem {
                    id: dev
                    required property var modelData
                    interactive: false
                    title: modelData.name
                    subtitle: I18n.tr("Paired, used {when}", { when: root.ago(modelData.last_used) })
                    IconButton {
                        icon: "delete_outline"
                        danger: true
                        onClicked: pairCmd.exec(["sh", "-c", "HL=\"$(command -v hyprlink || echo \"$HOME/.local/bin/hyprlink\")\"; \"$HL\" --vault-revoke \"$1\" >/dev/null; \"$HL\" --phone-status", "_", dev.modelData.device_id])
                    }
                }
            }
            ListItem {
                visible: !!root.link.running
                title: (root.link.base_url ?? "").replace(/^https?:\/\//, "")
                subtitle: I18n.tr("Certificate {code}", { code: (root.link.cert_sha256 ?? "").substring(0, 23) })
                interactive: false
            }
        }

        // ---- inline Wireless ADB pairing (opened if ADB isn't connected) ----
        Group {
            visible: root.showAdbPair
            GroupBox {
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    UiText { Layout.fillWidth: true; text: I18n.tr("Pair wireless debugging"); title: true; size: 15 }
                    IconButton { icon: adbDiscoverCmd.running ? "hourglass_empty" : "refresh"; size: 32; onClicked: adbDiscoverCmd.exec(Theme.bridge(["--adb-pair-services"])) }
                    IconButton { icon: "close"; size: 32; onClicked: root.showAdbPair = false }
                }
                UiText {
                    Layout.fillWidth: true
                    text: I18n.tr("On the phone: Developer options, Wireless debugging, Pair with code. Or connect it once by USB.")
                    muted: true
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    visible: root.adbServices.length > 0
                    Repeater {
                        model: root.adbServices
                        delegate: OptionChip {
                            required property var modelData
                            label: modelData.address || ""
                            on: adbAddrField.text.trim() === (modelData.address || "")
                            onToggled: adbAddrField.text = modelData.address || ""
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    TextField { id: adbAddrField; Layout.fillWidth: true; placeholder: "IP:Port"; mono: true }
                    TextField { id: adbCodeField; Layout.preferredWidth: 104; placeholder: I18n.tr("Code"); mono: true }
                }
                Button {
                    Layout.fillWidth: true
                    text: I18n.tr("Pair")
                    primary: true
                    enabled: adbAddrField.text.trim().length > 0 && adbCodeField.text.trim().length >= 6
                    onClicked: pairCmd.exec(Theme.bridge(["--adb-pair", adbAddrField.text.trim(), adbCodeField.text.trim()]))
                }
            }
        }

        UiText {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            visible: text !== ""
            text: root.phone.action_message ?? ""
            color: root.phone.adb_missing || root.phone.ok === false ? Theme.error : Theme.textDim
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
    }

    // ---- background and tray apps ----------------------------------------------
    MenuSection {
        menu: "power"
        name: "background"

        Heading {
            title: root.bgApps.length > 0 ? I18n.tr("Running in the background") : I18n.tr("Nothing runs in the background")
            IconButton {
                icon: "refresh"
                size: 32
                onClicked: {
                    root.bgMessage = "";
                    bgCmd.exec(["python3", Theme.script("background-apps.py"), "list"]);
                }
            }
        }
        Group {
            visible: root.bgApps.length > 0
            Repeater {
                model: root.bgApps
                delegate: ListItem {
                    id: bgItem
                    required property var modelData
                    readonly property bool stubborn: root.stubbornPid === modelData.pid
                    interactive: false
                    title: modelData.name
                    UiText { visible: bgItem.modelData.rss_mb > 0; text: Math.round(bgItem.modelData.rss_mb) + " MB"; muted: true }
                    Button {
                        visible: bgItem.stubborn
                        text: I18n.tr("Force quit")
                        danger: true
                        implicitHeight: 32
                        onClicked: {
                            root.stubbornPid = -1;
                            bgCmd.exec(["python3", Theme.script("background-apps.py"), "kill", String(bgItem.modelData.pid)]);
                        }
                    }
                    IconButton {
                        visible: !bgItem.stubborn
                        icon: "close"
                        danger: true
                        onClicked: {
                            root.stubbornPid = bgItem.modelData.pid;
                            bgCmd.exec(["python3", Theme.script("background-apps.py"), "stop", String(bgItem.modelData.pid)]);
                        }
                    }
                }
            }
        }
        UiText {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            visible: root.bgMessage !== ""
            text: root.bgMessage
            muted: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
    }
}
