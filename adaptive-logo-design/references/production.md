# Capability discovery and production routes

Inspect the host capabilities at the start of each design session. A tool can be present but unusable. The inventory helper only checks availability signals, never installs, runs arbitrary executables, checks secrets, or verifies a subscription. Run minimal authorized rendering tests for selected tools and inspect their results.

## Status and escalation

| State | Meaning |
|---|---|
| ready | An actual create → render/export → view smoke test succeeded |
| present | Executable, module, application or connected tool is visible; needs testing |
| installable | Known compatible dependency; installation/permission still needed |
| needs-configuration | Missing setup, access, or authorization |
| paid-access | Metered or paid, use only within user-approved budget |
| unavailable | Current environment cannot use it; explain briefly if relevant |
| failed | Probe failed; try a working route and report if requested scope changes |

Use existing ready tools first, prioritizing low-friction production. A local p5.js/Three.js bundle is a lightweight JavaScript dependency; it still needs a renderer with the required APIs. Avoid assuming CDN access. If the host already permits scoped dependency installation and the user requests the technique, use trusted pinned packages when needed. System installs, integrations, external uploads, authentication and metered services follow host/user authorization. Do not repeatedly offer the same unavailable option. Avoid asking a user to install everything. Present a concrete recommendation such as “The existing SVG and image tools can make the first round. Blender could add editable matte 3D options if you want to explore those; it is free but needs a desktop install.”

Check OS and execution location. On macOS check app bundles and CLI entry points, on Windows check PATH and common installed-app paths, on Linux check executables. Don't claim user PC availability based on remote sandbox. For user-specific local tools, inspect the machine only if the host provides that access.

## Technique-to-tool guide

| Visual goal/method | Low-friction route if available | Other useful routes / prerequisites |
|---|---|---|
| Crisp geometrical vector | Direct SVG paths, primitive shapes, geometric math | Inkscape CLI or GUI, Figma connected editing, Illustrator when available |
| Organic vector or hand-made mark | SVG cubic Bezier paths, custom contours, iterative raster preview | Inkscape path editing, SVG path geometry libraries, raster-to-vector tracing |
| Wordmark/monogram | SVG type, custom letterforms and spacing | Install/licensed fonts, Inkscape or Figma. Outline final type with permitted fonts and retain editable text source |
| Procedural 2D / organic lines | HTML Canvas, SVG, p5.js and seeded noise | Processing, Python image libraries |
| Expressive illustration | Native image generation, existing authorized image-gen skill | Gemini Nano Banana, Midjourney, ComfyUI with compatible models or another actually available generator; Krita/GIMP for editing where controllable |
| 3D / material icon | Three.js/WebGL if browser and library work | Blender Python and headless/interactive rendering, available MCP, Spline |
| 3D to 2D or illustrative vector | Render in Blender/Three.js at orthographic angles, derive clean silhouette | Potrace (single-color tracing), Inkscape multi-color tracing/cleanup, rebuild curves as needed |
| Compositing and postprocessing | Existing image editor or safe image processing route | Pillow/OpenCV, GIMP, Krita, available image-edit tools subject to host constraints |

Inspect agent-specific installed skills and tools (including any existing ChatGPT Image skill under Claude). Use the actual capability rather than assuming all image generation is accessible as an API. Do not fabricate a Nano Banana, Midjourney, or Figma invocation; if needed verify current official documentation, permissions, plan limits, rate limits, and support. Figma has a free plan but automation may have different limits. Prefer direct SVG + working renderer for common vector tasks; commercial tools are optional. A sophisticated diagram/program does not automatically yield a sophisticated mark: run visual loops.

For vector work, use actual paths and negative space, render at target sizes, inspect, adjust control points and spacing, then rerender. Inkscape CLI can convert an SVG to PNG when installed; browser rendering or another verified renderer is also fine. For procedural/3D work save source, reproducible parameters (seed, camera, material, lighting, paths, version where practical), render a small test and inspect full resolution. Do not assume Blender MCP is needed if local Python scripts and CLI are available. For image generation, record real model and reference use, set controlled palette/composition, inspect actual strokes and typography, and iterate. Avoid default image-generator ornament, glossy gradients, and fake letterforms unless stylistically intended.

## Comparing agents and generators

Use a common brief and visual constraints. For agent comparison, give Claude and Codex matching assets, test concepts and tool access where possible, with comparable budgets and refinement opportunities. Collect their actual candidate files with provenance; if the user can run another agent separately, share a manifest format and merge genuine outputs. If the current agent cannot invoke the other, explain that and do not synthesize an imitation labeled as the other agent. For generator comparison distinguish orchestrator, source generator, subsequent tools and postprocessing. An agent may invoke another vendor's image model through an existing skill. The tournament remains blind by default. Compare outcomes qualitatively and under matched designs where possible. A style/tool correlation alone is weak evidence of superior quality.
