# VFX pass 6: stroke meshes and the layered ribbon (T-267)

**Human, Dec 8 2026:**
- "which looks better": we chose his methods, beam ribbons plus stroke-mesh particles;
- "why did we not use his layering ribbons technique before": T-267.

The human paints greyscale strips with ChatGPT, using the prompts the Architect gave him on Dec 8 (the shared header plus one item, with library style references). The Architect converts them with the private `net_textures.py`, with the same v2 flags as the pass-5 trail.

## Files

| File | What | Status |
|---|---|---|
| `receive_stroke_net_strip.png` (1024 × 256) | The receive swirl's stroke texture. U runs along the stroke: tail (thin) at u = 0, head at u = 1; the bright leading edge is on top. Worn by the 3–4 arc strip meshes of the receive swirl. | Painted 8:0x PM Dec 8, deskewed 2.2°, converted. **A: upload as Image.** |
| `air_stroke_net_strip.png` (1024 × 256) | The jump take-off swirl's wind stroke: 2–3 hair-thin braided threads, tail at u = 0, tip at u = 1. Worn by the 2–3 thin strips rising around the legs. Conversion keeps specks ≥ 4 px (thin threads), rim 1 px; the alpha survives 8× mip down (max 255). | Painted 8:1x PM Dec 8, deskewed 0.35°, converted. **A: upload as Image.** |

The `.json` beside each file holds its conversion settings.

## Preview

`preview/receive_stroke_arc_strip.png` (made by `preview/arc_preview.py`) is a flat stand-in for the swirl:
- three arcs at different radii, seen at an angle, each wearing the strip;
- the heads sweep at different speeds, the strokes grow in the first 25 %, then erode head to tail;
- tinted receive orange on court wood.

The real effect is 3D strip meshes (T-267), so judge it moving, in Studio.
