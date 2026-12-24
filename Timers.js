// Which idle timer is due. Times are seconds, 0 means never. `config` is the
// "timers" object of sleep-lock.json: { unlocked: { screenOff, sleep },
// locked: { sleep, shutdown } }, each { battery, plugged }.
function seconds(config, state, action, source) {
  var a = config && config[state] && config[state][action]
  var n = Number(a && a[source])
  return isFinite(n) && n >= 60 ? n : 0
}

// s: { now, idleSince, lockedSince, battery, dark } with times in ms, 0 = not.
function due(config, s) {
  if (!s.idleSince) return ""
  var source = s.battery ? "battery" : "plugged"
  if (s.lockedSince) {
    // The locked clock starts at the lock, not when the user walked away.
    var locked = (s.now - Math.max(s.idleSince, s.lockedSince)) / 1000
    var off = seconds(config, "locked", "shutdown", source)
    var nap = seconds(config, "locked", "sleep", source)
    // Honor the earlier deadline even after a delayed check. Sleep wins ties.
    if (off && (!nap || off < nap) && locked >= off) return "shutdown"
    return nap && locked >= nap ? "sleep" : ""
  }
  var idle = (s.now - s.idleSince) / 1000
  var sleep = seconds(config, "unlocked", "sleep", source)
  if (sleep && idle >= sleep) return "sleep"
  var dark = seconds(config, "unlocked", "screenOff", source)
  return dark && !s.dark && idle >= dark ? "screen-off" : ""
}

function any(config) {
  return ["battery", "plugged"].some(function(p) {
    return seconds(config, "unlocked", "screenOff", p) || seconds(config, "unlocked", "sleep", p)
      || seconds(config, "locked", "sleep", p) || seconds(config, "locked", "shutdown", p)
  })
}

if (typeof module !== "undefined") module.exports = { due: due, any: any }
