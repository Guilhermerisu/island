import QtQuick
import Quickshell.Io
import qs.Commons as Commons

// The island's colours, font and motion speed. The fill is classic black,
// neutral light, or follows Omarchy's theme. Text and greys stay neutral
// (macOS-like); only the accent comes from the theme.
Item {
  id: theme
  required property var settings
  required property string home

  readonly property string fontFamily: "monospace"
  // Text family for the island's surfaces: its own, Omarchy's (the menu font,
  // so `omarchy font set` and OMARCHY_MENU_FONT carry over), or a custom one.
  readonly property string pluginFont: "Adwaita Sans"
  readonly property string textFontFamily: {
    var mode = settings.textFontMode || "island"
    if (mode === "omarchy") return Commons.Style.font.menuFamily || Commons.Style.font.family || pluginFont
    var custom = String(settings.customFont || "").trim()
    if (mode === "custom" && custom) return custom
    return pluginFont
  }
  // One knob for every text size in the island: sizes are written as the
  // value at 1.0 and passed through px().
  readonly property real textScale: settings.textScale > 0 ? settings.textScale : 1
  function px(size) { return Math.max(1, Math.round(size * textScale)) }
  // The text sizes, named as macOS's text styles. Glyphs and the few big
  // numerals are sized on their own with px().
  readonly property var size: ({
    largeTitle: px(26), title1: px(22), title2: px(17), title3: px(15),
    body: px(13), callout: px(12), subheadline: px(11), footnote: px(10)
  })
  // Letter spacing for the island's own font (Adwaita Sans, drawn from
  // Inter): Inter's size-based tracking, a touch looser below 12px and
  // tighter as text grows, as macOS does. Other fonts keep their spacing.
  function tracking(family, size) {
    if (family !== pluginFont || !(size > 0)) return 0
    return size * (-0.0223 + 0.185 * Math.exp(-0.1745 * size))
  }
  readonly property string appearanceMode: settings.appearance === "light" || settings.appearance === "dark" || settings.appearance === "theme"
    ? settings.appearance
    : (settings.themeBackground === true ? "theme" : "dark")
  // Opaque reference fill used for WCAG contrast math and classic solid mode.
  readonly property color solidBackground: appearanceMode === "light" ? "#f5f5f7" : appearanceMode === "theme" ? Commons.Color.background : "#000000"
  readonly property color background: solidBackground
  readonly property bool isLight: contrastRatio(solidBackground, "#1a1a1a") > contrastRatio(solidBackground, "#e6e6e6")
  // Liquid Glass material state (works orthogonally with Dark / Light / Theme).
  readonly property bool isLiquidGlass: !!settings.liquidGlass
  readonly property bool glassDynamic: settings.glassStyle !== "static"
  readonly property real glassOpacity: Math.max(0.16, Math.min(0.80,
    typeof settings.glassOpacity === "number" && isFinite(settings.glassOpacity) ? settings.glassOpacity : 0.38))
  readonly property real glassIntensity: Math.max(0.20, Math.min(1.0,
    typeof settings.glassIntensity === "number" && isFinite(settings.glassIntensity) ? settings.glassIntensity : 0.85))
  // Base hue for Liquid Glass: lifts pure black slightly to rich obsidian glass
  // so blurred wallpapers keep depth without turning muddy.
  readonly property color glassBase: appearanceMode === "light" ? "#f4f6fa"
    : appearanceMode === "theme" ? Commons.Color.background
    : "#12141a"
  readonly property color surfaceBackground: isLiquidGlass ? withAlpha(glassBase, glassOpacity) : solidBackground
  // High-legibility translucent fill for floating popovers/tooltips over glass.
  readonly property color popoverSurface: isLiquidGlass
    ? withAlpha(Qt.tint(glassBase, withAlpha(text, isLight ? 0.04 : 0.08)), Math.min(0.92, glassOpacity + 0.24))
    : solid("raised")
  // A neutral label rather than the theme's foreground, which is often
  // tinted; every grey below is derived from it. Flip light/dark ink so
  // light theme backgrounds stay readable.
  readonly property color text: isLight ? "#1a1a1a" : "#e6e6e6"
  // Secondary text and glyphs: a neutral grey, as macOS's secondary label,
  // not the theme's muted colour, which is often tinted and looks dirty
  // next to the neutral cards. The accent alone carries the theme.
  readonly property color muted: secondary
  // The accent is mostly a fill (bars, switches, selections), so it needs
  // WCAG's 3:1 for non-text against the island. A theme accent that is
  // missing or too close to the island falls back to the neutral label.
  readonly property color accent: {
    var a = Commons.Color.accent
    return a !== undefined && a !== null && contrastRatio(a, solidBackground) >= 3 ? a : text
  }
  // Apple's system colours (adapted for dark or light backgrounds), for what
  // keeps its meaning whatever the Omarchy theme: status, live activities, charts.
  readonly property var system: isLight ? ({
    red: "#ff3b30", orange: "#e07b00", yellow: "#b88200", green: "#248a3d", cyan: "#0082a8",
    blue: "#007aff", indigo: "#5856d6", purple: "#af52de", gray: "#6e6e73"
  }) : ({
    red: "#ff453a", orange: "#ff9f0a", yellow: "#ffd60a", green: "#30d158", cyan: "#64d2ff",
    blue: "#0a84ff", indigo: "#5e5ce6", purple: "#bf5af2", gray: "#8e8e93"
  })
  readonly property color accentText: contrastOn(accent)
  readonly property color urgent: Commons.Color.urgent
  readonly property color surface: card
  // The island's greys: a few text-tint levels every view shares, so a card,
  // a hover or a divider is the same grey everywhere. `fill()` is see-through
  // (for hovers and edges laid over anything); `solid()` is that grey on the
  // island fill (or a frosted translucent layer when Liquid Glass is active).
  // Accent tints follow the same idea with `accentFill()`.
  readonly property var greys: ({ quiet: 0.05, subtle: 0.08, raised: 0.12, strong: 0.16, stronger: 0.22 })
  readonly property var glassGreys: isLight
    ? ({ quiet: 0.04, subtle: 0.07, raised: 0.11, strong: 0.15, stronger: 0.20 })
    : ({ quiet: 0.06, subtle: 0.10, raised: 0.15, strong: 0.20, stronger: 0.27 })
  readonly property var accentTints: ({ soft: 0.18, medium: 0.3, ring: 0.5 })
  function fill(level) { return withAlpha(text, greys[level]) }
  function solid(level) {
    if (isLiquidGlass) {
      var a = glassGreys[level] !== undefined ? glassGreys[level] : 0.10
      return withAlpha(isLight ? "#ffffff" : text, isLight ? Math.min(0.62, a * 2.4 + 0.18) : a)
    }
    return Qt.tint(solidBackground, fill(level))
  }
  function accentFill(level) { return withAlpha(accent, accentTints[level]) }
  readonly property color secondary: isLiquidGlass ? withAlpha(text, isLight ? 0.72 : 0.74) : Qt.tint(solidBackground, withAlpha(text, 0.6))
  // Neutral (not theme-tinted) grey for placeholders and the search glyph.
  readonly property color placeholder: isLiquidGlass ? withAlpha(text, isLight ? 0.48 : 0.50) : Qt.tint(solidBackground, withAlpha(text, 0.38))
  // macOS's tertiary label: timestamps, chevrons, empty-state symbols.
  readonly property color tertiary: placeholder
  readonly property color card: solid("subtle")
  readonly property color tile: solid("raised")
  readonly property color well: solid("strong")
  readonly property color wellHover: solid("stronger")
  readonly property color hairline: isLiquidGlass
    ? (isLight ? withAlpha("#ffffff", 0.52) : withAlpha("#ffffff", 0.16))
    : (isLight ? withAlpha(text, 0.12) : fill("subtle"))
  // The island's own outline, brighter than the chrome's hairlines so the
  // black pill stays visible against a black wallpaper.
  readonly property color outlineColor: isLiquidGlass
    ? (isLight ? withAlpha("#ffffff", 0.72) : withAlpha("#ffffff", 0.34))
    : withAlpha(text, 0.28)
  // Corner radii, so a corner is the same size everywhere. A box sitting
  // directly in an open view (a card, a group, a list) is concentric with
  // the island: its 30 radius minus the usual 16 padding.
  readonly property var radii: ({ small: 6, medium: 8, large: 10, card: 14 })
  readonly property real motionScale: settings.motionScale > 0 ? settings.motionScale : 1.5
  // Motion roles share one cadence at every user-selected speed. Curves end
  // with a soft landing; geometry stays inside its bounds, except the
  // island itself, which swings a touch past its size as it grows
  // (morphBounce) and dips a touch under it as a pill shrinks back
  // (shrugBounce).
  readonly property var motionDurations: ({
    press: 65, quick: 110, standard: 170, expressive: 220,
    morph: 240, collapse: 190, fade: 110, exit: 90,
    data: 330
  })
  readonly property int contentRevealDelay: Math.round(45 * motionScale)
  // How far the island's height trails its width as it grows (and the width
  // trails the height as it shrinks), so it morphs as one shape.
  readonly property int morphLag: Math.round(28 * motionScale)
  readonly property real morphBounce: 0.2
  // How far a pill dips under its resting size as it shrinks back.
  readonly property real shrugBounce: 0.3
  // Any other timing (a stagger step, an offset after contentRevealDelay, a
  // pulse) at the user's motion speed, given at Fast (1×) like the table
  // above, so it keeps its rhythm with the rest at every speed.
  function scaled(ms) { return Math.round(ms * motionScale) }
  function motionDuration(pace) {
    return Math.round((motionDurations[pace] || motionDurations.standard) * motionScale)
  }
  function motionCurve(curve) {
    if (curve === "morph") return [0.22, 0.8, 0.24, 1, 1, 1]
    if (curve === "fade") return [0.2, 0, 0.2, 1, 1, 1]
    if (curve === "exit") return [0.4, 0, 1, 1, 1, 1]
    return [0.16, 1, 0.3, 1, 1, 1]
  }
  // The current Omarchy theme's name, for the theme and wallpaper switchers.
  property string name: ""

  function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function linearChannel(c) { return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4) }
  function relativeLuminance(c) {
    c = Qt.color(c)
    return 0.2126 * linearChannel(c.r) + 0.7152 * linearChannel(c.g) + 0.0722 * linearChannel(c.b)
  }
  function contrastRatio(a, b) {
    var first = relativeLuminance(a), second = relativeLuminance(b)
    return (Math.max(first, second) + 0.05) / (Math.min(first, second) + 0.05)
  }
  // The island's fill or its label, whichever reads better on `c` (WCAG
  // contrast), so ink on the accent keeps the theme's own surfaces.
  function contrastOn(c) {
    return contrastRatio(c, background) >= contrastRatio(c, text) ? background : text
  }

  FileView {
    path: theme.home + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onLoaded: theme.name = text().trim()
    onFileChanged: reload()
  }
}
