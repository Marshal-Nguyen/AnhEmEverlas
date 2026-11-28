# Cinema Lighting, Aerial Perspective & Compositing Physics Reference

Combine this reference with the installed `cinematography` and `photo-editing` skills when building multi-plate composites in Compositor.

## 1. The Law of Motivated Light & Backlighting

Every highlight and shadow in a composite must answer: **"Which visible or implied light source caused this?"**

| Scenario | Physically Correct Behavior | Common Compositing Mistake (Avoid!) |
|---|---|---|
| **Strong Backlight** (Eclipse, sun, bright portal, neon wall behind subject) | The atmosphere directly behind the subject glows with scattered haze; distant structures fade into luminous mist; subject's front chest/face has deeper shadow core while top/shoulders catch crisp directional rim light. | Bright eclipse at top, pitch-black dead void directly behind subject's shoulders/torso, and brightly front-lit studio chest. |
| **Practical Light on Subject** (Plasma blade, torch, phone, lamp) | Warm/colored bounce illuminates ONLY the nearby surfaces facing the practical (collar, jaw, sleeve, upper chest) with rapid inverse-square falloff. | Uniform flat color wash across the entire body or glowing outline around the far side of the body. |
| **Dual Color Contrast** (Teal & Orange / Cyan & Amber) | Assign each color to a clear physical side/role (e.g., cool ambient night city + cyan neon on one side, warm eclipse/katana practical on the other). | Random conflicting colored blobs floating over dark shadows. |

## 2. Aerial / Atmospheric Perspective (Depth Separation)

In real cinema photography (especially rain, mist, night exteriors):
1. **Far Plane (Sky / Celestial Light)**: Highest atmospheric scatter, softest contrast, luminous highlights.
2. **Far-Mid Plane (Distant Skyscrapers / Mountains)**: **Blacks are lifted** by intervening mist/light scatter (typically `luma 22–55`, never `0–8` pure black!). Contrast is reduced.
3. **Near-Mid Plane (Closer Structures / Street)**: Richer contrast, sharper specular wet reflections.
4. **Hero Foreground Plane**: **Deepest true blacks (`luma 4–18`)**, highest micro-contrast, crispest lens focus, grounded by contact AO shadow (`Multiply`).
5. **Near-Camera Parallax (Rain / Embers / Bokeh)**: Out-of-focus (`Screen`), framing the perimeter without blocking the hero's face, eyes, or clean focal pockets.

**Golden Depth Check**: If the region immediately behind a backlit hero's torso is darker than the hero's own shadow core, the composite breaks atmospheric perspective and feels pasted.

## 3. Directional Light Wrap vs. Sticker Halo & Glowing-Prop Extraction

- **Glowing Props (Lightsabers, Plasma Blades, Neon, Fire)**: **NEVER** keep baked-in studio wall glow inside an opaque alpha cutout — against bright backgrounds (like white title letters), baked wall glow turns into an ugly brown/gray muddy halo! Instead:
  1. Mask **strictly the crisp solid physical core/geometry** (0% studio wall spill).
  2. Re-synthesize pure **3-stage additive optical glow** (`tight 6–8px` + `mid 18–24px` + `wide 48–60px` Gaussian falloff) on a separate `Linear Dodge (Add)` layer so the glow adds pure luminous energy cleanly over both dark skies and bright typography.
- **Real Light Wrap**: Occurs ONLY where a bright background directly touches a dark silhouette edge. It is soft, wide (20–45px), low opacity (`12–22%`), colored by the actual background pixels behind that specific edge, and completely absent where the background is dark.
- **Sticker Halo (FORBIDDEN)**: Eroding the subject's mask uniformly and filling it with a bright color in `Add` mode wraps dark crevices, armpits, and shaded undersides in an unnatural glowing wire.

## 4. Compositor Filter Tuning Cheat Sheet

| Filter Layer | Placement | Safe Pro Range | Purpose |
|---|---|---|---|
| `Tonal Contrast` | Below HUD text | `amount 25–40`, `radius 12–18` | Micro-detail in armor, fabric, rain |
| `Sharpen` | Below HUD text | `amount 90–125`, `radius 1.0–1.2` | Final crispness without haloing |
| `Bloom / Glow` | Below HUD text | `amount 10–18`, `radius 14–22`, opacity `35–50%` | Gentle optical halation on speculars |
| `Lens Effects (Anamorphic Flare)` | Below HUD text | `threshold 94–97`, `flareAmount 22–32`, opacity `50–65%` | True specular horizontal cinema streaks |
| `RGB Split` | Below HUD text (optional) | `radial: true`, `distance 1.5–2.5`, opacity `40%` | Subtle corner lens aberration |
| `Vignette` | Below or above HUD | `amount 35–48`, `feather 70–85` | Draws eye to focal center |
| `Grain` | Topmost or below HUD | `amount 6–10`, `size 1.0–1.2`, opacity `50–65%` | Ties multi-plate textures together |
