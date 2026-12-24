import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One card for when the screen turns off, locks, sleeps and shuts down.
// bin/sleep-lock reads and writes the settings; this only shows what it
// reports, so the card never claims a choice that did not take. Service.qml
// runs the timers.
BarWidget {
  id: root
  moduleName: "minimac.sleep"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string tool: decodeURIComponent(String(Qt.resolvedUrl("bin/sleep-lock")).replace(/^file:\/\//, ""))
  readonly property var sources: ["battery", "plugged"]
  readonly property int fieldWidth: Style.space(116)
  readonly property int fieldGap: Style.space(8)

  property bool appearance: false
  property bool popupOpen: false
  property var info: null
  property string message: ""
  readonly property bool busy: writer.running

  function close() { popupOpen = false }
  property bool explorerPresent: false
  onAppearanceChanged: {
    scroll.contentY = 0
    if (appearance && !dependency.running) dependency.running = true
    if (!appearance) explorerPresent = false
  }
  // Check before resolving the external QML imports. Timers remain independent.
  Process {
    id: dependency
    command: [root.tool, "check-explorer"]
    onExited: function(code) { root.explorerPresent = root.appearance && code === 0 }
  }
  function refresh() { if (!reader.running) reader.running = true }
  function write(args) {
    if (busy) return
    message = ""
    writer.command = [tool].concat(args)
    writer.running = true
  }

  onPopupOpenChanged: if (popupOpen) { message = ""; refresh() } else appearance = false

  // omarchy-shell minimac.sleep toggle
  IpcHandler {
    target: "minimac.sleep"
    function customize(): void { root.popupOpen = true; root.appearance = true }
    function dismiss(): void { root.close() }
    function toggle(): void { root.popupOpen = !root.popupOpen }
  }

  Process {
    id: explorer
    command: ["omarchy-shell", "lock", "exploreFull"]
  }
  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: reader
    command: [root.tool, "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.info = JSON.parse(text) } catch (e) { root.info = null }
      }
    }
  }

  Process {
    id: writer
    onExited: function(code) {
      root.message = code === 0 ? "" : code === 3 ? "overridden" : code === 5 ? "reloadFailed" : "failed"
      root.refresh()
    }
  }

  // Power, monitors and other settings pages can change things meanwhile.
  Timer {
    interval: 3000
    repeat: true
    running: root.popupOpen && !root.busy && !root.appearance
    onTriggered: root.refresh()
  }

  function duration(s) {
    if (s === 0) return strings.t("never")
    if (s % 3600 === 0) return strings.t("hours").arg(Commons.I18n.formatNumber(s / 3600))
    if (s % 60 === 0) return strings.t("minutes").arg(Commons.I18n.formatNumber(s / 60))
    return strings.t("seconds").arg(Commons.I18n.formatNumber(s))
  }
  // The usual steps, plus whatever is set now if it is not one of them.
  function times(steps, current) {
    var list = steps.slice()
    if (current > 0 && list.indexOf(current) < 0) list.push(current)
    list.sort(function(a, b) { return a - b })
    return list.concat([0]).map(function(s) { return { value: String(s), label: duration(s) } })
  }
  readonly property var minuteSteps: [60, 120, 300, 600, 900, 1200, 1800, 2700, 3600, 7200, 14400]
  readonly property var blankSteps: [5, 10, 30, 60, 120, 300, 600, 1800]

  function lidOptions() {
    var list = ["suspend", "ignore", "poweroff"]
    if (info && info.hibernate) list.push("hibernate")
    return list.map(function(v) { return { value: v, label: strings.t(v) } })
  }
  function at(state, action, source) { return info ? info.timers[state][action][source] : 0 }
  function anySource(test) { return !!info && sources.some(test) }

  readonly property bool unlockedUnreached: anySource(function(p) {
    var lock = info.timers.lock
    return lock > 0 && (at("unlocked", "sleep", p) >= lock || at("unlocked", "screenOff", p) >= lock)
  })
  readonly property bool shutdownSet: anySource(function(p) { return at("locked", "shutdown", p) > 0 })
  readonly property bool shutdownUnreached: anySource(function(p) {
    var nap = at("locked", "sleep", p), off = at("locked", "shutdown", p)
    return nap > 0 && off >= nap
  })

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F0904}"
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) { root.popupOpen = !root.popupOpen }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.WordWrap
  }
  component Note: Label {
    opacity: 0.65
    width: parent ? parent.width : 0
    font.pixelSize: Style.font.caption
  }
  component Line: Rectangle {
    width: parent ? parent.width : 0
    height: 1
    color: Commons.Color.popups.text
    opacity: 0.12
  }

  // Dropdown overwrites its own value on a pick, so put back what is really
  // set each time the settings are read.
  component Pick: Dropdown {
    id: pick
    required property string current
    property var args: []
    showLabel: false
    width: root.fieldWidth
    height: implicitHeight
    value: current
    onChanged: function(picked) { if (picked !== current) root.write(args.concat([picked])) }
    Connections {
      target: root
      function onInfoChanged() { pick.value = pick.current }
    }
  }

  // A setting that is the same on battery and plugged in.
  component SharedRow: Item {
    id: shared
    property string label
    property string name
    property var steps: root.minuteSteps
    readonly property int seconds: root.info ? root.info.timers[name] : 0
    width: parent ? parent.width : 0
    height: sharedPick.height
    Label { anchors.verticalCenter: parent.verticalCenter; text: shared.label }
    Pick {
      id: sharedPick
      anchors.right: parent.right
      width: root.fieldWidth * 2 + root.fieldGap
      current: String(shared.seconds)
      options: root.times(shared.steps, shared.seconds)
      args: ["timer", shared.name]
    }
  }

  // A setting with one time for battery and one for plugged in.
  component SplitRow: Item {
    id: split
    property string label
    property string group
    property string action
    width: parent ? parent.width : 0
    height: splitFields.height
    Label { anchors.verticalCenter: parent.verticalCenter; text: split.label }
    Row {
      id: splitFields
      anchors.right: parent.right
      spacing: root.fieldGap
      Repeater {
        model: root.sources
        delegate: Pick {
          required property string modelData
          readonly property int seconds: root.at(split.group, split.action, modelData)
          current: String(seconds)
          options: root.times(root.minuteSteps, seconds)
          args: ["timer", split.group + "." + split.action + "." + modelData]
        }
      }
    }
  }

  // The section name, with the two column names over the fields.
  component Heading: Item {
    id: heading
    property string label
    property bool columns: true
    width: parent ? parent.width : 0
    height: headingLabel.implicitHeight
    Label { id: headingLabel; text: heading.label; font.bold: true }
    Row {
      visible: heading.columns
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      spacing: root.fieldGap
      Repeater {
        model: root.sources
        delegate: Label {
          required property string modelData
          readonly property bool now: !!root.info && (root.info.now === "monitor" ? false : root.info.now === modelData)
          width: root.fieldWidth
          text: strings.t(modelData)
          font.pixelSize: Style.font.caption
          color: now ? Commons.Color.accent : Commons.Color.popups.text
          opacity: now ? 1 : 0.65
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(440))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Flickable {
      id: scroll
      anchors.fill: parent
      contentHeight: column.implicitHeight
      interactive: contentHeight > height
      clip: interactive
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: column
        width: parent.width
        spacing: Style.space(8)

        Row {
          width: parent.width
          spacing: Style.space(8)
          Repeater {
            model: ["title", "appearance"]
            delegate: Button {
              required property int index
              required property string modelData
              width: (parent.width - parent.spacing) / 2
              text: strings.t(modelData)
              foreground: Commons.Color.popups.text
              selected: root.appearance === (index === 1)
              bordered: true
              onClicked: { root.appearance = index === 1; if (!root.appearance) root.refresh() }
            }
          }
        }
        Loader {
          id: customization
          width: parent.width
          active: root.popupOpen && root.appearance && root.explorerPresent
          visible: active
          source: "LockScreen.qml"
          onLoaded: item.openExplorer.connect(function() { root.close(); explorer.running = true })
        }
        Note { visible: root.appearance && !dependency.running && (!root.explorerPresent || customization.status === Loader.Error); text: strings.t("unavailable") }
        Label { visible: !root.appearance && !root.info; text: strings.t("unreadable"); width: parent.width }

        Column {
          visible: !!root.info && !root.appearance
          width: parent.width
          spacing: Style.space(8)

          Item {
            width: parent.width
            height: awakeSwitch.implicitHeight
            Label { anchors.verticalCenter: parent.verticalCenter; text: strings.t("awake") }
            ToggleSwitch {
              id: awakeSwitch
              anchors.right: parent.right
              cursorRing: false
              checked: !!root.info && root.info.awake
              busy: root.busy
              foreground: Commons.Color.popups.text
              onToggled: root.write(["awake", checked ? "off" : "on"])
            }
          }
          Note { text: strings.t("awakeNote") }

          Line {}
          Heading { label: strings.t("unlocked") }
          SharedRow { label: strings.t("screensaver"); name: "screensaver" }
          SharedRow { label: strings.t("lockAfter"); name: "lock" }
          SplitRow { label: strings.t("screenOff"); group: "unlocked"; action: "screenOff" }
          SplitRow { label: strings.t("sleep"); group: "unlocked"; action: "sleep" }
          Note { text: strings.t(root.unlockedUnreached ? "note.unreached" : "note.sleepLocks") }

          Line {}
          Heading { label: strings.t("locked") }
          SharedRow {
            visible: !!root.info && root.info.timers.blank >= 0
            label: strings.t("screenOff"); name: "blank"; steps: root.blankSteps
          }
          SplitRow { label: strings.t("sleep"); group: "locked"; action: "sleep" }
          SplitRow { label: strings.t("shutdown"); group: "locked"; action: "shutdown" }
          Note {
            visible: root.shutdownSet
            text: strings.t("note.shutdown")
          }

          Note { visible: root.shutdownUnreached; text: strings.t("note.shutdownUnreached") }

          Line {}
          Heading { label: strings.t("lid"); columns: false }
          Repeater {
            model: ["battery", "plugged", "monitor"]
            delegate: Item {
              id: lidRow
              required property string modelData
              readonly property string action: root.info ? root.info.action[modelData] : ""
              width: parent.width
              height: lidPick.height
              Label {
                anchors.verticalCenter: parent.verticalCenter
                text: strings.t(lidRow.modelData)
                color: !!root.info && root.info.now === lidRow.modelData ? Commons.Color.accent : Commons.Color.popups.text
              }
              Pick {
                id: lidPick
                anchors.right: parent.right
                anchors.rightMargin: root.fieldWidth + root.fieldGap
                width: root.fieldWidth + Style.space(14)
                current: lidRow.action
                options: root.lidOptions()
                args: ["set", lidRow.modelData]
              }
              // Sleep and hibernate always lock, so only staying awake has a choice.
              Row {
                visible: lidRow.action !== "poweroff"
                x: parent.width - root.fieldWidth
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)
                opacity: lidRow.action === "ignore" ? 1 : 0.5
                ToggleSwitch {
                  anchors.verticalCenter: parent.verticalCenter
                  cursorRing: false
                  interactive: lidRow.action === "ignore"
                  checked: !interactive || (!!root.info && root.info.lock[lidRow.modelData])
                  busy: root.busy
                  foreground: Commons.Color.popups.text
                  onToggled: root.write(["lock", lidRow.modelData, checked ? "off" : "on"])
                }
                Label { anchors.verticalCenter: parent.verticalCenter; text: strings.t("lock") }
              }
            }
          }
          Note { visible: !!root.info && root.info.action.battery === "ignore"; text: strings.t("note.lidBattery") }
          Note { visible: !!root.info && !root.info.bound; opacity: 1; color: Commons.Color.urgent; text: strings.t("bindingMissing") }

          Item {
            visible: (!!root.info && root.info.custom) || root.busy || root.message !== ""
            width: parent.width
            height: Math.max(resetButton.implicitHeight, resultMessage.implicitHeight)
            Label {
              id: resultMessage
              anchors.left: parent.left
              anchors.right: resetButton.visible ? resetButton.left : parent.right
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              text: root.busy ? strings.t("saving") : root.message !== "" ? strings.t(root.message) : ""
              color: root.message !== "" && !root.busy ? Commons.Color.urgent : Commons.Color.popups.text
            }
            Button {
              id: resetButton
              anchors.right: parent.right
              visible: !!root.info && root.info.custom
              text: strings.t("reset")
              bordered: true
              foreground: Commons.Color.popups.text
              onClicked: root.write(["reset"])
            }
          }
        }
      }
    }
  }
}
