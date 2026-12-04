import QtQuick
import Quickshell
import Quickshell.Wayland

// One display, drawn live by the compositor (no screenshots), scaled to fit
// and centred. With a crop (STREAM's clean screen), only that part shows:
// exactly what goes out. `mapX/mapY/scale` turn display pixels into this
// item's pixels, for drawing on top of the picture.
Item {
  id: view

  property string screenName: ""
  property var crop: null // { x, y, w, h } in the display's own (logical) pixels
  property bool live: true

  readonly property var screen: {
    const screens = Quickshell.screens
    for (let i = 0; i < screens.length; i++)
      if (screens[i].name === view.screenName) return screens[i]
    return null
  }
  readonly property bool online: view.screen !== null
  readonly property bool hasPicture: view.online && capture.hasContent

  readonly property real fullW: view.screen ? view.screen.width : 1920
  readonly property real fullH: view.screen ? view.screen.height : 1080
  readonly property real srcX: view.crop ? view.crop.x : 0
  readonly property real srcY: view.crop ? view.crop.y : 0
  readonly property real srcW: view.crop ? view.crop.w : view.fullW
  readonly property real srcH: view.crop ? view.crop.h : view.fullH
  readonly property real scale: Math.max(0.0001, Math.min(view.width / view.srcW, view.height / view.srcH))
  // The picture's rectangle inside this item.
  readonly property real picX: Math.round((view.width - view.srcW * view.scale) / 2)
  readonly property real picY: Math.round((view.height - view.srcH * view.scale) / 2)
  readonly property real picW: view.srcW * view.scale
  readonly property real picH: view.srcH * view.scale

  clip: true

  ScreencopyView {
    id: capture
    captureSource: view.screen
    live: view.live && view.visible && view.online
    paintCursor: false
    x: view.picX - view.srcX * view.scale
    y: view.picY - view.srcY * view.scale
    width: view.fullW * view.scale
    height: view.fullH * view.scale
  }
}
