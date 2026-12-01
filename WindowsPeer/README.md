# Bolt Windows Peer preview

This optional foreground process accepts only two confirmed actions on the PC: open Calculator or open Notepad. It cannot run commands, send keyboard input, browse files, install apps, change settings, or stream the desktop. It refuses launches while a detected game or game client is running, or if it cannot verify activity. No background startup service is installed. The peer refuses to start as Administrator. If Windows asks for elevation, complete that specific approval at the PC; Bolt does not send passwords or act on the secure desktop.

1. In a regular PowerShell session on Windows, keep the pairing file in your own profile:
   ```powershell
   $d = Join-Path $env:LOCALAPPDATA 'BoltPeer'
   New-Item -ItemType Directory -Path $d -Force | Out-Null
   $f = Join-Path $d 'pairing.key'
   python .\bolt_peer.py --key-file $f --init-key
   python .\bolt_peer.py --key-file $f
   ```
2. Keep the peer bound to loopback. Only for a private, authenticated Tailscale network you administer, use **Tailscale Serve** to forward HTTPS to `127.0.0.1:48771`. Do not forward a public router port, expose the loopback service directly, enable **Funnel**, or disable TLS checks. Follow [Tailscale Serve's current instructions](https://tailscale.com/docs/reference/tailscale-cli/serve) for your installation. If private HTTPS is not already enabled, note that [certificate issuance can publish the host DNS name](https://tailscale.com/docs/how-to/set-up-https-certificates); decide privately before enabling it.
3. On the iPhone, connect to that private network. In Bolt, use **Toolbox → Windows PC**. Enter the full hostname only, then transfer the 64-character pairing key privately. Never send it in a group chat, include it in screenshots, save it in source control, or print it in logs. Confirm each requested launch on your phone.
4. To stop the peer, use Ctrl+C in its Windows console. Forget the pairing on your phone, and rotate the key on the PC if it is no longer private. Bolt's Offline mode blocks PC requests and does not replay them after reconnection.

Test without launching any apps: `python -m unittest discover -s WindowsPeer -v` from the repository root. Loopback tests simulate Windows effects and do not certify physical iPhone connectivity.

## Add your own PC actions

The updated Windows helper can advertise Paint and Character Map when those apps are present. It also supports a local list of app shortcuts. Each shortcut launches one explicitly registered executable without arguments, using the normal Windows user, after you confirm on your phone. The phone cannot register an app or change the list.

In a regular PowerShell window, from the `WindowsPeer` folder:

```powershell
$d = Join-Path $env:LOCALAPPDATA 'BoltPeer'
$key = Join-Path $d 'pairing.key'
$actions = Join-Path $d 'actions.json'
python .\manage_bolt_actions.py --file $actions add wordpad 'My app' 'C:\Program Files\Vendor\App.exe'
python .\manage_bolt_actions.py --file $actions list
python .\bolt_peer.py --key-file $key --apps-file $actions
```

Replace the example path with your installed app's actual executable in Program Files, and choose an ID (lowercase letters, digits, hyphens or underscores). To remove it, run `python .\manage_bolt_actions.py --file $actions remove wordpad`. Restart Bolt Peer after any list change, then tap **Check connection** in Bolt's Windows PC screen. Keep the same pairing key. A changed executable is blocked until you add it again locally; shell launchers, arguments, and elevation are not supported.

## One-time pairing (2.0 candidate)

Existing paired phones do not need to pair again. To pair an additional device, keep the local helper on the same private Tailscale Serve route and start it in a regular Windows terminal with the additional option `--pairing-console`. Use the same existing key file and, if used previously, the same `--apps-file`.

1. Type `begin` locally in the Bolt Peer console.
2. On the iPhone, enter the complete private Tailscale hostname in **Toolbox → Windows PC**, then tap **Get one-time pairing code**.
3. Back in that Windows console, type `approve NUMBER`, replacing NUMBER with the exact six digits shown on your iPhone. Do not approve a number from anyone else's phone.
4. On your iPhone, tap **Check PC approval** before two minutes elapse.

The code matches a pending request; it is not a password. The result is a separate credential for that phone. Use `devices` and `revoke ID` in the local terminal to remove a phone's credential. Use `cancel` to close new pairing without changing existing devices. A Windows restart closes enrollment, and does not remove successfully paired phones. This flow must not run behind Tailscale Funnel or any public port.
