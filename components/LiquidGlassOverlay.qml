import QtQuick

// Crisp optical Liquid Glass overlay for Island surfaces (main pill/panel,
// live activities, hover capsules, satellite pill, popovers, activity previews).
// Unloaded completely while Liquid Glass is disabled.
Item {
  id: glass
  required property var theme
  property real topRadius: 0
  property real bottomRadius: 0
  // Multiplier on top of theme.glassIntensity (e.g. softer on compact popovers).
  property real strengthScale: 1.0
  // Enables pointer-reactive specular rim glint when theme.glassDynamic is on.
  property bool interactive: true

  readonly property bool active: !!theme && theme.isLiquidGlass && width > 1 && height > 1
    && (!parent || (parent.visible && parent.opacity > 0.005))
  readonly property bool dynamicEnabled: active && interactive && theme.glassDynamic

  visible: active

  property real smoothPointerActive: (dynamicEnabled && pointerWatch.hovered) ? 1.0 : 0.0
  Behavior on smoothPointerActive {
    MotionAnimation { theme: glass.theme; pace: "standard"; curve: "fade" }
  }

  property real pointerX: width * 0.5
  property real pointerY: height * 0.35
  Behavior on pointerX {
    enabled: glass.dynamicEnabled
    MotionAnimation { theme: glass.theme; pace: "quick" }
  }
  Behavior on pointerY {
    enabled: glass.dynamicEnabled
    MotionAnimation { theme: glass.theme; pace: "quick" }
  }

  // Non-blocking watcher so clicks and child HoverHandlers are never stolen;
  // 2px deadzone avoids animation thrashing on high-polling-rate mice.
  HoverHandler {
    id: pointerWatch
    enabled: glass.dynamicEnabled
    blocking: false
    onPointChanged: {
      if (!hovered) return
      var nx = point.position.x
      var ny = point.position.y
      if (Math.abs(nx - glass.pointerX) >= 2.0) glass.pointerX = nx
      if (Math.abs(ny - glass.pointerY) >= 2.0) glass.pointerY = ny
    }
  }

  Loader {
    anchors.fill: parent
    active: glass.active
    sourceComponent: ShaderEffect {
      property real intensity: Math.max(0, Math.min(1, glass.theme.glassIntensity * glass.strengthScale))
      property real lightMode: glass.theme.isLight ? 1.0 : 0.0
      property real topRadius: glass.topRadius
      property real bottomRadius: glass.bottomRadius
      property real pointerActive: glass.dynamicEnabled ? glass.smoothPointerActive : 0.0
      property size size: Qt.size(width, height)
      property point pointer: Qt.point(glass.pointerX, glass.pointerY)
      fragmentShader: Qt.resolvedUrl("../shaders/liquid_glass.frag.qsb")
    }
  }
}
