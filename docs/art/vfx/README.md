# VFX art (Architect, T-170)

These are flipbook sprite sheets for the anime smears. They follow the rules in `docs/research/library/VFX_ART.md`.

- Every sheet is a **1024×1024 RGBA PNG**. RGB is white under transparent pixels, and the art stays inside a 16 px margin in each cell.
- Generators live in `src/`, written in Python with PIL and numpy:
  - run one with `python3 src/<name>.py <out.png>`;
  - the output is the same on every run (seeded).
- The human uploads the sheets to Roblox and pastes the ids into `Config.Anim.Smear.Sheets`. Until then the game uses the parts / Beams
  stand-in.

| File | Kind | Layout | Mode / timing | Status |
|---|---|---|---|---|
| `test_frame_order_2x2.png` | test: numbers 1–4 | Grid2x2 | OneShot, 2 s lifetime | Upload once to confirm the frame order is 1 2 / 3 4 (row-major) |
| `run_smear_2x2.png` | run-leg smear (T-168.3) | Grid2x2 | OneShot, 0.2 s lifetime, `:Emit(1)` at each step switch | **Draft 2.** Frames: 1 full wrap; 2 tails eroded; 3 fragments; 4 specks. Facing: runs toward the left of the sheet, so mirror the sheet for the other facing. Pivot: the hips at about (250, 235) in each 512 cell. |

**Draft 2** (Dec 3, 4:45 PM):

- The tails now break into dry-brush dashes past the middle of each stroke.
- The fragments in frames 3 and 4 trail along the whole swirl and drift forward, instead of bunching at the heads.

**Next:**

- Check it at game size next to the real rig (T-168.3 / T-170 Studio rows).
- Frame 4 should thin out more than frame 3.
- The clip's smear covers the legs more densely; try one more inner wrap.
