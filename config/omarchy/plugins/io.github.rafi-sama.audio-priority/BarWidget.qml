import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Priority.js" as Priority

// The bar icon and the panel it opens. All work happens in Service.qml; with
// several monitors there are several of these and still one service.
Panel {
  id: root
  moduleName: "io.github.rafi-sama.audio-priority"
  ipcTarget: "io.github.rafi-sama.audio-priority"

  property var service: bar?.shell?.serviceFor("io.github.rafi-sama.audio-priority") ?? null
  readonly property bool paused: service?.paused ?? false
  readonly property var outputRow: service?.output.rows.find(function(r) { return r.inUse }) ?? null
  readonly property var inputRow: service?.input.rows.find(function(r) { return r.inUse }) ?? null

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }

  function tooltipName(row) {
    if (!row) return catalog.t("tooltip.none")
    return row.manual && !paused ? catalog.t("tooltip.manual").arg(row.name) : row.name
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.outputRow ? Priority.GLYPHS[root.outputRow.icon] : "󰓄"
    dimmed: root.paused
    tooltipText: [
      catalog.t("tooltip.output").arg(root.tooltipName(root.outputRow)),
      catalog.t("tooltip.input").arg(root.tooltipName(root.inputRow))
    ].concat(root.paused ? [catalog.t("paused")] : []).join("\n")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.service?.setPaused(!root.paused)
      else if (mouseButton === Qt.LeftButton) root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(680))

    content: PanelView {
      anchors.fill: parent
      service: root.service
      opened: root.opened
      strings: catalog
      foreground: root.bar.foreground
      fontFamily: root.bar.fontFamily
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
    }
  }
}
