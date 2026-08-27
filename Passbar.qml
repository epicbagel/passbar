import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Ui
import "PassSearch.js" as PassSearch

Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property bool cursorActive: false

  property var entries: []
  property var recents: []
  property string copying: ""
  property string listError: ""

  // Resolved from this file's own location rather than a fixed path, so the
  // plugin works the same whether it was installed by `omarchy plugin add` or
  // symlinked from a clone during development.
  readonly property string pluginDir: {
    var url = String(Qt.resolvedUrl("."))
    if (url.indexOf("file://") === 0) url = url.substring(7)
    return url.replace(/\/$/, "")
  }
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/passbar"
  readonly property string recentsPath: root.stateDir + "/recents.json"
  readonly property string applicationsDir: Quickshell.env("HOME") + "/.local/share/applications"
  readonly property string desktopPath: root.applicationsDir + "/passbar.desktop"

  // The Omarchy menu indexes .desktop files, so this is what makes the overlay
  // reachable from app search. `omarchy plugin add` only copies the plugin
  // folder, which is not on any launcher's search path — so the plugin writes
  // its own entry on load rather than leaving the launcher half-wired.
  readonly property string desktopEntry: [
    "[Desktop Entry]",
    "Type=Application",
    "Name=Passbar",
    "GenericName=Password Search",
    "Comment=Search the pass store and copy a password to the clipboard",
    "Exec=omarchy-shell shell toggle io.github.epicbagel.passbar",
    "Icon=dialog-password",
    "Terminal=false",
    "StartupNotify=false",
    "Categories=Utility;Security;System;",
    "Keywords=pass;password;passwords;gpg;secret;clipboard;store;",
    ""
  ].join("\n")

  // Shares the [menu] surface tokens, so a theme that styles the Omarchy menu
  // and emoji picker styles this the same way without extra theming work.
  property color background: Color.menu.background
  property color foreground: Color.menu.text
  property color border: Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Color.menu.scrim
  property color selectedBackground: Color.menu.selectedBackground
  property color selectedText: Color.menu.selectedText
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily
  property int contentMargin: Style.spacing.panelPadding
  property int headerHeight: Math.max(Style.space(34), Style.font.title + Style.spacing.controlPaddingY * 2)
  property int footerHeight: Math.max(Style.space(20), Style.font.caption + Style.spacing.controlPaddingY)
  property int contentSpacing: Style.spacing.md
  property int rowHeight: Math.max(Style.space(38), Style.font.title + Style.spacing.md)
  property int cardWidth: Math.min(Style.space(520), panel.width - Style.gapsOut * 2)
  property int cardHeight: Math.min(Style.space(560), panel.height - Style.gapsOut * 2)

  function open(payloadJson) {
    root.opened = true
    root.filterText = ""
    root.selectedIndex = 0
    root.cursorActive = true
    root.rebuildDisplay()
    // The store changes outside this process — `pass insert` in a terminal,
    // a `git pull` in the store — so re-read on every open rather than
    // trusting the list from whenever the shell last started.
    root.loadEntries()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "io.github.epicbagel.passbar")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function loadEntries() {
    if (listProc.running) return
    listProc.running = true
  }

  function applyEntries(raw) {
    root.entries = PassSearch.parseEntries(raw)
    if (root.opened) root.rebuildDisplay()
  }

  function rebuildDisplay() {
    var out = PassSearch.filterEntries(root.entries, root.filterText, root.recents)

    displayModel.clear()
    for (var i = 0; i < out.length; i++) {
      displayModel.append({ entryPath: out[i].path, entryName: out[i].name, entryFolder: out[i].folder })
    }

    if (displayModel.count === 0) selectedIndex = 0
    else if (selectedIndex >= displayModel.count) selectedIndex = displayModel.count - 1
    else if (selectedIndex < 0) selectedIndex = 0
    cursorActive = displayModel.count > 0

    Qt.callLater(function() {
      if (displayModel.count > 0) resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
    })
  }

  function select(delta) {
    if (displayModel.count === 0) return
    if (!cursorActive) {
      cursorActive = true
      selectedIndex = delta < 0 ? displayModel.count - 1 : 0
    } else {
      selectedIndex = (selectedIndex + delta + displayModel.count) % displayModel.count
    }
    resultList.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  function selectPage(delta) {
    if (displayModel.count === 0) return
    if (!cursorActive) {
      cursorActive = true
      selectedIndex = delta < 0 ? displayModel.count - 1 : 0
      resultList.positionViewAtIndex(selectedIndex, ListView.Contain)
      return
    }
    var visibleRows = Math.max(1, Math.floor(resultList.height / root.rowHeight))
    var next = selectedIndex + delta * visibleRows
    if (next < 0) next = 0
    if (next >= displayModel.count) next = displayModel.count - 1
    selectedIndex = next
    resultList.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  function selectEdge(toEnd) {
    if (displayModel.count === 0) return
    cursorActive = true
    selectedIndex = toEnd ? displayModel.count - 1 : 0
    resultList.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  function setFilter(nextFilter) {
    root.filterText = nextFilter
    root.selectedIndex = 0
    root.cursorActive = true
    root.rebuildDisplay()
  }

  function activateIndex(index) {
    if (index < 0 || index >= displayModel.count) return
    root.copyEntry(displayModel.get(index).entryPath)
  }

  // Dismiss first, then decrypt. With a hardware key the copy blocks on a
  // pinentry prompt and a touch, and leaving the overlay up would sit on top
  // of that prompt holding exclusive keyboard focus. The result arrives as a
  // notification instead.
  function copyEntry(path) {
    if (!path) return
    root.dismiss()
    root.copying = path
    copyProc.command = [root.pluginDir + "/copy.sh", path]
    copyProc.running = true
  }

  // Write only when the entry is absent. Never on a difference: once the file
  // exists it belongs to whoever has it, and a plugin that silently restores
  // its own version of a file the user changed is overwriting their config.
  // The cost is that a changed Exec line needs the old entry deleted first,
  // which the README says.
  function writeDesktopEntryIfMissing() {
    desktopFile.setText(root.desktopEntry)
  }

  function notify(urgency, summary, body) {
    Quickshell.execDetached(["notify-send", "-a", "Passbar", "-u", urgency, summary, body])
  }

  function finishCopy(exitCode, errorText) {
    var path = root.copying
    root.copying = ""
    if (!path) return

    if (exitCode === 0) {
      root.recents = PassSearch.addRecent(root.recents, path)
      recentsFile.setText(JSON.stringify(root.recents, null, 2) + "\n")
      root.notify("normal", "Copied " + path, "Clears from the clipboard in 45s")
    } else {
      // A cancelled pinentry is the ordinary case here, not a fault worth a
      // critical popup — but it still needs saying, or a copy that silently
      // did nothing looks like a copy that worked.
      var reason = String(errorText || "").trim().split("\n").pop()
      root.notify("critical", "Could not copy " + path, reason || "pass exited with code " + exitCode)
    }
  }

  ListModel { id: displayModel }

  Process {
    id: listProc
    running: false
    command: [root.pluginDir + "/list.sh"]
    stdout: StdioCollector { id: listStdout; waitForEnd: true }
    stderr: StdioCollector { id: listStderr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.listError = ""
        root.applyEntries(listStdout.text)
      } else {
        root.listError = String(listStderr.text || "").trim() || "Could not read the password store"
      }
    }
  }

  Process {
    id: copyProc
    running: false
    command: []
    stderr: StdioCollector { id: copyStderr; waitForEnd: true }
    onExited: function(exitCode) { root.finishCopy(exitCode, copyStderr.text) }
  }

  Process {
    id: ensureDirsProc
    running: false
    command: ["mkdir", "-p", root.stateDir, root.applicationsDir]
    // FileView reports a missing directory the same way as a missing file, so
    // both views wait for the mkdir rather than racing it and writing nothing.
    onExited: {
      recentsFile.reload()
      desktopFile.reload()
    }
  }

  FileView {
    id: recentsFile
    path: root.recentsPath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      root.recents = PassSearch.parseRecents(text())
      if (root.opened) root.rebuildDisplay()
    }
    onLoadFailed: root.recents = []
  }

  FileView {
    id: desktopFile
    path: root.desktopPath
    atomicWrites: true
    printErrors: false
    // Loading is the "already there, leave it alone" case; only a failed load
    // means there is nothing to overwrite.
    onLoaded: {}
    onLoadFailed: root.writeDesktopEntryIfMissing()
  }

  Component.onCompleted: {
    ensureDirsProc.running = true
    root.loadEntries()
  }

  PanelWindow {
    id: panel
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "passbar"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      radius: root.cornerRadius
      anchors.centerIn: parent
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.setFilter("")
            else root.dismiss()
            event.accepted = true
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
            event.accepted = true
          } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && event.modifiers === Qt.ControlModifier)) {
            root.select(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && event.modifiers === Qt.ControlModifier)) {
            root.select(1)
            event.accepted = true
          } else if (event.key === Qt.Key_PageUp) {
            root.selectPage(-1)
            event.accepted = true
          } else if (event.key === Qt.Key_PageDown) {
            root.selectPage(1)
            event.accepted = true
          } else if (event.key === Qt.Key_Home) {
            root.selectEdge(false)
            event.accepted = true
          } else if (event.key === Qt.Key_End) {
            root.selectEdge(true)
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.cursorActive) root.activateIndex(root.selectedIndex)
            else if (displayModel.count > 0) root.cursorActive = true
            event.accepted = true
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
            root.setFilter(root.filterText + event.text)
            event.accepted = true
          }
        }
      }

      Column {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: root.contentSpacing

        Item {
          width: parent.width
          height: root.headerHeight

          Text {
            id: filterLabel
            anchors.left: parent.left
            anchors.right: countLabel.left
            anchors.rightMargin: Style.spacing.md
            anchors.verticalCenter: parent.verticalCenter
            text: root.filterText || "Search passwords…"
            color: root.foreground
            opacity: root.filterText ? 1 : 0.58
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            elide: Text.ElideLeft
          }

          Text {
            id: countLabel
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: displayModel.count + "/" + root.entries.length
            color: root.foreground
            opacity: 0.45
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Item {
          width: parent.width
          height: parent.height - root.headerHeight - root.footerHeight - root.contentSpacing * 2

          ListView {
            id: resultList
            anchors.fill: parent
            model: displayModel
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            visible: displayModel.count > 0

            delegate: Rectangle {
              required property int index
              required property string entryName
              required property string entryFolder

              readonly property bool hasCursor: root.cursorActive && index === root.selectedIndex

              width: resultList.width
              height: root.rowHeight
              radius: root.cornerRadius
              color: hasCursor ? root.selectedBackground : "transparent"

              // The name takes whatever the folder leaves. Sizing it the other
              // way round — name to its content, folder to the remainder —
              // loops, because each anchor would then depend on the other's
              // resolved width.
              Text {
                id: nameText
                anchors.left: parent.left
                anchors.leftMargin: Style.spacing.md
                anchors.right: folderText.left
                anchors.rightMargin: Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
                text: parent.entryName
                color: parent.hasCursor ? root.selectedText : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                elide: Text.ElideRight
              }

              Text {
                id: folderText
                anchors.right: parent.right
                anchors.rightMargin: Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
                // Capped, not content-sized: the folder is context, and a deep
                // path must never crowd out the name actually being read.
                width: Math.min(implicitWidth, parent.width * 0.4)
                text: parent.entryFolder
                color: parent.hasCursor ? root.selectedText : root.foreground
                opacity: 0.5
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: if (containsMouse) {
                  root.cursorActive = true
                  root.selectedIndex = index
                }
                onClicked: {
                  root.cursorActive = true
                  root.selectedIndex = index
                  root.activateIndex(index)
                }
              }
            }
          }

          Column {
            anchors.centerIn: parent
            spacing: Style.space(8)
            visible: displayModel.count === 0

            Text {
              text: "󰌾"
              color: root.selectedText
              opacity: 0.8
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              horizontalAlignment: Text.AlignHCenter
              width: parent.width
            }

            Text {
              text: {
                if (root.listError) return root.listError
                if (root.entries.length === 0) return "No entries in the password store"
                return "No matches for “" + root.filterText + "”"
              }
              color: root.foreground
              opacity: 0.7
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              horizontalAlignment: Text.AlignHCenter
              width: parent.width
            }
          }
        }

        Text {
          width: parent.width
          height: root.footerHeight
          text: root.copying ? "Decrypting " + root.copying + "…" : "↵ copy password   ·   ↑↓ move   ·   esc close"
          color: root.foreground
          opacity: 0.45
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          verticalAlignment: Text.AlignVCenter
        }
      }
    }
  }
}
