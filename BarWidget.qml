import QtQuick
import qs.Commons
import qs.Ui

// PrivateVPN in the bar: a shield that fills in while the tunnel is up, and
// the host for the connection panel. Left click opens the panel, right click
// connects or disconnects without opening anything.
BarWidget {
  id: root
  moduleName: "atiku.privatevpn"

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function togglePanel() { if (panelLoader.item) panelLoader.item.toggle() }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
    if ("service" in target) target.service = service
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Service {
    id: service
    settings: root.settings
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  ShellIpc {
    target: "atiku.privatevpn"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.togglePanel() }
    function connect(): void { service.toggle() }
    function refresh(): void { service.refresh() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: service.active ? "󰒘" : "󰒙"
    active: service.active
    tooltipText: service.active
      ? strings.t("privatevpn.tooltipConnected").arg(service.server)
      : strings.t("privatevpn.tooltipDisconnected")

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) service.toggle()
      else root.togglePanel()
    }
  }
}
