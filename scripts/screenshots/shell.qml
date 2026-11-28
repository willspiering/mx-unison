// Screenshot harness for MX Unison. capture.sh assembles a throwaway
// Quickshell config around this file (Omarchy's Commons/Ui modules), copies
// the plugin to $MX_PLUGIN_DIR with mxctl.py replaced by stub_mxctl.py, and
// points the plugin at a runtime dir holding the synthetic fixture.json.
// Nothing here touches real devices.
//
// Like the real shell, the plugin is loaded by URL from outside the config
// root. Each shot renders one surface, grabs it to $MX_SHOT_OUT/<name>.png,
// and the harness quits after the last one.
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

ShellRoot {
  id: shell

  readonly property string outDir: Quickshell.env("MX_SHOT_OUT")
  readonly property string pluginDir: Quickshell.env("MX_PLUGIN_DIR")
  readonly property string only: Quickshell.env("MX_SHOT_ONLY") || ""
  readonly property real shotScale: Number(Quickshell.env("MX_SHOT_SCALE") || 2)

  function pluginUrl(file) { return "file://" + pluginDir + "/" + file }

  // The host API the plugin looks for (bar.shell / MxSettings.shell).
  readonly property var service: serviceLoader.item
  function ensureService(id) { return service }
  function serviceFor(id) { return service }
  function hide(id) {}

  Loader {
    id: serviceLoader
    source: shell.pluginUrl("Service.qml")
    onLoaded: item.passive = false
  }

  // A minimal stand-in for Omarchy's bar host: one strip with the widget.
  PanelWindow {
    id: barWindow
    anchors { top: true; right: true }
    implicitWidth: 240
    implicitHeight: Commons.Style.bar.sizeHorizontal
    exclusiveZone: 0
    color: "transparent"
    WlrLayershell.namespace: "mx-unison-screenshots"

    QtObject {
      id: fakeBar
      property var shell: shell
      property string position: "top"
      property bool vertical: false
      property int barSize: Commons.Style.bar.sizeHorizontal
      function barSizeFor(name) { return barSize }
      property string fontFamily: Commons.Style.font.family
      property color foreground: Commons.Color.bar.text
      property color barForeground: Commons.Color.bar.text
      property color background: Commons.Color.bar.background
      property color urgent: Commons.Color.bar.active
      property bool foregroundAnimationEnabled: false
      property var activePopout: null
      function requestPopout(key) { activePopout = key }
      function releasePopout(key) { if (activePopout === key) activePopout = null }
      function showTooltip(target, text) {}
      function hideTooltip(target) {}
      function switchPanelFrom(panel, direction) { return false }
      function moduleWidgets(name) { return widgetLoader.item ? [widgetLoader.item] : [] }
      function notePopoutCard(card) {}
      function popoutCardFor(owner) { return null }
    }

    Rectangle {
      id: barStrip
      anchors.fill: parent
      color: fakeBar.background

      Row {
        anchors.right: parent.right
        anchors.rightMargin: Commons.Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        Loader {
          id: widgetLoader
          active: !!shell.service
          source: shell.pluginUrl("BarWidget.qml")
          onLoaded: {
            item.moduleName = "local.mx-unison"
            item.bar = fakeBar
          }
        }
      }
    }
  }

  Loader {
    id: settingsLoader
    active: !!shell.service
    source: shell.pluginUrl("MxSettings.qml")
    onLoaded: item.shell = shell
  }

  // ---- capture plumbing ------------------------------------------------

  // Depth-first search for the first visible window object below obj: the
  // popup card inside Panel, the FloatingWindow inside MxSettings.
  function findWindow(obj, depth) {
    if (!obj || depth > 10) return null
    var kids = []
    try { if (obj.data) for (var i = 0; i < obj.data.length; i++) kids.push(obj.data[i]) } catch (e) {}
    try { if (obj.item) kids.push(obj.item) } catch (e) {}
    for (var j = 0; j < kids.length; j++) {
      var k = kids[j]
      // FloatingWindow, or Omarchy's PopupCard (a PopupWindow). Flickables
      // and KeyboardPanel also have a contentItem, so match the type name.
      var isWindow = /Window|PopupCard/.test(String(k))
      if (k && k !== obj && k.contentItem && isWindow && k.visible)
        return k
    }
    for (var m = 0; m < kids.length; m++) {
      var found = findWindow(kids[m], depth + 1)
      if (found) return found
    }
    return null
  }

  // grabToImage needs an item owned by the QML engine, so grab the window's
  // first content child rather than the proxy content item itself.
  // A fixed size makes shots independent of the monitor and window rules;
  // the grab renders offscreen, so it does not need to match the window.
  function windowContent(owner, width, height) {
    var w = findWindow(owner, 0)
    if (!w) return null
    var kids = w.contentItem.children
    var item = kids && kids.length ? kids[0] : null
    if (!item) return null
    shotBackground = String(w.color)
    if (width && height) {
      item.anchors.fill = undefined
      item.width = width
      item.height = height
    }
    return item
  }

  property string shotBackground: "transparent"

  // Depth-first search for the first object whose type name matches re.
  function findByType(obj, re, depth) {
    if (!obj || depth > 12) return null
    if (depth > 0 && re.test(String(obj))) return obj
    var kids = []
    try { if (obj.data) for (var i = 0; i < obj.data.length; i++) kids.push(obj.data[i]) } catch (e) {}
    try { if (obj.item) kids.push(obj.item) } catch (e) {}
    for (var j = 0; j < kids.length; j++) {
      var found = findByType(kids[j], re, depth + 1)
      if (found) return found
    }
    return null
  }

  // The popup is a full-screen layer (KeyboardPanel) that draws one card;
  // grab just the card.
  function popupCard() {
    var panel = findByType(widget, /^KeyboardPanel_/, 0)
    var card = panel ? findByType(panel, /^BorderSurface_/, 0) : null
    shotBackground = "#00000000"
    return card
  }

  function grab(item, name, next) {
    if (!item) { console.warn("mx-shot: nothing to grab for", name); next(); return }
    var size = Qt.size(Math.round(item.width * shotScale), Math.round(item.height * shotScale))
    var ok = item.grabToImage(function(result) {
      var path = shell.outDir + "/" + name + ".png"
      if (result.saveToFile(path)) console.log("mx-shot: wrote", path, "bg", shell.shotBackground)
      else console.warn("mx-shot: failed to write", path)
      next()
    }, size)
    if (!ok) { console.warn("mx-shot: grab refused for", name); next() }
  }

  readonly property var widget: widgetLoader.item
  readonly property var settings: settingsLoader.item

  // Each step: [name, setup, settle ms, item getter]
  property var steps: [
    ["popup", function() { widget.open() }, 1200, function() { return popupCard() }],
    ["settings-desk", function() { widget.close(); settings.open(JSON.stringify({ section: "hosts" })) }, 1200,
      function() { return windowContent(settings, 1100, 860) }],
    ["settings-mouse", function() { settings.open(JSON.stringify({ device: "5EED0001", section: "pointer" })) }, 1200,
      function() { return windowContent(settings, 1100, 860) }],
    ["settings-mouse-buttons", function() { settings.open(JSON.stringify({ device: "5EED0001", section: "buttons" })) }, 1500,
      function() { return windowContent(settings, 1100, 860) }],
    ["settings-keyboard", function() { settings.open(JSON.stringify({ device: "5EED0002", section: "keyboard" })) }, 1200,
      function() { return windowContent(settings, 1100, 860) }]
  ]
  property int stepIndex: -1

  function runNext() {
    stepIndex += 1
    while (stepIndex < steps.length && only !== "" && only.split(",").indexOf(steps[stepIndex][0]) === -1)
      stepIndex += 1
    if (stepIndex >= steps.length) { quitTimer.start(); return }
    var step = steps[stepIndex]
    step[1]()
    settle.interval = step[2]
    settle.restart()
  }

  Timer {
    id: settle
    onTriggered: {
      var step = shell.steps[shell.stepIndex]
      shell.grab(step[3](), step[0], shell.runNext)
    }
  }

  Timer { id: quitTimer; interval: 200; onTriggered: Qt.quit() }

  // Let the service load status.json, the theme load and first frames paint.
  Timer { interval: 1500; running: true; onTriggered: shell.runNext() }
}
