# PrivateVPN for the Omarchy shell

A bar widget and panel that connect and disconnect PrivateVPN through
NetworkManager, with a system-wide kill switch, a server picker, and the
account kept in the Secret Service keyring.

## Requirements

- Omarchy with the shell plugin system (`~/.config/omarchy/plugins/`).
- `openvpn`, `networkmanager`, `nftables`, `secret-tool` (libsecret), `sudo`.
- A PrivateVPN subscription, and at least one `.ovpn` file from the account
  control panel in `~/.config/openvpn/`. The plugin uses it as the template
  for every generated profile; it is not bundled, because the CA certificate
  and tls-auth key in it are PrivateVPN's to distribute.

## What it drives

The plugin does not run OpenVPN or WireGuard itself. It uses NetworkManager
profiles, so the tunnel, routes and DNS behave exactly as they do for any other
NetworkManager VPN.

- **Protocol** — OpenVPN or WireGuard, chosen in the panel and remembered for
  the next connect and for auto-connect.
- **Connect** brings up the profile for the server you picked, after bringing
  down any other active VPN.
- **Disconnect** brings the active VPN down.
- **Servers** lists the full PrivateVPN catalog (83 locations), grouped by
  region and then by country.
- **Sync** repopulates NetworkManager from the catalog.
- **Connect on login** reconnects to the last server when the shell starts.

## Protocols

| Protocol | Transport | Profiles |
| --- | --- | --- |
| OpenVPN | UDP 1194 (TCP 443 also offered by PrivateVPN) | Generated from your own `.ovpn` in `~/.config/openvpn/` for every catalog host and imported with `nmcli connection import type openvpn`. |
| WireGuard | UDP 3389 | Imported from the `.conf` files you download from the PrivateVPN control panel into `~/.config/privatevpn/wireguard/`. |

PrivateVPN publishes WireGuard endpoints (`<host>:3389`) but not the per-server
public keys; those come from the account control panel. Put the downloaded
`.conf` files in `~/.config/privatevpn/wireguard/` and press **Sync** while
WireGuard is selected.

OpenVPN profiles are named `PrivateVPN · <Region> · <Country> · <City>`;
WireGuard profiles are named `PrivateVPN WG · <Country> · <City>`.

## Server catalog

`catalog.json` holds the 83 locations from
<https://privatevpn.com/serverlist> and
<https://privatevpn.com/why-privatevpn/server-locations>, grouped by region
(Europe, North America, South America, Asia, Oceania, Africa) and then by
country. `bin/privatevpn sync-servers --protocol openvpn` regenerates the
`.ovpn` files in `~/.config/privatevpn/openvpn/` and imports them.

The panel draws the catalog as a collapsible tree: region, then country (with
its flag), then city. Click a region or country to fold it; the keyboard walks
the same rows, with Right/Left to open and close a branch and Enter to connect
on a city. Typing in the search box expands every matching branch.

## Account

PrivateVPN credentials are not stored in the NetworkManager profile. The panel
asks for the email and password once and keeps them in the keyring under
`service=atiku.privatevpn`. Each connect writes a `0600` temporary
`passwd-file`, hands it to `nmcli connection up … passwd-file`, then deletes it
and clears `vpn.user-name` again, so the password never lands in the profile.

`Forget` removes the keyring entry.

## Kill switch

The kill switch is a root-owned nftables helper at
`/usr/local/bin/privatevpn-killswitch`, driven by a sudoers rule that allows
only `on`, `off` and `status` without a password. Toggling is instant and
silent; the switch re-arms itself when the shell starts.

Install it once from the panel (**Install** next to the kill-switch row). It
opens a terminal and asks for your password, then writes:

- `/usr/local/bin/privatevpn-killswitch` — root-owned, mode `0755`
- `/etc/sudoers.d/privatevpn-killswitch` — root-owned, mode `0440`. Root stages
  its own copy of the policy and helper in a root-owned directory under
  `/run`, validates the staged policy with `visudo -cf`, and installs those
  same protected bytes.

The rule is scoped to your user and to those three arguments only.

### What it allows while armed

| Traffic | Rule |
| --- | --- |
| Loopback | allowed |
| `tun*`, `wg*` | allowed |
| OpenVPN transport (UDP/TCP 1194) | allowed |
| Resolved PrivateVPN server IPs | allowed |
| DHCP (67/68) | allowed |
| LAN (`10/8`, `172.16/12`, `192.168/16`, `169.254/16`) | allowed |
| LAN DNS (port 53 to those ranges) | **dropped** |
| IPv6 link-local / ULA (`fe80::/10`, `fc00::/7`) | allowed |
| Everything else, including all other IPv6 | **dropped** |

The `forward` chain accepts only `tun*`/`wg*` and drops the rest, so containers
and VMs cannot bypass the tunnel.

The OpenVPN transport exceptions (UDP/TCP 1194) are scoped to the resolved
addresses of the servers in your `.ovpn` files, not opened to every host. If no
server address resolves, `on` refuses to apply a ruleset and keeps the previous
table in place. The ruleset is loaded as one nftables transaction, so a rejected
update leaves the running rules untouched.

Because LAN DNS is dropped, a local resolver (router, Pi-hole) stops answering
while the switch is armed. Point the system at a DNS server reachable through
the tunnel, or turn the switch off when you need the LAN resolver.

## Install

```bash
git clone https://github.com/nouseridz/omarchy-privatevpn ~/.config/omarchy/plugins/atiku.privatevpn
omarchy plugin enable atiku.privatevpn
omarchy bar put atiku.privatevpn --section right
```

Then open the panel, **Sign in** with your PrivateVPN account, and press
**Sync** to generate the profiles.

## Remove

```bash
omarchy bar remove atiku.privatevpn
omarchy plugin disable atiku.privatevpn
rm -rf ~/.config/omarchy/plugins/atiku.privatevpn
```

If you installed the kill switch, remove it and its sudoers rule:

```bash
sudo rm -f /usr/local/bin/privatevpn-killswitch /etc/sudoers.d/privatevpn-killswitch
```

The generated NetworkManager profiles (`PrivateVPN · …`) and the keyring entry
stay until you delete them with `nmcli connection delete` and `secret-tool clear`.

## Files

| Path | Purpose |
| --- | --- |
| `bin/privatevpn` | Backend. Every command prints one JSON object. |
| `bin/privatevpn-killswitch` | Root-only nftables helper (`on`/`off`/`status`). |
| `Service.qml` | State, polling, and the backend processes. |
| `BarWidget.qml` | The shield in the bar. |
| `Panel.qml` | The connection panel. |
| `i18n/en.json` | Strings. |

State lives in `~/.local/state/atiku.privatevpn/state.json` (last server,
auto-connect, kill-switch preference).

## Commands

```bash
bin/privatevpn status
bin/privatevpn servers
bin/privatevpn connect --host de-fra.pvdata.host
bin/privatevpn disconnect
bin/privatevpn set-killswitch on
bin/privatevpn set-auto-connect on
bin/privatevpn install-killswitch
```

## Troubleshooting

- **"Kill switch needs the sudoers rule"** — run the install from the panel, or
  `bin/privatevpn install-killswitch` in a terminal.
- **"Sign in first"** — save the account from the panel.
- **No servers listed** — the profiles are missing from NetworkManager; import
  the `.ovpn` files from `~/.config/openvpn` with `nmcli connection import`.
- **Panel shows raw keys after an edit** — the shell caches compiled QML;
  restart it with `omarchy-restart-shell`.
