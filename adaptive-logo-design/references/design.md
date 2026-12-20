# Designing a usable identity

## Initial exploration

Translate the brief into a concise creative direction. Identify 3–6 distinct visual narratives rooted in brand meaning (not just surface styling). Research relevant competitor marks, what visual conventions they share, and differentiating opportunities. If supplied a reference, extract attributes, not a copy of another identity. Consider the cultural associations and pronunciation of names and symbols.

For 32 concepts, one starting distribution is 8 across brand metaphor/symbol families, 6 typography/monogram, 6 organic or illustrative, 6 3D/material/hybrid if appropriate, and 6 controlled variations across promising directions. Adjust based on the requested style, brand needs, and actual tools. In vector-only mode, explore silhouette, lettering, geometry, negative space, hand-made curves, arrangements and palettes within that family. In all-style mode represent each viable requested family, including relevant hybrid methods. Keep distinct concepts separate from mere recolors. Design changes that help distinguish preference (one trait at a time) alongside genuinely different approaches.

Use visually comparable artboards, optical size, margins, neutral backgrounds and presentation. If the user needs a logo on both white and black, include the secondary context as a separate gallery or inspect it yourself. For an app icon, evaluate inside a suitable mask without baking in platform-specific rounded corners unless required. Avoid relying on placement mockups or elaborate presentation to win attention. Prefer direct artwork. Use equal care for each production model or agent when comparing.

## Design tags

Record visual attributes observed in the actual rendered output. Use a project vocabulary and canonical values shared across agents (lowercase, consistent categories). Choose only relevant tags, avoid synonyms and arbitrary precision. Some possibilities:

| Category | Examples |
|---|---|
| visual family | flat, illustrative, 3d, hybrid |
| logo form | symbol, wordmark, monogram, combination, emblem |
| motif / metaphor | interlocking, growth, speech, negative-space |
| geometry | rounded, angular, organic, geometric, asymmetric, symmetric |
| stroke | thin, medium, thick, variable, filled |
| composition | centered, horizontal, stacked, generous-space, condensed |
| typography | sans-serif, serif, handwritten, custom, none |
| color | monochrome, muted, warm, cool, neutral, pastel, high-saturation |
| complexity | minimal, moderate, detailed |
| abstraction | literal, symbolic, abstract |
| affect | playful, refined, energetic, calm, friendly, technical |
| emphasis | name, feature, core-value, story |
| texture/material | flat, paper, ceramic, glass, metallic |

Store exact colors separately where measurable. Store production provenance separately. A flat-looking mark produced in Blender can be tagged flat and method 3d-to-2d; a raster illustration that looks vector-like is visually flat but its source format is raster.

## Visual checks before showing

- No accidental clipping, illegible lettering, overlapping text, spelling errors, extraneous image-generation marks or random artifacts.
- Distinctive silhouette and optical balance, purposeful spacing and curves, recognizable at representative small size (e.g. 16, 24, 32, 48, 128 pixels depending on purpose).
- Suitable contrast on intended surfaces, useful monochrome form when relevant, sensible positive and negative versions. Check actual output size and transparent background where intended.
- A differentiated design and avoid direct resemblance to recognizable competitors or known trademark symbols. No definitive legal clearance without appropriate work.
- Compare rendered image to intended visual tags. Fix or replace failing candidates, use genuine outputs, retain preview/source linkage.

## Iteration and evaluation

Read the matched votes across all rounds, not only the final bracket. Compare tags exclusive to each side for relative preference; for double-like and reject-both examine actual absolute signals. Relative loser can still be appealing. Record a hypothesis with its evidence and plausible alternatives. A shared tag among both means that matchup cannot distinguish that tag. Missing tags are unknown rather than negative. Confirm a significant trait with controlled variation or ask the user if ambiguity matters. Keep previously liked anchors visually unchanged.

An example 16-concept next round could include 6 variants of favored distinctive concepts, 4 recombinations of appealing elements, 4 targeted single-variable comparisons, 2 fresh directions. Adapt to evidence and user choices. If all candidates were rejected, inspect common disliked themes without overclaiming and include genuinely new concepts. If production method appears implicated, explore another route for a comparable visual goal.

## Final outputs

For an accepted flat identity, create clean SVG with viewBox, true paths or appropriately editable text, valid XML, intentional clipping/masks and no unintended external assets. If source is raster and vector is necessary, rebuild manually or trace then simplify and adjust shapes. Compare a re-render to the accepted preview at small and large sizes. If the chosen imagery cannot be faithfully represented by vectors, retain the raster and explain rather than changing the logo or pretending to have vectorized it. For deliberately 3D or photographic marks, provide the native project (e.g. .blend, runnable JS/assets) when created and practical, and high-resolution rendered exports. A generated bitmap cannot be made into a guaranteed editable 3D source. For a wordmark preserve independent editable and outlined forms when the font permits.

Provide compatible exports selected for the user's actual context:
- primary logo, symbol and wordmark if applicable; versions for light and dark surfaces; monochrome if suitable
- transparent PNG sizes such as 256, 512, 1024 for brand use; app icon at platform-appropriate size; favicon 16/32/48 or ICO as requested
- SVG for vector artwork, original generative source and parameters as applicable, editable project as available
- accurate colors HEX/RGB, typeface and licensing information (flag unknown licenses), clear space, minimum size, example uses and obvious misuses
- preview contact sheet and named assets; explain any fidelity/export limitations and what the user explicitly approved

Keep style variants consistent. Do not rasterize a vector just to call it an SVG or promise legal uniqueness. Verify every exported deliverable opens and represents the accepted design.
