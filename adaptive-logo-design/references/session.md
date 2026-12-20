# Session files and tournament interface

Keep each design session in a separate user-authorized project folder. Store brand brief, capability summary, concept plan, candidate source and preview files, per-generation manifests, exported votes, preference summaries and final assets. Retain previous rounds and keep unique stable IDs across generations. The user controls whether preference data should persist across projects; default to project-local evidence.

## Manifest (JSON)

A manifest describes a single evaluation batch. Keep the manifest in the evaluation batch folder and previews within that folder (subdirectories are supported). Use relative paths for actual preview files; paths and symlinks escaping the manifest folder are rejected. The portable browser UI supports PNG, JPEG and WebP previews only. Render SVG/3D/JS to a real raster preview first. Normalize framing/background before packaging. Each manifest must contain at least two candidates; a single finalist can be directly accepted or rejected without tournament. A new batch gets a new round_id; use same exact file to analyze its votes.

```json
{
  "project": "Example brand",
  "round_id": "generation-01",
  "generation": 1,
  "seed": 42,
  "candidates": [
    {
      "id": "g01-01",
      "preview": "previews/g01-01.png",
      "source": ["sources/g01-01.svg"],
      "visual": {
        "family": ["flat"],
        "form": ["symbol"],
        "geometry": ["rounded", "organic"],
        "color": ["warm", "muted"],
        "complexity": ["minimal"],
        "emphasis": ["connection"]
      },
      "palette": ["#262626", "#F5CBA6"],
      "production": {
        "orchestrator": "Codex",
        "generation_model": null,
        "method": "direct-svg",
        "tools": ["SVG"],
        "source_formats": ["svg"],
        "editable": true
      },
      "lineage": {"parent_ids": [], "strategy": "initial"}
    },
    {
      "id": "g01-02",
      "preview": "previews/g01-02.png",
      "source": ["sources/g01-02.svg"],
      "visual": {
        "family": ["flat"],
        "form": ["symbol"],
        "geometry": ["angular"],
        "color": ["warm", "muted"],
        "complexity": ["minimal"]
      },
      "production": {"orchestrator": "Claude", "generation_model": null, "method": "direct-svg", "tools": ["SVG"], "source_formats": ["svg"], "editable": true},
      "lineage": {"parent_ids": [], "strategy": "initial"}
    }
  ]
}
```

Use `null` for unknown provenance where appropriate. Visual values are nonempty lists of strings; use consistent labels rather than natural-language paragraphs. Actual tools and techniques may change across revisions. Preserve raw source and render evidence. Use a seed for random initial ordering; subsequent order is deterministic based on advancing candidates. If a match is rejected, both are eliminated. Odd candidate at a round end gets a bye, without inferring a vote. A single survivor terminates; zero survivors terminates with no winner. Double likes remain recorded independently of subsequent outcomes.

## UI and vote JSON

Run `python3 <skill-dir>/scripts/tournament.py build manifest.json --output tournament.html`. The standalone file embeds rendered previews and only candidate IDs (blind by default); no agent/model/tool labels, credentials, or source files. Large images can create large HTML; keep previews reasonably sized (e.g. 512–768 pixels). Open it in a local browser where available, or deliver it as a file to the user. If the current interface can't render interactive HTML, the user can use a local browser on their own machine. No network requests or server required. File-URL local storage behavior varies by browser; always use JSON export to preserve the user's choices. Import the JSON into the same tournament to resume. The user may undo their most recent vote; this clears final satisfaction but keeps any written notes as an editable draft. The saved event sequence is replayed to validate integrity.

Example export (real exports include a manifest fingerprint and complete event sequence):
```json
{
  "schema": 1,
  "round_id": "generation-01",
  "fingerprint": "<actual value from generated tournament>",
  "events": [
    {"round": 1, "left": "g01-01", "right": "g01-02", "choice": "left_double"}
  ],
  "satisfaction": "revise",
  "notes": "Like the curve, but want calmer colors."
}
```

Choice values: `left_double`, `left`, `reject_both`, `right`, `right_double`. Final satisfaction values: `accept`, `revise`, `explore`, `reject`, or null. An unfinished tournament can be exported, imported and analyzed. Satisfaction applies to the final survivor when present; after no survivors, `explore` and `reject` are offered. If user explicitly chooses another previously liked candidate, record that in the project and final selection confirmation.

If an agent cannot make an HTML file, use chat or the available response UI for pairwise comparisons. Choose an initial randomized order and keep a consistent round bracket, actual events and absolute feedback, then analyze using the same principles. When possible write the standard vote artifact from genuine user selections, using the manifest fingerprint printed by the helper. Avoid presenting the user with raw IDs without real previews.

## Interpreting the analysis

Run `python3 <skill-dir>/scripts/tournament.py analyze manifest.json votes.json --output analysis.json`. It validates pairing order against the same manifest and replays choices. It reports candidate outcomes, double-liked candidate IDs, tag-exclusive relative wins/losses, positive/negative counts associated with absolute feedback, and production associations kept separate. Counts are descriptive, not calibrated probabilities or causal conclusions. One match can generate many correlated tag observations. Prefer repeated independent comparisons and near-identical variants for attributing preference. Never use a bye as a win, a loss as an absolute rejection, or the final match as sole evidence. For several generations, read each analysis and preserve their separate contexts; anchor candidates can be compared repeatedly but should not be treated as independent new evidence. If the user is satisfied, prepare the final assets without forcing another tournament.
