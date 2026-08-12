# Cover pages in TikZ

A designed cover — title on a colored band — is a small TikZ picture occupying page 1. It has one notorious bug: the **descender clip**. Glyphs whose strokes dip below the baseline ('p', 'q', 'g', 'y') get sliced off where the band's straight edge crosses them. The clip is invisible in the source; it only shows up in the render as white-on-white text loss — the bottom of a 'p' or 'y' quietly missing.

## Why the clip happens

LaTeX's text bounding box includes the full glyph *ascent and descent*, but the visible ink doesn't fill that box. A band drawn to exactly the box's bottom edge covers the descender pixels of the last text line — the band edge is a straight horizontal line, and descenders cross it. Moving the text around doesn't fix it; the band must end *below* the lowest baseline it must contain, by the descender depth (≈0.2–0.3cm at 11pt) plus a margin.

## The rule

End the band **at least 0.5cm below the lowest text baseline** it must contain. In the MoE study-note cover the band runs from y=+7.5cm to y=−12.3cm while the subtitle baseline sits at ≈ −8cm; that margin is what protects the 'p' in "Experts". If a glyph touches the band boundary, extend the band (move the rectangle's edge) rather than moving the text — the band is the element that should adapt.

## Structure that works

- Draw the band as a **background layer** (e.g. a `tikzpicture` with `[remember picture, overlay]` via `\AddToHook{shipout/background}`, or a `textblock` from `textpos`), then typeset the title *over* it as normal text.
- Title in the band's contrast color (white on teal is fine), **≥0.5cm inside** both the band's top and bottom edges.
- Keep every text line either **fully on the band or fully off it** — a line straddling the band edge reads as clipping even when it isn't.

## Verification (before delivery)

1. Render page 1: `pdftoppm -png -r 60 -f 1 -l 1 main.pdf /tmp/cover`
2. Vision pass with a *targeted* question: "does the band cover the full title including the 'p' descender? does the band overlap any body content below it?"
3. Fix by extending the band, recompile, re-render, re-check.

## Cover checklist

- [ ] Title and subtitle fully inside the band — top edge, bottom edge, and descenders included
- [ ] Band does not collide with body content, headers, or footers below it
- [ ] Title contrast is readable on the band color
- [ ] Page 1 has no page furniture (page number, running header) intruding on the cover
