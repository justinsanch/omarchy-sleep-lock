import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import "Timers.js" as Timers

// Runs the idle timers Omarchy has no setting for: screen off and sleep while
// unlocked, sleep and shut down while locked. Omarchy keeps the screensaver and
// lock timers. bin/sleep-lock makes the last check before anything happens.
Item {
  id: root
  readonly property int idleAfter: 30
  readonly property string tool: decodeURIComponent(String(Qt.resolvedUrl("bin/sleep-lock")).replace(/^file:\/\//, ""))

  property var config: ({})
  readonly property bool wanted: Timers.any(config)
  property double idleSince: 0
  property double lockedSince: 0
  property double lastTick: 0
  property double notBefore: 0
  property bool dark: false

  readonly property bool locked: lockedSince > 0

  function wake() {
    if (!dark) return
    dark = false
    Quickshell.execDetached(["omarchy-system-wake"])
  }

  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/sleep-lock.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.config = JSON.parse(text()).timers || ({}) } catch (e) { root.config = ({}) }
    }
    onLoadFailed: root.config = ({})
  }

  IdleMonitor {
    id: monitor
    enabled: root.wanted
    timeout: root.idleAfter
    respectInhibitors: true
    onIsIdleChanged: {
      root.idleSince = isIdle ? Date.now() - root.idleAfter * 1000 : 0
      root.lastTick = Date.now()
      root.lockedSince = 0
      if (!isIdle) root.wake()
    }
  }
  onWantedChanged: if (!wanted) { idleSince = 0; wake() }

  Timer {
    interval: 10000
    repeat: true
    running: root.wanted && root.idleSince > 0
    onTriggered: {
      var now = Date.now()
      // A gap means the laptop slept. Start over, or it would go straight back.
      if (now - root.lastTick > 40000 || now < root.lastTick) root.idleSince = now
      root.lastTick = now
      if (now >= root.notBefore && !runner.running && !lockProbe.running) lockProbe.running = true
    }
  }

  // Which timers count depends on the lock, and Omarchy tells only bars about
  // it, so ask the lock screen. No clear answer means do nothing this time.
  Process {
    id: lockProbe
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: StdioCollector {
      onStreamFinished: {
        var answer = text.trim()
        if (!root.idleSince || (answer !== "true" && answer !== "false")) return
        var now = Date.now()
        if (answer === "false") root.lockedSince = 0
        else if (!root.lockedSince) root.lockedSince = now
        // The lock screen owns the display, including waking it.
        if (root.locked) root.dark = false
        root.check(now)
      }
    }
  }

  function check(now) {
    var action = Timers.due(config, {
      now: now, idleSince: idleSince, lockedSince: lockedSince,
      battery: UPower.onBattery, dark: dark
    })
    if (action === "" || runner.running) return
    runner.action = action
    runner.command = [tool, "act", action]
    runner.running = true
  }

  Process {
    id: runner
    property string action: ""
    onExited: function(code) {
      // Something is keeping the laptop awake, or it failed: ask again in a minute.
      if (code !== 0) root.notBefore = Date.now() + 60000
      else if (action === "screen-off" && !root.locked) {
        root.dark = true
        if (!monitor.isIdle) root.wake()
      }
      else root.notBefore = Date.now() + 60000
    }
  }

  IpcHandler {
    target: "minimac.sleep.timers"
    function status(): string {
      return JSON.stringify({ wanted: root.wanted, locked: root.locked, idle: monitor.isIdle,
        idleSince: root.idleSince, lockedSince: root.lockedSince, dark: root.dark,
        battery: UPower.onBattery, config: root.config })
    }
  }
}
