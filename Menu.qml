import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  readonly property string menuScript: decodeURIComponent(
    Qt.resolvedUrl("src/show-chrome-theme-menu").toString().replace(/^file:\/\//, "")
  )

  function open() {
    if (opened)
      return

    opened = true
    picker.running = true
  }

  function close() {
    if (!opened)
      return

    opened = false
    if (picker.running)
      Quickshell.execDetached(["omarchy-menu", "close"])
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Process {
    id: picker
    command: [
      "/usr/bin/bash", root.menuScript,
      strings.t("title"),
      strings.t("chrome.label"), strings.t("chrome.detail"),
      strings.t("omarchy.label"), strings.t("omarchy.detail")
    ]

    onExited: (exitCode) => {
      if (exitCode !== 0 && root.opened)
        console.warn("Chrome Theme Unlock picker exited with code", exitCode)
      root.opened = false
      if (root.shell && root.manifest)
        root.shell.hide(root.manifest.id)
    }
  }
}
