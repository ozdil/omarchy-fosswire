import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The standard About card for ozdil's Omarchy plugins. Name, version, author,
// license and description come from the plugin's own manifest.json, so the card
// never drifts from the release; the panel only passes its colors, font, the
// links and (optionally) translated labels.
//
// Drop-in use, inside a panel's PanelKeyCatcher:
//
//   AboutCard {
//     id: about
//     anchors.fill: parent
//     visible: root.showingAbout
//     manifestUrl: Qt.resolvedUrl("manifest.json")
//     repoUrl: "https://github.com/ozdil/omarchy-example"
//     foreground: root.fg
//     rightToLeft: root.rightToLeft
//     fontFamily: root.fontFamily
//     onCloseRequested: root.showingAbout = false
//   }
//
// The panel toggles it with an 󰋽 header button and the `a` key, and Esc closes
// it before it closes the panel. Size the panel with about.implicitHeight while
// it is shown.
Item {
  id: root

  property url manifestUrl
  property string repoUrl: ""
  property string sponsorUrl: "https://github.com/sponsors/ozdil"
  property string coffeeUrl: "https://buymeacoffee.com/ozdil"

  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property bool rightToLeft: false

  // Labels in the panel's language; any key left out falls back to English.
  property var labels: ({})
  readonly property var english: ({
    about: "About", version: "Version", developer: "Developer", license: "License",
    source: "Source code", sponsor: "Sponsor on GitHub", coffee: "Buy Me a Coffee", close: "Close"
  })
  function label(key) { return root.labels[key] || root.english[key] }
  function ltr(text) {
    var s = String(text === null || text === undefined ? "" : text)
    if (s === "") return ""
    return root.rightToLeft ? ("\u2066" + s + "\u2069") : s
  }

  // Overrides the manifest description, e.g. with a translated one.
  property string description: ""

  property var manifest: ({})
  readonly property string name: manifest.name || ""
  readonly property string version: manifest.version || ""
  readonly property string author: manifest.author || ""
  readonly property string license: manifest.license || ""
  readonly property bool verified: manifest.verified === true

  signal closeRequested()

  function safeManifestPath(url) {
    var raw = String(url || "").replace(/^file:\/\//, "")
    if (!raw) return ""
    try { return decodeURIComponent(raw) } catch (e) { return raw }
  }

  function isSafeHttpsUrl(url) {
    if (typeof url !== "string") return false
    var text = url.trim()
    if (text === "" || text.length > 2048) return false
    if (/[\s\x00-\x1f\x7f-\x9f\xa0\u200b-\u200f\u2028-\u202e\u2066-\u2069\ufeff\\]/.test(text)) return false
    var m = /^https:\/\/([^/?#]+)((?:[/?#].*)?)$/i.exec(text)
    if (!m) return false
    var authority = m[1]
    if (authority.indexOf("@") !== -1) return false
    var host = authority
    var colon = authority.lastIndexOf(":")
    if (colon !== -1) {
      var port = authority.substring(colon + 1)
      host = authority.substring(0, colon)
      if (!/^\d{1,5}$/.test(port)) return false
      var portNum = Number(port)
      if (!isFinite(portNum) || portNum < 1 || portNum > 65535) return false
    }
    var d = host.toLowerCase().replace(/\.$/, "")
    if (d === "" || d.length > 253 || d.indexOf(".") === -1) return false
    if (/^\d{1,3}(?:\.\d{1,3}){3}$/.test(d)) return false
    var labelsList = d.split(".")
    for (var i = 0; i < labelsList.length; i++) {
      if (!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(labelsList[i])) return false
    }
    var tld = labelsList[labelsList.length - 1]
    return /^[a-z]{2,63}$/.test(tld) || /^xn--[a-z0-9-]{2,59}$/.test(tld)
  }

  function openUrl(url) {
    if (!isSafeHttpsUrl(url)) return
    Qt.openUrlExternally(url.trim())
  }

  implicitHeight: card.implicitHeight

  FileView {
    path: root.safeManifestPath(root.manifestUrl)
    printErrors: false
    onLoaded: {
      try {
        var parsed = JSON.parse(text())
        root.manifest = (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({})
      } catch (e) {
        root.manifest = ({})
      }
    }
    onLoadFailed: root.manifest = ({})
  }

  Flickable {
    id: aboutFlick
    anchors.fill: parent
    contentWidth: width
    contentHeight: card.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick
    interactive: contentHeight > height
    QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

    Column {
      id: card
      width: aboutFlick.width
      spacing: Style.space(12)

      // ---- Title: name, the verified mark, close.
      Item {
        width: parent.width
        implicitHeight: Math.max(title.implicitHeight, closeButton.implicitHeight)

        RowLayout {
          id: title
          anchors.left: parent.left
          anchors.right: closeButton.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            textFormat: Text.PlainText
            text: root.ltr(root.name)
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
            elide: Text.ElideRight
          }

          Rectangle {
            visible: root.verified
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: verifiedText.implicitWidth + Style.space(8)
            implicitHeight: verifiedText.implicitHeight + Style.space(4)
            radius: Style.space(4)
            color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18)
            border.color: root.accent
            border.width: 1

            Text {
              id: verifiedText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.ltr("VERIFIED")
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Math.max(8, Style.font.caption - 2)
              font.bold: true
            }
          }
        }

        Button {
          id: closeButton
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: "󰅖"
          tooltipText: root.label("close")
          bordered: true
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          onClicked: root.closeRequested()
        }
      }

      // ---- Facts, aligned in two columns.
      GridLayout {
        width: parent.width
        columns: 2
        columnSpacing: Style.space(12)
        rowSpacing: Style.space(4)

        Repeater {
          // Label, value, label, value...
          model: [
            root.label("version"), root.ltr(root.version),
            root.label("developer"), root.ltr(root.author),
            root.label("license"), root.ltr(root.license)
          ]

          delegate: Text {
            required property var modelData
            required property int index
            Layout.fillWidth: index % 2 === 1
            Layout.minimumWidth: 0
            textFormat: Text.PlainText
            text: modelData
            color: root.foreground
            opacity: index % 2 ? 0.95 : 0.62
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: index % 2 ? Text.ElideRight : Text.ElideNone
          }
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: root.description || root.manifest.description || ""
        color: root.foreground
        opacity: 0.85
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        lineHeight: 1.3
      }

      PanelSeparator { width: parent.width; foreground: root.foreground }

      // ---- Links: the code, then the two ways to support the work.
      Button {
        width: parent.width
        visible: root.repoUrl !== ""
        text: root.label("source")
        iconText: "󰊤"
        tooltipText: root.ltr(root.repoUrl.replace(/^https:\/\//, ""))
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: root.openUrl(root.repoUrl)
      }

      Button {
        width: parent.width
        visible: root.sponsorUrl !== ""
        text: root.label("sponsor")
        iconText: "󰋑"
        tooltipText: root.ltr(root.sponsorUrl.replace(/^https:\/\//, ""))
        bordered: true
        foreground: "#ea4aaa"
        accent: "#ea4aaa"
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: root.openUrl(root.sponsorUrl)
      }

      Button {
        width: parent.width
        visible: root.coffeeUrl !== ""
        text: root.label("coffee")
        iconText: "󰅶"
        tooltipText: root.ltr(root.coffeeUrl.replace(/^https:\/\//, ""))
        foreground: "#000000"
        accent: "#000000"
        // Only properties every Omarchy 4.x Button has: a fixed fill, no hover tint.
        color: "#FFDD00"
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: root.openUrl(root.coffeeUrl)
      }
    }
  }
}
