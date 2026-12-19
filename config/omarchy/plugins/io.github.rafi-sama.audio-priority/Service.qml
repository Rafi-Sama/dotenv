import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.Commons as Commons
import "Priority.js" as Priority

// Keeps the system's default output and microphone on the best connected device.
// One instance runs per shell, whatever bars and panels exist.
//
//   PipeWire event -> short wait -> list the devices -> Priority.decide() -> set
//
// PipeWire's own objects say when something changed and take the new default.
// `pactl` says what is there, because Quickshell exposes neither whether a
// monitor or jack is plugged in nor which jack of a card is playing.
Scope {
  id: service

  readonly property alias output: outputs
  readonly property alias input: inputs
  property bool paused: false
  // Whether the audio server answered the last time it was asked.
  readonly property bool available: output.answered && input.answered

  // ---- Multi-output (simultaneous playback via module-combine-sink) ----
  readonly property string combinedSinkName: "audio_priority_combined"
  property var multiOutputIds: []
  readonly property var multiOutputDevices: output.rows.filter(function(r) {
    return r.connected && multiOutputIds.indexOf(r.id) >= 0
  })
  readonly property var multiOutputSlaves: {
    var nodes = []
    for (let i = 0; i < output.present.length; i++) {
      const d = output.present[i]
      if (d.connected && multiOutputIds.indexOf(d.id) >= 0 && d.node && nodes.indexOf(d.node) < 0)
        nodes.push(d.node)
    }
    return nodes
  }
  readonly property bool multiOutputActive: multiOutputSlaves.length >= 2
  readonly property string desiredSlavesKey: multiOutputActive ? multiOutputSlaves.slice().sort().join(",") : ""
  property string combinedModuleId: ""
  property string combinedSlavesKey: ""
  property bool combinePending: false

  onDesiredSlavesKeyChanged: syncCombine()

  function toggleMultiOutputDevice(id) {
    var next = multiOutputIds.slice()
    var idx = next.indexOf(id)
    if (idx >= 0) next.splice(idx, 1)
    else next.push(id)
    setMultiOutputIds(next)
  }

  function setMultiOutputIds(ids) {
    var next = []
    for (let i = 0; i < ids.length; i++) {
      if (ids[i] && next.indexOf(ids[i]) < 0) next.push(ids[i])
    }
    multiOutputIds = next
    save()
    syncCombine()
  }

  function selectAllBluetoothMultiOutput() {
    var bt = output.rows.filter(function(r) { return r.connected && r.via === "bluetooth" })
      .map(function(r) { return r.id })
    setMultiOutputIds(bt)
  }

  function clearMultiOutput() {
    if (multiOutputIds.length === 0 && combinedSlavesKey === "" && combinedModuleId === "") return
    setMultiOutputIds([])
  }

  function ensureCombinedDefault() {
    if (!multiOutputActive) return
    const node = Pipewire.nodes.values.find(function(n) { return !n.isStream && n.name === combinedSinkName })
    const preferred = Pipewire.preferredDefaultAudioSink
    if (node && (!preferred || String(preferred.name) !== combinedSinkName)) {
      Pipewire.preferredDefaultAudioSink = node
    }
  }

  function syncCombine() {
    if (combineUnloader.running || combineLoader.running) {
      combinePending = true
      return
    }
    if (desiredSlavesKey === combinedSlavesKey) {
      if (desiredSlavesKey !== "") ensureCombinedDefault()
      return
    }
    if (combinedModuleId !== "" || combinedSlavesKey !== "") {
      if (combinedModuleId === "") {
        combinedSlavesKey = ""
      } else {
        combineUnloader.exec(["pactl", "unload-module", combinedModuleId])
        return
      }
    }
    if (desiredSlavesKey !== "") {
      combineLoader.targetKey = desiredSlavesKey
      combineLoader.exec([
        "pactl", "load-module", "module-combine-sink",
        "sink_name=" + combinedSinkName,
        "slaves=" + desiredSlavesKey,
        "sink_properties=device.description=\"Combined Audio\""
      ])
    }
  }

  Process {
    id: combineUnloader
    onExited: {
      service.combinedModuleId = ""
      service.combinedSlavesKey = ""
      if (service.desiredSlavesKey !== "" || service.combinePending) {
        service.combinePending = false
        Qt.callLater(service.syncCombine)
      } else {
        service.output.evaluate()
      }
    }
  }

  Process {
    id: combineLoader
    property string targetKey: ""
    stdout: StdioCollector { id: loadedModuleId }
    onExited: function(code) {
      var id = loadedModuleId.text.trim()
      var ok = code === 0 && /^\d+$/.test(id)
      if (ok) {
        service.combinedModuleId = id
        service.combinedSlavesKey = targetKey
        service.ensureCombinedDefault()
        service.output.relist()
      } else {
        console.warn("audio-priority: failed to load module-combine-sink for " + targetKey + (code === 0 ? " (missing module id)" : ""))
      }
      if (service.combinePending || (ok && service.desiredSlavesKey !== service.combinedSlavesKey)) {
        service.combinePending = false
        Qt.callLater(service.syncCombine)
      }
    }
  }

  function setPaused(value) {
    paused = value
    output.evaluate("", !value)
    input.evaluate("", !value)
  }

  component Direction: Scope {
    id: dir

    required property bool isOutput
    property var list: Priority.emptyList()
    property var present: []
    property string inUse: ""
    property bool answered: true
    // The system default our last change replaced, until PipeWire reports the
    // change: seeing it again before then isn't somebody's choice.
    property var replaced: null

    readonly property var rows: Priority.rows(list, present, inUse)
    readonly property bool overridden: Priority.overriding(list) !== ""

    function choose(id) { evaluate(id) }
    function automatic() { evaluate("", true) }
    function move(id, to) { change(Priority.move(list, id, to)) }
    function setNever(id, never) { change(Priority.edit(list, id, { never: never })) }
    function forget(id) { change(Priority.forget(list, id)) }
    function rename(id, name) {
      var alias = Priority.cleanText(name)
      var device = list.devices.find(function(d) { return d.id === id })
      change(Priority.edit(list, id, { alias: device && alias === device.name ? "" : alias }))
    }

    function change(next) {
      list = next
      evaluate()
    }

    function relist() {
      if (listing.running) listing.again = true
      else listing.running = true
    }

    function evaluate(pick, automatic) {
      var preferred = isOutput ? Pipewire.preferredDefaultAudioSink : Pipewire.preferredDefaultAudioSource
      var used = isOutput ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource
      var configured = preferred ? String(preferred.name) : ""
      inUse = used ? String(used.name) : ""

      if (isOutput && service.multiOutputActive) {
        if (pick || automatic) {
          service.clearMultiOutput()
        } else {
          service.ensureCombinedDefault()
          service.save()
          return
        }
      }

      var result = Priority.decide(list, {
        devices: present,
        configured: configured === replaced ? list.configured : configured,
        inUse: inUse,
        now: Date.now(),
        paused: service.paused,
        pick: pick || "",
        automatic: automatic === true
      })
      if (result.target !== "" && result.target !== configured) {
        const node = Pipewire.nodes.values.find(function(n) { return !n.isStream && n.name === result.target })
        if (!node) {
          // Listed but not announced to us yet: its own event comes next.
          result.list.configured = configured
        } else {
          replaced = configured
          if (isOutput) Pipewire.preferredDefaultAudioSink = node
          else Pipewire.preferredDefaultAudioSource = node
        }
      }
      list = result.list
      service.save()
    }

    Process {
      id: listing
      property bool again: false
      command: ["timeout", "2", "pactl", "-f", "json", "list", dir.isOutput ? "sinks" : "sources"]
      environment: ({ LC_ALL: "C" })
      stdout: StdioCollector { id: listed }
      onExited: {
        var devices = Priority.parseDevices(listed.text, dir.isOutput)
        dir.answered = devices !== null
        dir.present = service.withoutHidden(devices || [])
        dir.evaluate()
        if (!again) return
        again = false
        Qt.callLater(dir.relist)
      }
    }
  }

  Direction { id: outputs; isOutput: true }
  Direction { id: inputs; isOutput: false }

  // ---- What Omarchy itself keeps out of its device lists ----

  // The speakers behind an Omarchy speaker tuning: choosing them directly
  // would bypass the tuning.
  property string tunedSink: ""
  readonly property bool tuned: output.present.some(function(d) { return d.node === "omarchy_speaker_tuning" })
  onTunedChanged: {
    tunedSink = ""
    tuning.running = tuned
  }

  Process {
    id: tuning
    command: ["omarchy-audio-tuning", "fronted-sink"]
    stdout: StdioCollector { id: fronted }
    onExited: {
      service.tunedSink = fronted.text.trim()
      output.relist()
    }
  }

  function withoutHidden(devices) {
    var names = devices.map(function(d) { return d.node })
    return devices.filter(function(d) {
      return d.node !== service.tunedSink
        && d.node !== service.combinedSinkName
        && !Commons.AudioNodes?.platformHides(d.node, names)
    })
  }

  // ---- When to look ----

  // These handlers only start timers. Reading a PipeWire object while its
  // removal is being announced crashes Quickshell, and the shell with it, so
  // nothing here may bind to one either.
  property string knownNodes: ""

  Connections {
    target: Pipewire
    function onReadyChanged() { settle.start() }
    function onDefaultAudioSinkChanged() { settle.start() }
    function onDefaultAudioSourceChanged() { settle.start() }
    function onDefaultConfiguredAudioSinkChanged() { output.replaced = null; settle.start() }
    function onDefaultConfiguredAudioSourceChanged() { input.replaced = null; settle.start() }
  }

  Connections {
    target: Pipewire.nodes
    function onValuesChanged() { settle.start() }
  }

  // One device arrives as a burst of events.
  Timer {
    id: settle
    interval: 100
    onTriggered: {
      // Apps starting and stopping sound change the graph too, but not the devices.
      var nodes = Pipewire.nodes.values.filter(function(n) { return !n.isStream })
        .map(function(n) { return n.id + " " + n.name }).join("\n")
      if (nodes !== service.knownNodes || !service.available) {
        service.knownNodes = nodes
        output.relist()
        input.relist()
      } else {
        output.evaluate()
        input.evaluate()
      }
    }
  }

  // Nothing announces that the server answers again, so ask while it doesn't.
  Timer {
    interval: 2000
    running: !service.available
    repeat: true
    onTriggered: settle.start()
  }

  // A jack changes no PipeWire node, so where there is one, pactl listens for
  // it. It sleeps until the server has something to say.
  readonly property bool listens: output.present.concat(input.present).some(function(d) { return d.sensed })
  onListensChanged: jacks.running = listens

  Process {
    id: jacks
    command: ["pactl", "subscribe"]
    environment: ({ LC_ALL: "C" })
    stdout: SplitParser {
      onRead: function(line) { if (line.indexOf(" on card ") !== -1) jackSettle.restart() }
    }
  }

  Timer {
    interval: 2000
    running: service.listens && !jacks.running
    onTriggered: {
      jacks.running = true
      jackSettle.restart()
    }
  }

  // Sliding the volume of a card announces the card every time: wait it out.
  Timer {
    id: jackSettle
    interval: 100
    onTriggered: {
      output.relist()
      input.relist()
    }
  }

  // ---- Remembering ----

  // False until the file is known to be ours to replace.
  property bool writable: false
  property string saved: ""
  property int loadError: FileViewError.Success

  function save() {
    var text = Priority.serialize({ paused: paused, output: output.list, input: input.list, multiOutput: multiOutputIds })
    if (!writable || text === saved) return
    saved = text
    file.setText(text)
  }

  FileView {
    id: file
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/audio-priority.json"
    blockLoading: true
    atomicWrites: true
    printErrors: false
    onSaveFailed: function(error) { console.warn("audio-priority: could not save " + path + ": " + FileViewError.toString(error)) }
    onLoadFailed: function(error) { service.loadError = error }
  }

  Process {
    id: prepare
    onExited: function(code) {
      service.writable = code === 0
      if (code === 0) service.save()
      else console.warn("audio-priority: could not prepare " + file.path)
    }
  }

  Component.onCompleted: {
    var text = file.text()
    var state = Priority.parseState(text)
    if (state) {
      paused = state.paused
      output.list = state.output
      input.list = state.input
      multiOutputIds = state.multiOutput || []
      saved = text
      writable = true
    } else if (loadError === FileViewError.FileNotFound) {
      // Created empty first, so that it is never readable by others.
      prepare.exec(["install", "-D", "-m", "600", "/dev/null", file.path])
    } else if (loadError !== FileViewError.Success) {
      console.warn("audio-priority: could not read " + file.path + ", so nothing will be remembered: " + FileViewError.toString(loadError))
    } else {
      if (text !== "") console.warn("audio-priority: " + file.path + " is damaged; starting afresh and keeping it as " + file.path + ".broken if absent")
      prepare.exec(["cp", "-p", "--update=none", "--", file.path, file.path + ".broken"])
    }
    settle.start()
  }
}
