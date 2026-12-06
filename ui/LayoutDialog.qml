import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "components"

Dialog {
    id: dialog
    required property var service
    readonly property var palette: service.theme
    modal: true
    title: "Desktop layout"
    width: Math.min(760, parent ? parent.width - 32 : 760)
    height: Math.min(650, parent ? parent.height - 32 : 650)
    padding: 18

    property string profileName: "default"
    property string mode: "grid"
    property int snap: 16
    property var draft: ({})
    property var monitors: []
    property string selectedMonitor: ""
    property string statusText: "Drag widgets to position them, or choose Auto arrange."
    property bool loading: false

    function seedDraft() {
        let next = {}
        service.widgets.forEach(function(widget, index) {
            const col = index % 2
            const row = Math.floor(index / 2)
            next[widget.name] = {
                monitor: monitors.length ? (monitors.find(m => m.focused) || monitors[0]).name : "",
                x: 0.04 + col * 0.48,
                y: 0.05 + row * 0.28,
                width: Number(widget.layout_width || 360),
                height: Number(widget.layout_height || 220),
                order: index
            }
        })
        draft = next
    }

    function loadProfile() {
        profileProcess.exec(["python3", Quickshell.shellDir + "/scripts/layoutctl.py",
                             "get", profileName])
    }

    function autoArrange() {
        arrangeProcess.exec(["python3", Quickshell.shellDir + "/scripts/layoutctl.py",
                             "arrange", profileName, mode, JSON.stringify(service.widgets)])
    }

    function saveProfile() {
        saveProcess.exec(["python3", Quickshell.shellDir + "/scripts/layoutctl.py",
                          "save", profileName,
                          JSON.stringify({mode: mode, snap: snap, widgets: draft})])
    }

    background: Rectangle {
        color: dialog.palette.background
        radius: Number(dialog.palette.corner_radius || 0)
        border.width: 1
        border.color: dialog.palette.muted
    }

    header: Label {
        text: "Desktop layout manager"
        color: dialog.palette.foreground
        font.pixelSize: 20
        font.weight: Font.DemiBold
        padding: 16
    }

    contentItem: ColumnLayout {
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            TextField {
                Layout.fillWidth: true
                text: dialog.profileName
                placeholderText: "Layout profile name"
                color: dialog.palette.foreground
                onTextEdited: dialog.profileName = text
            }
            ThemeComboBox {
                Layout.preferredWidth: 125
                themePalette: dialog.palette
                model: ["Grid", "Stack", "Freeform"]
                currentIndex: dialog.mode === "stack" ? 1 : dialog.mode === "freeform" ? 2 : 0
                onActivated: dialog.mode = ["grid", "stack", "freeform"][currentIndex]
            }
            ThemeComboBox {
                Layout.preferredWidth: 150
                themePalette: dialog.palette
                model: dialog.monitors.map(m => m.name)
                currentIndex: Math.max(0, dialog.monitors.findIndex(m => m.name === dialog.selectedMonitor))
                onActivated: dialog.selectedMonitor = dialog.monitors[currentIndex].name
            }
            ThemeComboBox {
                Layout.preferredWidth: 90
                themePalette: dialog.palette
                model: ["8 px", "16 px", "24 px", "32 px"]
                currentIndex: [8, 16, 24, 32].indexOf(dialog.snap) < 0 ? 1 : [8,16,24,32].indexOf(dialog.snap)
                onActivated: dialog.snap = [8, 16, 24, 32][currentIndex]
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: dialog.monitors.length
                    ? dialog.monitors.length + " monitor(s): " + dialog.monitors.map(m => m.name).join(", ")
                    : "No monitor information available"
                color: dialog.palette.dark_foreground
                elide: Text.ElideRight
            }
            ThemedButton {
                themeColors: dialog.palette
                text: "Load"
                onClicked: dialog.loadProfile()
            }
            ThemedButton {
                themeColors: dialog.palette
                text: "Auto arrange"
                onClicked: dialog.autoArrange()
            }
            ThemedButton {
                themeColors: dialog.palette
                accent: true
                text: "Save"
                onClicked: dialog.saveProfile()
            }
        }

        Rectangle {
            id: canvas
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: dialog.palette.dark_background
            border.width: 1
            border.color: dialog.palette.muted
            clip: true

            Label {
                anchors.centerIn: parent
                visible: dialog.service.widgets.length === 0
                text: "No widgets discovered yet"
                color: dialog.palette.dark_foreground
            }

            Repeater {
                model: dialog.service.widgets
                delegate: Rectangle {
                    id: widgetTile
                    required property var modelData
                    required property int index
                    property var itemLayout: dialog.draft[modelData.name] || ({
                        x: 0.04 + (index % 2) * 0.48,
                        y: 0.05 + Math.floor(index / 2) * 0.28,
                        width: 360, height: 220
                    })
                    width: Math.max(112, Math.min(canvas.width * 0.46, canvas.width * Number(itemLayout.width || 360) / 1400))
                    height: 58
                    x: Math.max(0, Math.min(canvas.width - width, Number(itemLayout.x || 0) * canvas.width))
                    y: Math.max(0, Math.min(canvas.height - height, Number(itemLayout.y || 0) * canvas.height))
                    radius: 8
                    color: dialog.palette.selection
                    border.width: 1
                    border.color: dialog.palette.accent

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 12
                        spacing: 3
                        Label {
                            width: parent.width
                            text: widgetTile.modelData.label || widgetTile.modelData.name
                            color: dialog.palette.foreground
                            font.bold: true
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                        }
                        Label {
                            width: parent.width
                            text: widgetTile.modelData.running ? "RUNNING · DRAG TO MOVE" : "STOPPED · DRAG TO PLACE"
                            color: dialog.palette.dark_foreground
                            font.pixelSize: 9
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.SizeAllCursor
                        drag.target: widgetTile
                        drag.minimumX: 0
                        drag.minimumY: 0
                        drag.maximumX: canvas.width - widgetTile.width
                        drag.maximumY: canvas.height - widgetTile.height
                        onReleased: {
                            const next = Object.assign({}, dialog.draft)
                            const old = Object.assign({}, next[widgetTile.modelData.name] || {})
                            old.x = widgetTile.x / Math.max(1, canvas.width)
                            old.y = widgetTile.y / Math.max(1, canvas.height)
                            old.monitor = dialog.selectedMonitor
                            next[widgetTile.modelData.name] = old
                            dialog.draft = next
                        }
                    }
                }
            }
        }

        Label {
            Layout.fillWidth: true
            text: dialog.statusText
            color: dialog.palette.dark_foreground
            wrapMode: Text.WordWrap
            font.pixelSize: 11
        }
    }

    footer: DialogButtonBox {
        alignment: Qt.AlignRight
        ThemedButton {
            themeColors: dialog.palette
            text: "Close"
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
        }
    }

    Process {
        id: monitorProcess
        command: ["python3", Quickshell.shellDir + "/scripts/layoutctl.py", "monitors"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    dialog.monitors = JSON.parse(this.text).monitors || []
                    dialog.selectedMonitor = dialog.monitors.length
                        ? (dialog.monitors.find(m => m.focused) || dialog.monitors[0]).name : ""
                    dialog.loadProfile()
                } catch (error) {
                    dialog.statusText = "Monitor detection failed: " + error
                }
            }
        }
    }
    Process {
        id: profileProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(this.text)
                    const profile = result.profile || {}
                    dialog.mode = profile.mode || "grid"
                    dialog.snap = Number(profile.snap || 16)
                    dialog.draft = profile.widgets || {}
                    dialog.statusText = "Loaded profile: " + dialog.profileName
                } catch (error) { dialog.statusText = "Could not load profile: " + error }
            }
        }
    }
    Process {
        id: arrangeProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(this.text)
                    if (result.error) throw new Error(result.error)
                    dialog.draft = result.profile.widgets || {}
                    dialog.statusText = "Auto-arranged. Review positions and save the profile."
                } catch (error) { dialog.statusText = "Auto arrange failed: " + error }
            }
        }
    }
    Process {
        id: saveProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(this.text)
                    dialog.statusText = result.error || ("Saved " + result.widgets + " widget positions.")
                } catch (error) { dialog.statusText = "Save failed: " + error }
            }
        }
    }

    onOpened: {
        monitorProcess.running = true
    }
}
