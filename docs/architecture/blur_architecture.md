# Blur architecture

How KWin background blur works in Caelestia, and how to add it to a new panel.

---

## Overview

Caelestia uses KWin's native background-blur effect, exposed through Quickshell's
`BackgroundEffect.blurRegion`. Rather than blurring the whole layer-shell window, it
registers a set of **Wayland surface regions** that KWin blurs behind. Every panel that
wants blur must register its on-screen rectangle in that region, and keep it in sync as
the panel moves or resizes.

`BlurMask` (in `shell/modules/drawers/blur/`) is the component that owns this
responsibility for a single panel. It lives in `ContentWindow`'s region tree.

---

## Components

### `BackgroundEffect.blurRegion` (`ContentWindow.qml`)

The root `StyledWindow` sets `BackgroundEffect.blurRegion` to a combined `Region`
tree. This is the single Wayland protocol surface sent to KWin. Everything else is
additive.

```qml
BackgroundEffect.blurRegion: Region {
    // static baseline + bar strips + border-rounding corners …
    BlurMask { target: bar; … }
    BlurMask { target: panels.launcher; … }
    BlurMask { target: panels.notifications; … }
    …
}
```

### `BlurMask` (`shell/modules/drawers/blur/BlurMask.qml`)

A `Region` subtype that wraps three helpers:

| Helper | Job |
|---|---|
| `BlurOffsets` | Computes the integer-snapped on-screen rect (`bX`, `bY`, `bW`, `bH`), accounting for `blurOffset*`, deform matrix, per-edge radii (`rTop`, `rBottom`, `rLeft`, `rRight`), and inverted fillet radius (`ir`) |
| `BlurInvertedCorners` | Emits integer-snapped concave fillet regions for `blobGroup`-attached drawers where an anchored edge meets the screen border (`ir > 0`) |
| `BlurFillet` | Builds one concave fillet from a rectangular `Region` with a native elliptical cut-out (`RegionShape.Ellipse` + `Intersection.Subtract`) |

`BlurMask` itself is the rounded body: when `blurMask` is enabled it sets its own
`x`/`y`/`width`/`height` and per-corner radii from `BlurOffsets` instead of
emitting a cross plus discretized corner strips. `RoundedRegion` carries the same
native rounded geometry for the `ContentWindow` corner cut-out, which subtracts
it from the border mask.

**Required properties:**

| Property | Source |
|---|---|
| `target` | The `Item` to blur behind (set to `null` when hidden) |
| `contentItem` | `root.contentItem`: the layer shell's surface item |
| `blurOffsetTop/Bottom/Left/Right` | `root.blurOffset*`: per-edge crop for the bar border |

**Optional properties** (pulled from `target` automatically if present):

| Property | Default | Usage |
|---|---|---|
| `vAnchor` | `"bottom"` | `"top"`, `"bottom"`, `"both"`, or `"none"` |
| `hAnchor` | `"right"` | `"left"`, `"right"`, `"both"`, or `"none"` |
| `offsetScale` | `0` | Fraction of the panel's slide-in animation offset already applied |
| `radius` | `target.radius` / `Surface.panelRounding` | Corner rounding radius (set `Surface.panelRounding` explicitly when `target.radius` differs from `PanelBg`) |
| `invertedRadius` | `0` | Concave SDF fillet radius (`bar.isIsland ? 0 : Config.border.smoothing`) for `blobGroup`-attached drawers; leave `0` for floating/seamed menus |
| `deformMatrix` | identity | Transform applied by a `BlobRect` background shape |

> [!NOTE]
> `vAnchor` and `hAnchor` default to `"bottom"` and `"right"` if omitted on both `target` and `BlurMask`.
> For floating panels or menus that need rounded corners, you must explicitly set `vAnchor` and `hAnchor` to `"none"` or the appropriate seam anchor.

Setting `target: null` when the panel is closed is important: it collapses the
region to zero so KWin stops blurring that area immediately.

---

## How to add blur to a new panel

### 1. Expose the panel item

`BlurMask.target` must be the concrete `Item` whose on-screen bounds KWin blurs.
If that item is internal to a component, expose it via a `readonly property alias`.

```qml
// MyPanel.qml
Item {
    id: root
    readonly property alias panelItem: card   // ← expose the inner rect

    Rectangle {
        id: card
        // … panel visuals …
    }
}
```

This mirrors the pattern `Controls.Menu` uses for `backgroundItem`.

### 2. Register a `BlurMask` in `ContentWindow.qml`

Inside the existing `BackgroundEffect.blurRegion` block, add one entry:

```qml
BlurMask {
    target: myPanel.visible ? myPanel.panelItem : null
    contentItem: root.contentItem
    blurOffsetTop:    root.blurOffsetTop
    blurOffsetBottom: root.blurOffsetBottom
    blurOffsetLeft:   root.blurOffsetLeft
    blurOffsetRight:  root.blurOffsetRight
}
```

- For **docked panels sliding from an edge**: Set the edge anchor (e.g. `hAnchor: "left"` for a left-docked sidebar).
- For **floating popups / menus with 4 rounded corners** (like `Controls.Menu`): Set `vAnchor: "none"` and `hAnchor: "none"` on the target (or pass to `BlurMask`).
- For **seamed panels / submenus**: Set `vAnchor: "none"` and `hAnchor: opensRight ? "left" : "right"`. This squares off the shared seam while rounding the outer corners. Leave `invertedRadius` at `0` so the seam edge does not emit concave border fillets.
- Add `deformMatrix: myPanelBg.deformMatrix` if the panel uses a `BlobRect` background (for animated wave-deform shape panels), and `invertedRadius: bar.isIsland ? 0 : Config.border.smoothing` if the panel merges with the screen border via `blobGroup`.

### 3. Verify

Run `verify_qml_conventions` on modified files. The blur region updates live
with no build step needed.

---

## `vAnchor` / `hAnchor` & corner rounding reference

Corner radii in `BlurOffsets` are determined by:
- `rTop`: `(!isIsland && (vAnchor === "top" || vAnchor === "both")) ? 0 : r`
- `rBottom`: `(!isIsland && (vAnchor === "bottom" || vAnchor === "both")) ? 0 : r`
- `rLeft`: `(!isIsland && (hAnchor === "left" || hAnchor === "both")) ? 0 : r`
- `rRight`: `(!isIsland && (hAnchor === "right" || hAnchor === "both")) ? 0 : r`

Corner radii on `BlurMask` (and `RoundedRegion`) are then computed as:
- Top-Left: `rTL = Math.min(rTop, rLeft)`
- Top-Right: `rTR = Math.min(rTop, rRight)`
- Bottom-Left: `rBL = Math.min(rBottom, rLeft)`
- Bottom-Right: `rBR = Math.min(rBottom, rRight)`

| Panel type | `vAnchor` | `hAnchor` | Resulting corner rounding |
|---|---|---|---|
| Top bar | `"top"` | `"both"` | Top, left, and right squared; bottom corners rounded |
| Bottom bar | `"bottom"` | `"both"` | Bottom, left, and right squared; top corners rounded |
| Left sidebar | `"both"` | `"left"` | Top, bottom, and left squared; right corners rounded |
| Right sidebar | `"both"` | `"right"` | Top, bottom, and right squared; left corners rounded |
| Overview (full-screen) | `"both"` | `"both"` | All 4 edges squared (no rounded corners) |
| Floating popup / menu | `"none"` | `"none"` | All 4 corners rounded (`rTL`, `rTR`, `rBL`, `rBR` = `r`) |
| Seamed submenu (opens right) | `"none"` | `"left"` | Left seam squared (`rTL=0, rBL=0`); outer right corners rounded (`rTR=r, rBR=r`) |
| Seamed submenu (opens left) | `"none"` | `"right"` | Right seam squared (`rTR=0, rBR=0`); outer left corners rounded (`rTL=r, rBL=r`) |

---

## How rounded blur masks work

Quickshell's `Region` maps rounded corrections to a single `wl_region` rectangle list, so
the mask keeps the corner count constant instead of generating per-strip objects:

1. **`BlurMask` (Native rounded body)**:
   Sets its own `x`, `y`, `width`, `height`, and `topLeftRadius`/`topRightRadius`/
   `bottomLeftRadius`/`bottomRightRadius` from `BlurOffsets`. Corners whose effective
   radius is below 1px or whose edge is anchored get radius `0`. Quickshell builds the
   quarter-ellipses directly from this one `Region`.

2. **`BlurInvertedCorners` + `BlurFillet` (Concave `blobGroup` fillets)**:
   For drawers attached to a single screen-border edge (`ir > 0`, `!isIsland`), eight
   `BlurFillet` regions subtract one native `RegionShape.Ellipse` from an integer-snapped
   box, producing each outward `smin` fillet between the drawer and `BlobInvertedRect` with
   two `Region` objects per corner instead of up to 100 strips per corner.

3. **`RoundedRegion` (Corner cut-out helper)**:
   `ContentWindow` subtracts a rounded `RoundedRegion` from the border mask when `blurMask`
   is active so the border's anti-aliased corner blends against the unblurred backdrop.

When `GlobalConfig.appearance.blurMask` is disabled, `BlurMask` falls back to a single flat bounding rectangle covering `(tX, tY, tW, tH)`.

When `GlobalConfig.appearance.islands` is enabled, edge anchors do not collapse `rTop`/`rBottom`/`rLeft`/`rRight` to zero, allowing floating island panels to retain rounded corners along screen boundaries.

---

## Config guards

`BlurMask` and `BlurInvertedCorners` internally respect `GlobalConfig.appearance.blur` and
`GlobalConfig.appearance.blurMask`. You do not need to wrap your `BlurMask` in
a condition: when the user disables blur the component emits zero-sized regions
automatically.

---

## Files

| File | Role |
|---|---|
| [`shell/modules/drawers/ContentWindow.qml`](../../shell/modules/drawers/ContentWindow.qml) | Hosts all `BlurMask` entries inside `BackgroundEffect.blurRegion` |
| [`shell/modules/drawers/blur/BlurMask.qml`](../../shell/modules/drawers/blur/BlurMask.qml) | Per-panel rounded blur region component |
| [`shell/modules/drawers/blur/BlurOffsets.qml`](../../shell/modules/drawers/blur/BlurOffsets.qml) | Geometry computation |
| [`shell/modules/drawers/blur/RoundedRegion.qml`](../../shell/modules/drawers/blur/RoundedRegion.qml) | Native rounded `Region` helper reused by the corner cut-out |
| [`shell/modules/drawers/blur/BlurFillet.qml`](../../shell/modules/drawers/blur/BlurFillet.qml) | One concave fillet from a box minus an ellipse |
| [`shell/modules/drawers/blur/BlurInvertedCorners.qml`](../../shell/modules/drawers/blur/BlurInvertedCorners.qml) | Concave fillet mask regions for `blobGroup`-attached drawers |
