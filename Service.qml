import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Everything the PrivateVPN widget knows about the VPN lives here, outside the
// lazily built panel, so the bar icon stays honest while the panel is closed.
// The backend script does the talking to NetworkManager, the keyring and the
// kill switch; this item only runs it and publishes what it says.
Item {
  id: root

  property var settings: ({})

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Optimistic state so the icon and the switch react on the click itself,
  // rather than on the next poll. _desired is -1 while we follow reality.
  property bool connected: false
  property string server: ""
  property string serverHost: ""
  property string device: ""
  property bool killSwitch: false
  property bool killSwitchInstalled: false
  property bool hasCredentials: false
  property string lastServer: ""
  property bool autoConnect: false
  property int profileCount: 0
  property int catalogSize: 0
  property string protocol: "openvpn"
  property var servers: []
  property bool serversLoaded: false

  property bool busy: false
  property string actionStatus: ""
  property string lastError: ""
  property int _desired: -1
  property bool _autoConnectTried: false

  readonly property string backend: Qt.resolvedUrl("bin/privatevpn").toString().replace(/^file:\/\//, "")
  readonly property int refreshIntervalSec: intSetting("refreshIntervalSec", 15, 5, 300)
  readonly property bool active: _desired === -1 ? connected : _desired

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  function intSetting(name, fallback, min, max) {
    var n = parseInt(String(setting(name, fallback)), 10)
    if (!isFinite(n)) n = fallback
    return Math.max(min, Math.min(max, n))
  }

  function refresh() {
    if (statusProcess.running) return
    statusProcess.running = true
  }

  function applyStatus(payload) {
    connected = payload.connected === true
    server = String(payload.server || "")
    serverHost = String(payload.serverHost || "")
    device = String(payload.device || "")
    killSwitch = payload.killSwitch === true
    killSwitchInstalled = payload.killSwitchInstalled === true
    hasCredentials = payload.hasCredentials === true
    lastServer = String(payload.lastServer || "")
    autoConnect = payload.autoConnect === true
    profileCount = Number(payload.profiles || 0)
    catalogSize = Number(payload.catalogSize || 0)
    var nextProtocol = String(payload.protocol || "openvpn")
    if (nextProtocol !== protocol || !serversLoaded) {
      protocol = nextProtocol
      serversLoaded = false
      loadServers()
    }
    if (_desired !== -1 && connected === _desired) _desired = -1
    lastError = ""
    maybeAutoConnect()
  }

  // Auto-connect runs once per shell session, and only when the user asked
  // for it and there is a server to go back to.
  function maybeAutoConnect() {
    if (_autoConnectTried || !autoConnect || connected || busy) return
    if (lastServer === "") return
    if (protocol === "openvpn" && !hasCredentials) return
    _autoConnectTried = true
    connectTo(lastServer)
  }

  function loadServers() {
    if (serversProcess.running) return
    serversProcess.running = true
  }

  function connectTo(host) {
    if (busy || host === "") return
    _desired = true
    runAction(["connect", "--host", host], strings.t("privatevpn.connecting"))
  }

  function toggle() {
    if (busy) return
    if (active) disconnect()
    else if (lastServer !== "") connectTo(lastServer)
    else {
      for (var i = 0; i < servers.length; i++) {
        if (servers[i].available) { connectTo(servers[i].host); return }
      }
    }
  }

  function disconnect() {
    if (busy) return
    _desired = false
    runAction(["disconnect"], strings.t("privatevpn.disconnecting"))
  }

  function setKillSwitch(enabled) {
    if (busy) return
    killSwitch = enabled
    runAction(["set-killswitch", enabled ? "on" : "off"], "")
  }

  function setAutoConnect(enabled) {
    autoConnect = enabled
    runAction(["set-auto-connect", enabled ? "on" : "off"], "")
  }

  // The protocol is the one used for the next connect and for auto-connect.
  // Switching it reloads the server list, since each protocol has its own
  // NetworkManager profiles.
  function setProtocol(next) {
    if (busy || next === protocol) return
    protocol = next
    serversLoaded = false
    servers = []
    runAction(["set-protocol", next], "")
  }

  // Repopulate NetworkManager from the catalog. OpenVPN profiles are generated
  // from the bundled template; WireGuard profiles are imported from the .conf
  // files the user downloaded from the PrivateVPN control panel.
  function syncServers() {
    if (busy) return
    runAction(["sync-servers", "--protocol", protocol],
              strings.t("privatevpn.syncingServers"))
  }

  function saveCredentials(username, password) {
    if (busy) return
    runAction(["save-credentials"], strings.t("privatevpn.savingAccount"),
              JSON.stringify({ username: username, password: password }))
  }

  function forgetCredentials() {
    if (busy) return
    runAction(["forget-credentials"], "")
  }

  // Installing needs root once, and there is no polkit agent on this system,
  // so the password has to be typed in a real terminal. Launch one running the
  // backend; it asks for the password, writes the helper and the sudoers rule,
  // and the poll picks the new state up.
  function installKillSwitch() {
    if (busy) return
    busy = true
    actionStatus = strings.t("privatevpn.installingKillSwitch")
    lastError = ""
    installProcess.command = ["/usr/bin/omarchy-launch-terminal", backend, "install-killswitch"]
    installProcess.running = true
  }

  function runAction(args, status, stdinText) {
    if (actionProcess.running) return
    busy = true
    actionStatus = status || ""
    lastError = ""
    _actionOutput = ""
    _actionError = ""
    actionProcess.payload = stdinText !== undefined ? stdinText + "\n" : ""
    actionProcess.stdinEnabled = stdinText !== undefined
    actionProcess.command = [backend].concat(args)
    actionProcess.running = true
  }

  property string _actionOutput: ""
  property string _actionError: ""

  function parsePayload(text) {
    var trimmed = String(text || "").trim()
    if (trimmed === "") return null
    try {
      var value = JSON.parse(trimmed)
      return value && typeof value === "object" ? value : null
    } catch (e) {
      return null
    }
  }

  Process {
    id: statusProcess
    command: [root.backend, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var payload = root.parsePayload(text)
        if (payload && payload.ok === true) root.applyStatus(payload)
        else root.lastError = (payload && payload.error) || strings.t("privatevpn.backendFailed")
      }
    }
    onExited: function(code) {
      if (code !== 0 && root.lastError === "") root.lastError = strings.t("privatevpn.backendFailed")
    }
  }

  Process {
    id: serversProcess
    command: [root.backend, "servers"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var payload = root.parsePayload(text)
        if (payload && payload.ok === true && payload.servers instanceof Array) {
          root.servers = payload.servers
          root.serversLoaded = true
        }
      }
    }
  }

  Process {
    id: actionProcess
    property string payload: ""
    onStarted: {
      if (stdinEnabled) {
        write(payload)
        payload = ""
        stdinEnabled = false
      }
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { root._actionOutput = String(text || "") }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { root._actionError = String(text || "") }
    }
    onExited: function(code) {
      root.busy = false
      root.actionStatus = ""
      var payload = root.parsePayload(root._actionOutput)
      if (code === 0 && payload && payload.ok === true) {
        if (payload.message) root.actionStatus = String(payload.message)
        root.lastError = ""
      } else {
        root._desired = -1
        root.lastError = (payload && payload.error) || root._actionError.trim() || strings.t("privatevpn.actionFailed")
      }
      root.refresh()
      root.loadServers()
    }
  }

  Process {
    id: installProcess
    onExited: function(code) {
      root.busy = false
      root.actionStatus = ""
      if (code !== 0) root.lastError = strings.t("privatevpn.actionFailed")
      installRefresh.restart()
    }
  }

  // The terminal stays open while the password is typed, so give it a moment
  // before asking the backend whether the helper landed.
  Timer {
    id: installRefresh
    interval: 12000
    repeat: false
    onTriggered: root.refresh()
  }

  Timer {
    interval: root.refreshIntervalSec * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }
}
