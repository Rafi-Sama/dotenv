import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root

  moduleName: "rafi.system-monitor"
  ipcTarget: "rafi.system-monitor"
  manageIpc: false

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.activeView = "dashboard"; root.open() }
    function close(): void { root.close() }
    function show(): void { root.activeView = "dashboard"; root.open() }
    function hide(): void { root.close() }
    function toggle(): void {
      if (!root.opened) root.activeView = "dashboard"
      root.toggle()
    }
    function openSettings(): void {
      root.activeView = "settings"
      if (!root.opened) root.open()
    }
    function openTasks(): void {
      root.activeView = "tasks"
      if (!root.opened) root.open()
      else root.pollNow()
    }
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property color foreground: Commons.Color.popups.text
  readonly property color surface: Commons.Color.popups.background
  readonly property color accent: {
    if (accentPreset === "blue") return "#72a8e8"
    if (accentPreset === "green") return netDownColor
    if (accentPreset === "purple") return themePurple
    if (accentPreset === "red") return urgent
    return Commons.Color.accent
  }
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color warning: Commons.Color.warning
  readonly property color muted: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.62)
  readonly property color dim: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.45)
  readonly property color cardBg: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.035)
  readonly property color cardBorder: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.12)
  readonly property color trackColor: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.12)
  readonly property color warmColor: Qt.tint(accent, Qt.rgba(urgent.r, urgent.g, urgent.b, 0.68))
  property color netDownColor: "#adda78"
  property color themePurple: "#b993bf"
  readonly property color barBlueColor: "#72a8e8"
  readonly property color netUpColor: urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  function parseThemeColors(raw) {
    var txt = String(raw || "")
    var gm = txt.match(/^\s*green\s*=\s*["']?(#[0-9A-Fa-f]{6})["']?/m)
    netDownColor = gm ? gm[1] : "#adda78"
    var mm = txt.match(/^\s*magenta\s*=\s*["']?(#[0-9A-Fa-f]{6})["']?/m)
    themePurple = mm ? mm[1] : "#b993bf"
  }

  FileView {
    id: themeGreenFile
    path: Commons.Color.currentThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.parseThemeColors(text())
    onFileChanged: reload()
  }

  Connections {
    target: Commons.Color
    function onForegroundChanged() { themeGreenFile.reload() }
    function onAccentChanged() { themeGreenFile.reload() }
  }

  // Settings
  readonly property bool showCpu: setting("showCpu", true) !== false
  readonly property bool showTemp: setting("showTemp", true) !== false
  readonly property bool showRam: setting("showRam", true) !== false
  readonly property bool showGpu: setting("showGpu", true) !== false
  readonly property bool showNetDown: setting("showNetDown", true) !== false
  readonly property bool showNetUp: setting("showNetUp", false) === true
  readonly property bool showCores: setting("showCores", true) !== false
  readonly property bool showThermals: setting("showThermals", true) !== false
  readonly property bool showNetwork: setting("showNetwork", true) !== false
  readonly property bool showProcesses: setting("showProcesses", true) !== false
  readonly property real refreshIntervalSec: Math.max(0.5, Math.min(10, Number(setting("refreshIntervalSec", 1)) || 1))
  readonly property string tempUnit: String(setting("tempUnit", "C")) === "F" ? "F" : "C"
  readonly property string netUnit: String(setting("netUnit", "bytes")) === "bits" ? "bits" : "bytes"
  readonly property string processSort: String(setting("processSort", "ram")) === "cpu" ? "cpu" : "ram"
  readonly property bool groupProcesses: setting("groupProcesses", true) !== false
  readonly property int processCount: Math.max(3, Math.min(12, Number(setting("processCount", 5)) || 5))
  readonly property string accentPreset: {
    var p = String(setting("accentPreset", "orange"))
    if (p === "blue" || p === "green" || p === "purple" || p === "red") return p
    return "orange"
  }

  property string activeView: "dashboard" // "dashboard" | "tasks" | "settings"
  readonly property bool settingsOpen: activeView === "settings"
  readonly property bool tasksOpen: activeView === "tasks"

  // Task Manager state
  property string taskTab: "apps" // "apps" | "processes"
  property string taskSortBy: "ram" // "name" | "cpu" | "ram"
  property bool taskSortAsc: false
  property bool taskGroupProcesses: true
  property bool taskUserOnly: false
  property string taskSearch: ""
  property string selectedTaskKey: ""
  property string confirmCriticalKey: ""
  property string taskStatusMsg: ""
  property string pendingKillLabel: ""
  property var taskApps: []
  property var taskAllProcesses: []

  // Live metrics state
  property real prevCpuTotal: -1
  property real prevCpuIdle: -1
  property real cpuPercent: 0
  property int cpuTempC: -1
  property real memTotalBytes: 0
  property real memUsedBytes: 0
  property real memAvailableBytes: 0
  property real memCachedBytes: 0
  property real swapTotalBytes: 0
  property real swapUsedBytes: 0
  property bool gpuPresent: false
  property real gpuPercent: 0
  property int gpuTempC: -1
  property int gpuPowerW: -1
  property int gpuClockMhz: -1
  property int gpuMaxClockMhz: -1
  property string gpuName: ""
  property string gpuDriver: ""
  property real gpuVramUsedBytes: 0
  property real gpuVramTotalBytes: 0

  property string hostname: "omarchy"
  property string omarchyVersion: ""
  property int uptimeSec: 0
  property string cpuModel: "Processor"
  property int cpuCores: 1
  property int cpuThreads: 1
  property real cpuFreqGhz: 0
  property var cpuCoreLoads: []
  property real load1: 0
  property real load5: 0
  property real load15: 0

  property int nvmeTempC: -1
  property int fanRpm: -1

  property bool netPresent: false
  property string netIface: ""
  property string netIp: ""
  property real netRxBytes: 0
  property real netTxBytes: 0
  property real netRxBps: 0
  property real netTxBps: 0

  property bool zramPresent: false
  property string zramName: "zram0"
  property string zramAlgo: "zstd"
  property real zramDiskBytes: 0
  property real zramOrigBytes: 0
  property real zramComprBytes: 0
  property real zramMemUsedBytes: 0
  property real zramRatio: 0

  property int storageMountedCount: 0
  property var storageDrives: []
  property var rawProcesses: []

  property var cpuHistory: []
  property int cpuHistoryVersion: 0
  property var memHistory: []
  property int memHistoryVersion: 0
  property var gpuHistory: []
  property int gpuHistoryVersion: 0
  property var netDownHistory: []
  property var netUpHistory: []
  property int netHistoryVersion: 0

  readonly property real ramPercent: memTotalBytes > 0 ? Math.max(0, Math.min(100, Math.round((memUsedBytes / memTotalBytes) * 100))) : 0
  readonly property int swapPercent: swapTotalBytes > 0 ? Math.max(0, Math.min(100, Math.round((swapUsedBytes / swapTotalBytes) * 100))) : 0
  readonly property string collectorScript: decodeURIComponent(Qt.resolvedUrl("collect.sh").toString().replace(/^file:\/\//, ""))

  readonly property var displayedProcesses: {
    var src = rawProcesses || []
    if (src.length === 0) return []
    var items = []
    if (groupProcesses) {
      var map = {}
      for (var i = 0; i < src.length; i++) {
        var p = src[i]
        var key = String(p.name || "process")
        if (!map[key]) {
          map[key] = {
            name: key,
            pid: p.pid,
            count: 1,
            cpu: Number(p.cpu) || 0,
            rssBytes: Number(p.rssBytes) || 0,
            topPidRss: Number(p.rssBytes) || 0
          }
        } else {
          var g = map[key]
          g.count += 1
          g.cpu += Number(p.cpu) || 0
          g.rssBytes += Number(p.rssBytes) || 0
          if ((Number(p.rssBytes) || 0) > g.topPidRss) {
            g.topPidRss = Number(p.rssBytes) || 0
            g.pid = p.pid
          }
        }
      }
      for (var k in map) items.push(map[k])
    } else {
      for (var j = 0; j < src.length; j++) {
        var r = src[j]
        items.push({
          name: String(r.name || "process"),
          pid: r.pid,
          count: 1,
          cpu: Number(r.cpu) || 0,
          rssBytes: Number(r.rssBytes) || 0
        })
      }
    }

    var sortByCpu = root.processSort === "cpu"
    items.sort(function(a, b) {
      if (sortByCpu) {
        if (b.cpu !== a.cpu) return b.cpu - a.cpu
        return b.rssBytes - a.rssBytes
      }
      if (b.rssBytes !== a.rssBytes) return b.rssBytes - a.rssBytes
      return b.cpu - a.cpu
    })

    return items.slice(0, root.processCount)
  }

  readonly property real topProcessMaxMetric: {
    var list = displayedProcesses
    if (!list || list.length === 0) return 1
    if (processSort === "cpu") return Math.max(1, Number(list[0].cpu) || 1)
    return Math.max(1, Number(list[0].rssBytes) || 1)
  }

  readonly property var taskRows: {
    var q = String(taskSearch || "").replace(/^\s+|\s+$/g, "").toLowerCase()
    var rows = []
    if (taskTab === "apps") {
      var apps = taskApps || []
      for (var i = 0; i < apps.length; i++) {
        var a = apps[i]
        var pidList = Array.isArray(a.pids) ? a.pids : []
        var hay = (String(a.name || "") + " " + String(a.title || "") + " " + String(a.appClass || "") + " " + pidList.join(" ")).toLowerCase()
        if (q && hay.indexOf(q) === -1) continue
        rows.push({
          key: "app:" + String(a.appClass || a.name),
          kind: "app",
          name: String(a.name || "App"),
          appClass: String(a.appClass || ""),
          risk: "user",
          owned: true,
          subtitle: strings.tn("tasks.windows", Number(a.windowCount) || 1).arg(Number(a.windowCount) || 1)
            + " • " + strings.tn("processes.count", Number(a.processCount) || pidList.length).arg(Number(a.processCount) || pidList.length),
          address: String(a.address || ""),
          pids: pidList,
          cpu: Number(a.cpu) || 0,
          rssBytes: Number(a.rssBytes) || 0
        })
      }
    } else {
      var src = taskAllProcesses || []
      if (taskGroupProcesses) {
        var map = {}
        for (var j = 0; j < src.length; j++) {
          var p = src[j]
          var pRisk = String(p.risk || "user")
          var pOwned = p.owned !== false
          if (taskUserOnly && (pRisk !== "user" || !pOwned)) continue
          var pname = String(p.name || "process")
          if (!map[pname]) {
            map[pname] = {
              key: "grp:" + pname,
              kind: "group",
              name: pname,
              appClass: pname,
              risk: pRisk,
              owned: pOwned,
              pids: [Number(p.pid)],
              topPid: Number(p.pid),
              topPidRss: Number(p.rssBytes) || 0,
              cpu: Number(p.cpu) || 0,
              rssBytes: Number(p.rssBytes) || 0
            }
          } else {
            var g = map[pname]
            g.pids.push(Number(p.pid))
            g.cpu += Number(p.cpu) || 0
            g.rssBytes += Number(p.rssBytes) || 0
            if (pRisk === "critical") g.risk = "critical"
            else if (pRisk === "service" && g.risk === "user") g.risk = "service"
            if (!pOwned) g.owned = false
            if ((Number(p.rssBytes) || 0) > g.topPidRss) {
              g.topPidRss = Number(p.rssBytes) || 0
              g.topPid = Number(p.pid)
            }
          }
        }
        for (var k in map) {
          var item = map[k]
          var hayG = (item.name + " " + item.pids.join(" ")).toLowerCase()
          if (q && hayG.indexOf(q) === -1) continue
          item.subtitle = item.pids.length > 1
            ? strings.tn("processes.count", item.pids.length).arg(item.pids.length)
            : "PID " + item.topPid
          rows.push(item)
        }
      } else {
        for (var m = 0; m < src.length; m++) {
          var pr = src[m]
          var prRisk = String(pr.risk || "user")
          var prOwned = pr.owned !== false
          if (taskUserOnly && (prRisk !== "user" || !prOwned)) continue
          var pid = Number(pr.pid)
          var nm = String(pr.name || "process")
          var hayP = (nm + " " + pid).toLowerCase()
          if (q && hayP.indexOf(q) === -1) continue
          rows.push({
            key: "pid:" + pid,
            kind: "proc",
            name: nm,
            appClass: nm,
            risk: prRisk,
            owned: prOwned,
            subtitle: "PID " + pid + " • " + String(pr.state || "S"),
            address: "",
            pids: [pid],
            cpu: Number(pr.cpu) || 0,
            rssBytes: Number(pr.rssBytes) || 0
          })
        }
      }
    }

    var sortKey = root.taskSortBy
    var asc = root.taskSortAsc
    rows.sort(function(x, y) {
      var cmp = 0
      if (sortKey === "name") cmp = x.name.toLowerCase().localeCompare(y.name.toLowerCase())
      else if (sortKey === "cpu") cmp = (x.cpu - y.cpu) || (x.rssBytes - y.rssBytes)
      else cmp = (x.rssBytes - y.rssBytes) || (x.cpu - y.cpu)
      return asc ? cmp : -cmp
    })
    return rows
  }

  readonly property var selectedTaskItem: {
    var rows = taskRows
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].key === selectedTaskKey) return rows[i]
    }
    return null
  }

  function resolveTaskIcon(nameOrClass) {
    var s = String(nameOrClass || "").trim()
    if (!s) return ""
    var rev = DesktopEntries.applications.values.length
    var slug = s.toLowerCase().replace(/[^a-z0-9._-]+/g, "-")
    var p = Quickshell.iconPath(s, true) || Quickshell.iconPath(slug, true)
    if (p) return p
    var entry = DesktopEntries.heuristicLookup(s) || DesktopEntries.heuristicLookup(slug)
    if (entry && entry.icon) {
      var ic = String(entry.icon)
      return ic.charAt(0) === "/" ? "file://" + encodeURI(ic) : Quickshell.iconPath(ic, true)
    }
    return ""
  }

  function setTaskSort(col) {
    if (taskSortBy === col) taskSortAsc = !taskSortAsc
    else {
      taskSortBy = col
      taskSortAsc = (col === "name")
    }
  }

  function isCriticalTask(item) {
    if (!item) return false
    if (item.risk === "critical") return true
    var n = String(item.name || "").toLowerCase()
    return n === "hyprland" || n === "quickshell" || n === "systemd" || n === "dbus-daemon"
  }

  function isProtectedTask(item) {
    if (!item) return false
    return item.risk === "critical" || item.risk === "service"
  }

  function focusSelectedTask() {
    var item = selectedTaskItem
    if (!item || !item.address || !/^0x[0-9a-f]+$/i.test(item.address)) return
    Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "address:" + item.address])
    root.close()
  }

  function stopSelectedTask(force) {
    var item = selectedTaskItem
    if (!item || !Array.isArray(item.pids) || item.pids.length === 0) return
    if (item.owned === false) {
      taskStatusMsg = strings.t("tasks.warnRoot")
      return
    }
    if (force && isCriticalTask(item)) {
      taskStatusMsg = strings.t("tasks.warnCritical")
      return
    }
    if (isProtectedTask(item) && confirmCriticalKey !== item.key) {
      confirmCriticalKey = item.key
      taskStatusMsg = isCriticalTask(item)
        ? "Click End task again to confirm stopping " + item.name
        : "Click again to confirm stopping service " + item.name
      return
    }
    confirmCriticalKey = ""
    var sig = force ? "-KILL" : "-TERM"
    var safePids = []
    for (var i = 0; i < item.pids.length; i++) {
      var p = parseInt(item.pids[i], 10)
      if (isFinite(p) && p > 1) safePids.push(String(p))
    }
    if (safePids.length === 0) return
    pendingKillLabel = (force ? "Force killed " : "Stopped ") + item.name
    killProc.command = ["kill", sig].concat(safePids)
    killProc.running = true
  }

  function updateSetting(key, value) {
    var entry = {}
    for (var k in root.settings) {
      if (k !== "id") entry[k] = root.settings[k]
    }
    entry[key] = value
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
      root.bar.shell.updateEntryInline(root.moduleName, entry)
    }
  }

  function formatTemp(tempC) {
    var c = Number(tempC)
    if (!isFinite(c) || c < 0) return "—"
    if (tempUnit === "F") return Math.round(c * 9 / 5 + 32) + "°F"
    return Math.round(c) + "°C"
  }

  function formatTempNum(tempC) {
    var c = Number(tempC)
    if (!isFinite(c) || c < 0) return "—"
    if (tempUnit === "F") return Math.round(c * 9 / 5 + 32) + "°"
    return Math.round(c) + "°"
  }

  function tempTint(tempC, fallbackColor) {
    var c = Number(tempC)
    if (!isFinite(c) || c < 0) return fallbackColor
    if (c >= 85) return root.urgent
    if (c >= 70) return root.warning
    return fallbackColor
  }

  function formatGBDecimal(bytes) {
    var gb = Number(bytes) / (1024 * 1024 * 1024)
    if (!isFinite(gb) || gb < 0) return "0.0"
    return gb.toFixed(1)
  }

  function formatDiskGB(bytes) {
    var gb = Number(bytes) / (1024 * 1024 * 1024)
    if (!isFinite(gb) || gb < 0) return "0"
    return String(Math.round(gb))
  }

  function formatNetTotal(bytes) {
    var b = Number(bytes)
    if (!isFinite(b) || b < 0) return "0 B"
    if (b < 1024) return Math.round(b) + " B"
    if (b < 1024 * 1024) return (b / 1024).toFixed(1) + " KB"
    if (b < 1024 * 1024 * 1024) return (b / (1024 * 1024)).toFixed(1) + " MB"
    return (b / (1024 * 1024 * 1024)).toFixed(2) + " GB"
  }

  function formatNetRate(bps) {
    var b = Number(bps)
    if (!isFinite(b) || b < 0) b = 0
    if (netUnit === "bits") {
      var bits = b * 8
      if (bits < 1000) return Math.round(bits) + " bps"
      if (bits < 1000 * 1000) return (bits / 1000).toFixed(1) + " Kbps"
      if (bits < 1000 * 1000 * 1000) return (bits / (1000 * 1000)).toFixed(1) + " Mbps"
      return (bits / (1000 * 1000 * 1000)).toFixed(2) + " Gbps"
    }
    if (b < 1024) return Math.round(b) + " B/s"
    if (b < 1024 * 1024) return (b / 1024).toFixed(1) + " KB/s"
    if (b < 1024 * 1024 * 1024) return (b / (1024 * 1024)).toFixed(1) + " MB/s"
    return (b / (1024 * 1024 * 1024)).toFixed(2) + " GB/s"
  }

  function formatBarNet(bps) {
    var b = Number(bps)
    if (!isFinite(b) || b < 0) b = 0
    if (netUnit === "bits") {
      var bits = b * 8
      if (bits < 1000) return Math.round(bits) + "b"
      if (bits < 1000 * 1000) return Math.round(bits / 1000) + "k"
      if (bits < 1000 * 1000 * 1000) return (bits / (1000 * 1000)).toFixed(1) + "M"
      return (bits / (1000 * 1000 * 1000)).toFixed(1) + "G"
    }
    if (b < 1024) return Math.round(b / 1024) + "K"
    if (b < 1024 * 1024) return Math.round(b / 1024) + "K"
    if (b < 1024 * 1024 * 1024) return (b / (1024 * 1024)).toFixed(1) + "M"
    return (b / (1024 * 1024 * 1024)).toFixed(1) + "G"
  }

  function pushSample(arr, val) {
    var next = (arr || []).slice()
    next.push(val)
    if (next.length > 60) next = next.slice(next.length - 60)
    return next
  }

  function formatGiBShort(bytes) {
    var gb = Number(bytes) / (1024 * 1024 * 1024)
    if (!isFinite(gb) || gb < 0) return "0"
    return String(Math.round(gb))
  }

  function formatBarRam(used, total) {
    if (total <= 0) return "—"
    return formatGiBShort(used) + "/" + formatGiBShort(total) + "G"
  }

  function formatSize(bytes, forceOneDecimal) {
    var b = Number(bytes)
    if (!isFinite(b) || b < 0) return "—"
    var mib = b / (1024 * 1024)
    var gib = b / (1024 * 1024 * 1024)
    if (gib >= 100 && !forceOneDecimal) return Math.round(gib) + " GiB"
    if (gib >= 10 && !forceOneDecimal) return Math.round(gib) + " GiB"
    if (gib >= 0.45) return gib.toFixed(1) + " GiB"
    if (mib >= 10) return Math.round(mib) + " MiB"
    if (mib >= 0.1) return mib.toFixed(1) + " MiB"
    return Math.round(b / 1024) + " KiB"
  }

  function formatPairGiB(used, total) {
    if (total <= 0) return "—"
    var gib = total / (1024 * 1024 * 1024)
    if (gib >= 10) {
      return Math.round(used / (1024 * 1024 * 1024)) + " / " + Math.round(gib) + " GiB"
    }
    if (gib >= 1.0) {
      return (used / (1024 * 1024 * 1024)).toFixed(1) + " / " + gib.toFixed(1) + " GiB"
    }
    return Math.round(used / (1024 * 1024)) + " / " + Math.round(total / (1024 * 1024)) + " MiB"
  }

  function formatVramPair(used, total) {
    if (total <= 0) return "—"
    var gib = total / (1024 * 1024 * 1024)
    var pct = Math.round((used / total) * 100)
    if (gib >= 1.0) {
      return (used / (1024 * 1024 * 1024)).toFixed(1) + " / " + gib.toFixed(1) + " GiB (" + pct + "%)"
    }
    return Math.round(used / (1024 * 1024)) + " / " + Math.round(total / (1024 * 1024)) + " MiB (" + pct + "%)"
  }

  function formatUptime(sec) {
    var s = Math.max(0, Math.floor(Number(sec) || 0))
    var days = Math.floor(s / 86400)
    var hrs = Math.floor((s % 86400) / 3600)
    var mins = Math.floor((s % 3600) / 60)
    if (days > 0) return "up " + days + "d " + hrs + "h"
    if (hrs > 0) return "up " + hrs + "h " + mins + "m"
    return "up " + mins + "m"
  }

  function updateCpuUsage(totalJiffies, idleJiffies) {
    var t = Number(totalJiffies)
    var id = Number(idleJiffies)
    if (!isFinite(t) || !isFinite(id) || t <= 0) return
    if (prevCpuTotal >= 0 && t > prevCpuTotal) {
      var dt = t - prevCpuTotal
      var didle = Math.max(0, id - prevCpuIdle)
      var pct = Math.max(0, Math.min(100, Math.round(((dt - didle) / dt) * 100)))
      cpuPercent = pct
      var next = cpuHistory.slice()
      next.push(pct)
      if (next.length > 60) next = next.slice(next.length - 60)
      cpuHistory = next
      cpuHistoryVersion += 1
    }
    prevCpuTotal = t
    prevCpuIdle = id
  }

  function applyBarPayload(raw) {
    try {
      var d = JSON.parse(raw)
      updateCpuUsage(d.cpuTotal, d.cpuIdle)
      memTotalBytes = Number(d.memTotal) || 0
      memUsedBytes = Number(d.memUsed) || 0
      if (memTotalBytes > 0) {
        memHistory = pushSample(memHistory, ramPercent)
        memHistoryVersion += 1
      }
      cpuTempC = d.cpuTempC !== undefined ? Number(d.cpuTempC) : -1
      gpuPresent = d.gpuPresent === true
      if (gpuPresent && d.gpuLoad !== undefined && Number(d.gpuLoad) >= 0) {
        gpuPercent = Number(d.gpuLoad)
        gpuHistory = pushSample(gpuHistory, gpuPercent)
        gpuHistoryVersion += 1
      }
      if (d.netPresent === true) {
        netPresent = true
        netRxBps = Math.max(0, Number(d.netRxBps) || 0)
        netTxBps = Math.max(0, Number(d.netTxBps) || 0)
        netDownHistory = pushSample(netDownHistory, netRxBps)
        netUpHistory = pushSample(netUpHistory, netTxBps)
        netHistoryVersion += 1
      }
    } catch (e) {}
  }

  function applyFullPayload(raw) {
    try {
      var d = JSON.parse(raw)
      if (d.hostname) hostname = String(d.hostname)
      if (d.omarchyVersion) omarchyVersion = String(d.omarchyVersion)
      uptimeSec = Number(d.uptimeSec) || 0

      if (d.cpu) {
        cpuModel = String(d.cpu.model || "Processor")
        cpuCores = Math.max(1, Number(d.cpu.cores) || 1)
        cpuThreads = Math.max(1, Number(d.cpu.threads) || 1)
        cpuFreqGhz = Number(d.cpu.avgClockGhz) || 0
        cpuTempC = d.cpu.tempC !== undefined ? Number(d.cpu.tempC) : -1
        cpuCoreLoads = Array.isArray(d.cpu.coreLoads) ? d.cpu.coreLoads : []
        load1 = Number(d.cpu.load1) || 0
        load5 = Number(d.cpu.load5) || 0
        load15 = Number(d.cpu.load15) || 0
        updateCpuUsage(d.cpu.totalJiffies, d.cpu.idleJiffies)
      }

      if (d.memory) {
        memTotalBytes = Number(d.memory.totalBytes) || 0
        memUsedBytes = Number(d.memory.usedBytes) || 0
        memAvailableBytes = Number(d.memory.availableBytes) || 0
        memCachedBytes = Number(d.memory.cachedBytes) || 0
        swapTotalBytes = Number(d.memory.swapTotalBytes) || 0
        swapUsedBytes = Number(d.memory.swapUsedBytes) || 0
        if (memTotalBytes > 0) {
          memHistory = pushSample(memHistory, ramPercent)
          memHistoryVersion += 1
        }

        if (d.memory.zram && d.memory.zram.present) {
          zramPresent = true
          zramName = String(d.memory.zram.name || "zram0")
          zramAlgo = String(d.memory.zram.algo || "zstd")
          zramDiskBytes = Number(d.memory.zram.diskSizeBytes) || 0
          zramOrigBytes = Number(d.memory.zram.origBytes) || 0
          zramComprBytes = Number(d.memory.zram.comprBytes) || 0
          zramMemUsedBytes = Number(d.memory.zram.memUsedBytes) || 0
          zramRatio = Number(d.memory.zram.ratio) || 0
        } else {
          zramPresent = false
        }
      }

      if (d.storage) {
        storageMountedCount = Number(d.storage.mountedCount) || 0
        storageDrives = d.storage.drives || []
      }

      if (d.gpu && d.gpu.present) {
        gpuPresent = true
        gpuName = String(d.gpu.name || "GPU")
        gpuDriver = String(d.gpu.driver || "")
        gpuPercent = Number(d.gpu.loadPercent) || 0
        gpuTempC = d.gpu.tempC !== undefined ? Number(d.gpu.tempC) : -1
        gpuPowerW = d.gpu.powerW !== undefined ? Number(d.gpu.powerW) : -1
        gpuClockMhz = d.gpu.clockMhz !== undefined ? Number(d.gpu.clockMhz) : -1
        gpuMaxClockMhz = d.gpu.maxClockMhz !== undefined ? Number(d.gpu.maxClockMhz) : -1
        gpuVramUsedBytes = Number(d.gpu.vramUsedBytes) || 0
        gpuVramTotalBytes = Number(d.gpu.vramTotalBytes) || 0
        gpuHistory = pushSample(gpuHistory, gpuPercent)
        gpuHistoryVersion += 1
      } else {
        gpuPresent = false
      }

      if (d.thermals) {
        nvmeTempC = d.thermals.nvmeTempC !== undefined ? Number(d.thermals.nvmeTempC) : -1
        fanRpm = d.thermals.fanRpm !== undefined ? Number(d.thermals.fanRpm) : -1
      }

      if (d.network && d.network.present) {
        var newIface = String(d.network.iface || "")
        if (netIface !== "" && netIface !== newIface) {
          netDownHistory = []
          netUpHistory = []
        }
        netPresent = true
        netIface = newIface
        netIp = String(d.network.ip || "")
        netRxBytes = Number(d.network.rxBytes) || 0
        netTxBytes = Number(d.network.txBytes) || 0
        netRxBps = Math.max(0, Number(d.network.rxBps) || 0)
        netTxBps = Math.max(0, Number(d.network.txBps) || 0)
        netDownHistory = pushSample(netDownHistory, netRxBps)
        netUpHistory = pushSample(netUpHistory, netTxBps)
        netHistoryVersion += 1
      } else {
        netPresent = false
      }

      if (d.processes) {
        rawProcesses = d.processes
      }
    } catch (e) {}
  }

  function applyTasksPayload(raw) {
    try {
      var d = JSON.parse(raw)
      if (d.cpuTotal !== undefined && d.cpuIdle !== undefined) {
        updateCpuUsage(d.cpuTotal, d.cpuIdle)
      }
      if (d.memTotalBytes !== undefined) memTotalBytes = Number(d.memTotalBytes) || memTotalBytes
      if (d.memUsedBytes !== undefined) memUsedBytes = Number(d.memUsedBytes) || memUsedBytes
      taskApps = Array.isArray(d.apps) ? d.apps : []
      taskAllProcesses = Array.isArray(d.processes) ? d.processes : []
    } catch (e) {}
  }

  function pollNow() {
    if (root.opened && root.tasksOpen) {
      if (!tasksProc.running) tasksProc.running = true
    } else if (root.opened) {
      if (!fullProc.running) fullProc.running = true
    } else {
      if (!barProc.running) barProc.running = true
    }
  }

  onOpenedChanged: {
    if (opened) {
      confirmCriticalKey = ""
      taskStatusMsg = ""
      pollNow()
    }
  }

  onActiveViewChanged: {
    confirmCriticalKey = ""
    taskStatusMsg = ""
    if (root.opened) pollNow()
  }

  Component.onCompleted: pollNow()

  Process {
    id: barProc
    command: [root.collectorScript, "--bar"]
    stdout: StdioCollector {
      onStreamFinished: root.applyBarPayload(text)
    }
  }

  Process {
    id: fullProc
    command: [root.collectorScript, "--full"]
    stdout: StdioCollector {
      onStreamFinished: root.applyFullPayload(text)
    }
  }

  Process {
    id: tasksProc
    command: [root.collectorScript, "--tasks"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyTasksPayload(text)
    }
  }

  Process {
    id: killProc
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.taskStatusMsg = root.pendingKillLabel || "Stopped process"
      } else {
        root.taskStatusMsg = "Unable to stop process (permission denied or exited)"
      }
      root.pendingKillLabel = ""
      tasksRefreshTimer.restart()
    }
  }

  Timer {
    id: tasksRefreshTimer
    interval: 220
    repeat: false
    onTriggered: root.pollNow()
  }

  Timer {
    id: pollTimer
    interval: root.tasksOpen ? 2000 : Math.round(root.refreshIntervalSec * 1000)
    running: true
    repeat: true
    onTriggered: root.pollNow()
  }

  readonly property real leftBarGap: barButton.vertical ? 0 : Style.space(14)
  implicitWidth: leftBarGap + barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  // ---- Bar Widget Button ----
  WidgetButton {
    id: barButton
    x: root.leftBarGap
    y: 0
    width: implicitWidth
    height: implicitHeight
    bar: root.bar
    labelVisible: false
    hasVisualContent: true
    fixedWidth: vertical ? barSize : Math.max(Style.space(28), barRow.implicitWidth + Style.space(16))
    fixedHeight: vertical ? Math.max(Style.space(28), barCol.implicitHeight + Style.space(12)) : barSize
    tooltipText: strings.t("tooltip.summary")
      .arg(Math.round(root.cpuPercent))
      .arg(root.formatTemp(root.cpuTempC))
      .arg(root.formatSize(root.memUsedBytes))
      .arg(root.formatSize(root.memTotalBytes))
      .arg(root.gpuPresent ? Math.round(root.gpuPercent) : 0)
    onPressed: function(button) {
      if (button === Qt.LeftButton) {
        if (root.opened && root.activeView !== "dashboard") {
          root.activeView = "dashboard"
        } else if (!root.opened) {
          root.activeView = "dashboard"
          root.open()
        } else {
          root.close()
        }
      } else if (button === Qt.RightButton) {
        if (!root.opened) {
          root.activeView = "tasks"
          root.open()
        } else if (!root.tasksOpen) {
          root.activeView = "tasks"
        } else {
          root.close()
        }
      } else if (button === Qt.MiddleButton) {
        if (!root.opened) {
          root.activeView = "settings"
          root.open()
        } else if (!root.settingsOpen) {
          root.activeView = "settings"
        } else {
          root.close()
        }
      }
    }

    Row {
      id: barRow
      visible: !barButton.vertical
      anchors.centerIn: parent
      spacing: Style.space(11)
      scale: barButton.pressScale

      // CPU
      Row {
        visible: root.showCpu
        spacing: Style.space(5)
        anchors.verticalCenter: parent.verticalCenter
        Text {
          textFormat: Text.PlainText
          text: "󰻠"
          color: root.barBlueColor
          font.family: barButton.fontFamily
          font.pixelSize: Style.bar.iconFont
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          textFormat: Text.PlainText
          text: Math.round(root.cpuPercent) + "%"
          color: barButton.foreground
          font.family: barButton.fontFamily
          font.pixelSize: Style.font.bodySmall
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // Temp
      Row {
        visible: root.showTemp && root.cpuTempC >= 0
        spacing: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        Text {
          textFormat: Text.PlainText
          text: ""
          color: root.tempTint(root.cpuTempC, root.warning)
          font.family: barButton.fontFamily
          font.pixelSize: Style.bar.iconFont
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          textFormat: Text.PlainText
          text: root.formatTempNum(root.cpuTempC)
          color: root.cpuTempC >= 85 ? root.urgent : barButton.foreground
          font.family: barButton.fontFamily
          font.pixelSize: Style.font.bodySmall
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // Memory
      Row {
        visible: root.showRam && root.memTotalBytes > 0
        spacing: Style.space(5)
        anchors.verticalCenter: parent.verticalCenter
        Text {
          textFormat: Text.PlainText
          text: ""
          color: root.netDownColor
          font.family: barButton.fontFamily
          font.pixelSize: Style.bar.iconFont
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          textFormat: Text.PlainText
          text: root.ramPercent + "%"
          color: barButton.foreground
          font.family: barButton.fontFamily
          font.pixelSize: Style.font.bodySmall
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // GPU
      Row {
        visible: root.showGpu && root.gpuPresent
        spacing: Style.space(5)
        anchors.verticalCenter: parent.verticalCenter
        Text {
          textFormat: Text.PlainText
          text: "󰢮"
          color: Commons.Color.accent
          font.family: barButton.fontFamily
          font.pixelSize: Style.bar.iconFont
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          textFormat: Text.PlainText
          text: Math.round(root.gpuPercent) + "%"
          color: barButton.foreground
          font.family: barButton.fontFamily
          font.pixelSize: Style.font.bodySmall
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // Network Down
      Row {
        visible: root.showNetDown && root.netPresent
        spacing: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        Text {
          textFormat: Text.PlainText
          text: "↓"
          color: root.netDownColor
          font.family: barButton.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          textFormat: Text.PlainText
          text: root.formatBarNet(root.netRxBps)
          color: barButton.foreground
          font.family: barButton.fontFamily
          font.pixelSize: Style.font.bodySmall
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // Network Up
      Row {
        visible: root.showNetUp && root.netPresent
        spacing: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        Text {
          textFormat: Text.PlainText
          text: "↑"
          color: root.netUpColor
          font.family: barButton.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          textFormat: Text.PlainText
          text: root.formatBarNet(root.netTxBps)
          color: barButton.foreground
          font.family: barButton.fontFamily
          font.pixelSize: Style.font.bodySmall
          anchors.verticalCenter: parent.verticalCenter
        }
      }
    }

    Column {
      id: barCol
      visible: barButton.vertical
      anchors.centerIn: parent
      spacing: Style.space(3)
      scale: barButton.pressScale

      Text {
        visible: root.showCpu
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: Math.round(root.cpuPercent) + "%"
        color: barButton.foreground
        font.family: barButton.fontFamily
        font.pixelSize: Style.font.caption
      }
      Text {
        visible: root.showTemp && root.cpuTempC >= 0
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: root.formatTemp(root.cpuTempC)
        color: root.tempTint(root.cpuTempC, barButton.foreground)
        font.family: barButton.fontFamily
        font.pixelSize: Style.font.caption
      }
      Text {
        visible: root.showRam && root.memTotalBytes > 0
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: root.formatGiBShort(root.memUsedBytes) + "G"
        color: barButton.foreground
        font.family: barButton.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  // ---- Popup Dashboard Panel ----
  KeyboardPanel {
    id: panel
    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(424))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: root.settingsOpen ? settingsCol.implicitHeight : (root.tasksOpen ? tasksCol.implicitHeight : scrollView.height)

      onCloseRequested: {
        if (root.tasksOpen && root.taskSearch !== "") {
          root.taskSearch = ""
          taskSearchInput.text = ""
        } else if (root.activeView !== "dashboard") {
          root.activeView = "dashboard"
        } else {
          root.close()
        }
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_R && !taskSearchInput.activeFocus) {
          root.pollNow()
          event.accepted = true
        }
      }

      Flickable {
        id: scrollView
        visible: root.activeView === "dashboard"
        width: parent.width
        height: Math.min(contentHeight, Math.max(Style.space(260), panel.availableCardHeight - panel.verticalContentInset))
        contentWidth: width
        contentHeight: mainColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        ScrollBar.vertical: ScrollBar {
          policy: scrollView.contentHeight > scrollView.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        }

        Column {
          id: mainColumn
          width: scrollView.width
          spacing: Style.space(10)

          // ---- Header ----
          Item {
            width: parent.width
            implicitHeight: Math.max(headerIcon.implicitHeight, headerLabels.implicitHeight, settingsBtn.implicitHeight)

            Text {
              id: headerIcon
              textFormat: Text.PlainText
              text: "󰻠"
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Column {
              id: headerLabels
              anchors.left: headerIcon.right
              anchors.leftMargin: Style.space(10)
              anchors.right: headerActions.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.cpuModel
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.hostname
                  + (root.omarchyVersion ? " • Omarchy " + root.omarchyVersion : "")
                  + " • " + root.formatUptime(root.uptimeSec)
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            Row {
              id: headerActions
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              PanelActionButton {
                id: tasksBtn
                iconText: ""
                tooltipText: strings.t("header.btop")
                fontSize: Style.font.body
                foreground: root.muted
                hoverColor: root.accent
                fontFamily: root.fontFamily
                bordered: true
                onClicked: {
                  Quickshell.execDetached(["omarchy-launch-or-focus-tui", "btop"])
                  root.close()
                }

                Text {
                  textFormat: Text.PlainText
                  x: Math.round((parent.width - width) / 2)
                  y: Math.round((parent.height - height) / 2)
                  text: "B"
                  color: tasksBtn.enabled ? "#d70000" : Qt.darker("#d70000", 2.0)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                }
              }

              PanelActionButton {
                id: settingsBtn
                iconText: "󰒓"
                fontSize: Style.font.body
                foreground: root.muted
                hoverColor: root.accent
                fontFamily: root.fontFamily
                bordered: true
                onClicked: root.activeView = "settings"
              }
            }
          }

          // ---- 2x2 Telemetry Grid (CPU / Memory / GPU / Disk) ----
          Rectangle {
            id: telemetryGrid
            width: parent.width
            implicitHeight: topGridRow.implicitHeight + 1 + bottomGridRow.implicitHeight
            color: root.cardBg
            border.width: 1
            border.color: root.cardBorder
            radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
            clip: true

            readonly property real halfWidth: Math.floor((width - 1) / 2)
            readonly property var primaryDrive: root.storageDrives.length > 0 ? root.storageDrives[0] : null
            readonly property int coreBarCount: Math.max(1, root.cpuCoreLoads && root.cpuCoreLoads.length > 0 ? root.cpuCoreLoads.length : root.cpuThreads)
            readonly property string gpuMetaText: {
              if (!root.gpuPresent) return strings.t("grid.notDetected")
              var parts = []
              if (root.gpuClockMhz >= 0 && root.gpuMaxClockMhz > 0) {
                parts.push(root.gpuClockMhz + " / " + root.gpuMaxClockMhz + " MHz")
              } else if (root.gpuClockMhz >= 0) {
                parts.push(root.gpuClockMhz + " MHz")
              } else if (root.gpuPowerW >= 0) {
                parts.push(root.gpuPowerW + " W")
              }
              if (root.gpuTempC >= 0) {
                parts.push(root.formatTemp(root.gpuTempC))
              }
              return parts.length > 0 ? parts.join(" · ") : (root.gpuDriver || "—")
            }

            Column {
              width: parent.width

              // Top Row: CPU | Memory
              Row {
                id: topGridRow
                width: parent.width
                readonly property real cellH: Math.max(cpuCellCol.implicitHeight, memCellCol.implicitHeight) + Style.space(18)

                // Q1: CPU
                Item {
                  width: telemetryGrid.halfWidth
                  height: topGridRow.cellH

                  Column {
                    id: cpuCellCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Style.space(10)
                    anchors.topMargin: Style.space(9)
                    spacing: Style.space(6)

                    Row {
                      width: parent.width
                      Text {
                        textFormat: Text.PlainText
                        text: strings.t("grid.cpu")
                        color: root.muted
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        anchors.baseline: cpuPctText.baseline
                      }
                      Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - cpuPctText.implicitWidth); height: 1 }
                      Text {
                        id: cpuPctText
                        textFormat: Text.PlainText
                        text: Math.round(root.cpuPercent) + "%"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.heading
                        font.bold: true
                      }
                    }

                    LoadHistoryChart {
                      width: parent.width
                      height: Style.space(26)
                      active: root.opened && root.activeView === "dashboard"
                      samples: root.cpuHistory
                      samplesVersion: root.cpuHistoryVersion
                      maxValue: 100
                      showGrid: false
                      showBaseline: true
                      accentColor: root.accent
                      gridColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.10)
                    }

                    Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      text: (root.cpuFreqGhz > 0 ? root.cpuFreqGhz.toFixed(2) + " GHz" : "—")
                        + (root.cpuTempC >= 0 ? " · " + root.formatTemp(root.cpuTempC) : "")
                      color: root.muted
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }

                    Row {
                      id: coreBarsRow
                      visible: root.showCores
                      width: parent.width
                      height: Style.space(16)
                      spacing: telemetryGrid.coreBarCount > 10 ? Style.space(2) : Style.space(3)

                      Repeater {
                        model: telemetryGrid.coreBarCount
                        Rectangle {
                          required property int index
                          readonly property int totalCount: telemetryGrid.coreBarCount
                          readonly property real coreLoad: (root.cpuCoreLoads && index < root.cpuCoreLoads.length)
                            ? Math.max(0, Math.min(100, Number(root.cpuCoreLoads[index]) || 0))
                            : 0
                          width: Math.max(2, (coreBarsRow.width - coreBarsRow.spacing * (totalCount - 1)) / totalCount)
                          height: coreBarsRow.height
                          radius: Style.space(1)
                          color: root.trackColor
                          clip: true

                          Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: coreLoad > 0
                              ? Math.max(3, Math.round(2 + (parent.height - 2) * (coreLoad / 100)))
                              : 2
                            color: coreLoad >= 85 ? root.urgent : root.accent
                            Behavior on height {
                              NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
                            }
                          }
                        }
                      }
                    }
                  }
                }

                // Vertical Divider
                Rectangle {
                  width: 1
                  height: topGridRow.cellH
                  color: root.cardBorder
                }

                // Q2: Memory
                Item {
                  width: topGridRow.width - telemetryGrid.halfWidth - 1
                  height: topGridRow.cellH

                  Item {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    anchors.topMargin: Style.space(9)
                    anchors.bottomMargin: Style.space(9)

                    Column {
                      id: memCellCol
                      width: parent.width
                      height: parent.height

                      Row {
                        id: memHdrRow
                        width: parent.width
                        Text {
                          textFormat: Text.PlainText
                          text: strings.t("grid.memory")
                          color: root.muted
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.bodySmall
                          anchors.baseline: memPctText.baseline
                        }
                        Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - memPctText.implicitWidth); height: 1 }
                        Text {
                          id: memPctText
                          textFormat: Text.PlainText
                          text: root.ramPercent + "%"
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.heading
                          font.bold: true
                        }
                      }
                    }

                    LoadHistoryChart {
                      width: parent.width
                      height: Style.space(34)
                      anchors.bottom: memSubText.top
                      anchors.bottomMargin: Style.space(8)
                      active: root.opened && root.activeView === "dashboard"
                      samples: root.memHistory
                      samplesVersion: root.memHistoryVersion
                      maxValue: 100
                      showGrid: false
                      showBaseline: true
                      accentColor: root.accent
                      gridColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.10)
                    }

                    Text {
                      id: memSubText
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.bottom: parent.bottom
                      textFormat: Text.PlainText
                      text: strings.t("grid.of").arg(root.formatGBDecimal(root.memUsedBytes)).arg(root.formatGBDecimal(root.memTotalBytes))
                        + " · " + strings.t("grid.swap").arg(root.swapPercent)
                      color: root.muted
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }
                }
              }

              // Horizontal Center Divider
              Rectangle {
                width: parent.width
                height: 1
                color: root.cardBorder
              }

              // Bottom Row: GPU | Disk /
              Row {
                id: bottomGridRow
                width: parent.width
                readonly property real cellH: Math.max(gpuCellCol.implicitHeight, diskCellCol.implicitHeight, Style.space(86))

                // Q3: GPU
                Item {
                  width: telemetryGrid.halfWidth
                  height: bottomGridRow.cellH

                  Item {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    anchors.topMargin: Style.space(9)
                    anchors.bottomMargin: Style.space(9)

                    Column {
                      id: gpuCellCol
                      width: parent.width
                      spacing: Style.space(6)

                      Row {
                        width: parent.width
                        Text {
                          textFormat: Text.PlainText
                          text: strings.t("grid.gpu")
                          color: root.muted
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.bodySmall
                          anchors.baseline: gpuPctText.baseline
                        }
                        Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - gpuPctText.implicitWidth); height: 1 }
                        Text {
                          id: gpuPctText
                          textFormat: Text.PlainText
                          text: root.gpuPresent ? Math.round(root.gpuPercent) + "%" : "—"
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.heading
                          font.bold: true
                        }
                      }

                      LoadHistoryChart {
                        width: parent.width
                        height: Style.space(26)
                        active: root.opened && root.activeView === "dashboard"
                        samples: root.gpuHistory
                        samplesVersion: root.gpuHistoryVersion
                        maxValue: 100
                        showGrid: false
                        showBaseline: true
                        accentColor: root.accent
                        gridColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.10)
                      }

                      Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: telemetryGrid.gpuMetaText
                        color: root.muted
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                      }
                    }
                  }
                }

                // Vertical Divider
                Rectangle {
                  width: 1
                  height: bottomGridRow.cellH
                  color: root.cardBorder
                }

                // Q4: Disk /
                Item {
                  width: bottomGridRow.width - telemetryGrid.halfWidth - 1
                  height: bottomGridRow.cellH

                  Item {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    anchors.topMargin: Style.space(9)
                    anchors.bottomMargin: Style.space(9)

                    Column {
                      id: diskCellCol
                      width: parent.width

                      Row {
                        width: parent.width
                        Text {
                          textFormat: Text.PlainText
                          text: telemetryGrid.primaryDrive
                            ? (strings.t("grid.disk") + " " + String(telemetryGrid.primaryDrive.mount || "/"))
                            : strings.t("grid.disk")
                          color: root.muted
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.bodySmall
                          anchors.baseline: diskPctText.baseline
                        }
                        Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - diskPctText.implicitWidth); height: 1 }
                        Text {
                          id: diskPctText
                          textFormat: Text.PlainText
                          text: telemetryGrid.primaryDrive
                            ? (Math.round(Number(telemetryGrid.primaryDrive.usedPercent) || 0) + "%")
                            : "—"
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.heading
                          font.bold: true
                        }
                      }
                    }

                    ProgressBarTrack {
                      width: parent.width
                      anchors.verticalCenter: parent.verticalCenter
                      barHeight: Style.space(5)
                      fraction: telemetryGrid.primaryDrive ? ((Number(telemetryGrid.primaryDrive.usedPercent) || 0) / 100) : 0
                      fillColor: root.accent
                    }

                    Text {
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.bottom: parent.bottom
                      textFormat: Text.PlainText
                      text: telemetryGrid.primaryDrive
                        ? (strings.t("grid.of")
                            .arg(root.formatDiskGB(telemetryGrid.primaryDrive.usedBytes))
                            .arg(root.formatDiskGB(telemetryGrid.primaryDrive.totalBytes))
                          + " · " + strings.t("grid.free").arg(root.formatDiskGB(telemetryGrid.primaryDrive.freeBytes)))
                        : "—"
                      color: root.muted
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }
                }
              }
            }
          }

          // ---- Thermal & Fan Strip ----
          Column {
            visible: root.showThermals
            width: parent.width
            spacing: Style.space(6)

            Item {
              width: parent.width
              implicitHeight: thermalRow.implicitHeight + Style.space(4)

              Row {
                id: thermalRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(2)
                anchors.rightMargin: Style.space(2)
                anchors.verticalCenter: parent.verticalCenter

                readonly property real usedW: cpuThermItem.implicitWidth
                  + (gpuThermItem.visible ? gpuThermItem.implicitWidth : 0)
                  + (nvmeThermItem.visible ? nvmeThermItem.implicitWidth : 0)
                  + fanThermItem.implicitWidth
                readonly property int gaps: 1 + (gpuThermItem.visible ? 1 : 0) + (nvmeThermItem.visible ? 1 : 0)
                readonly property real gapW: gaps > 0 ? Math.max(Style.space(8), (width - usedW) / gaps) : 0

                Row {
                  id: cpuThermItem
                  spacing: Style.space(5)
                  Text {
                    textFormat: Text.PlainText
                    text: root.cpuTempC >= 0 ? root.formatTempNum(root.cpuTempC) : "—"
                    color: root.tempTint(root.cpuTempC, root.foreground)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                    anchors.baseline: cpuThermLbl.baseline
                  }
                  Text {
                    id: cpuThermLbl
                    textFormat: Text.PlainText
                    text: strings.t("thermals.cpu")
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                Item { width: thermalRow.gapW; height: 1 }

                Row {
                  id: gpuThermItem
                  visible: root.gpuPresent
                  spacing: Style.space(5)
                  Text {
                    textFormat: Text.PlainText
                    text: root.gpuTempC >= 0 ? root.formatTempNum(root.gpuTempC) : "—"
                    color: root.tempTint(root.gpuTempC, root.foreground)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                    anchors.baseline: gpuThermLbl.baseline
                  }
                  Text {
                    id: gpuThermLbl
                    textFormat: Text.PlainText
                    text: strings.t("thermals.gpu")
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                Item { visible: gpuThermItem.visible; width: thermalRow.gapW; height: 1 }

                Row {
                  id: nvmeThermItem
                  visible: root.nvmeTempC >= 0
                  spacing: Style.space(5)
                  Text {
                    textFormat: Text.PlainText
                    text: root.formatTempNum(root.nvmeTempC)
                    color: root.tempTint(root.nvmeTempC, root.foreground)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                    anchors.baseline: nvmeThermLbl.baseline
                  }
                  Text {
                    id: nvmeThermLbl
                    textFormat: Text.PlainText
                    text: strings.t("thermals.nvme")
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                Item { visible: nvmeThermItem.visible; width: thermalRow.gapW; height: 1 }

                Row {
                  id: fanThermItem
                  readonly property bool showFan: root.fanRpm >= 0
                  readonly property bool showPower: !showFan && root.gpuPowerW >= 0 && root.gpuClockMhz >= 0
                  spacing: Style.space(5)
                  Text {
                    textFormat: Text.PlainText
                    text: fanThermItem.showFan
                      ? String(root.fanRpm)
                      : (fanThermItem.showPower ? (root.gpuPowerW + "W") : root.load1.toFixed(2))
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                    anchors.baseline: fanThermLbl.baseline
                  }
                  Text {
                    id: fanThermLbl
                    textFormat: Text.PlainText
                    text: fanThermItem.showFan
                      ? strings.t("thermals.fanRpm")
                      : (fanThermItem.showPower ? strings.t("thermals.power") : strings.t("thermals.load1m"))
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }
              }
            }

            Rectangle {
              width: parent.width
              height: 1
              color: root.cardBorder
            }
          }

          // ---- Network Section ----
          Column {
            visible: root.showNetwork
            width: parent.width
            spacing: Style.space(6)

            Row {
              width: parent.width
              spacing: Style.space(8)

              Text {
                width: parent.width - netTotalsText.implicitWidth - parent.spacing
                textFormat: Text.PlainText
                text: root.netPresent
                  ? (strings.t("network.title") + " · " + root.netIface + (root.netIp !== "" ? " · " + root.netIp : ""))
                  : (strings.t("network.title") + " · " + strings.t("network.offline"))
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: netTotalsText
                textFormat: Text.PlainText
                text: root.netPresent
                  ? ("↓ " + root.formatNetTotal(root.netRxBytes) + "  ↑ " + root.formatNetTotal(root.netTxBytes))
                  : ""
                color: root.muted
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(12)

              // Down
              Column {
                width: (parent.width - parent.spacing) / 2
                spacing: Style.space(4)

                Row {
                  width: parent.width
                  Text {
                    textFormat: Text.PlainText
                    text: "↓ " + strings.t("network.down")
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    anchors.baseline: netDownRateText.baseline
                  }
                  Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - netDownRateText.implicitWidth); height: 1 }
                  Text {
                    id: netDownRateText
                    textFormat: Text.PlainText
                    text: root.netPresent ? root.formatNetRate(root.netRxBps) : "—"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.subtitle
                    font.bold: true
                  }
                }

                LoadHistoryChart {
                  width: parent.width
                  height: Style.space(26)
                  active: root.opened && root.activeView === "dashboard"
                  samples: root.netDownHistory
                  samplesVersion: root.netHistoryVersion
                  autoScale: true
                  minAutoScaleMax: 10240
                  showGrid: false
                  showBaseline: true
                  accentColor: root.netDownColor
                  gridColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.10)
                }
              }

              // Up
              Column {
                width: (parent.width - parent.spacing) / 2
                spacing: Style.space(4)

                Row {
                  width: parent.width
                  Text {
                    textFormat: Text.PlainText
                    text: "↑ " + strings.t("network.up")
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    anchors.baseline: netUpRateText.baseline
                  }
                  Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - netUpRateText.implicitWidth); height: 1 }
                  Text {
                    id: netUpRateText
                    textFormat: Text.PlainText
                    text: root.netPresent ? root.formatNetRate(root.netTxBps) : "—"
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.subtitle
                    font.bold: true
                  }
                }

                LoadHistoryChart {
                  width: parent.width
                  height: Style.space(26)
                  active: root.opened && root.activeView === "dashboard"
                  samples: root.netUpHistory
                  samplesVersion: root.netHistoryVersion
                  autoScale: true
                  minAutoScaleMax: 10240
                  showGrid: false
                  showBaseline: true
                  accentColor: root.netUpColor
                  gridColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.10)
                }
              }
            }
          }

          // ---- Top Processes ----
          SectionCard {
            visible: root.showProcesses
            Column {
              width: parent.width
              spacing: Style.space(8)

              Item {
                width: parent.width
                implicitHeight: Math.max(processesHeader.implicitHeight, toggleRow.implicitHeight)

                CardHeader {
                  id: processesHeader
                  width: parent.width - toggleRow.implicitWidth - Style.space(8)
                  icon: ""
                  title: strings.t("section.processes")
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                Row {
                  id: toggleRow
                  spacing: Style.space(12)
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter

                  Row {
                    spacing: Style.space(4)
                    anchors.verticalCenter: parent.verticalCenter

                    ModePill {
                      label: strings.t("processes.cpu")
                      active: root.processSort === "cpu"
                      onClicked: root.updateSetting("processSort", "cpu")
                    }
                    ModePill {
                      label: strings.t("processes.ram")
                      active: root.processSort === "ram"
                      onClicked: root.updateSetting("processSort", "ram")
                    }
                  }

                  ModePill {
                    label: strings.t("processes.group")
                    active: root.groupProcesses
                    onClicked: root.updateSetting("groupProcesses", !root.groupProcesses)
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }
              }

              Column {
                width: parent.width
                spacing: Style.space(6)

                Repeater {
                  model: root.displayedProcesses
                  Column {
                    required property var modelData
                    required property int index
                    width: parent.width
                    spacing: Style.space(3)

                    readonly property real itemMetric: root.processSort === "cpu"
                      ? (Number(modelData.cpu) || 0)
                      : (Number(modelData.rssBytes) || 0)
                    readonly property real itemFraction: Math.max(0.02, Math.min(1, itemMetric / root.topProcessMaxMetric))

                    Row {
                      width: parent.width
                      spacing: Style.space(6)

                      Row {
                        id: procLeft
                        width: Math.max(Style.space(80), parent.width - procRight.implicitWidth - parent.spacing)
                        spacing: 0
                        clip: true

                        Text {
                          id: procNameText
                          textFormat: Text.PlainText
                          text: (index + 1) + ". " + String(modelData.name || "")
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          elide: Text.ElideRight
                          width: Math.min(implicitWidth, parent.width - procMetaText.implicitWidth)
                        }
                        Text {
                          id: procMetaText
                          textFormat: Text.PlainText
                          text: root.groupProcesses && Number(modelData.count) > 1
                            ? " • " + strings.tn("processes.count", Number(modelData.count)).arg(Number(modelData.count))
                            : " (" + Number(modelData.pid) + ")"
                          color: root.muted
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                        }
                      }

                      Text {
                        id: procRight
                        textFormat: Text.PlainText
                        text: root.formatSize(modelData.rssBytes, true) + " • CPU " + Math.round(Number(modelData.cpu) || 0) + "%"
                        color: root.accent
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }
                    }

                    ProgressBarTrack {
                      width: parent.width
                      barHeight: Style.space(3)
                      fraction: itemFraction
                      fillColor: root.accent
                    }
                  }
                }
              }
            }
          }

        }
      }

      // ---- Task Manager View ----
      Column {
        id: tasksCol
        visible: root.tasksOpen
        width: parent.width
        spacing: Style.space(10)

        // Header + Tabs
        Item {
          width: parent.width
          implicitHeight: Math.max(taskBackBtn.implicitHeight, taskTabRow.implicitHeight)

          Row {
            spacing: Style.space(8)
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter

            PanelActionButton {
              id: taskBackBtn
              iconText: "󰁍"
              fontSize: Style.font.body
              foreground: root.foreground
              hoverColor: root.accent
              fontFamily: root.fontFamily
              bordered: true
              anchors.verticalCenter: parent.verticalCenter
              onClicked: root.activeView = "dashboard"
            }

            Text {
              textFormat: Text.PlainText
              text: strings.t("tasks.title")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          Row {
            id: taskTabRow
            spacing: Style.space(4)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            ModePill {
              label: strings.t("tasks.tabApps")
              active: root.taskTab === "apps"
              onClicked: {
                root.taskTab = "apps"
                root.selectedTaskKey = ""
                root.confirmCriticalKey = ""
              }
            }
            ModePill {
              label: strings.t("tasks.tabProcesses")
              active: root.taskTab === "processes"
              onClicked: {
                root.taskTab = "processes"
                root.selectedTaskKey = ""
                root.confirmCriticalKey = ""
              }
            }
            ModePill {
              visible: root.taskTab === "processes"
              label: strings.t("processes.group")
              active: root.taskGroupProcesses
              onClicked: {
                root.taskGroupProcesses = !root.taskGroupProcesses
                root.selectedTaskKey = ""
              }
            }
            ModePill {
              visible: root.taskTab === "processes"
              label: strings.t("tasks.userOnly")
              active: root.taskUserOnly
              onClicked: {
                root.taskUserOnly = !root.taskUserOnly
                root.selectedTaskKey = ""
              }
            }
          }
        }

        // Search input
        Rectangle {
          width: parent.width
          height: Style.space(30)
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(5)
          color: root.cardBg
          border.width: 1
          border.color: taskSearchInput.activeFocus ? root.accent : root.cardBorder

          TextInput {
            id: taskSearchInput
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(26)
            verticalAlignment: TextInput.AlignVCenter
            color: root.foreground
            selectionColor: Style.selectionFill
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            clip: true
            onTextChanged: root.taskSearch = text
            Keys.onEscapePressed: {
              if (text !== "") {
                text = ""
                root.taskSearch = ""
              } else {
                keyCatcher.forceActiveFocus()
              }
            }

            Text {
              anchors.fill: parent
              verticalAlignment: Text.AlignVCenter
              textFormat: Text.PlainText
              text: strings.t("tasks.searchPlaceholder")
              color: root.muted
              font: taskSearchInput.font
              visible: taskSearchInput.text === ""
            }
          }

          Text {
            visible: taskSearchInput.text !== ""
            textFormat: Text.PlainText
            text: "×"
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            anchors.right: parent.right
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter

            MouseArea {
              anchors.fill: parent
              anchors.margins: -Style.space(4)
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                taskSearchInput.text = ""
                root.taskSearch = ""
              }
            }
          }
        }

        // Table container
        Rectangle {
          width: parent.width
          readonly property real maxTableH: Math.max(Style.space(220), panel.availableCardHeight - panel.verticalContentInset - Style.space(170))
          height: Math.min(maxTableH, Style.space(380))
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
          color: root.cardBg
          border.width: 1
          border.color: root.cardBorder
          clip: true

          // Sortable column header
          Rectangle {
            id: tableHeader
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: Style.space(26)
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.04)

            Row {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)

              Item {
                width: parent.width - cpuColHdr.width - memColHdr.width
                height: parent.height
                Text {
                  textFormat: Text.PlainText
                  text: strings.t("tasks.colName") + (root.taskSortBy === "name" ? (root.taskSortAsc ? " ▴" : " ▾") : "")
                  color: root.taskSortBy === "name" ? root.accent : root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.setTaskSort("name")
                }
              }

              Item {
                id: cpuColHdr
                width: Style.space(64)
                height: parent.height
                Text {
                  textFormat: Text.PlainText
                  text: strings.t("tasks.colCpu") + (root.taskSortBy === "cpu" ? (root.taskSortAsc ? " ▴" : " ▾") : "")
                  color: root.taskSortBy === "cpu" ? root.accent : root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                }
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.setTaskSort("cpu")
                }
              }

              Item {
                id: memColHdr
                width: Style.space(76)
                height: parent.height
                Text {
                  textFormat: Text.PlainText
                  text: strings.t("tasks.colMemory") + (root.taskSortBy === "ram" ? (root.taskSortAsc ? " ▴" : " ▾") : "")
                  color: root.taskSortBy === "ram" ? root.accent : root.muted
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                }
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.setTaskSort("ram")
                }
              }
            }

            Rectangle {
              anchors.bottom: parent.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              height: 1
              color: root.cardBorder
            }
          }

          Text {
            visible: taskList.count === 0
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("tasks.empty")
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          ListModel {
            id: taskModel
          }

          Connections {
            target: root
            function onTaskRowsChanged() {
              if (!taskList) return
              var rows = root.taskRows || []
              var savedY = taskList.contentY
              var existingCount = taskModel.count
              var n = rows.length

              for (var i = 0; i < n; i++) {
                var r = rows[i]
                var entry = {
                  rowKey: String(r.key || ""),
                  kind: String(r.kind || "proc"),
                  name: String(r.name || ""),
                  appClass: String(r.appClass || ""),
                  risk: String(r.risk || "user"),
                  owned: r.owned !== false,
                  subtitle: String(r.subtitle || ""),
                  address: String(r.address || ""),
                  cpu: Number(r.cpu) || 0,
                  rssBytes: Number(r.rssBytes) || 0
                }
                if (i < existingCount) {
                  taskModel.set(i, entry)
                } else {
                  taskModel.append(entry)
                }
              }
              if (existingCount > n) {
                taskModel.remove(n, existingCount - n)
              }
              var maxY = Math.max(0, taskList.contentHeight - taskList.height)
              taskList.contentY = Math.max(0, Math.min(savedY, maxY))
            }
          }

          ListView {
            id: taskList
            anchors.top: tableHeader.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: taskModel

            Component.onCompleted: {
              var rows = root.taskRows || []
              for (var i = 0; i < rows.length; i++) {
                var r = rows[i]
                taskModel.append({
                  rowKey: String(r.key || ""),
                  kind: String(r.kind || "proc"),
                  name: String(r.name || ""),
                  appClass: String(r.appClass || ""),
                  risk: String(r.risk || "user"),
                  owned: r.owned !== false,
                  subtitle: String(r.subtitle || ""),
                  address: String(r.address || ""),
                  cpu: Number(r.cpu) || 0,
                  rssBytes: Number(r.rssBytes) || 0
                })
              }
            }

            ScrollBar.vertical: ScrollBar {
              policy: taskList.contentHeight > taskList.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
            }

            delegate: Rectangle {
              id: taskDelegate
              required property string rowKey
              required property string kind
              required property string name
              required property string appClass
              required property string risk
              required property bool owned
              required property string subtitle
              required property string address
              required property real cpu
              required property real rssBytes
              required property int index

              readonly property bool selected: root.selectedTaskKey === rowKey
              readonly property string iconUrl: kind === "app" ? root.resolveTaskIcon(appClass) : ""

              width: taskList.width
              height: Style.space(42)
              color: selected
                ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.16)
                : (rowMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05) : "transparent")

              Rectangle {
                visible: taskDelegate.selected
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Style.space(2)
                color: root.accent
              }

              Row {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(8)

                // App icon / process initial
                Rectangle {
                  width: Style.space(24)
                  height: Style.space(24)
                  radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(4)) : Style.space(4)
                  color: taskDelegate.iconUrl !== "" ? "transparent" : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.09)
                  anchors.verticalCenter: parent.verticalCenter
                  clip: true

                  Image {
                    anchors.fill: parent
                    visible: taskDelegate.iconUrl !== "" && status === Image.Ready
                    source: taskDelegate.iconUrl
                    sourceSize.width: 48
                    sourceSize.height: 48
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: true
                  }

                  Text {
                    visible: taskDelegate.iconUrl === ""
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String(taskDelegate.name || "?").charAt(0).toUpperCase()
                    color: taskDelegate.selected ? root.accent : root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }

                // Name + flag badge + subtitle
                Column {
                  width: Math.max(60, parent.width - Style.space(24) - Style.space(64) - Style.space(76) - parent.spacing * 3)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(1)

                  Row {
                    width: parent.width
                    spacing: Style.space(5)

                    Text {
                      textFormat: Text.PlainText
                      text: String(taskDelegate.name || "")
                      color: taskDelegate.risk === "critical" ? root.urgent : root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.bold: taskDelegate.selected
                      elide: Text.ElideRight
                      width: Math.min(implicitWidth, parent.width - (riskBadge.visible ? riskBadge.implicitWidth + parent.spacing : 0))
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    Rectangle {
                      id: riskBadge
                      visible: taskDelegate.risk !== "user" || !taskDelegate.owned
                      implicitWidth: badgeTxt.implicitWidth + Style.space(8)
                      implicitHeight: badgeTxt.implicitHeight + Style.space(2)
                      radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(3)) : Style.space(3)
                      color: taskDelegate.risk === "critical"
                        ? Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.16)
                        : Qt.rgba(root.warmColor.r, root.warmColor.g, root.warmColor.b, 0.14)
                      border.width: 1
                      border.color: taskDelegate.risk === "critical"
                        ? Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.55)
                        : Qt.rgba(root.warmColor.r, root.warmColor.g, root.warmColor.b, 0.45)
                      anchors.verticalCenter: parent.verticalCenter

                      Text {
                        id: badgeTxt
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: taskDelegate.risk === "critical"
                          ? strings.t("tasks.badgeCritical")
                          : (!taskDelegate.owned ? strings.t("tasks.badgeRoot") : strings.t("tasks.badgeService"))
                        color: taskDelegate.risk === "critical" ? root.urgent : root.warmColor
                        font.family: root.fontFamily
                        font.pixelSize: Math.max(8, Style.font.caption - 1)
                        font.bold: true
                      }
                    }
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: String(taskDelegate.subtitle || "")
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }

                // CPU %
                Text {
                  width: Style.space(64) - parent.spacing
                  textFormat: Text.PlainText
                  text: (Number(taskDelegate.cpu) || 0).toFixed(1) + "%"
                  color: (Number(taskDelegate.cpu) || 0) >= 10 ? root.accent : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  horizontalAlignment: Text.AlignRight
                  anchors.verticalCenter: parent.verticalCenter
                }

                // Memory
                Text {
                  width: Style.space(76) - parent.spacing
                  textFormat: Text.PlainText
                  text: root.formatSize(taskDelegate.rssBytes, true)
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  horizontalAlignment: Text.AlignRight
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.selectedTaskKey = taskDelegate.rowKey
                  root.confirmCriticalKey = ""
                  root.taskStatusMsg = ""
                }
                onDoubleClicked: {
                  if (taskDelegate.address) root.focusSelectedTask()
                }
              }
            }
          }
        }

        // Bottom summary + End task / Force kill actions
        Column {
          width: parent.width
          spacing: Style.space(6)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            readonly property string selectedWarn: {
              if (!root.selectedTaskItem) return ""
              if (root.selectedTaskItem.owned === false) return strings.t("tasks.warnRoot")
              if (root.selectedTaskItem.risk === "critical") return strings.t("tasks.warnCritical")
              if (root.selectedTaskItem.risk === "service") return strings.t("tasks.warnService")
              return ""
            }
            text: root.taskStatusMsg !== ""
              ? root.taskStatusMsg
              : (selectedWarn !== ""
                ? selectedWarn
                : ("CPU " + Math.round(root.cpuPercent) + "% • RAM " + root.formatPairGiB(root.memUsedBytes, root.memTotalBytes)
                   + " • " + root.taskApps.length + " apps • " + root.taskAllProcesses.length + " procs"))
            color: (root.confirmCriticalKey !== "" || (root.selectedTaskItem && root.selectedTaskItem.risk === "critical"))
              ? root.urgent
              : (selectedWarn !== "" ? root.warmColor : root.muted)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            Button {
              width: (parent.width - parent.spacing) / 2
              text: root.confirmCriticalKey !== "" && root.selectedTaskItem && root.confirmCriticalKey === root.selectedTaskItem.key
                ? strings.t("tasks.confirmEnd")
                : strings.t("tasks.endTask")
              fontSize: Style.font.bodySmall
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              enabled: !!root.selectedTaskItem && root.selectedTaskItem.owned !== false && !killProc.running
              onClicked: root.stopSelectedTask(false)
            }

            Button {
              width: (parent.width - parent.spacing) / 2
              text: strings.t("tasks.forceKill")
              fontSize: Style.font.bodySmall
              foreground: root.urgent
              fontFamily: root.fontFamily
              bordered: true
              enabled: !!root.selectedTaskItem && root.selectedTaskItem.owned !== false && !root.isCriticalTask(root.selectedTaskItem) && !killProc.running
              onClicked: root.stopSelectedTask(true)
            }
          }
        }
      }

      // ---- Inline Settings View (gear button) ----
      Column {
        id: settingsCol
        visible: root.settingsOpen
        width: parent.width
        spacing: Style.space(10)

        Row {
          width: parent.width
          spacing: Style.space(8)

          PanelActionButton {
            iconText: "󰁍"
            fontSize: Style.font.body
            foreground: root.foreground
            hoverColor: root.accent
            fontFamily: root.fontFamily
            bordered: true
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.activeView = "dashboard"
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("settings.title")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        // Top bar modules
        Column {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: strings.t("settings.topBarModules")
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Flow {
            width: parent.width
            spacing: Style.space(12)

            SettingCheck { label: strings.t("settings.barCpu"); checked: root.showCpu; onToggled: root.updateSetting("showCpu", !root.showCpu) }
            SettingCheck { label: strings.t("settings.barTemp"); checked: root.showTemp; onToggled: root.updateSetting("showTemp", !root.showTemp) }
            SettingCheck { label: strings.t("settings.barMemory"); checked: root.showRam; onToggled: root.updateSetting("showRam", !root.showRam) }
            SettingCheck { label: strings.t("settings.barGpu"); checked: root.showGpu; onToggled: root.updateSetting("showGpu", !root.showGpu) }
            SettingCheck { label: strings.t("settings.barDown"); checked: root.showNetDown; onToggled: root.updateSetting("showNetDown", !root.showNetDown) }
            SettingCheck { label: strings.t("settings.barUp"); checked: root.showNetUp; onToggled: root.updateSetting("showNetUp", !root.showNetUp) }
          }
        }

        // Popup sections
        Column {
          width: parent.width
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: strings.t("settings.popupSections")
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Flow {
            width: parent.width
            spacing: Style.space(12)

            SettingCheck { label: strings.t("settings.secCores"); checked: root.showCores; onToggled: root.updateSetting("showCores", !root.showCores) }
            SettingCheck { label: strings.t("settings.secThermals"); checked: root.showThermals; onToggled: root.updateSetting("showThermals", !root.showThermals) }
            SettingCheck { label: strings.t("settings.secNetwork"); checked: root.showNetwork; onToggled: root.updateSetting("showNetwork", !root.showNetwork) }
            SettingCheck { label: strings.t("settings.secProcesses"); checked: root.showProcesses; onToggled: root.updateSetting("showProcesses", !root.showProcesses) }
          }
        }

        Rectangle {
          width: parent.width
          height: 1
          color: root.cardBorder
        }

        // Display
        Column {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: strings.t("settings.display")
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          // Temperature
          SettingOptionRow {
            label: strings.t("settings.temperature")
            Row {
              spacing: 0
              SegmentButton { label: "°C"; active: root.tempUnit === "C"; onClicked: root.updateSetting("tempUnit", "C") }
              SegmentButton { label: "°F"; active: root.tempUnit === "F"; onClicked: root.updateSetting("tempUnit", "F") }
            }
          }

          // Network units
          SettingOptionRow {
            label: strings.t("settings.networkUnits")
            Row {
              spacing: 0
              SegmentButton { label: strings.t("settings.bytes"); active: root.netUnit === "bytes"; onClicked: root.updateSetting("netUnit", "bytes") }
              SegmentButton { label: strings.t("settings.bits"); active: root.netUnit === "bits"; onClicked: root.updateSetting("netUnit", "bits") }
            }
          }

          // Refresh every
          SettingOptionRow {
            label: strings.t("settings.refreshEvery")
            Row {
              spacing: 0
              SegmentButton { label: "0.5s"; active: root.refreshIntervalSec === 0.5; onClicked: root.updateSetting("refreshIntervalSec", 0.5) }
              SegmentButton { label: "1s"; active: root.refreshIntervalSec === 1; onClicked: root.updateSetting("refreshIntervalSec", 1) }
              SegmentButton { label: "2s"; active: root.refreshIntervalSec === 2; onClicked: root.updateSetting("refreshIntervalSec", 2) }
              SegmentButton { label: "5s"; active: root.refreshIntervalSec === 5; onClicked: root.updateSetting("refreshIntervalSec", 5) }
            }
          }

          // Processes shown
          SettingOptionRow {
            label: strings.t("settings.processCount")
            Row {
              spacing: 0
              SegmentButton { label: "3"; active: root.processCount === 3; onClicked: root.updateSetting("processCount", 3) }
              SegmentButton { label: "5"; active: root.processCount === 5; onClicked: root.updateSetting("processCount", 5) }
              SegmentButton { label: "8"; active: root.processCount === 8; onClicked: root.updateSetting("processCount", 8) }
            }
          }

          // Default list
          SettingOptionRow {
            label: strings.t("settings.defaultList")
            Row {
              spacing: 0
              SegmentButton { label: strings.t("settings.listCpu"); active: root.processSort === "cpu"; onClicked: root.updateSetting("processSort", "cpu") }
              SegmentButton { label: strings.t("settings.listMemory"); active: root.processSort === "ram"; onClicked: root.updateSetting("processSort", "ram") }
            }
          }

          // Accent
          SettingOptionRow {
            label: strings.t("settings.accent")
            Row {
              spacing: Style.space(6)
              AccentSwatch { swatchColor: Commons.Color.accent; active: root.accentPreset === "orange"; onClicked: root.updateSetting("accentPreset", "orange") }
              AccentSwatch { swatchColor: root.barBlueColor; active: root.accentPreset === "blue"; onClicked: root.updateSetting("accentPreset", "blue") }
              AccentSwatch { swatchColor: root.netDownColor; active: root.accentPreset === "green"; onClicked: root.updateSetting("accentPreset", "green") }
              AccentSwatch { swatchColor: root.themePurple; active: root.accentPreset === "purple"; onClicked: root.updateSetting("accentPreset", "purple") }
              AccentSwatch { swatchColor: root.urgent; active: root.accentPreset === "red"; onClicked: root.updateSetting("accentPreset", "red") }
            }
          }
        }
      }
    }
  }

  // ---- Local UI Components ----
  component SectionCard: Rectangle {
    default property alias content: innerCol.children
    width: parent.width
    implicitHeight: innerCol.implicitHeight + Style.space(20)
    color: root.cardBg
    border.width: 1
    border.color: root.cardBorder
    radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)

    Column {
      id: innerCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(10)
    }
  }

  component CardHeader: Row {
    property string icon: ""
    property string title: ""
    property string trailingText: ""
    width: parent.width
    spacing: Style.space(6)

    Text {
      textFormat: Text.PlainText
      text: icon
      color: root.accent
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      anchors.verticalCenter: parent.verticalCenter
    }
    Text {
      textFormat: Text.PlainText
      text: title
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      elide: Text.ElideRight
      width: Math.min(implicitWidth, Math.max(40, parent.width - parent.children[0].implicitWidth - (trailingText !== "" ? trailingLabel.implicitWidth + Style.space(12) : Style.space(6))))
      anchors.verticalCenter: parent.verticalCenter
    }
    Item {
      visible: trailingText !== ""
      width: Math.max(0, parent.width - parent.children[0].implicitWidth - parent.children[1].width - trailingLabel.implicitWidth - Style.space(12))
      height: 1
    }
    Text {
      id: trailingLabel
      visible: trailingText !== ""
      textFormat: Text.PlainText
      text: trailingText
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  component StatRow: Row {
    property string label: ""
    property string value: ""
    property color valueColor: root.foreground
    width: parent.width
    spacing: Style.space(6)

    Text {
      textFormat: Text.PlainText
      text: label
      color: root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
    Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - parent.children[2].implicitWidth - parent.spacing * 2); height: 1 }
    Text {
      textFormat: Text.PlainText
      text: value
      color: valueColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  component ProgressBarTrack: Rectangle {
    property real fraction: 0
    property color fillColor: root.foreground
    property real barHeight: Style.space(5)
    implicitHeight: barHeight
    radius: height / 2
    color: root.trackColor
    clip: true

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      radius: parent.radius
      color: parent.fillColor
      width: Math.max(0, Math.min(parent.width, parent.width * Math.max(0, Math.min(1, parent.fraction))))
      Behavior on width {
        NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic }
      }
    }
  }

  component LoadCell: Column {
    property string label: ""
    property real loadVal: 0
    property int maxCores: 1
    spacing: Style.space(4)

    Row {
      width: parent.width
      Text {
        textFormat: Text.PlainText
        text: label
        color: root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
      Item { width: Math.max(0, parent.width - parent.children[0].implicitWidth - parent.children[2].implicitWidth); height: 1 }
      Text {
        textFormat: Text.PlainText
        text: loadVal.toFixed(2)
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }

    ProgressBarTrack {
      width: parent.width
      barHeight: Style.space(2)
      fraction: maxCores > 0 ? Math.min(1, loadVal / maxCores) : 0
      fillColor: root.foreground
    }
  }

  component ModePill: Rectangle {
    property string label: ""
    property bool active: false
    signal clicked()

    implicitWidth: pillText.implicitWidth + Style.space(12)
    implicitHeight: pillText.implicitHeight + Style.space(6)
    radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(4)
    color: active ? root.accent : (pillMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.14) : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.06))
    border.width: 1
    border.color: active ? root.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)

    Text {
      id: pillText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: label
      color: active ? root.surface : root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: active
    }

    MouseArea {
      id: pillMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: parent.clicked()
    }
  }

  component SettingCheck: Item {
    id: checkItem
    property string label: ""
    property bool checked: false
    signal toggled()

    implicitWidth: checkRow.implicitWidth
    implicitHeight: checkRow.implicitHeight

    Row {
      id: checkRow
      spacing: Style.space(5)

      Rectangle {
        width: Style.space(13)
        height: Style.space(13)
        radius: Style.space(2)
        color: checkItem.checked ? root.accent : "transparent"
        border.width: 1
        border.color: checkItem.checked ? root.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.35)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          visible: checkItem.checked
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "✓"
          color: root.surface
          font.family: root.fontFamily
          font.pixelSize: Math.max(9, Style.font.caption - 1)
          font.bold: true
        }
      }

      Text {
        textFormat: Text.PlainText
        text: checkItem.label
        color: checkItem.checked ? root.foreground : root.muted
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: checkItem.toggled()
    }
  }

  component SettingOptionRow: Item {
    property string label: ""
    default property alias control: controlHolder.children
    width: parent.width
    implicitHeight: Math.max(optLbl.implicitHeight, controlHolder.implicitHeight)

    Text {
      id: optLbl
      textFormat: Text.PlainText
      text: label
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
    }

    Row {
      id: controlHolder
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  component SegmentButton: Rectangle {
    property string label: ""
    property bool active: false
    signal clicked()

    implicitWidth: segTxt.implicitWidth + Style.space(12)
    implicitHeight: segTxt.implicitHeight + Style.space(6)
    radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(3)) : Style.space(3)
    color: active
      ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
      : (segMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent")
    border.width: 1
    border.color: active ? root.accent : root.cardBorder

    Text {
      id: segTxt
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: label
      color: active ? root.foreground : root.muted
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: active
    }

    MouseArea {
      id: segMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: parent.clicked()
    }
  }

  component AccentSwatch: Rectangle {
    property color swatchColor: root.accent
    property bool active: false
    signal clicked()

    width: Style.space(16)
    height: Style.space(16)
    radius: Style.space(2)
    color: swatchColor
    border.width: active ? 2 : 0
    border.color: root.foreground

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: parent.clicked()
    }
  }
}
