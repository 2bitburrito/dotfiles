import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "omarchy.workspaces"

  IpcHandler {
    target: "hpalmer.workspace-debug-" + root.screenName
    function state(): string { return root.workspaceDebugState("") }
  }

  function workspaceDebugState(payload) {
    return JSON.stringify({
      screen: screenName,
      monitors: Hyprland.monitors.values.map(function(m) {
        return { name: m.name, active: m.activeWorkspace ? m.activeWorkspace.id : null }
      }),
      workspaces: Hyprland.workspaces.values.map(function(w) {
        return { id: w.id, monitor: w.monitor ? w.monitor.name : null, active: w.active }
      })
    })
  }

  // A workspace move can change both monitors' active workspaces without a
  // workspacev2 event. Re-query after the move instead of keeping stale pills.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "moveworkspacev2") workspaceMoveRefresh.restart()
    }
  }

  Timer {
    id: workspaceMoveRefresh
    interval: 50
    onTriggered: {
      Hyprland.refreshMonitors()
      Hyprland.refreshWorkspaces()
    }
  }

  readonly property var hostWindow: root.QsWindow.window
  readonly property string screenName: hostWindow && hostWindow.screen ? hostWindow.screen.name : ""
  readonly property var monitor: {
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) {
      if (monitors[i].name === screenName) return monitors[i]
    }
    return null
  }
  readonly property bool monitorFocused: Hyprland.focusedMonitor !== null && Hyprland.focusedMonitor.name === screenName
  readonly property string monitorLabel: {
    if (screenName.indexOf("eDP") === 0) return "Laptop"
    var description = monitor ? String(monitor.description || "") : ""
    if (/dell/i.test(description)) return "Dell"
    if (/giga/i.test(description)) return "Home"
    return screenName
  }

  function workspaceTooltip(workspace) {
    if (!workspace) return ""
    var owner = workspace.monitor
    var ownerName = owner ? owner.name : "Unassigned"
    if (owner && owner.name.indexOf("eDP") === 0) ownerName = "Laptop"
    else if (owner && /dell/i.test(String(owner.description || ""))) ownerName = "Dell"
    else if (owner && /giga/i.test(String(owner.description || ""))) ownerName = "Home"
    var lines = ["Workspace " + workspace.id + " — " + ownerName]
    if (owner && owner.name !== screenName) lines.push("Click to switch to the other monitor")
    var windows = workspace.toplevels.values
    for (var i = 0; i < windows.length; i++) {
      lines.push(windows[i].title || windows[i].appId || "Window")
    }
    if (!windows.length) lines.push("No windows")
    return lines.join("\n")
  }

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }

    return null
  }

  function workspaceIds() {
    var ids = [1, 2, 3, 4, 5]
    var values = Hyprland.workspaces.values

    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id > 5 && values[i].monitor && values[i].monitor.name === screenName) ids.push(id)
    }

    ids.sort(function(left, right) { return left - right })
    return ids
  }

  function focusWorkspace(id) {
    if (!root.bar) return
    root.bar.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + id + "\" })"))
  }

  readonly property real trailingGap: Style.space(6)
  readonly property color pillAccent: Color.accent

  // Reserve one expanded pill even during focus transitions, so the centred
  // group and its monitor indicator never shift as active workspaces change.
  implicitWidth: (root.vertical ? grid.implicitWidth
    : Style.space(18 + root.workspaceIds().length * 35 + 30)) + trailingGap * 2
  implicitHeight: root.vertical ? grid.implicitHeight + trailingGap * 2 : root.barSize

  Rectangle {
    anchors.fill: parent
    anchors.topMargin: root.vertical ? 0 : Style.space(3)
    anchors.bottomMargin: root.vertical ? 0 : Style.space(3)
    radius: Math.min(width, height) / 2
    color: Color.background
    border.width: 1
    border.color: Util.alpha(Color.foreground, 0.15)
  }

  GridLayout {
    id: grid
    anchors.verticalCenter: parent.verticalCenter
    anchors.horizontalCenter: root.vertical ? parent.horizontalCenter : undefined
    anchors.left: root.vertical ? undefined : parent.left
    anchors.leftMargin: root.trailingGap
    columns: root.vertical ? 1 : root.workspaceIds().length + 1
    columnSpacing: root.vertical ? 0 : Style.space(5)
    rowSpacing: root.vertical ? Style.space(5) : 0

    WidgetButton {
      bar: root.bar
      text: root.monitorFocused ? "●" : "○"
      foreground: root.monitorFocused ? root.pillAccent : Color.muted
      fixedWidth: Style.space(18)
      fixedHeight: root.barSize - Style.space(12)
      tooltipText: root.monitorLabel + " (" + root.screenName + ")\n"
        + (root.monitorFocused ? "Keyboard focus is here" : "Click to focus this monitor")
        + "\nSuper+N: next monitor · Super+Tab: local workspaces"
      onPressed: function() {
        if (root.bar && root.screenName)
          root.bar.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = " + JSON.stringify(root.screenName) + " })"))
      }
    }

    Repeater {
      model: root.workspaceIds()

      WidgetButton {
        required property int modelData

        readonly property var workspace: root.workspaceById(modelData)
        readonly property bool occupied: workspace !== null && workspace.toplevels.values.length > 0
        readonly property bool onOtherMonitor: workspace !== null && workspace.monitor !== null && workspace.monitor.name !== root.screenName
        readonly property bool focused: workspace !== null && !onOtherMonitor && workspace.active

        bar: root.bar
        // Show only the active workspace number; other pills stay uncluttered.
        text: focused ? String(modelData) : ""
        keepSpace: true
        foreground: Color.background
        tooltipText: workspace ? root.workspaceTooltip(workspace) : "Workspace " + modelData + " — empty\nClick to open on " + root.monitorLabel
        opacity: 1
        horizontalMargin: 6
        verticalPadding: 6
        fixedWidth: root.vertical ? root.barSize - Style.space(18) : Style.space(focused ? 60 : 30)
        fixedHeight: root.vertical ? Style.space(focused ? 46 : 30) : root.barSize - Style.space(18)
        Rectangle {
          anchors.fill: parent
          z: -1
          radius: Math.min(width, height) / 2
          color: parent.focused ? root.pillAccent
            : parent.onOtherMonitor ? "transparent"
            : Util.alpha(Color.foreground, parent.occupied ? 0.32 : 0.12)
          border.width: parent.onOtherMonitor ? 1 : 0
          border.color: root.pillAccent
          Behavior on color { ColorAnimation { duration: 150 } }
        }
        onPressed: function() { root.focusWorkspace(modelData) }
      }
    }
  }
}
