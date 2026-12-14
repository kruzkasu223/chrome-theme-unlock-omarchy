pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons as Commons
import qs.Ui as Ui

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property string activeMode: ""
  property int selectedIndex: 0

  readonly property var menuColors: Commons.Color.menu
  readonly property var menuFont: Commons.Style.font
  readonly property string controllerPath: decodeURIComponent(
    Qt.resolvedUrl("src/use-chrome-theme").toString().replace(/^file:\/\//, "")
  )
  readonly property var options: ["chrome", "omarchy"].map(function(mode) {
    return { mode: mode, label: strings.t(mode + ".label"), detail: strings.t(mode + ".detail") }
  })
  readonly property var matches: {
    const query = filter.text.trim().toLowerCase()
    return options.filter(option => (option.label + " " + option.detail).toLowerCase().includes(query))
  }

  function open() {
    if (opened)
      return

    activeMode = ""
    filter.clear()
    selectedIndex = 0
    opened = true
    statusProcess.running = true
    Qt.callLater(function() {
      if (root.opened)
        filter.forceActiveFocus()
    })
  }

  function close() {
    opened = false
    statusProcess.running = false
  }

  function dismiss() {
    if (shell && manifest && shell.hide(manifest.id))
      return
    close()
  }

  function select(mode) {
    if (statusProcess.running)
      return

    if (mode !== activeMode) {
      Commons.Util.execArgv([
        "omarchy-launch-floating-terminal-with-presentation",
        Commons.Util.shellQuote(controllerPath) + " " + mode
      ])
    }
    dismiss()
  }

  function moveSelection(offset) {
    if (matches.length)
      selectedIndex = (selectedIndex + offset + matches.length) % matches.length
  }

  function selectHighlighted() {
    if (matches.length)
      select(matches[selectedIndex].mode)
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Process {
    id: statusProcess
    command: ["/usr/bin/timeout", "5s", root.controllerPath, "status"]
    stdout: StdioCollector {
      onStreamFinished: if (root.opened) root.activeMode = text.trim()
    }
  }

  Ui.OverlayWindow {
    shown: root.opened
    WlrLayershell.namespace: "omarchy-chrome-theme-unlock"

    Rectangle {
      anchors.fill: parent
      color: root.menuColors.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    Ui.BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(parent.width - 2 * Commons.Style.gapsOut, Commons.Style.space(520))
      height: content.implicitHeight + contentTopInset + contentBottomInset
      padding: Commons.Style.space(20)
      radius: Commons.Style.cornerRadius
      color: root.menuColors.background
      borderSpec: Commons.Border.surfaceSpec("menu", "border", root.menuColors.border,
                                             Commons.Style.normalBorderWidth)

      MouseArea { anchors.fill: parent }

      Column {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: card.contentLeftInset
        anchors.rightMargin: card.contentRightInset
        anchors.topMargin: card.contentTopInset
        spacing: Commons.Style.space(8)

        Text {
          width: parent.width
          text: strings.t("title")
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: root.menuColors.text
          font.family: root.menuFont.family
          font.pixelSize: root.menuFont.heading
        }

        Item {
          id: shortcutHandler
          Keys.onEscapePressed: root.dismiss()
          Keys.onUpPressed: root.moveSelection(-1)
          Keys.onDownPressed: root.moveSelection(1)
          Keys.onReturnPressed: root.selectHighlighted()
          Keys.onEnterPressed: root.selectHighlighted()
        }

        Ui.FilterInput {
          id: filter
          width: parent.width
          keyHandler: shortcutHandler
          color: root.menuColors.text
          font.family: root.menuFont.family
          font.pixelSize: root.menuFont.body
          onTextChanged: root.selectedIndex = 0

          Text {
            anchors.fill: parent
            visible: !filter.text && !filter.preeditText
            text: strings.t("filter")
            textFormat: Text.PlainText
            color: filter.color
            opacity: 0.7
            font: filter.font
          }
        }

        Repeater {
          model: root.matches

          Ui.Button {
            required property int index
            required property var modelData

            width: content.width
            leftAlign: true
            text: modelData.label
            tooltipText: modelData.detail
            iconText: selected ? "✓" : "○"
            selected: modelData.mode === root.activeMode
            hasCursor: index === root.selectedIndex
            foreground: root.menuColors.text
            accent: root.menuColors.selectedText
            onHovered: hovered => { if (hovered) root.selectedIndex = index }
            onClicked: root.select(modelData.mode)
          }
        }

        Text {
          visible: !root.matches.length
          text: strings.t("empty")
          textFormat: Text.PlainText
          color: filter.color
          font: filter.font
        }
      }
    }
  }
}
