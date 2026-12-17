import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root

  moduleName: "rafi.notifications-center"
  ipcTarget: "rafi.notifications-center"
  manageIpc: false

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function clear(): void { root.clearAll() }
    function toggleDnd(): void { root.toggleDnd() }
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property color foreground: Commons.Color.popups.text
  readonly property color surface: Commons.Color.popups.background
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color muted: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.58)
  readonly property color cardBg: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.04)
  readonly property color cardHoverBg: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.08)
  readonly property color cardBorder: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.09)
  readonly property color tileBg: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.10)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string notifStateDir: homeDir + "/.local/state/omarchy/notifications"

  property var liveItems: []
  property var historyItems: []
  property bool doNotDisturb: false
  property real clearedBeforeTs: 0
  property real seenTs: 0
  property var dismissedKeys: ({})
  property bool dismissedLoaded: false
  property bool pendingDismissSave: false
  property double lastLocalDismissWriteMs: 0
  property bool seenLoaded: false
  property bool pendingSeenSave: false
  property double lastLocalSeenWriteMs: 0
  property bool clearQueued: false

  property bool searchOpen: false
  property string searchQuery: ""
  property double nowMs: Date.now()
  property double lastLocalDndAtMs: 0
  property bool dndSyncQueued: false

  // ---- Combined, filtered, date-grouped notification list ----
  readonly property var visibleItems: {
    var byKey = {}
    var combined = []
    var sources = [liveItems || [], historyItems || []]
    for (var s = 0; s < sources.length; s++) {
      var list = sources[s]
      for (var i = 0; i < list.length; i++) {
        var row = list[i]
        if (!row || !row.key) continue
        var key = String(row.key)
        if (dismissedKeys[key]) continue
        var stamp = Number(row.closed_ts || row.ts || 0)
        if (clearedBeforeTs > 0 && stamp <= clearedBeforeTs) continue
        if (!byKey[key]) {
          byKey[key] = true
          combined.push(row)
        }
      }
    }

    combined.sort(function(a, b) {
      return (Number(b.ts) || 0) - (Number(a.ts) || 0)
    })

    var q = String(searchQuery || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    if (q.length > 0) {
      combined = combined.filter(function(item) {
        var hay = (
          String(item.source || "") + " " +
          String(item.app || "") + " " +
          String(item.summary || "") + " " +
          String(item.body || "")
        ).toLowerCase()
        return hay.indexOf(q) !== -1
      })
    }

    return combined.slice(0, 80)
  }

  readonly property var groupedSections: {
    var items = visibleItems
    if (!items || items.length === 0) return []
    var now = new Date(nowMs)
    var todayStr = now.toDateString()
    var yestStr = new Date(nowMs - 86400000).toDateString()
    var locale = Qt.locale(Commons.I18n.formatLocale)

    var groups = []
    var groupMap = {}
    for (var i = 0; i < items.length; i++) {
      var item = items[i]
      var tsMs = (Number(item.ts) || 0) * 1000
      var dt = tsMs > 0 ? new Date(tsMs) : now
      var dStr = dt.toDateString()
      var label = ""
      if (dStr === todayStr) label = strings.t("group.today")
      else if (dStr === yestStr) label = strings.t("group.yesterday")
      else label = locale.toString(dt, "ddd, MMM d").toUpperCase()

      if (!groupMap[label]) {
        var grp = { label: label, items: [] }
        groupMap[label] = grp
        groups.push(grp)
      }
      groupMap[label].items.push(item)
    }
    return groups
  }

  readonly property int unreadCount: {
    var count = 0
    var list = visibleItems
    for (var i = 0; i < list.length; i++) {
      if ((Number(list[i].ts) || 0) > seenTs) count++
    }
    return count
  }

  // ---- Parsing & Safety Helpers ----
  function parseJsonArray(raw) {
    try {
      var parsed = JSON.parse(String(raw || "[]"))
      return Array.isArray(parsed) ? parsed : []
    } catch (e) {
      return []
    }
  }

  function parseQuiet(raw) {
    var txt = String(raw || "").replace(/^\s+|\s+$/g, "")
    var withinLocalGrace = (Date.now() - lastLocalDndAtMs) < 1000
    if (!txt) {
      if (!withinLocalGrace) doNotDisturb = false
      return
    }
    try {
      var obj = JSON.parse(txt)
      var diskDnd = !!(obj && obj.dnd)
      // Service.qml flushes quiet.json on a 250ms debounce timer; ignore stale
      // snapshots while that write is still pending.
      if (withinLocalGrace && diskDnd !== doNotDisturb) return
      doNotDisturb = diskDnd
    } catch (e) {}
  }

  function stripMarkup(text) {
    var s = String(text || "")
    // Strip markup tags and decode common entities before assigning to Text.PlainText
    s = s.replace(/<[^>]+>/g, "")
    s = s.replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    return s.replace(/^\s+|\s+$/g, "")
  }

  function safeLocalImagePath(path) {
    var p = String(path || "").replace(/^file:\/\//, "")
    if (!p || p.indexOf("..") !== -1) return ""
    if (p.charAt(0) !== "/") return ""
    if (!/\.(png|jpe?g|webp|gif)$/i.test(p)) return ""
    if (p.indexOf(homeDir + "/") !== 0 && p.indexOf("/tmp/") !== 0) return ""
    return "file://" + encodeURI(p)
  }

  function previewImageUrl(item) {
    if (!item) return ""
    var direct = safeLocalImagePath(item.image)
    if (direct) return direct
    // Extract screenshot file path from omasnap's execArgv if present
    try {
      if (item.execArgv) {
        var argv = JSON.parse(String(item.execArgv))
        if (Array.isArray(argv) && argv.length >= 2) {
          var candidate = safeLocalImagePath(argv[1])
          if (candidate) return candidate
        }
      }
    } catch (e) {}
    return ""
  }

  function resolveAppIcon(item) {
    if (!item) return ""
    var appsRev = DesktopEntries.applications.values.length
    var candidates = []
    if (item.appIcon) candidates.push(String(item.appIcon))
    if (item.source) candidates.push(String(item.source))
    if (item.app) candidates.push(String(item.app))

    for (var i = 0; i < candidates.length; i++) {
      var name = candidates[i].replace(/^\s+|\s+$/g, "")
      if (!name) continue
      if (name.charAt(0) === "/") {
        if (name.indexOf("..") === -1) return "file://" + encodeURI(name)
        continue
      }
      var slug = name.toLowerCase().replace(/[^a-z0-9._-]+/g, "-")
      var iconP = Quickshell.iconPath(name, true) || Quickshell.iconPath(slug, true)
      if (iconP) return iconP

      var entry = DesktopEntries.heuristicLookup(name) || DesktopEntries.heuristicLookup(slug)
      if (entry && entry.icon) {
        var eIcon = String(entry.icon)
        var resolved = eIcon.charAt(0) === "/" ? "file://" + encodeURI(eIcon) : Quickshell.iconPath(eIcon, true)
        if (resolved) return resolved
      }
    }
    return ""
  }

  function formatTimestamp(tsSec) {
    var t = Number(tsSec || 0) * 1000
    if (!t) return ""
    var diffSec = Math.max(0, (nowMs - t) / 1000)
    if (diffSec < 60) return strings.t("time.now")
    if (diffSec < 3600) return strings.t("time.minutesAgo").arg(Math.max(1, Math.floor(diffSec / 60)))
    var then = new Date(t)
    var locale = Qt.locale(Commons.I18n.formatLocale)
    return locale.toString(then, "HH:mm")
  }

  function sourceLabel(item) {
    if (!item) return ""
    var s = String(item.source || item.app || "")
    return s || "notification"
  }

  function fallbackChar(item) {
    var lbl = sourceLabel(item)
    if (lbl === "omarchy-displays") return "0"
    return lbl ? lbl.charAt(0).toUpperCase() : "•"
  }

  function activateNotification(item) {
    if (!item) return
    if (item.execArgv) {
      try {
        var argv = JSON.parse(String(item.execArgv))
        if (Array.isArray(argv) && argv.length > 0 && typeof argv[0] === "string" && argv[0].length > 0) {
          Quickshell.execDetached(argv.map(String))
          root.close()
          return
        }
      } catch (e) {}
    }
    var link = String(item.link || "")
    if (/^https?:\/\//i.test(link)) {
      Quickshell.execDetached(["xdg-open", link])
      root.close()
      return
    }
    var appName = String(item.app || item.source || "")
    if (appName && appName !== "omarchy-action" && appName !== "notify-send") {
      Quickshell.execDetached(["omarchy-hyprland-focus-app", appName])
      root.close()
    }
  }

  function pruneDismissed(map, nowSec) {
    var cutoff = nowSec - 48 * 3600
    var out = {}
    if (!map || typeof map !== "object") return out
    for (var k in map) {
      if (!Object.prototype.hasOwnProperty.call(map, k)) continue
      var ts = Number(map[k])
      if (map[k] === true) out[k] = nowSec
      else if (isFinite(ts) && ts > cutoff) out[k] = ts
    }
    return out
  }

  function parseDismissed(raw) {
    var nowSec = Date.now() / 1000
    var parsed = {}
    try {
      var obj = JSON.parse(String(raw || "{}"))
      if (obj && typeof obj === "object" && !Array.isArray(obj)) parsed = obj
    } catch (e) {}

    var next = pruneDismissed(parsed, nowSec)
    var withinGrace = (Date.now() - lastLocalDismissWriteMs) < 500
    if (pendingDismissSave || withinGrace) {
      var local = pruneDismissed(dismissedKeys, nowSec)
      for (var k in local) next[k] = Math.max(Number(next[k] || 0), Number(local[k] || 0))
    }
    dismissedKeys = next
    dismissedLoaded = true
    if (pendingDismissSave) saveDismissed()
  }

  function saveDismissed() {
    if (!dismissedLoaded) {
      pendingDismissSave = true
      return
    }
    pendingDismissSave = false
    lastLocalDismissWriteMs = Date.now()
    dismissedFile.setText(JSON.stringify(dismissedKeys) + "\n")
  }

  function saveSeenTs() {
    if (!seenLoaded) {
      pendingSeenSave = true
      return
    }
    pendingSeenSave = false
    lastLocalSeenWriteMs = Date.now()
    seenTsFile.setText(String(seenTs) + "\n")
  }

  function dismissNotification(key) {
    if (!key) return
    var nowSec = Date.now() / 1000
    var next = pruneDismissed(dismissedKeys, nowSec)
    next[String(key)] = nowSec
    dismissedKeys = next
    saveDismissed()
  }

  function syncDndToDaemon() {
    if (dndProc.running) {
      dndSyncQueued = true
      return
    }
    dndProc.command = ["omarchy-shell", "-q", "notifications", "setDnd", doNotDisturb ? "true" : "false"]
    dndProc.running = true
  }

  function toggleDnd() {
    doNotDisturb = !doNotDisturb
    lastLocalDndAtMs = Date.now()
    syncDndToDaemon()
  }

  function clearAll() {
    var nowSec = Date.now() / 1000
    var next = pruneDismissed(dismissedKeys, nowSec)
    var sources = [liveItems || [], historyItems || []]
    for (var s = 0; s < sources.length; s++) {
      var list = sources[s]
      for (var i = 0; i < list.length; i++) {
        var row = list[i]
        if (row && row.key) next[String(row.key)] = nowSec
      }
    }
    dismissedKeys = next
    saveDismissed()

    clearedBeforeTs = nowSec
    seenTs = nowSec
    saveSeenTs()
    liveItems = []
    historyItems = []
    if (clearProc.running) {
      clearQueued = true
    } else {
      clearProc.running = true
    }
  }

  function reloadFiles() {
    liveFile.reload()
    historyFile.reload()
    quietFile.reload()
    clearedTsFile.reload()
    dismissedFile.reload()
    seenTsFile.reload()
  }

  onOpenedChanged: {
    nowMs = Date.now()
    if (opened) {
      reloadFiles()
    } else {
      // Mark notifications seen once the user closes the panel after reading them
      if (visibleItems.length > 0) {
        var newest = Number(visibleItems[0].ts) || 0
        if (newest > seenTs) {
          seenTs = newest
          saveSeenTs()
        }
      }
      searchOpen = false
      searchQuery = ""
    }
  }

  // ---- File Watchers & Processes ----
  FileView {
    id: liveFile
    path: root.notifStateDir + "/live.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.liveItems = root.parseJsonArray(text())
    onFileChanged: reload()
    onLoadFailed: root.liveItems = []
  }

  FileView {
    id: historyFile
    path: root.notifStateDir + "/history.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.historyItems = root.parseJsonArray(text())
    onFileChanged: reload()
    onLoadFailed: root.historyItems = []
  }

  FileView {
    id: quietFile
    path: root.notifStateDir + "/quiet.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.parseQuiet(text())
    onFileChanged: reload()
    onLoadFailed: root.doNotDisturb = false
  }

  FileView {
    id: clearedTsFile
    path: root.notifStateDir + "/center-cleared-ts.txt"
    watchChanges: true
    printErrors: false
    onLoaded: {
      var n = Number(String(text() || "").trim())
      if (isFinite(n) && n > 0 && n > root.clearedBeforeTs) root.clearedBeforeTs = n
    }
    onFileChanged: reload()
    onLoadFailed: {}
  }

  FileView {
    id: dismissedFile
    path: root.notifStateDir + "/center-dismissed.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.parseDismissed(text())
    onFileChanged: reload()
    onLoadFailed: root.parseDismissed("{}")
  }

  FileView {
    id: seenTsFile
    path: root.notifStateDir + "/center-seen-ts.txt"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      var n = Number(String(text() || "").trim())
      var withinGrace = (Date.now() - root.lastLocalSeenWriteMs) < 500
      if (isFinite(n) && n > 0 && (!withinGrace || n > root.seenTs)) {
        root.seenTs = Math.max(root.seenTs, n)
      }
      root.seenLoaded = true
      if (root.pendingSeenSave) root.saveSeenTs()
    }
    onFileChanged: reload()
    onLoadFailed: {
      root.seenLoaded = true
      if (root.pendingSeenSave) root.saveSeenTs()
    }
  }

  Process {
    id: dndProc
    onExited: {
      if (root.dndSyncQueued) {
        root.dndSyncQueued = false
        root.syncDndToDaemon()
      }
    }
  }

  Process {
    id: clearProc
    command: [
      "bash", "-c",
      "omarchy-shell -q notifications dismissAll; " +
      "sleep 0.05; " +
      "ts=$(date +%s.%3N); " +
      "mkdir -p -- \"$1\" && printf '%s' \"$ts\" > \"$1/center-cleared-ts.txt\" && printf '[]' > \"$1/history.json\"",
      "notif-clear", root.notifStateDir
    ]
    onExited: {
      if (root.clearQueued) {
        root.clearQueued = false
        clearProc.running = true
      } else {
        root.reloadFiles()
      }
    }
  }

  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  implicitWidth: barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  // ---- Bar Widget Button ----
  BarIconButton {
    id: barButton
    anchors.fill: parent
    bar: root.bar
    text: root.doNotDisturb ? "󰂛" : "󰂚"
    dimmed: root.doNotDisturb
    tooltipText: root.doNotDisturb ? strings.t("tooltip.dnd") : strings.t("tooltip.normal")
    onPressed: function(button) {
      if (button === Qt.RightButton) root.toggleDnd()
      else if (button === Qt.LeftButton) root.toggle()
    }

    // Trigger right-click / two-finger click on press instead of waiting for
    // WidgetButton's onClicked (release). Left-click still goes through Bar's
    // drag handler, and forwarded right-clicks via an open panel's dismissArea
    // still invoke barButton.onPressed above.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.RightButton
      hoverEnabled: false
      enabled: barButton.interactive && barButton.pressable && !barButton.concealed
      onPressed: {
        barButton.heldButtons = Qt.RightButton
        barButton.hideOwnTooltip()
        root.toggleDnd()
      }
      onReleased: barButton.heldButtons = Qt.NoButton
      onCanceled: barButton.heldButtons = Qt.NoButton
    }

    Rectangle {
      visible: !root.doNotDisturb && root.unreadCount > 0
      width: Style.space(5)
      height: Style.space(5)
      radius: width / 2
      color: root.accent
      x: Math.round(parent.width / 2 + Style.space(4))
      y: Math.round(parent.height / 2 - Style.space(8))
    }
  }

  // ---- Popup Notification Center Panel ----
  KeyboardPanel {
    id: panel
    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(396))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: headerCol.implicitHeight + Style.space(8) + listArea.height

      onCloseRequested: {
        if (root.searchOpen) {
          root.searchOpen = false
          root.searchQuery = ""
        } else {
          root.close()
        }
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: headerCol
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Style.space(8)

        // ---- Header Row ----
        Item {
          width: parent.width
          implicitHeight: Math.max(headerTitle.implicitHeight, headerControls.implicitHeight)

          Text {
            id: headerTitle
            textFormat: Text.PlainText
            text: strings.t("header.title")
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 1.1
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Row {
            id: headerControls
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)

            PanelActionButton {
              iconText: "󰍉"
              fontSize: Style.font.body
              foreground: root.searchOpen ? root.accent : root.muted
              hoverColor: root.foreground
              fontFamily: root.fontFamily
              anchors.verticalCenter: parent.verticalCenter
              onClicked: {
                root.searchOpen = !root.searchOpen
                if (root.searchOpen) Qt.callLater(function() { searchInput.forceActiveFocus() })
                else root.searchQuery = ""
              }
            }

            PanelActionButton {
              iconText: root.doNotDisturb ? "󰂛" : "󰂚"
              fontSize: Style.font.body
              foreground: root.doNotDisturb ? root.urgent : root.foreground
              hoverColor: root.doNotDisturb ? root.urgent : root.accent
              fontFamily: root.fontFamily
              anchors.verticalCenter: parent.verticalCenter
              onClicked: root.toggleDnd()
            }

            Rectangle {
              implicitWidth: clearLabel.implicitWidth + Style.space(10)
              implicitHeight: Style.space(22)
              radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(4)
              color: clearMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent"
              anchors.verticalCenter: parent.verticalCenter

              Text {
                id: clearLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: strings.t("header.clear")
                color: clearMouse.containsMouse ? root.foreground : root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                id: clearMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.clearAll()
              }
            }
          }
        }

        // ---- Optional Search Bar ----
        Rectangle {
          visible: root.searchOpen
          width: parent.width
          height: Style.space(30)
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(5)
          color: root.cardBg
          border.width: 1
          border.color: searchInput.activeFocus ? root.accent : root.cardBorder

          TextInput {
            id: searchInput
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(10)
            verticalAlignment: TextInput.AlignVCenter
            color: root.foreground
            selectionColor: Style.selectionFill
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            clip: true
            onTextChanged: root.searchQuery = text
            Keys.onEscapePressed: {
              root.searchOpen = false
              root.searchQuery = ""
              keyCatcher.forceActiveFocus()
            }

            Text {
              anchors.fill: parent
              verticalAlignment: Text.AlignVCenter
              textFormat: Text.PlainText
              text: strings.t("header.searchPlaceholder")
              color: root.muted
              font: searchInput.font
              visible: searchInput.text === ""
            }
          }
        }
      }

      // ---- Scrollable Notification List ----
      Item {
        id: listArea
        anchors.top: headerCol.bottom
        anchors.topMargin: Style.space(8)
        anchors.left: parent.left
        anchors.right: parent.right
        readonly property real maxListHeight: Math.max(Style.space(180), panel.availableCardHeight - panel.verticalContentInset - headerCol.implicitHeight - Style.space(8))
        height: root.groupedSections.length === 0
          ? Style.space(120)
          : Math.min(listFlick.contentHeight, maxListHeight)

        // Empty state
        Column {
          visible: root.groupedSections.length === 0
          anchors.centerIn: parent
          spacing: Style.space(6)

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.doNotDisturb ? "󰂛" : "󰂚"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.searchQuery.trim() !== "" ? strings.t("empty.noMatches") : strings.t("empty.none")
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }
        }

        Flickable {
          id: listFlick
          visible: root.groupedSections.length > 0
          anchors.fill: parent
          contentWidth: width
          contentHeight: sectionsCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height

          ScrollBar.vertical: ScrollBar {
            policy: listFlick.contentHeight > listFlick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
          }

          Column {
            id: sectionsCol
            width: listFlick.width
            spacing: Style.space(10)

            Repeater {
              model: root.groupedSections

              Column {
                required property var modelData
                width: sectionsCol.width
                spacing: Style.space(6)

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: String(modelData.label || "")
                  color: root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.letterSpacing: 0.9
                }

                Repeater {
                  model: modelData.items || []

                  Rectangle {
                    id: cardRect
                    required property var modelData

                    readonly property string resolvedIcon: root.resolveAppIcon(modelData)
                    readonly property string imgUrl: root.previewImageUrl(modelData)
                    readonly property string cleanBody: root.stripMarkup(modelData.body)
                    readonly property bool isUnread: (Number(modelData.ts) || 0) > root.seenTs

                    width: sectionsCol.width
                    implicitHeight: cardRow.implicitHeight + Style.space(16)
                    radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
                    color: cardMouse.containsMouse ? root.cardHoverBg : root.cardBg
                    border.width: 1
                    border.color: root.cardBorder

                    MouseArea {
                      id: cardMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.activateNotification(cardRect.modelData)
                    }

                    Row {
                      id: cardRow
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.top: parent.top
                      anchors.margins: Style.space(8)
                      spacing: Style.space(8)

                      // Unread / recent accent dot
                      Rectangle {
                        width: Style.space(5)
                        height: Style.space(5)
                        radius: width / 2
                        color: root.accent
                        opacity: cardRect.isUnread ? 1.0 : 0.72
                        y: Math.round((iconTile.height - height) / 2)
                      }

                      // App icon / glyph tile
                      Rectangle {
                        id: iconTile
                        width: Style.space(30)
                        height: Style.space(30)
                        radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(6)) : Style.space(6)
                        color: cardRect.resolvedIcon !== "" ? "transparent" : root.tileBg
                        clip: true

                        Image {
                          anchors.fill: parent
                          visible: cardRect.resolvedIcon !== "" && status === Image.Ready
                          source: cardRect.resolvedIcon
                          sourceSize.width: Math.max(32, Math.round(iconTile.width * 2))
                          sourceSize.height: Math.max(32, Math.round(iconTile.height * 2))
                          fillMode: Image.PreserveAspectFit
                          smooth: true
                          asynchronous: true
                        }

                        Text {
                          anchors.centerIn: parent
                          visible: cardRect.resolvedIcon === ""
                          textFormat: Text.PlainText
                          text: String(cardRect.modelData.glyph || "") !== ""
                            ? String(cardRect.modelData.glyph)
                            : root.fallbackChar(cardRect.modelData)
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.subtitle
                        }
                      }

                      // Text + Optional Screenshot Preview
                      Column {
                        width: Math.max(40, parent.width - Style.space(5) - iconTile.width - parent.spacing * 2)
                        spacing: Style.space(3)

                        Row {
                          width: parent.width
                          spacing: Style.space(6)

                          Text {
                            textFormat: Text.PlainText
                            text: root.sourceLabel(cardRect.modelData)
                            color: root.muted
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            elide: Text.ElideRight
                            width: Math.max(30, parent.width - timeText.implicitWidth - parent.spacing)
                            anchors.verticalCenter: parent.verticalCenter
                          }

                          Text {
                            id: timeText
                            textFormat: Text.PlainText
                            text: root.formatTimestamp(cardRect.modelData.ts)
                            color: root.muted
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            anchors.verticalCenter: parent.verticalCenter
                          }
                        }

                        Text {
                          width: parent.width
                          textFormat: Text.PlainText
                          text: String(cardRect.modelData.summary || "")
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.bodySmall
                          font.bold: true
                          wrapMode: Text.Wrap
                          maximumLineCount: 2
                          elide: Text.ElideRight
                        }

                        Text {
                          visible: cardRect.cleanBody !== ""
                          width: parent.width
                          textFormat: Text.PlainText
                          text: cardRect.cleanBody
                          color: root.muted
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          wrapMode: Text.Wrap
                          maximumLineCount: 3
                          elide: Text.ElideRight
                        }

                        Rectangle {
                          visible: cardRect.imgUrl !== "" && previewImg.status === Image.Ready
                          width: parent.width
                          height: Style.space(96)
                          radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(5)) : Style.space(5)
                          color: root.tileBg
                          clip: true

                          Image {
                            id: previewImg
                            anchors.fill: parent
                            source: cardRect.imgUrl
                            sourceSize.width: Math.max(120, Math.round(parent.width * 2))
                            sourceSize.height: Math.max(80, Math.round(parent.height * 2))
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            asynchronous: true
                          }
                        }
                      }
                    }

                    // Subtle dismiss button on hover
                    Rectangle {
                      visible: cardMouse.containsMouse || dismissMouse.containsMouse
                      width: Style.space(18)
                      height: Style.space(18)
                      radius: width / 2
                      color: dismissMouse.containsMouse ? root.urgent : Qt.rgba(root.surface.r, root.surface.g, root.surface.b, 0.85)
                      anchors.top: parent.top
                      anchors.right: parent.right
                      anchors.margins: Style.space(4)

                      Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: "×"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                      }

                      MouseArea {
                        id: dismissMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.dismissNotification(cardRect.modelData.key)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
