---
name: adaptive-logo-design
description: Design original logos, brand marks, wordmarks, and app icons using the available AI models and design tools. Use for brand discovery, logo exploration, 2D/vector/illustrative/3D concept generation, comparing Claude and Codex/ChatGPT outputs, pairwise logo tournaments (including double likes and rejecting both), preference-driven revisions, or exporting editable artwork and production assets. Works with the tools already available in the executing environment and expands them when useful.
---

# Adaptive Logo Design

Create distinctive, usable brand identities through research, diverse visual exploration, direct visual feedback, and careful production. Treat the user's choices as evidence about taste. Support a short direct design request, a full preference tournament, and resuming a prior session.

## 1. Understand the brief

Read relevant project materials and supplied brand assets first. Ask only for missing decisions that materially affect design. Establish:

- Exact brand name and spelling, tagline if needed, what the business does, core values, audience, intended identity and competitors.
- Deliverables and use cases (logo, symbol, wordmark, combination, app icon, favicon, print, dark/light surfaces).
- Constraints (required/excluded symbols, colors, typography, existing identity, cultural or accessibility considerations).
- Desired visual direction: **automatic recommendation**, vector/flat, illustration/hand-drawn, 3D, hybrid, or **explore all**. Allow multiple choices and specific tools/models by request.
- Exploration size and evaluation: propose 32 distinct concepts for broad exploration, 8–16 for a shorter round or targeted revision, or the user's specified count. Offer direct shortlist or pairwise tournament. Explain that comparisons decrease when both candidates are eliminated.
- Confirm any budget/latency limits and external model preferences before invoking metered services.

Research the category, brand meanings, and visual references when useful. Use them to identify opportunities and avoid similarity to competitors. Use original artwork and verify precisely spelled text. Do not claim trademark clearance.

## 2. Discover production capabilities

Read [references/production.md](references/production.md). Inspect the **actual executing environment** for existing tools, installed skills, image generation, image inspection, terminal and file access, browser rendering, connected MCPs and authorized APIs. Never confuse a cloud machine with the user's PC.

If a shell with Python 3 exists, run `python3 <skill-dir>/scripts/discover.py --workspace <project-directory>` for a non-installing inventory. Verify relevant production paths with a tiny end-to-end smoke test (create, render/export, inspect). Check native/connected tools using the agent's tool and skill discovery mechanisms. Respect the host's permissions and networking.

Start with useful capabilities already working. Prefer low-friction direct SVG, browser graphics, existing packages and connected image generators. Do not hold up design for optional installations. If a meaningful style or requested comparison cannot be produced well, or the user requests broader exploration, explain the concrete gap and propose only relevant additions with cost, install/auth effort, and expected benefit. Offer to keep going with the available tools. Install permitted project dependencies or programs only in accordance with the user's instructions and host controls. Do not seek credentials or spend money without appropriate authorization. Recheck a newly enabled capability. Keep other branches of the work moving when possible.

Summarize a practical proposed mix, unavailable requested capabilities, and any cost or setup decisions. Distinguish visual style from actual production technique, tools, directing agent, and generating model. Both Claude and Codex may use SVG, Three.js, Blender, or a shared image-generation skill when those capabilities are available.

## 3. Generate and inspect concepts

Read [references/design.md](references/design.md) for the exploration plan and production checks, and [references/session.md](references/session.md) for records.

- Plan meaningful clusters of concepts across shapes, visual metaphors, composition, colors, and typography. For full exploration, cover each viable requested visual family and relevant production method. Include both bold departures and controlled single-variable variations. Adapt quantities to the brief, time, capabilities, and desired aesthetic. Each concept must be distinct enough to teach something.
- Select the best existing tools per concept. Mix generation techniques where useful (e.g. generated illustration refined into a vector, or 3D form rendered as a flat symbol). Avoid arbitrary equal allocations to tools. If the user explicitly requests every available method/tool, try each relevant verified route at least once where feasible, disclose any method that cannot be tested, and avoid duplicates merely to fill a quota. Use a shared brief, comparable constraints and matched concepts when explicitly comparing agents/models. Never invent a model's participation.
- Save each genuine visual candidate with stable ID, actual preview, visual tags based on the rendered output, and actual production provenance (unknown if unavailable), editable source if available, and lineage. Track artifacts and failures explicitly. Retain all candidates and avoid overwriting previous rounds.
- Render and inspect every candidate before presenting it. Check small-size legibility, distinctive silhouette, exact lettering, optical spacing, unintended artifacts, and background behavior. Fix failures or replace them. Equalize framing, size and neutral background when evaluating. Avoid relying solely on prompt descriptions.
- Create a gallery and/or the tournament below. If 32 high-quality candidates are infeasible in the chosen environment, disclose the limitation and agree on a reasonable batch or continue in batches. Do not pass off near-duplicates or placeholders as complete designs.

## 4. Evaluate with a preference tournament

Read [references/session.md](references/session.md). Use the bundled standalone browser UI when Python 3 and a browser are accessible. It requires no server, package installation, accounts, or external requests.

1. Create a round-specific manifest JSON of candidate previews and tags. Generate the UI with:
   ```sh
   python3 <skill-dir>/scripts/tournament.py build <manifest.json> --output <tournament.html>
   ```
2. Deliver/open the self-contained HTML for the user to vote. The buttons are **👍👍 left**, **👍 left**, **기권 / reject both**, **👍 right**, **👍👍 right**. Single like advances the relatively better candidate; double like also records that the choice is positively appealing. Reject both eliminates both. Handle odd survivors with a bye. Zero survivors means no winner. Keep strongly liked candidates even if eliminated later. Seed and preserve pairing order. Hide model/tool/provenance by default so choices are based on appearance.
3. User can export a JSON vote file at any point and import it to resume. Local browser progress is best-effort. Never treat browser-local state as accessible to the agent without actual access. Let the user complete the vote, and provide or retrieve the exported JSON. If HTML cannot be used, show paired previews in the available interface and collect the same five choices, preserving records and round state. Never invent votes.
4. Ask absolute satisfaction at the end: use as-is, small revision, explore again, or reject. A tournament champion is only the survivor of relative choices; a double-like during a match is meaningful but does not authorize final selection. All rejected: regenerate. Use the shortlist of all double-liked candidates plus useful alternatives.
5. Analyze the exported evidence:
   ```sh
   python3 <skill-dir>/scripts/tournament.py analyze <manifest.json> <votes.json> --output <analysis.json>
   ```
   The script reports relative comparisons, absolute positive/negative signals, controlled tag differences, liked candidates and tag counts. Discuss the evidence in human terms. Treat small or confounded samples as uncertain. A single-like loss does not imply dislike, and the bracket does not establish a full ranking.

## 5. Adapt and repeat

If the user accepts a candidate, move to production. If minor revisions are wanted, work from that candidate and validate the correction. For exploration:

- Identify likely liked/disliked traits using all matches and absolute reactions, including double-liked candidates formerly eliminated. Separate appearance from tool or model correlations. Ask a focused question only when necessary (e.g. whether blue or curved shape was the attraction).
- Preserve evaluation and lineage across rounds. Vary combinations of promising traits, refine favorites, test plausible hypotheses using near-identical candidates differing in one trait, and keep a few fresh directions. Consider another capable production method if the visual target is hard to achieve. Propose new setup only if it would help and continue other work.
- Keep successive rounds smaller when useful (e.g. 8–16), unless the user wants another broad round. Keep old favorites available as anchors with the same IDs, and assign unique IDs to new candidates. Create a new manifest and tournament each round, preserving earlier evidence. Do not conclude taste from a single bracket or infer an exact preference percentage.
- Reassess final satisfaction after every round. Stop when the user explicitly selects a design, wants to pause, or declines more exploration.

## 6. Final production

Read the final-production checks in [references/design.md](references/design.md). Preserve the chosen appearance, create actual editable vector paths for suitable flat logos, or retain editable 3D/source and high-quality raster for intentionally illustrative/3D designs. Reconstruct or trace only when faithful and verify against the accepted preview. Never label an embedded bitmap as a true vector. Ask the user to review material appearance changes.

Deliver source artwork and appropriate exports with consistent names and backgrounds, a small usage guide (colors, type/license, clear space, minimum size, variants), and final preview. Include transparent PNG and SVG where appropriate, app icon/favicon variants if requested, and provenance for any generated imagery or fonts. Make them accessible in the actual workspace and save them using the host's delivery mechanism. Report any remaining limitations or unverified tools and preserve the evaluation history in the project.
