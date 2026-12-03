pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Patch Streamer — OBS-free Omarchy bar plugin for live Wayland + PipeWire
// streaming to RTMP/RTMPS, SRT, Icecast, or File, with virtual STREAM display
// lifecycle management. Speaks the exact same broadcast.sock protocol as Patch.
Panel {
  id: root
  moduleName: "patch.streamer"
  ipcTarget: "patch.streamer"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string cli: root.homeDir !== ""
    ? (root.homeDir + "/.local/bin/patch-streamer")
    : "patch-streamer"
  readonly property string settingsPath: root.homeDir !== ""
    ? (root.homeDir + "/.config/patch-streamer/settings.json")
    : ""

  readonly property string localServerScript: decodeURIComponent(
    Qt.resolvedUrl("local-rtmp.py").toString().replace(/^file:\/\//, "")
  )
  property var localEndpoint: null
  property bool localTab: false
  property bool outgoingExpanded: false
  property bool localServerReady: false
  readonly property bool previewWanted: root.opened && root.localTab && root.localServerReady

  // Material Design broadcast glyph (md-broadcast U+F0439).
  readonly property string iconGlyph: "\u{F0439}"
  readonly property color fg: root.barForeground
  // Omarchy's font tokens are exposed as a dynamic object.
  readonly property var fonts: Style.font
  readonly property string ff: root.fonts.family

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Live daemon & system state (never named `state` to avoid QML Item.state).
  property var statusObj: null
  property var monitorObj: null
  property var audioSources: []
  property bool busy: false
  property bool streamBusy: false
  property string actionMessage: ""
  property string errorMessage: ""
  property bool settingsLoaded: false

  // Form fields (non-secret values persisted to settings.json; secrets stay in memory).
  property string destKind: "rtmp"
  property string destTarget: ""
  property string destKey: ""
  property string srtPassphrase: ""
  property string destMount: "patch"
  property string destUser: "source"
  property string destPassword: ""
  property string videoPicture: "output:STREAM"
  property string videoPreset: "1080p60"
  property string audioSource: ""
  property string audioLabel: ""

  readonly property string bcState: Model.statusState(root.statusObj)
  readonly property bool isActive: Model.isActive(root.statusObj)
  readonly property bool isLive: root.bcState === "live"
  readonly property bool streamOnline: Boolean(root.monitorObj && root.monitorObj.online)
  readonly property int streamWindows: root.monitorObj ? (Number(root.monitorObj.windows) || 0) : 0
  readonly property bool arrangerAvailable: Boolean(root.monitorObj && root.monitorObj.arranger_available)
  readonly property real meterLevel: root.isActive && root.statusObj ? Model.ampToMeter(root.statusObj.level) : 0.0
  readonly property string peakText: root.isActive && root.statusObj ? Model.ampToDb(root.statusObj.peak) : "-∞"
  readonly property int dropoutsCount: root.isActive && root.statusObj ? (Number(root.statusObj.dropouts) || 0) : 0
  readonly property string uptimeText: root.isActive && root.statusObj ? Model.formatClock(root.statusObj.wall) : "00:00:00"
  readonly property string sentMbText: root.isActive && root.statusObj ? Model.formatMegabytes(root.statusObj.bytes) : "0.0"
  readonly property string activeTarget: root.isActive && root.statusObj && root.statusObj.target ? String(root.statusObj.target) : ""
  readonly property bool pictureWaiting: root.isActive && root.statusObj && root.statusObj.picture && root.statusObj.picture_live === false
  readonly property string statusNoteText: root.errorMessage !== "" ? root.errorMessage : Model.statusNote(root.statusObj)

  readonly property var videoOptions: Model.buildVideoOptions(
    root.monitorObj ? root.monitorObj.monitors : [],
    strings.t("video.stream"),
    strings.t("video.monitor"),
    strings.t("video.performer"),
    strings.t("video.visualiser"),
    strings.t("video.none")
  )
  readonly property var audioOptions: Model.buildAudioOptions(root.audioSources)
  readonly property var presetOptions: [
    { value: "1080p60", label: "1080p · 60 fps (6 Mb/s)" },
    { value: "1080p30", label: "1080p · 30 fps (4.5 Mb/s)" },
    { value: "720p60",  label: "720p · 60 fps (4.5 Mb/s)" },
    { value: "720p30",  label: "720p · 30 fps (4 Mb/s)" }
  ]

  function selectTab(local) {
    root.localTab = local
    panelScroll.cancelFlick()
    panelScroll.contentY = 0
  }

  function statusHeading() {
    if (root.bcState === "live") return strings.t("state.live")
    if (root.bcState === "connecting") return strings.t("state.connecting")
    if (root.bcState === "reconnecting") return strings.t("state.reconnecting")
    if (root.bcState === "error") return strings.t("state.error")
    return strings.t("state.offline")
  }

  function tooltipLabel() {
    if (root.bcState === "live") return strings.t("tooltip.live").arg(Model.plainText(root.uptimeText))
    if (root.bcState === "connecting") return strings.t("tooltip.connecting")
    if (root.bcState === "reconnecting") return strings.t("tooltip.reconnecting")
    if (root.bcState === "error") return strings.t("tooltip.error")
    return strings.t("tooltip.offline")
  }

  function refreshStatus() {
    if (!statusProc.running) statusProc.running = true
  }

  function refreshDevices() {
    if (!monitorsProc.running) monitorsProc.running = true
    if (!sourcesProc.running) sourcesProc.running = true
  }

  function saveSettings() {
    if (root.settingsPath === "" || saveProc.running) return
    var data = {
      kind: root.destKind,
      target: root.destTarget,
      mount: root.destMount,
      user: root.destUser,
      picture: root.videoPicture,
      preset: root.videoPreset,
      source: root.audioSource,
      sourceLabel: root.audioLabel
    }
    saveProc.environment = {
      PATCH_STREAMER_SETTINGS_PATH: root.settingsPath,
      PATCH_STREAMER_SETTINGS_JSON: JSON.stringify(data, null, 2)
    }
    saveProc.running = true
  }

  function toggleStreamDisplay() {
    if (root.streamBusy || streamToggleProc.running) return
    root.streamBusy = true
    streamToggleProc.running = true
  }

  function startBroadcast() {
    if (root.busy || root.isActive) return
    const local = root.localTab && root.localServerReady && root.localEndpoint
    if (root.localTab && !local) return
    if (!local && root.destTarget.trim() === "") {
      root.errorMessage = strings.t("error.noTarget")
      return
    }
    root.errorMessage = ""
    root.actionMessage = strings.t("action.starting")
    root.busy = true
    root.saveSettings()
    var payload = Model.buildStartPayload({
      kind: local ? "rtmp" : root.destKind,
      target: local ? root.localEndpoint.publishUrl : root.destTarget,
      key: local ? root.localEndpoint.key : (root.destKind === "srt" ? root.srtPassphrase : root.destKey),
      mount: root.destMount,
      user: root.destUser,
      password: root.destPassword,
      picture: root.videoPicture,
      preset: root.videoPreset,
      source: root.audioSource,
      sourceLabel: root.audioLabel
    })
    startProc.environment = { PATCH_STREAMER_CONFIG: JSON.stringify(payload) }
    startProc.running = true
  }

  function stopBroadcast() {
    if (root.busy || !root.isActive) return
    root.errorMessage = ""
    root.actionMessage = strings.t("action.stopping")
    root.busy = true
    stopProc.running = true
  }

  // ---- Background processes (no shell interpolation of user input) --------

  Process {
    id: endpointProc
    command: ["python3", root.localServerScript, "info"]
    stdout: StdioCollector {
      onStreamFinished: {
        const endpoint = Model.parseJson(text)
        if (endpoint && /^rtmp:\/\/[0-9.]+:1935\/live$/.test(endpoint.url)
            && endpoint.publishUrl === "rtmp://127.0.0.1:1935/live"
            && /^[a-f0-9]{48}$/.test(endpoint.key))
          root.localEndpoint = endpoint
      }
    }
    onExited: function(code) {
      if (code !== 0) root.errorMessage = strings.t("error.localEndpoint")
    }
  }

  Process {
    id: localServerProc
    command: ["python3", root.localServerScript, "serve"]
    stdout: SplitParser {
      onRead: function(line) {
        if (line.includes("[RTMP] started with listener")) root.localServerReady = true
      }
    }
    stderr: SplitParser {}
    onExited: function(code) {
      root.localServerReady = false
      if (code !== 0) root.errorMessage = strings.t("error.localServer")
    }
  }

  onPreviewWantedChanged: {
    if (previewWanted) previewProc.running = true
    else {
      previewRetry.stop()
      previewExpiry.stop()
      previewProc.running = false
      previewDisplay.clearFrames()
    }
  }

  Process {
    id: previewProc
    command: ["python3", root.localServerScript, "preview"]
    stdout: SplitParser {
      onRead: function(data) {
        if (root.previewWanted && data.length <= 344000) {
          previewDisplay.showFrame(data)
          previewExpiry.restart()
        }
      }
    }
    onExited: {
      if (root.previewWanted) previewRetry.restart()
    }
  }

  Timer {
    id: previewExpiry
    interval: 4000
    onTriggered: previewDisplay.clearFrames()
  }

  Timer {
    id: previewRetry
    interval: 1500
    onTriggered: if (root.previewWanted) previewProc.running = true
  }

  Process {
    id: statusProc
    command: [root.cli, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseJson(text)
        if (parsed) root.statusObj = parsed
      }
    }
  }

  Process {
    id: monitorsProc
    command: [root.cli, "monitors"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseJson(text)
        if (parsed) root.monitorObj = parsed
      }
    }
  }

  Process {
    id: sourcesProc
    command: [root.cli, "sources"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseJson(text)
        if (parsed && Array.isArray(parsed.sources)) {
          root.audioSources = parsed.sources
          if (root.audioSource === "") {
            root.audioSource = Model.defaultAudioValue(parsed.sources)
            for (let i = 0; i < parsed.sources.length; i++) {
              if (parsed.sources[i].source === root.audioSource) {
                root.audioLabel = String(parsed.sources[i].label || root.audioSource)
                break
              }
            }
          }
        }
      }
    }
  }

  Process {
    id: streamToggleProc
    command: [root.cli, "stream-display", "toggle"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseJson(text)
        if (parsed) root.monitorObj = parsed
      }
    }
    stderr: StdioCollector { id: streamErr; waitForEnd: true }
    onExited: function(code) {
      root.streamBusy = false
      if (code !== 0) {
        root.errorMessage = Model.lastErrorLine(streamErr.text)
      }
      root.refreshDevices()
    }
  }

  Process {
    id: startProc
    command: [root.cli, "start-env"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseJson(text)
        if (parsed) root.statusObj = parsed
      }
    }
    stderr: StdioCollector { id: startErr; waitForEnd: true }
    onExited: function(code) {
      root.busy = false
      root.actionMessage = ""
      if (code !== 0) {
        root.errorMessage = Model.lastErrorLine(startErr.text) || strings.t("error.missingBinary")
      } else {
        root.errorMessage = ""
      }
      root.refreshStatus()
    }
  }

  Process {
    id: stopProc
    command: [root.cli, "stop"]
    stderr: StdioCollector { id: stopErr; waitForEnd: true }
    onExited: function(code) {
      root.busy = false
      root.actionMessage = ""
      if (code !== 0) {
        root.errorMessage = Model.lastErrorLine(stopErr.text)
      }
      root.refreshStatus()
    }
  }

  Process {
    id: loadSettingsProc
    command: ["cat", root.settingsPath]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseJson(text)
        if (parsed && typeof parsed === "object") {
          if (parsed.kind) root.destKind = String(parsed.kind)
          if (parsed.target !== undefined) root.destTarget = String(parsed.target)
          if (parsed.mount) root.destMount = String(parsed.mount)
          if (parsed.user) root.destUser = String(parsed.user)
          if (parsed.picture) root.videoPicture = String(parsed.picture)
          if (parsed.preset) root.videoPreset = String(parsed.preset)
          if (parsed.source) root.audioSource = String(parsed.source)
          if (parsed.sourceLabel) root.audioLabel = String(parsed.sourceLabel)
        }
        root.settingsLoaded = true
      }
    }
    onExited: root.settingsLoaded = true
  }

  Process {
    id: saveProc
    command: [
      "python3", "-c",
      "import os, pathlib; p = pathlib.Path(os.environ['PATCH_STREAMER_SETTINGS_PATH']); p.parent.mkdir(parents=True, exist_ok=True); p.write_text(os.environ['PATCH_STREAMER_SETTINGS_JSON'])"
    ]
  }

  Timer {
    interval: (root.opened || root.isActive) ? 1500 : 12000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refreshStatus()
  }

  onOpenedChanged: {
    if (opened) {
      if (!endpointProc.running) endpointProc.running = true
      if (!root.settingsLoaded && root.settingsPath !== "") loadSettingsProc.running = true
      root.refreshStatus()
      root.refreshDevices()
    }
  }

  // ---- Bar button ---------------------------------------------------------

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.iconGlyph
    active: root.isLive
    tooltipText: root.tooltipLabel()
    onPressed: root.toggle()
  }

  component SecretField: Row {
    id: secretField
    required property string secret
    required property string label
    signal edited(string value)
    spacing: Style.space(6)

    TextField {
      width: parent.width - copyButton.width - parent.spacing
      text: root.isActive || root.busy ? "" : secretField.secret
      placeholderText: (root.isActive || root.busy) && secretField.secret !== ""
        ? "••••" : secretField.label
      Accessible.name: secretField.label
      password: true
      enabled: !root.isActive && !root.busy
      foreground: root.fg
      onTextEdited: secretField.edited(text)
    }

    CopyButton {
      id: copyButton
      value: secretField.secret
      label: strings.t("action.copySecret")
    }
  }

  component CopyButton: Button {
    id: copyControl
    required property string value
    required property string label
    text: copied.running ? strings.t("action.copied") : label
    bordered: true
    foreground: root.fg
    enabled: value !== "" && !copyProc.running
    onClicked: {
      copyProc.stdinEnabled = true
      copyProc.running = true
    }

    Process {
      id: copyProc
      command: ["wl-copy", "--sensitive", "--type", "text/plain;charset=utf-8"]
      onStarted: {
        write(copyControl.value)
        stdinEnabled = false
      }
      onExited: function(code) {
        if (code === 0) copied.restart()
        else root.errorMessage = strings.t("error.copyValue")
      }
    }

    Timer { id: copied; interval: 1500 }
  }

  // ---- Popup panel --------------------------------------------------------

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panelColumn.implicitHeight, Style.space(620))

    Flickable {
      id: panelScroll
      anchors.fill: parent
      contentWidth: width
      contentHeight: panelColumn.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      interactive: contentHeight > height
      ScrollBar.vertical: ScrollBar { id: panelScrollbar; policy: ScrollBar.AsNeeded }

      Column {
        id: panelColumn
        width: panelScroll.width - (panelScroll.interactive ? panelScrollbar.implicitWidth : 0)
        spacing: Style.space(10)

        Row {
          width: parent.width
          spacing: Style.space(6)

          Button {
            width: (parent.width - parent.spacing) / 2
            text: strings.t("tab.stream")
            bordered: true
            foreground: root.fg
            selected: !root.localTab
            onClicked: root.selectTab(false)
          }

          Button {
            width: (parent.width - parent.spacing) / 2
            text: strings.t("tab.local")
            bordered: true
            foreground: root.fg
            selected: root.localTab
            onClicked: root.selectTab(true)
          }
        }

        // Header: title + live state + uptime
        Row {
          width: parent.width
          spacing: Style.space(8)

          Rectangle {
            width: Style.space(8)
            height: Style.space(8)
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: root.isLive ? Commons.Color.urgent
              : root.bcState === "error" ? Commons.Color.urgent
              : root.isActive ? Commons.Color.accent
              : Qt.darker(root.fg, 2.0)
          }

          Text {
            textFormat: Text.PlainText
            text: root.statusHeading()
            font.bold: true
            color: root.isLive ? Commons.Color.urgent : root.fg
            font.family: root.ff
            font.pixelSize: root.fonts.title
            anchors.verticalCenter: parent.verticalCenter
          }

          Item { width: Style.space(4); height: 1 }

          Text {
            textFormat: Text.PlainText
            text: root.isActive ? root.uptimeText : ""
            color: Qt.darker(root.fg, 1.35)
            font.family: root.ff
            font.pixelSize: root.fonts.bodySmall
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        // Live audio level meter + telemetry row
        Column {
          width: parent.width
          spacing: Style.space(4)

          Rectangle {
            width: parent.width
            height: Style.space(6)
            radius: Style.space(3)
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.14)

            Rectangle {
              height: parent.height
              radius: parent.radius
              width: Math.max(0, Math.min(parent.width, parent.width * root.meterLevel))
              color: root.meterLevel > 0.92 ? Commons.Color.urgent : Commons.Color.accent
              Behavior on width {
                NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
              }
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(12)

            Text {
              textFormat: Text.PlainText
              text: strings.t("metrics.peak").arg(root.peakText)
              color: Qt.darker(root.fg, 1.45)
              font.family: root.ff
              font.pixelSize: root.fonts.caption
            }
            Text {
              textFormat: Text.PlainText
              text: strings.tn("metrics.dropouts", root.dropoutsCount).arg(Commons.I18n.formatNumber(root.dropoutsCount))
              color: root.dropoutsCount > 0 ? Commons.Color.urgent : Qt.darker(root.fg, 1.45)
              font.family: root.ff
              font.pixelSize: root.fonts.caption
            }
            Text {
              textFormat: Text.PlainText
              text: root.isActive ? strings.t("metrics.sent").arg(root.sentMbText) : strings.t("metrics.notSending")
              color: Qt.darker(root.fg, 1.45)
              font.family: root.ff
              font.pixelSize: root.fonts.caption
            }
          }

          Text {
            visible: root.activeTarget !== ""
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: strings.t("metrics.sendsTo").arg(root.activeTarget)
            color: Qt.darker(root.fg, 1.5)
            font.family: root.ff
            font.pixelSize: root.fonts.caption
          }

          Text {
            visible: root.pictureWaiting
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: strings.t("metrics.pictureWaiting")
            color: Commons.Color.accent
            font.family: root.ff
            font.pixelSize: root.fonts.caption
          }

          Text {
            visible: root.statusNoteText !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: root.statusNoteText
            color: root.bcState === "error" || root.errorMessage !== "" ? Commons.Color.urgent : Qt.darker(root.fg, 1.4)
            font.family: root.ff
            font.pixelSize: root.fonts.caption
          }
        }

        Column {
          visible: !root.localTab
          width: parent.width
          spacing: Style.space(10)

          PanelSeparator { foreground: root.fg }

          // Video & Audio sources
          PanelSectionHeader { text: strings.t("section.sources"); foreground: root.fg }

          Dropdown {
            width: parent.width
            label: strings.t("field.video")
            value: root.videoPicture
            options: root.videoOptions
            enabled: !root.isActive
            foreground: root.fg
            fontFamily: root.ff
            onChanged: function(v) {
              root.videoPicture = v
              root.saveSettings()
            }
          }

          Dropdown {
            visible: root.videoPicture !== "none"
            width: parent.width
            label: strings.t("field.preset")
            value: root.videoPreset
            options: root.presetOptions
            enabled: !root.isActive
            foreground: root.fg
            fontFamily: root.ff
            onChanged: function(v) {
              root.videoPreset = v
              root.saveSettings()
            }
          }

          Dropdown {
            width: parent.width
            label: strings.t("field.audio")
            value: root.audioSource
            options: root.audioOptions
            enabled: !root.isActive
            foreground: root.fg
            fontFamily: root.ff
            onChanged: function(v) {
              root.audioSource = v
              for (let i = 0; i < root.audioOptions.length; i++) {
                if (root.audioOptions[i].value === v) {
                  root.audioLabel = root.audioOptions[i].label
                  break
                }
              }
              root.saveSettings()
            }
          }

          PanelSeparator { foreground: root.fg }

          // Virtual STREAM display section
          PanelSectionHeader { text: strings.t("streamDisplay.section"); foreground: root.fg }

          Row {
            width: parent.width
            spacing: Style.space(8)

            Column {
              width: parent.width - streamSwitch.implicitWidth - Style.space(8)
              spacing: Style.space(2)
              anchors.verticalCenter: parent.verticalCenter

              Text {
                textFormat: Text.PlainText
                text: strings.t("streamDisplay.toggle")
                color: root.fg
                font.family: root.ff
                font.pixelSize: root.fonts.body
              }
              Text {
                textFormat: Text.PlainText
                text: root.streamOnline
                  ? strings.tn("streamDisplay.online", root.streamWindows).arg(Commons.I18n.formatNumber(root.streamWindows))
                  : strings.t("streamDisplay.offline")
                color: root.streamOnline ? Commons.Color.accent : Qt.darker(root.fg, 1.5)
                font.family: root.ff
                font.pixelSize: root.fonts.caption
              }
            }

            ToggleSwitch {
              id: streamSwitch
              checked: root.streamOnline
              busy: root.streamBusy
              anchors.verticalCenter: parent.verticalCenter
              onToggled: root.toggleStreamDisplay()
            }
          }

          Button {
            visible: root.arrangerAvailable
            width: parent.width
            text: strings.t("streamDisplay.arranger")
            bordered: true
            foreground: root.fg
            onClicked: {
              Quickshell.execDetached(["omarchy-stream-arranger"])
            }
          }

          PanelSeparator { foreground: root.fg }

          Button {
            width: parent.width
            text: (root.outgoingExpanded ? "▾ " : "▸ ") + strings.t("section.sendOrRecord")
            bordered: true
            foreground: root.fg
            onClicked: root.outgoingExpanded = !root.outgoingExpanded
          }

          Column {
            visible: root.outgoingExpanded
            width: parent.width
            spacing: Style.space(10)

            Row {
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: [
                  { id: "rtmp", label: strings.t("kind.rtmp") },
                  { id: "srt", label: strings.t("kind.srt") },
                  { id: "icecast", label: strings.t("kind.icecast") },
                  { id: "file", label: strings.t("kind.file") }
                ]
                delegate: Button {
                  required property var modelData
                  width: (panelColumn.width - Style.space(18)) / 4
                  text: modelData.label
                  bordered: true
                  selected: root.destKind === modelData.id
                  enabled: !root.isActive
                  foreground: root.fg
                  onClicked: {
                    root.destKind = modelData.id
                    root.saveSettings()
                  }
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              text: root.destKind === "file" ? strings.t("field.file") : strings.t("field.server")
              color: Qt.darker(root.fg, 1.45)
              font.family: root.ff
              font.pixelSize: root.fonts.caption
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              TextField {
                width: parent.width - (copyUrl.visible ? copyUrl.width + parent.spacing : 0)
                text: (root.isActive || root.busy) && root.destKind !== "file" ? "" : root.destTarget
                placeholderText: (root.isActive || root.busy) && root.destKind !== "file"
                  ? "••••"
                  : root.destKind === "rtmp" ? strings.t("placeholder.rtmp")
                  : root.destKind === "srt" ? strings.t("placeholder.srt")
                  : root.destKind === "icecast" ? strings.t("placeholder.icecast")
                  : strings.t("placeholder.file")
                enabled: !root.isActive && !root.busy
                foreground: root.fg
                Accessible.name: root.destKind === "file" ? strings.t("field.file") : strings.t("field.server")
                onTextEdited: root.destTarget = text
                onEditingFinished: root.saveSettings()
              }

              CopyButton {
                id: copyUrl
                visible: root.destKind !== "file"
                value: root.destTarget
                label: strings.t("action.copyUrl")
              }
            }

            SecretField {
              visible: root.destKind === "rtmp" || root.destKind === "srt"
              width: parent.width
              secret: root.destKind === "rtmp" ? root.destKey : root.srtPassphrase
              label: root.destKind === "rtmp" ? strings.t("field.key") : strings.t("field.passphrase")
              onEdited: function(value) {
                if (root.destKind === "rtmp") root.destKey = value
                else root.srtPassphrase = value
              }
            }

            // Icecast mount, user, password
            Column {
              visible: root.destKind === "icecast"
              width: parent.width
              spacing: Style.space(6)

              Row {
                width: parent.width
                spacing: Style.space(6)

                TextField {
                  width: (parent.width - Style.space(6)) / 2
                  text: root.destMount
                  placeholderText: strings.t("placeholder.mount")
                  enabled: !root.isActive
                  foreground: root.fg
                  onTextEdited: root.destMount = text
                  onEditingFinished: root.saveSettings()
                }
                TextField {
                  width: (parent.width - Style.space(6)) / 2
                  text: root.destUser
                  placeholderText: strings.t("placeholder.user")
                  enabled: !root.isActive
                  foreground: root.fg
                  onTextEdited: root.destUser = text
                  onEditingFinished: root.saveSettings()
                }
              }

              SecretField {
                width: parent.width
                secret: root.destPassword
                label: strings.t("field.password")
                onEdited: function(value) { root.destPassword = value }
              }
            }
          }
        }

        Column {
          visible: root.localTab
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader { text: strings.t("local.section"); foreground: root.fg }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: root.localEndpoint ? root.localEndpoint.url : strings.t("local.loading")
            color: root.fg
            font.family: root.ff
            font.pixelSize: root.fonts.body
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            CopyButton {
              value: root.localEndpoint ? root.localEndpoint.url : ""
              label: strings.t("action.copyUrl")
            }

            CopyButton {
              value: root.localEndpoint ? root.localEndpoint.key : ""
              label: strings.t("action.copySecret")
            }
          }

          Button {
            width: parent.width
            text: root.localServerReady ? strings.t("local.stop")
              : localServerProc.running ? strings.t("local.starting") : strings.t("local.start")
            bordered: true
            enabled: !!root.localEndpoint && !root.busy && !root.isActive && (!localServerProc.running || root.localServerReady)
            foreground: root.fg
            onClicked: {
              root.errorMessage = ""
              localServerProc.running = !localServerProc.running
            }
          }
        }

        // Keep the stop control available on either tab whenever a stream is active.
        Button {
          visible: root.localTab || root.outgoingExpanded || root.busy || root.isActive
          width: parent.width
          text: root.busy ? root.actionMessage
            : root.isActive ? strings.t("action.stop")
            : root.localTab ? strings.t("local.publish") : strings.t("action.goLive")
          bordered: true
          active: root.isActive
          enabled: !root.busy && (root.isActive || !root.localTab || root.localServerReady)
          foreground: root.isActive ? Commons.Color.urgent : root.fg
          onClicked: if (root.isActive) root.stopBroadcast(); else root.startBroadcast()
        }

        Rectangle {
          id: previewDisplay
          property Item frontFrame: null

          function showFrame(data) {
            const back = frontFrame === frameA ? frameB : frameA
            if (back.status !== Image.Loading) back.source = "data:image/jpeg;base64," + data
          }

          function clearFrames() {
            frontFrame = null
            frameA.source = ""
            frameB.source = ""
          }

          visible: root.localTab && root.localServerReady
          width: parent.width
          height: width * 9 / 16
          color: "#101010"
          radius: Style.cornerRadius
          clip: true

          Accessible.name: strings.t("local.preview")

          Image {
            id: frameA
            anchors.fill: parent
            visible: previewDisplay.frontFrame === frameA
            asynchronous: true
            cache: false
            fillMode: Image.PreserveAspectFit
            onStatusChanged: if (status === Image.Ready && root.previewWanted) previewDisplay.frontFrame = frameA
          }

          Image {
            id: frameB
            anchors.fill: parent
            visible: previewDisplay.frontFrame === frameB
            asynchronous: true
            cache: false
            fillMode: Image.PreserveAspectFit
            onStatusChanged: if (status === Image.Ready && root.previewWanted) previewDisplay.frontFrame = frameB
          }

          Text {
            visible: previewDisplay.frontFrame === null
            anchors.centerIn: parent
            width: parent.width - Style.space(16)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: strings.t("local.previewWaiting")
            color: "#e5e5e5"
            font.family: root.ff
            font.pixelSize: root.fonts.caption
          }
        }
      }
    }
  }
}
