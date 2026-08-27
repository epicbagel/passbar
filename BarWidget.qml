import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.epicbagel.passbar"

  // The overlay ships in this same plugin, so the in-process shell handle
  // opens it without a round trip through a subprocess. bar.run is the
  // fallback for a host that doesn't expose one — the same call the keybinding
  // and the desktop entry make, just the slow way.
  function toggleOverlay() {
    if (root.bar && root.bar.shell && typeof root.bar.shell.toggle === "function")
      root.bar.shell.toggle(root.moduleName, "{}")
    else if (root.bar && typeof root.bar.run === "function")
      root.bar.run("omarchy-shell shell toggle " + root.moduleName)
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uf084"                      // nf-fa-key
    slotSize: Style.bar.statusSlot
    fontSize: Style.font.caption
    tooltipText: "Passwords"
    onPressed: root.toggleOverlay()
  }
}
