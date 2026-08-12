# TikZ diagram QA: overlap and cleanliness checks

A compile that succeeds can still ship diagrams with text overlapping boxes, arrows crossing labels, or boxes touching. This is the workflow for finding and fixing those collisions — learned from a 6-figure study note that shipped three real bugs.

## Ground-truth hierarchy

1. **Geometry check from the TikZ source** — deterministic, catches what vision cannot. Compute node extents from coordinates and minimum sizes, then check gaps. This is the binding check.
2. **Vision pass on rendered pages** — fast, catches *appearance* issues (alignment, clipping, colors), but misreads small elements and confabulates. Never the final word.
3. **`pdftotext`** — ground truth for text content (caption wording, small print).

## The loop

1. **Locate figures.** Captions move between pages on every recompile — re-locate after each change:
   ```bash
   for p in $(seq 1 $(pdfinfo main.pdf | awk '/Pages/{print $2}')); do
     pdftotext -f $p -l $p main.pdf - | grep -q "Figure 3-2" && echo "page $p"
   done
   ```
2. **Render.** `pdftoppm -png -r 100 -f P -l P main.pdf /tmp/diagP` — 100 DPI reads text and thin bars; 60 DPI for full-page text QA; 200 DPI for a zoomed crop of a suspect region.
3. **Vision pass.** One image per call (batches time out with some providers). Ask *specific* collision questions — "does X overlap Y", "does the arrow cross the label" — not "is it clean". If a crop is used, confirm the crop actually contains the figure before trusting the answer.
4. **Geometry check.** For every figure, compute from source coordinates:
   - box extent: x_center ± min_width/2, y_center ± min_height/2
   - label extent: ≈0.11–0.14cm per character at \scriptsize (7pt), ≈0.25cm per line
   - look for negative gaps: box↔box, box↔label, label↔arrow
5. **Fix → recompile → re-locate → re-render.** The fix moves the figures' pages; start the loop again.

## Known collision patterns (each one bit a real document)

- **Label anchored below a middle box of a vertical stack** — `below=0.05cm of e2` when e2 is *not* the bottom box: a two-line label (≈0.55cm tall at \scriptsize) overlaps the box below it. Anchor below the **bottom** box of the stack (e4), and budget the full label height, not one line.
- **Arrow from the bottom expert crosses the label** — the label's second line ends up in the arrow's path. Move the label below the entire stack so the arrow passes above it.
- **Long annotation arrow under a diagram** — `node[midway, below]` text is ≈6–7cm wide even when the arrow is 2.4cm; its text overlaps labels above it. Give it a full row of clearance (move down ≥1cm) or shorten the text.
- **Stacked boxes touching** — after any text change, re-check gaps between adjacent boxes (timeline events, expert stacks); keep ≥0.15cm.
- **`\\` in a TikZ node needs `align=center`** — without it the line break is ignored or errors.
- **Figures wider than the text column** — wrap in `\resizebox{\linewidth}{!}{...}`.

## What vision models get wrong (observed)

- **Undercounts thin elements**: 8 bars at 0.08–0.28cm width read as "3 bars" at 100 DPI. Verify counts in source or scale tiny elements up.
- **Confabulates on off-target crops**: described a text page as if it were the requested diagram. Always confirm the crop contains the figure.
- **Misses tight overlaps** (a 0.03cm sliver) and reports marginal ones inconsistently — the geometry check settles these.
- **Misses arrow-through-text** when arrow and text are both small.

## Completion criteria

- Every figure page rendered and checked; each collision either fixed or verified clear by geometry
- Zero `Overfull` boxes in the log
- Captions present and matching figure content
