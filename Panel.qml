import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The PrivateVPN panel: connection state and the power switch in the hero,
// the server list under it, and the kill switch, auto-connect and account
// below. Built to sit beside the network and Tailscale panels — same hero
// over detail composition, same spacing scale, same small-caps labels.
Panel {
  id: root
  moduleName: "atiku.privatevpn"
  ipcTarget: "atiku.privatevpn"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var service: null
  readonly property var barIdentity: hostWidget || root

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Cursor. One section at a time: the hero switch, the server list, or
  // the settings rows. The account form takes the keyboard while it is open.
  property string focusSection: "header"
  property int serverIndex: 0
  property int settingIndex: 0
  property bool cursorActive: false
  property string query: ""

// ---- Tree state. Regions and countries start collapsed; a search expands
// every match so results are never hidden behind a closed branch.
  property var expandedRegions: ({})
  property var expandedCountries: ({})

  function regionKey(name) { return String(name) }
  function countryKey(region, country) { return String(region) + "|" + String(country) }

  function isRegionExpanded(region) {
    if (query.trim() !== "") return true
    return expandedRegions[regionKey(region)] === true
  }

  function isCountryExpanded(region, country) {
    if (query.trim() !== "") return true
    return expandedCountries[countryKey(region, country)] === true
  }

  function toggleRegion(region) {
    var key = regionKey(region)
    var next = Object.assign({}, expandedRegions)
    next[key] = !(next[key] === true)
    expandedRegions = next
  }

  function toggleCountry(region, country) {
    var key = countryKey(region, country)
    var next = Object.assign({}, expandedCountries)
    next[key] = !(next[key] === true)
    expandedCountries = next
  }

// Two-letter country code to a regional-indicator flag, e.g. "AT" -> 🇦🇹.
  function flagFor(code) {
    var c = String(code || "").toUpperCase()
    if (c.length !== 2) return ""
    var a = c.charCodeAt(0)
    var b = c.charCodeAt(1)
    if (a < 65 || a > 90 || b < 65 || b > 90) return ""
    return String.fromCodePoint(0x1F1E6 + a - 65) + String.fromCodePoint(0x1F1E6 + b - 65)
  }

    // ---- Account form
    property bool accountFormOpen: false
    property bool accountFormPassword: false
    property bool confirmForget: false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color hoverFill: bar ? Style.hoverFillFor(bar.foreground, Commons.Color.accent) : "transparent"
  readonly property color selectedFill: bar ? Style.selectedFillFor(bar.foreground, Commons.Color.accent) : "transparent"

  readonly property bool connected: service ? service.active : false
  readonly property bool busy: service ? service.busy : false
  readonly property bool killSwitch: service ? service.killSwitch : false
  readonly property bool killSwitchInstalled: service ? service.killSwitchInstalled : false
  readonly property bool hasCredentials: service ? service.hasCredentials : false
  readonly property bool autoConnect: service ? service.autoConnect : false
  readonly property string lastError: service ? service.lastError : ""
  readonly property string actionStatus: service ? service.actionStatus : ""
  readonly property string currentServer: service ? service.server : ""
  readonly property string currentHost: service ? service.serverHost : ""
  readonly property string protocol: service ? service.protocol : "openvpn"

  readonly property var filteredServers: {
    var all = service ? service.servers : []
    var q = query.trim().toLowerCase()
    if (q === "") return all
    var result = []
    for (var i = 0; i < all.length; i++) {
      var s = all[i]
      var haystack = String(s.region) + " " + String(s.country) + " " + String(s.city) + " " + String(s.host)
      if (haystack.toLowerCase().indexOf(q) !== -1) result.push(s)
    }
    return result
  }

  // The list is a tree: region, then country, then city. Collapsed branches
  // contribute only their header row, so the Repeater can draw the whole tree
  // from one flat list. serverIndex counts the visible servers, which is what
  // the keyboard cursor walks.
  readonly property var serverRows: {
    var all = filteredServers
    // Touch the tree state so the binding re-evaluates when a branch folds.
    var regions = expandedRegions
    var countries = expandedCountries
    var search = query
    var rows = []
    var lastRegion = ""
    var lastCountry = ""
    var regionOpen = false
    var countryOpen = false
    var visibleIndex = 0
    for (var i = 0; i < all.length; i++) {
      var s = all[i]
      var region = String(s.region)
      var country = String(s.country)
      if (region !== lastRegion) {
        regionOpen = isRegionExpanded(region)
        rows.push({ kind: "region", label: region, region: region, expanded: regionOpen })
        lastRegion = region
        lastCountry = ""
      }
      if (!regionOpen) continue
      if (country !== lastCountry) {
        countryOpen = isCountryExpanded(region, country)
        rows.push({ kind: "country", label: country, region: region, country: country,
                    code: String(s.countryCode || ""), expanded: countryOpen })
        lastCountry = country
      }
      if (!countryOpen) continue
      rows.push({ kind: "server", server: s, serverIndex: visibleIndex })
      visibleIndex++
    }
    return rows
  }

  readonly property var settingRows: [
    { key: "killSwitch", label: strings.t("privatevpn.killSwitch"),
      description: killSwitchInstalled
        ? strings.t("privatevpn.killSwitchDescription")
        : strings.t("privatevpn.killSwitchNotInstalled"),
      checked: killSwitch, enabled: killSwitchInstalled },
    { key: "autoConnect", label: strings.t("privatevpn.autoConnect"),
      description: strings.t("privatevpn.autoConnectDescription"),
      checked: autoConnect, enabled: true },
    { key: "account", label: hasCredentials ? strings.t("privatevpn.changeAccount") : strings.t("privatevpn.signIn"),
      description: hasCredentials ? strings.t("privatevpn.accountSaved") : strings.t("privatevpn.accountMissing"),
      checked: false, enabled: true }
  ]

  readonly property string heroTitle: connected ? currentServer : strings.t("privatevpn.disconnected")
  readonly property string heroMeta: {
    if (busy) return actionStatus !== "" ? actionStatus : strings.t("privatevpn.working")
    if (lastError !== "") return lastError
    if (connected) return strings.t("privatevpn.connectedMeta")
    if (protocol === "openvpn" && !hasCredentials) return strings.t("privatevpn.signInFirst")
    return strings.t("privatevpn.disconnectedMeta")
  }

  function open() {
    if (service) {
      service.refresh()
      if (!service.serversLoaded) service.loadServers()
    }
    root.controller.show()
  }

  function close() {
    if (root.accountFormOpen) root.closeAccountForm()
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function clampServerIndex() {
    serverIndex = Math.max(0, Math.min(serverIndex, serverRows.length - 1))
  }

  // Keep the keyboard cursor on screen: the list is long enough to scroll.
  function ensureCursorVisible() {
    if (focusSection !== "servers") return
    for (var i = 0; i < serverRepeater.count; i++) {
      var item = serverRepeater.itemAt(i)
      if (!item || !item.modelData) continue
      if (item.index !== serverIndex) continue
      var top = item.y
      var bottom = item.y + item.height
      if (top < scroll.contentY) scroll.contentY = top
      else if (bottom > scroll.contentY + scroll.height) scroll.contentY = bottom - scroll.height
      return
    }
  }

  function moveCursor(dx, dy) {
    if (focusSection === "servers" && dy === 0 && dx !== 0) {
      var row = serverRows[Math.max(0, Math.min(serverIndex, serverRows.length - 1))]
      if (!row) return
      if (row.kind === "region") {
        if (dx > 0 && !row.expanded) toggleRegion(row.region)
        else if (dx < 0 && row.expanded) toggleRegion(row.region)
      } else if (row.kind === "country") {
        if (dx > 0 && !row.expanded) toggleCountry(row.region, row.country)
        else if (dx < 0 && row.expanded) toggleCountry(row.region, row.country)
      } else if (row.kind === "server" && dx < 0) {
        toggleCountry(row.server.region, row.server.country)
        for (var i = 0; i < serverRows.length; i++) {
          var r = serverRows[i]
          if (r.kind === "country" && r.region === row.server.region && r.country === row.server.country) {
            serverIndex = i
            break
          }
        }
      }
      ensureCursorVisible()
      return
    }
    if (dy === 0) return
    if (focusSection === "header") {
      if (dy > 0) { focusSection = "servers"; clampServerIndex(); ensureCursorVisible() }
      return
    }
    if (focusSection === "servers") {
      if (dy < 0 && serverIndex === 0) { focusSection = "header"; return }
      if (dy > 0 && serverIndex >= serverRows.length - 1) { focusSection = "settings"; settingIndex = 0; return }
      serverIndex = Math.max(0, Math.min(serverRows.length - 1, serverIndex + dy))
      ensureCursorVisible()
      return
    }
    if (focusSection === "settings") {
      if (dy < 0 && settingIndex === 0) { focusSection = "servers"; clampServerIndex(); ensureCursorVisible(); return }
      settingIndex = Math.max(0, Math.min(settingRows.length - 1, settingIndex + dy))
    }
  }

  function activateCursor() {
    if (focusSection === "header") { if (service) service.toggle(); return }
    if (focusSection === "servers") {
      var row = serverRows[Math.max(0, Math.min(serverIndex, serverRows.length - 1))]
      if (!row) return
      if (row.kind === "region") toggleRegion(row.region)
      else if (row.kind === "country") toggleCountry(row.region, row.country)
      else if (row.kind === "server" && service) service.connectTo(row.server.host)
      return
    }
    if (focusSection === "settings") activateSetting(settingIndex)
  }

  function activateSetting(index) {
    var row = settingRows[index]
    if (!row || !service) return
    if (row.key === "killSwitch") {
      if (!killSwitchInstalled) { service.installKillSwitch(); return }
      service.setKillSwitch(!killSwitch)
    } else if (row.key === "autoConnect") {
      service.setAutoConnect(!autoConnect)
    } else if (row.key === "account") {
      openAccountForm()
    }
  }

  function openAccountForm() {
    accountFormOpen = true
    accountFormPassword = false
    confirmForget = false
    Qt.callLater(function() {
      var content = panel.loadedContent
      if (!content) return
      content.usernameField.text = ""
      content.passwordField.text = ""
      content.usernameField.forceActiveFocus()
    })
  }

  function closeAccountForm() {
    accountFormOpen = false
    confirmForget = false
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  function submitAccount() {
    var content = panel.loadedContent
    if (!content || !service) return
    var username = String(content.usernameField.text || "").trim()
    var password = String(content.passwordField.text || "")
    if (username === "" || password === "") return
    service.saveCredentials(username, password)
    content.passwordField.text = ""
    closeAccountForm()
  }

  function handleAccountKey(event, other) {
    if (event.key === Qt.Key_Escape) {
      closeAccountForm()
      event.accepted = true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      submitAccount()
      event.accepted = true
    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      other.forceActiveFocus()
      event.accepted = true
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias usernameField: usernameField
      property alias passwordField: passwordField
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      blocked: root.accountFormOpen
      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "k" || t === "K") { if (root.service) root.service.setKillSwitch(!root.killSwitch) }
        else if (t === "r" || t === "R") { if (root.service) root.service.refresh() }
        else if (t === "a" || t === "A") root.openAccountForm()
      }

      Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: column.width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: column
          width: scroll.width
          spacing: Style.space(10)

          // ---- Hero
          PanelHero {
            id: hero
            width: parent.width
            title: root.heroTitle
            meta: root.heroMeta
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.connected ? 1.0 : 0.5
            iconComponent: Component {
              Text {
                text: root.connected ? "󰒘" : "󰒙"
                color: root.connected ? root.foreground : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
            trailingControl: Component {
              ToggleSwitch {
                id: powerSwitch
                checked: root.connected
                busy: root.busy
                hasCursor: root.cursorActive && root.focusSection === "header"
                foreground: hero.foreground
                onHovered: function(on) { if (on) { root.cursorActive = true; root.focusSection = "header" } }
                onToggled: { if (root.service) root.service.toggle() }
              }
            }
          }

          // ---- Protocol
          Row {
            width: parent.width
            spacing: Style.space(6)

            Repeater {
              model: ["openvpn", "wireguard"]

              Button {
                required property string modelData
                width: (parent.width - Style.space(6)) / 2
                text: modelData === "openvpn"
                  ? strings.t("privatevpn.protocolOpenvpn")
                  : strings.t("privatevpn.protocolWireguard")
                selected: root.protocol === modelData
                bordered: true
                foreground: root.foreground
                accent: Commons.Color.accent
                fontFamily: root.fontFamily
                onClicked: { if (root.service) root.service.setProtocol(modelData) }
              }
            }
          }

          // ---- Server list
          Row {
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width - syncButton.width - Style.space(6)
              text: strings.t("privatevpn.servers")
              foreground: root.dim
              fontFamily: root.fontFamily
            }

            Button {
              id: syncButton
              text: strings.t("privatevpn.sync")
              bordered: true
              foreground: root.foreground
              accent: Commons.Color.accent
              fontFamily: root.fontFamily
              onClicked: { if (root.service) root.service.syncServers() }
            }
          }

          TextField {
            id: search
            width: parent.width
            foreground: root.foreground
            font.family: root.fontFamily
            placeholderText: strings.t("privatevpn.searchServers")
            onTextChanged: { root.query = text; root.clampServerIndex() }
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Down) { root.moveCursor(0, 1); event.accepted = true }
              else if (event.key === Qt.Key_Up) { root.moveCursor(0, -1); event.accepted = true }
              else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.activateCursor()
                event.accepted = true
              }
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(2)

            Repeater {
              id: serverRepeater
              model: root.serverRows

              Item {
                id: serverRow
                required property var modelData
                required property int index
                width: parent.width
                height: modelData.kind === "server" ? Style.space(38)
                  : modelData.kind === "region" ? Style.space(26)
                  : Style.space(22)

                readonly property bool isRegion: modelData.kind === "region"
                readonly property bool isCountry: modelData.kind === "country"
                readonly property bool isServer: modelData.kind === "server"
                readonly property bool hasCursor: root.cursorActive && root.focusSection === "servers" && root.serverIndex === index

                // Region header: chevron and name, click to fold the branch.
                Rectangle {
                  visible: serverRow.isRegion
                  anchors.fill: parent
                  radius: Style.cornerRadius
                  color: serverRow.hasCursor ? root.selectedFill : (regionMouse.containsMouse ? root.hoverFill : "transparent")

                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(4)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: serverRow.modelData.expanded ? "▾" : "▸"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(20)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: String(serverRow.modelData.label)
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                  MouseArea {
                    id: regionMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      root.cursorActive = true
                      root.focusSection = "servers"
                      root.serverIndex = serverRow.index
                      root.toggleRegion(String(serverRow.modelData.region))
                    }
                  }
                }

                // Country header: chevron, flag and name, click to fold.
                Rectangle {
                  visible: serverRow.isCountry
                  anchors.fill: parent
                  radius: Style.cornerRadius
                  color: serverRow.hasCursor ? root.selectedFill : (countryMouse.containsMouse ? root.hoverFill : "transparent")

                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(14)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: serverRow.modelData.expanded ? "▾" : "▸"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(30)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: root.flagFor(serverRow.modelData.code)
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                  }
                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(52)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: String(serverRow.modelData.label)
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                  MouseArea {
                    id: countryMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      root.cursorActive = true
                      root.focusSection = "servers"
                      root.serverIndex = serverRow.index
                      root.toggleCountry(String(serverRow.modelData.region), String(serverRow.modelData.country))
                    }
                  }
                }

                // City row: connect on click.
                Rectangle {
                  visible: serverRow.isServer
                  anchors.fill: parent
                  radius: Style.cornerRadius
                  readonly property var server: serverRow.modelData.server || ({})
                  readonly property bool isCurrent: root.connected && server.host !== undefined && String(server.host) === String(root.currentHost)
                  color: serverRow.hasCursor ? root.selectedFill : (rowMouse.containsMouse ? root.hoverFill : "transparent")

                  Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(52)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: parent.server ? String(parent.server.city) : ""
                    color: parent.isCurrent ? root.foreground : root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: parent.isCurrent
                  }
                  Text {
                    anchors.right: parent.right
                    anchors.rightMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    text: parent.isCurrent ? "󰄬" : ""
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                  MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      root.cursorActive = true
                      root.focusSection = "servers"
                      root.serverIndex = serverRow.index
                      if (root.service) root.service.connectTo(String(serverRow.modelData.server.host))
                    }
                  }
                }
              }
            }

            Text {
              width: parent.width
              visible: root.filteredServers.length === 0
              textFormat: Text.PlainText
              text: root.service && root.service.serversLoaded
                ? (root.protocol === "wireguard"
                    ? strings.t("privatevpn.wireguardHint")
                    : strings.t("privatevpn.noServers"))
                : strings.t("privatevpn.loadingServers")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              horizontalAlignment: Text.AlignHCenter
              topPadding: Style.space(8)
              bottomPadding: Style.space(8)
            }
          }

          PanelSeparator { width: parent.width; foreground: root.foreground }

          // ---- Settings
          Column {
            width: parent.width
            spacing: Style.space(6)

            Repeater {
              model: root.settingRows

              Column {
                id: settingRow
                required property var modelData
                required property int index
                width: parent.width
                spacing: Style.space(2)

                readonly property bool isAction: String(modelData.key) === "account"
                readonly property bool rowCursor: root.cursorActive && root.focusSection === "settings" && root.settingIndex === index

                Toggle {
                  width: parent.width
                  visible: !settingRow.isAction
                  label: String(settingRow.modelData.label)
                  description: String(settingRow.modelData.description)
                  checked: settingRow.modelData.checked
                  enabled: settingRow.modelData.enabled
                  hasCursor: settingRow.rowCursor
                  foreground: root.foreground
                  accent: Commons.Color.accent
                  fontFamily: root.fontFamily
                  opacity: settingRow.modelData.enabled ? 1 : 0.6
                  onHovered: function(on) {
                    if (!on) return
                    root.cursorActive = true
                    root.focusSection = "settings"
                    root.settingIndex = settingRow.index
                  }
                  onClicked: root.activateSetting(settingRow.index)
                }

                Button {
                  width: parent.width
                  visible: settingRow.isAction
                  text: String(settingRow.modelData.label)
                  leftAlign: true
                  bordered: true
                  hasCursor: settingRow.rowCursor
                  foreground: root.foreground
                  accent: Commons.Color.accent
                  fontFamily: root.fontFamily
                  onHovered: function(on) {
                    if (!on) return
                    root.cursorActive = true
                    root.focusSection = "settings"
                    root.settingIndex = settingRow.index
                  }
                  onClicked: root.activateSetting(settingRow.index)
                }

                Text {
                  width: parent.width
                  visible: settingRow.isAction
                  textFormat: Text.PlainText
                  text: String(settingRow.modelData.description)
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  wrapMode: Text.WordWrap
                }
              }
            }
          }

          // ---- Account form
          Column {
            width: parent.width
            visible: root.accountFormOpen
            spacing: Style.space(8)

            PanelSectionHeader {
              width: parent.width
              text: strings.t("privatevpn.account")
              foreground: root.dim
              fontFamily: root.fontFamily
            }

            TextField {
              id: usernameField
              width: parent.width
              placeholderText: strings.t("privatevpn.email")
              foreground: root.foreground
              font.family: root.fontFamily
              Keys.onPressed: function(event) { root.handleAccountKey(event, passwordField) }
            }

            TextField {
              id: passwordField
              width: parent.width
              password: true
              placeholderText: strings.t("privatevpn.password")
              foreground: root.foreground
              font.family: root.fontFamily
              Keys.onPressed: function(event) { root.handleAccountKey(event, usernameField) }
            }

            Row {
              spacing: Style.space(8)

              Button {
                text: strings.t("privatevpn.save")
                bordered: true
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.submitAccount()
              }

              Button {
                text: strings.t("privatevpn.cancel")
                foreground: root.dim
                fontFamily: root.fontFamily
                onClicked: root.closeAccountForm()
              }

              Button {
                visible: root.hasCredentials
                text: root.confirmForget ? strings.t("privatevpn.confirmForget") : strings.t("privatevpn.forget")
                foreground: root.confirmForget ? root.urgent : root.dim
                fontFamily: root.fontFamily
                onClicked: {
                  if (!root.confirmForget) { root.confirmForget = true; return }
                  if (root.service) root.service.forgetCredentials()
                  root.closeAccountForm()
                }
              }
            }
          }

          // ---- Kill switch install hint
          Row {
            width: parent.width
            visible: !root.killSwitchInstalled
            spacing: Style.space(8)

            Text {
              width: parent.width - installButton.width - parent.spacing
              textFormat: Text.PlainText
              text: strings.t("privatevpn.killSwitchInstallHint")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

            Button {
              id: installButton
              text: strings.t("privatevpn.install")
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: { if (root.service) root.service.installKillSwitch() }
            }
          }
        }
      }
    }
  }
}
