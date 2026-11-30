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
