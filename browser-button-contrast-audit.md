# TMB button contrast audit — 2026-10-15

This is a source and sRGB contrast calculation audit. It is not a screenshot or pointer interaction test. Ratios use the final TMB palette and include foreground tint where an ink-drop layer is painted above the control. Website content is outside this audit.

| Shared control / enabled state | Foreground | Background | Contrast |
| --- | --- | --- | --- |
| Solid WebUI hover, navigation and menu sub-buttons | #18191c | #ff7818 | 6.66:1 |
| Solid WebUI pressed and selected container | #18191c | #d86110 | 4.72:1 |
| Secondary Settings row label | #292a2e | #ff7818 | 5.43:1 |
| Native default button hover | #ff7818 | #3f2d24 | 4.93:1 |
| Native default button pressed | #ff7818 | #432f24 | 4.76:1 |
| Toolbar hover (overlay above foreground) | #ecd9d0 | #4d3c33 | 7.66:1 |
| Toolbar pressed (overlay above foreground) | #ecd7cc | #503d33 | 7.37:1 |
| Native prominent hover (conservative overlay on label) | #39261b | #ff7818 | 5.42:1 |
| Tonal button hover (conservative overlay on label) | #ecd9d0 | #4d3c33 | 7.66:1 |
| Native default hover + click ripple overlap | #ff7818 | #442f24 | 4.74:1 |
| Toolbar hover + press overlay overlap | #efcab3 | #69452f | 5.52:1 |
| Native prominent hover + click overlap | #3e281b | #ff7818 | 5.22:1 |

Findings fixed:

- Settings actionable rows used dark labels on a dark, translucent hover background. They now pair dark primary/secondary text and child icons with solid orange. Child text buttons receive the same contrasting foreground.
- cr-button now changes the host background and text together; its content is positioned above hover and ripple layers.
- Native menu sub-buttons used selected dark labels with a subtle dark background. Their selected background is now orange.
- Native toolbar and tab-strip control overlays were fully opaque and painted above their foreground. They now use alpha 36/255 for hover and 40/255 for press, with light toolbar icons.
- Tab hover foreground is independent of the toolbar foreground, retaining dark labels on orange tabs. Hover entry and exit use the same immediate background state as the label, preventing a mismatched pair during a background fade.
- Primary-container text is dark on its selected orange container. Native default and tonal buttons have explicit contrasting surface/foreground pairs.
- Prominent buttons with caller-supplied backgrounds retain caller-provided brand text colors.

Reproducible changes: scripts/button_contrast_tmb.sh, wired after controls_scrollbars_tmb.sh in browser-new finalization. Reapplying the script produced identical SHA-256 hashes for all seven affected source files.
Production build/package status is recorded in browser-build.log and TMB_PENDING.md.
