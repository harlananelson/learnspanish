# LearnSpanish — Adaptive Spanish Teaching System

**Domain:** Language acquisition, adaptive learning, speech analysis
**Ontology Level:** Level 2 — Domain-Native
**Stack:** Rhino Shiny (R) + Python voice pipeline (Whisper + Parselmouth)

This extends the global `/projects/CLAUDE.md`. Reference material is in
`.claude/rules/` (auto-loaded every session).

---

## 1. Architecture Overview

The system is a knowledge-graph-driven adaptive tutor. The concept graph (DAG)
defines what to learn; the IRT/Bayesian engine estimates mastery; the DOE engine
selects what to assess next; the voice pipeline evaluates pronunciation.

```
Concept Graph (DAG) → Learner State m(t) → DOE Selection → Assessment
    ↑                                                           │
    └──── Telemetry ←── Score + Voice Metrics ←─────────────────┘
```

### Key Invariants

- **Concept graph is a DAG** — no cycles in prerequisite relationships
- **Mastery is a vector** `m ∈ [0,1]^|C|` over concepts, not a scalar
- **Accessibility gate**: concept `c` is accessible iff all prerequisites have mastery > θ
- **DOE selects for information gain**, not random or sequential presentation
- **Voice scoring is multidimensional**: transcription accuracy, pitch similarity,
  tempo ratio, stress accuracy, vowel quality
- **All events produce telemetry** — append-only Parquet, never modified

---

## 2. Mode Selection

### Task Classification

- Curriculum content creation → **Implementation mode**
- Adaptive engine tuning → **Implementation mode** (requires validation gates)
- Voice pipeline work → **Implementation mode**
- UX/UI changes → **Implementation mode** (lighter validation)

### LLM Boundary

Claude MAY:
- Generate curriculum YAML (vocabulary, grammar rules, example sentences)
- Write R and Python code for the adaptive engine and voice pipeline
- Propose assessment items and scoring rubrics
- Suggest DOE design points and information gain calculations

Claude SHOULD NOT:
- Assign mastery levels without assessment data
- Override the adaptive engine's concept selection
- Skip telemetry logging for any event type

---

## 3. Coding Standards

Follow all rules from positron-verse (auto-loaded via global CLAUDE.md):
- `|>` not `%>%`, `<-` not `=`, `snake_case`, `\(x)` not `~ .x`
- Rhino box module conventions: explicit `stats::`, `utils::` namespacing
- No `!!` in box modules — rename local variables to avoid column conflicts
- Import `gt_output`/`render_gt` directly, not via `gt$`

### Box Module Pattern

```r
box::use(
  shiny[...],
  dplyr[filter, mutate, select, summarize, arrange, left_join, n],
  stats[median, quantile, sd],
)
```

---

## 4. Key Files

| File | Purpose |
|------|---------|
| `.claude/rules/ontology-schema.md` | Formal ontology: node types, edge types, mathematical structure |
| `.claude/rules/domain-constraints.md` | CEFR levels, linguistic constraints, assessment rules |
| `.claude/rules/method-decision-tree.md` | When to use which adaptive algorithm |
| `data/curriculum/*.yml` | Concept definitions organized by CEFR level |
| `app/logic/ontology.R` | Graph operations (tidygraph) |
| `app/logic/irt_engine.R` | Item Response Theory model |
| `app/logic/doe_engine.R` | Bayesian optimal design selection |
| `app/logic/spaced_rep.R` | Spaced repetition scheduler |
| `app/logic/voice_analyzer.R` | Python voice pipeline bridge |
| `app/logic/telemetry.R` | Event logging to Parquet |
| `python/voice_pipeline.py` | Whisper + Parselmouth analysis |

---

## 5. Running the App

```bash
# Enter nix shell
nix develop --impure

# Run the app (binds to 0.0.0.0:3838 for LAN access)
Rscript -e 'setwd("."); rhino::app()'

# Access from any device on LAN
# https://192.168.1.77:3838
```

### Client Device Setup

Clients must trust the self-signed certificate (generated on first `nix develop`):
- **macOS/iPhone Safari**: Open `https://192.168.1.77:3838`, tap "Show Details" →
  "visit this website", then go to Settings → General → About → Certificate Trust
  Settings and enable the cert
- **Chrome**: Navigate to URL, click "Advanced" → "Proceed to 192.168.1.77"
