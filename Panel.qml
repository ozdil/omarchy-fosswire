import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "Strings.js" as Strings

// The news panel and the data behind the bar label. BarWidget.qml loads this
// file and forwards the bar lifecycle to it, the way Omarchy's own weather
// widget does.
Panel {
  id: root
  moduleName: "org.fosswire.news"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // ---- Settings (inline on the shell.json bar entry) and the saved language.
  readonly property int count: Model.clampInt(setting("count", 12), 12, 3, 30)
  readonly property int refreshMinutes: Model.clampInt(setting("refreshMinutes", 30), 30, 5, 1440)
  property string savedLanguage: ""
  property string seenAt: ""
  // Live display language set explicitly in Omarchy 4.6 (~/.config/omarchy/language),
  // falling back to configuredLocale on older shells.
  readonly property string shellLanguage: {
    var i18n = Commons.I18n
    return (i18n && (i18n.language || i18n.configuredLocale)) || ""
  }
  // The PC's language from its locale (LANGUAGE, LC_ALL, LC_MESSAGES, LANG),
  // else Qt's idea of it.
  readonly property string pcLanguage: Model.systemLanguage({
    LANGUAGE: Quickshell.env("LANGUAGE"),
    LC_ALL: Quickshell.env("LC_ALL"),
    LC_MESSAGES: Quickshell.env("LC_MESSAGES"),
    LANG: Quickshell.env("LANG")
  }) || Model.languageFromLocale(Qt.locale().name)
  readonly property string lang: Model.pickLanguage(savedLanguage, setting("language", "auto"), shellLanguage, pcLanguage)
  readonly property bool rightToLeft: Model.isRightToLeft(lang)

  function tr(key) { return Strings.t(root.lang, key) }
  function ltr(text) { return Model.isolateLtr(text, root.lang) }

  // ---- Data. The last good copy stays on screen when a refresh fails.
  property var feed: null
  property var securityData: null
  property var items: []
  property var advisories: []
  readonly property bool feedLoading: feedProc.running
  readonly property bool securityLoading: securityProc.running
  readonly property bool loading: feedLoading || securityLoading
  property bool feedFailed: false
  property bool securityFailed: false
  readonly property bool failed: feedFailed

  property string feedBuffer: ""
  property bool feedStreamDone: false
  property bool feedExited: false
  property int feedExitCode: 0

  property string securityBuffer: ""
  property bool securityStreamDone: false
  property bool securityExited: false
  property int securityExitCode: 0

  property bool savePending: false

  property int cursor: -1
  property bool pickingLanguage: false
  property bool showingAbout: false
  property bool showingCve: false

  readonly property bool activeLoading: root.showingCve ? root.securityLoading : root.feedLoading
  readonly property bool activeFailed: root.showingCve ? root.securityFailed : root.feedFailed
  readonly property int activeCount: root.showingCve ? root.advisories.length : root.items.length
  readonly property string statusKey: {
    if (root.activeFailed) {
      if (root.showingCve) return root.activeCount > 0 ? "staleCve" : "failedCve"
      return root.activeCount > 0 ? "stale" : "failed"
    }
    if (root.activeLoading && root.activeCount === 0) return root.showingCve ? "loadingCve" : "loading"
    if (!root.activeLoading && root.activeCount === 0) return root.showingCve ? "emptyCve" : "empty"
    return ""
  }

  // Shown on the bar: the newest headline.
  readonly property string headline: items.length ? items[0].title : ""
  // Stories newer than the newest one seen in the panel: the bar glyph lights up.
  readonly property bool unseen: Model.hasUnseen(items, seenAt)

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.65)
  readonly property string fontFamily: (root.bar && root.bar.fontFamily) || (Style.font && Style.font.family) || "JetBrainsMono Nerd Font"

  function open() {
    root.pickingLanguage = false
    root.showingAbout = false
    var activeList = root.showingCve ? root.advisories : root.items
    root.cursor = activeList.length ? 0 : -1
    if (scroll) scroll.contentY = 0
    root.controller.show()
    if (root.unseen && root.items.length && root.items[0].publishedAt) {
      root.seenAt = root.items[0].publishedAt
      root.saveState()
    }
    Qt.callLater(function() { if (root.opened && keyCatcher) keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.pickingLanguage = false
    root.showingAbout = false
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

  function rebuild() {
    root.items = Model.buildItems(root.feed, root.count)
    root.advisories = Model.buildAdvisories(root.securityData, root.count)
    var activeList = root.showingCve ? root.advisories : root.items
    if (!activeList.length) root.cursor = -1
    else if (root.cursor >= activeList.length) root.cursor = activeList.length - 1
    else if (root.cursor < 0 && root.opened) root.cursor = 0
  }

  function refresh() {
    if (!feedProc.running) {
      root.feedBuffer = ""
      root.feedStreamDone = false
      root.feedExited = false
      root.feedExitCode = 0
      feedProc.running = true
    }
    if (!securityProc.running) {
      root.securityBuffer = ""
      root.securityStreamDone = false
      root.securityExited = false
      root.securityExitCode = 0
      securityProc.running = true
    }
  }

  function finalizeFeed() {
    if (!root.feedStreamDone || !root.feedExited) return
    var raw = root.feedBuffer
    root.feedBuffer = ""
    if (root.feedExitCode !== 0) {
      root.feedFailed = true
      return
    }
    var parsed = Model.parseObject(raw, Model.MAX_FEED_BYTES)
    if (!parsed || !Array.isArray(parsed.articles)) {
      root.feedFailed = true
      return
    }
    root.feed = parsed
    root.feedFailed = false
    root.rebuild()
  }

  function finalizeSecurity() {
    if (!root.securityStreamDone || !root.securityExited) return
    var raw = root.securityBuffer
    root.securityBuffer = ""
    if (root.securityExitCode !== 0) {
      root.securityFailed = true
      return
    }
    var parsed = Model.parseObject(raw, Model.MAX_FEED_BYTES)
    if (!parsed || !Array.isArray(parsed.advisories)) {
      root.securityFailed = true
      return
    }
    root.securityData = parsed
    root.securityFailed = false
    root.rebuild()
  }

  function setLanguage(lang) {
    if (!Model.isLanguage(lang)) return
    root.savedLanguage = String(lang).trim().toLowerCase()
    root.saveState()
  }

  function saveState() {
    if (!root.statePath) return
    if (saveProc.running) {
      root.savePending = true
      return
    }
    var payload = Model.serializeState(root.savedLanguage, root.seenAt)
    saveProc.command = [
      "sh", "-c",
      "dir=$(dirname -- \"$1\") && mkdir -p -- \"$dir\" && tmp=$(mktemp \"$dir/.fosswire.XXXXXX\") && { printf '%s' \"$2\" > \"$tmp\" && mv -f -- \"$tmp\" \"$1\" || { rm -f -- \"$tmp\"; exit 1; }; }",
      "sh",
      root.statePath,
      payload
    ]
    saveProc.running = true
  }

  function openUrl(url) {
    var safe = Model.safeHttpsUrl(url, Model.ALLOWED_HOSTS)
    if (!safe) return
    Quickshell.execDetached(["xdg-open", "--", safe])
    root.close()
  }

  function openItem(index) {
    var activeList = root.showingCve ? root.advisories : root.items
    if (index >= 0 && index < activeList.length) root.openUrl(activeList[index].url)
  }

  function moveCursor(dy) {
    var activeList = root.showingCve ? root.advisories : root.items
    if (!activeList.length) return
    var next = root.cursor < 0 ? 0 : root.cursor + dy
    root.cursor = Math.max(0, Math.min(activeList.length - 1, next))
  }

  function ensureRowVisible(rowItem) {
    if (!rowItem || !rowItem.parent || !body || !scroll) return
    var top = rowItem.mapToItem(body, 0, 0).y
    if (top < scroll.contentY) {
      scroll.contentY = Math.max(0, top)
    } else if (top + rowItem.height > scroll.contentY + scroll.height) {
      var maxY = Math.max(0, scroll.contentHeight - scroll.height)
      scroll.contentY = Math.min(maxY, top + rowItem.height - scroll.height)
    }
  }

  // Today's stories show their time; older ones their date, in the reading
  // language's own month names.
  function formatWhen(iso) {
    if (!iso) return ""
    var date = new Date(iso)
    if (isNaN(date.getTime())) return ""
    var now = new Date()
    if (date.toDateString() === now.toDateString()) return root.ltr(Qt.formatTime(date, "HH:mm"))
    return date.toLocaleDateString(Qt.locale(root.lang), "d MMM")
  }

  onLangChanged: rebuild()
  onCountChanged: rebuild()
  onShowingCveChanged: {
    var activeList = root.showingCve ? root.advisories : root.items
    root.cursor = activeList.length ? 0 : -1
    if (scroll) scroll.contentY = 0
  }
  onOpenedChanged: {
    if (root.opened) {
      Qt.callLater(function() { if (root.opened && keyCatcher) keyCatcher.forceActiveFocus() })
    }
  }

  readonly property string statePath: {
    var xdg = Quickshell.env("XDG_STATE_HOME") || ""
    if (xdg.charAt(0) === "/") return xdg + "/omarchy/settings/fosswire.json"
    var home = Quickshell.env("HOME") || ""
    if (home.charAt(0) === "/") return home + "/.local/state/omarchy/settings/fosswire.json"
    return ""
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: root.statePath !== ""
    printErrors: false
    onFileChanged: if (root.statePath !== "") reload()
    onLoaded: {
      if (!root.statePath) return
      var state = Model.parseState(text())
      root.savedLanguage = state.language
      root.seenAt = state.seenAt
    }
    onLoadFailed: {
      root.savedLanguage = ""
      root.seenAt = ""
    }
  }

  Process {
    id: saveProc
    onExited: {
      if (root.savePending) {
        root.savePending = false
        root.saveState()
      } else if (root.statePath !== "") {
        stateFile.reload()
      }
    }
  }

  Process {
    id: feedProc
    command: ["curl", "-fsS", "--proto", "=https", "--compressed", "--connect-timeout", "10", "--max-time", "15", "--max-filesize", String(Model.MAX_FEED_BYTES), "--", Model.feedUrl()]
    onExited: function(exitCode) {
      root.feedExited = true
      root.feedExitCode = exitCode
      root.finalizeFeed()
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.feedBuffer = text
        root.feedStreamDone = true
        root.finalizeFeed()
      }
    }
  }

  Process {
    id: securityProc
    command: ["curl", "-fsS", "--proto", "=https", "--compressed", "--connect-timeout", "10", "--max-time", "15", "--max-filesize", String(Model.MAX_FEED_BYTES), "--", Model.securityUrl()]
    onExited: function(exitCode) {
      root.securityExited = true
      root.securityExitCode = exitCode
      root.finalizeSecurity()
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.securityBuffer = text
        root.securityStreamDone = true
        root.finalizeSecurity()
      }
    }
  }

  Timer {
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(root.showingAbout ? about.implicitHeight : body.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      LayoutMirroring.enabled: root.rightToLeft
      LayoutMirroring.childrenInherit: true

      onCloseRequested: {
        if (root.showingAbout) root.showingAbout = false
        else if (root.pickingLanguage) root.pickingLanguage = false
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (root.showingAbout) return
        if (root.pickingLanguage && dx !== 0) root.setLanguage(Model.cycleLanguage(root.lang, dx))
        else if (dy !== 0) root.moveCursor(dy)
      }
      onActivateRequested: {
        if (root.showingAbout) return
        if (root.pickingLanguage) root.pickingLanguage = false
        else root.openItem(root.cursor)
      }
      onTextKey: function(text, modifiers) {
        if (text === "a") { root.showingAbout = !root.showingAbout; return }
        if (root.showingAbout) return
        if (text === "r") root.refresh()
        else if (text === "o") root.openUrl(root.showingCve ? Model.securityPageUrl() : Model.homeUrl())
        else if (text === "c") root.showingCve = !root.showingCve
        else if (text === "L") root.pickingLanguage = !root.pickingLanguage
      }

      // ---- About: version, developer, license and support links, read from manifest.json.
      AboutCard {
        id: about
        anchors.fill: parent
        visible: root.showingAbout
        manifestUrl: Qt.resolvedUrl("manifest.json")
        repoUrl: Model.REPO_URL
        foreground: root.fg
        accent: Commons.Color.accent
        rightToLeft: root.rightToLeft
        fontFamily: root.fontFamily
        labels: Strings.table(root.lang)
        description: root.tr("description")
        onCloseRequested: root.showingAbout = false
      }

      Flickable {
        id: scroll
        anchors.fill: parent
        visible: !root.showingAbout
        contentWidth: width
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

        Column {
          id: body
          width: scroll.width
          spacing: Style.space(10)

          // ---- Header: the site logo and name, then CVE Radar, about, language, refresh.
          Item {
            width: parent.width
            implicitHeight: Math.max(brand.implicitHeight, actions.implicitHeight)

            readonly property real buttonSize: Style.space(30)

            RowLayout {
              id: brand
              anchors.left: parent.left
              anchors.right: actions.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(10)

              SiteLogo {
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: Math.round(brandName.implicitHeight * 1.15)
              }

              Text {
                id: brandName
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignVCenter
                textFormat: Text.PlainText
                text: root.ltr("FOSSWIRE")
                color: Commons.Color.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                font.letterSpacing: 1
                elide: Text.ElideRight
              }
            }

            Row {
              id: actions
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.labelGap

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                size: parent.parent.buttonSize
                iconText: "󰒃"
                tooltipText: root.tr("cveRadar")
                foreground: root.showingCve ? Commons.Color.accent : root.fg
                fontFamily: root.fontFamily
                onClicked: root.showingCve = !root.showingCve
              }

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                size: parent.parent.buttonSize
                iconText: "󰋽"
                tooltipText: root.tr("about")
                foreground: root.fg
                fontFamily: root.fontFamily
                onClicked: root.showingAbout = true
              }

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                size: parent.parent.buttonSize
                iconText: root.ltr(root.lang.toUpperCase())
                tooltipText: root.tr("language")
                foreground: root.fg
                fontFamily: root.fontFamily
                fontSize: Style.font.bodySmall
                onClicked: root.pickingLanguage = !root.pickingLanguage
              }

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                size: parent.parent.buttonSize
                iconText: "󰑐"
                tooltipText: root.tr("refresh")
                foreground: root.fg
                fontFamily: root.fontFamily
                enabled: !root.loading
                onClicked: root.refresh()
              }
            }
          }

          // ---- Language picker: every site language by its own name.
          Flow {
            visible: root.pickingLanguage
            width: parent.width
            spacing: Style.space(6)
            clip: true

            Repeater {
              model: Model.LANGUAGES

              CursorSurface {
                required property string modelData
                foreground: root.fg
                current: modelData === root.lang
                hasCursor: chipMouse.containsMouse
                implicitWidth: chipLabel.implicitWidth + Style.spacing.controlPaddingX * 2
                implicitHeight: chipLabel.implicitHeight + Style.spacing.controlPaddingY * 2

                Text {
                  id: chipLabel
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData === "ar" ? (Model.LANGUAGE_NAMES[modelData] || modelData) : root.ltr(Model.LANGUAGE_NAMES[modelData] || modelData)
                  color: root.fg
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                MouseArea {
                  id: chipMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    root.setLanguage(modelData)
                    root.pickingLanguage = false
                  }
                }
              }
            }
          }

          PanelSeparator { foreground: root.fg }

          PanelSectionHeader {
            text: Model.upperForLocale(root.tr(root.showingCve ? "cveRadar" : "latest"), root.lang)
            foreground: root.fg
            fontFamily: root.fontFamily
          }

          Text {
            visible: root.statusKey !== ""
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            text: root.statusKey !== "" ? root.tr(root.statusKey) : ""
            color: root.activeFailed ? Commons.Color.urgent : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          // ---- CVE Radar advisories.
          Column {
            visible: root.showingCve
            width: parent.width
            spacing: Style.space(2)

            Repeater {
              model: root.advisories

              CursorSurface {
                id: cveRow
                required property var modelData
                required property int index
                readonly property bool selected: index === root.cursor

                width: parent.width
                clip: true
                implicitHeight: cveRowText.implicitHeight + Style.spacing.rowPaddingX
                foreground: root.fg
                hasCursor: selected

                Column {
                  id: cveRowText
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.spacing.rowPaddingX
                  anchors.rightMargin: Style.spacing.rowPaddingX
                  spacing: Style.space(3)

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: root.ltr(["[" + cveRow.modelData.severity + "] " + cveRow.modelData.cveId, cveRow.modelData.title].filter(Boolean).join(" · "))
                    color: cveRow.modelData.severity === "CRITICAL" ? Commons.Color.urgent : root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: cveRow.modelData.severity === "CRITICAL" || cveRow.index === 0
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                  }

                  Text {
                    visible: cveRow.selected && cveRow.modelData.summary !== ""
                    width: parent.width
                    textFormat: Text.PlainText
                    text: root.ltr(cveRow.modelData.summary)
                    color: root.fg
                    opacity: 0.85
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: [root.ltr(cveRow.modelData.product), root.formatWhen(cveRow.modelData.publishedAt)].filter(Boolean).join("  ·  ")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.cursor = cveRow.index
                  onClicked: root.openItem(cveRow.index)
                }

                onSelectedChanged: if (selected) Qt.callLater(function() { root.ensureRowVisible(cveRow) })
              }
            }
          }

          // ---- Headlines. The highlighted one also shows its takeaway.
          Column {
            visible: !root.showingCve
            width: parent.width
            spacing: Style.space(2)

            Repeater {
              model: root.items

              CursorSurface {
                id: row
                required property var modelData
                required property int index
                readonly property bool selected: index === root.cursor

                width: parent.width
                clip: true
                implicitHeight: rowText.implicitHeight + Style.spacing.rowPaddingX
                foreground: root.fg
                hasCursor: selected

                Column {
                  id: rowText
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.spacing.rowPaddingX
                  anchors.rightMargin: Style.spacing.rowPaddingX
                  spacing: Style.space(3)

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: root.ltr(row.modelData.title)
                    color: root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: row.index === 0
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                  }

                  Text {
                    visible: row.selected && row.modelData.takeaway !== ""
                    width: parent.width
                    textFormat: Text.PlainText
                    text: root.ltr(row.modelData.takeaway)
                    color: root.fg
                    opacity: 0.85
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    wrapMode: Text.WordWrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: [root.ltr(row.modelData.source), root.formatWhen(row.modelData.publishedAt)].filter(Boolean).join("  ·  ")
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onEntered: root.cursor = row.index
                  onClicked: root.openItem(row.index)
                }

                onSelectedChanged: if (selected) Qt.callLater(function() { root.ensureRowVisible(row) })
              }
            }
          }

          PanelSeparator { foreground: root.fg }

          CursorSurface {
            width: parent.width
            clip: true
            implicitHeight: siteLabel.implicitHeight + Style.spacing.rowPaddingX
            foreground: root.fg
            hasCursor: siteMouse.containsMouse

            Text {
              id: siteLabel
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: Style.spacing.rowPaddingX
              anchors.rightMargin: Style.spacing.rowPaddingX
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "󰖟  " + (root.showingCve ? root.tr("cveRadar") : root.tr("openSite"))
              color: root.fg
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }

            MouseArea {
              id: siteMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.openUrl(root.showingCve ? Model.securityPageUrl() : Model.homeUrl())
            }
          }
        }
      }
    }
  }
}
