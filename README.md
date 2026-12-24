# Sleep & Lock for Omarchy

Control idle timers and laptop lid actions from the moon icon in the Omarchy bar. Choose different sleep times for battery and external power, keep a docked laptop awake, or turn off the screen while leaving a job running.

**Version 2.0.1** · Community plugin · Tested on Omarchy 4.6.1-1 · Plugin ID `minimac.sleep`

> [!WARNING]
> Automatic shutdown can discard unsaved work. Leave **Shut down** at **Never** unless you want the computer to power off unattended. Check the lid action on battery before putting a laptop in a bag.

## Install

Use an Omarchy installation with the Quickshell bar, Lua bindings, systemd-logind, Bash and jq. The locked screen-off control also requires a compatible lock screen such as Lock Screen Explorer. Node.js is only needed for tests.

```bash
omarchy plugin add https://github.com/justinsanch/omarchy-sleep-lock.git --enable
```

If the moon icon is missing, run `omarchy bar put minimac.sleep --section right`. Click the icon to open the panel. Changes save immediately. New plugin timers default to **Never**. Existing Omarchy settings remain in effect.

### Optional laptop lid shortcut

The system handles lid power actions. To also choose whether to lock when the laptop stays awake, add this block **once** to `~/.config/hypr/bindings.lua`. If you already handle the lid switch, merge the actions into your existing binding. Skip this step on desktops.

```lua
-- Sleep & Lock
local lid = os.getenv("HOME") .. "/.config/omarchy/plugins/minimac.sleep/bin/sleep-lock"
o.rebind("switch:on:Lid Switch", nil,
  "if [ -x '" .. lid .. "' ]; then '" .. lid .. "' closed; else omarchy-system-lid-close; fi", { locked = true })
```

Run `hyprctl reload` and check `hyprctl configerrors`. The snippet assumes the default config directory. Without it, Omarchy uses its normal lid locking behavior.

## Choose your timers

| Panel section | How it works |
| --- | --- |
| Keep awake | Blocks Omarchy’s idle screensaver and auto-lock, plus the plugin’s idle actions. A manually locked screen can still go dark. Lid actions remain active. |
| Unlocked, idle | Screensaver and Lock apply to both power sources. Screen off and Sleep have separate battery and plugged-in settings. Turning off the screen alone leaves the session unlocked. |
| Locked | Sleep and Shut down count from detected inactivity while locked. The lock screen manages its own display timer. |
| Lid closed | Choose Sleep, Stay awake, Shut down or, when available without an authorization challenge, Hibernate. A connected monitor takes priority in the plugin’s lid controls. |

**Example.** Set Lock to 5 minutes and Locked → Sleep on battery to 15 minutes. Leave plugged-in sleep and both shutdown timers at Never. After about 20 minutes away on battery, the laptop sleeps. On external power it stays locked and awake.

- Locking replaces the unlocked timers. An unlocked sleep time longer than the lock time usually won’t run.
- The earlier locked action wins. Sleep wins a tie, even if both deadlines have passed. A sleeping laptop does not wake to shut down.
- The service detects idle after 30 seconds and checks every 10 seconds. It retries blocked actions after a minute. Keep awake blocks actions while enabled. Elapsed idle time can still count.
- Apps that inhibit idle can delay actions. The plugin skips timed sleep and shutdown during detected pacman, yay or paru activity and when the lid is closed without an external display.
- Omarchy handles locking before suspend. Passwordless login and external display detection can change lid behavior. Test your dock with work saved.

## Permissions and stored settings

The plugin runs inside your desktop session. It makes no network requests. **Lid power settings are system-wide** and persist after disabling the plugin. Saving or resetting them may prompt for authorization through polkit. The helper uses noninteractive sudo when already available.

| Location | Contents |
| --- | --- |
| `~/.config/omarchy/shell.json` | Omarchy screensaver and lock delays |
| `~/.config/omarchy/sleep-lock.json` | Per-source timers and lid lock preferences |
| `/etc/systemd/logind.conf.d/90-sleep-lock.conf` | Lid power actions, applied by reloading systemd-logind |

Keep awake uses Omarchy’s shared idle toggle. The locked display delay is saved by the lock screen.

## Troubleshooting

Run these read-only checks from an Omarchy session.

```bash
~/.config/omarchy/plugins/minimac.sleep/bin/sleep-lock status | jq
omarchy-shell minimac.sleep.timers status | jq
omarchy-shell idle status | jq
```

- **No timers running** — `wanted: false` is normal when all four per-source timers are disabled. Check Keep awake and `appInhibitors`.
- **Lid setting overridden** — inspect `systemd-analyze cat-config systemd/logind.conf` for a later override.
- **Reload failed** — the file changed on disk, but the running service may still use old values. Check `journalctl -u systemd-logind -n 30`, resolve the error, run `sudo systemctl reload systemd-logind` and verify the first status command before closing the lid.
- **Hibernate missing** — the plugin only offers it when logind reports `CanHibernate=yes`. It does not configure hibernation.

## Update or remove

Update a Git installation with `omarchy plugin update minimac.sleep`.

Before removal, click **Reset lid, sleep and shut down** to remove the system override and local plugin preferences. Restore the shared screensaver, lock, Keep awake and locked display settings separately if desired. Remove the optional Lua block, run `hyprctl reload`, then run `omarchy plugin remove minimac.sleep`.

## Development

From the repository root, run the manifest validator and the isolated test suite.

```bash
omarchy plugin validate "$PWD"
./tests/run
```

The tests use temporary settings and stand-ins for power actions and privileged commands. They exercise the Bash helper and JavaScript timer decisions. They do not verify real suspend, docking or firmware behavior.

### Changes in 2.0.1

Sleep wins tied deadlines. The panel explains independent lock-screen blanking, distinguishes a failed logind reload from a failed write, and only offers hibernation when the helper can select it.
