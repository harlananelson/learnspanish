# Ontology Schema — Spanish Language Learning

## Ontology Level: 2 (Domain-Native)

The domain objects ARE the product. The knowledge graph is what the system reasons
over — not scaffolding for project management.

---

## Mathematical Structure

Let `G = (V, E, τ)` be a typed directed graph where:
- `V` is the set of all nodes (concepts, assessments, voice events, etc.)
- `E ⊆ V × V` is the set of directed edges
- `τ: E → R` maps each edge to its relation type `R`

### Concept Prerequisite Subgraph

The concept prerequisite subgraph `G_p = (C, E_p)` is a **DAG** (directed acyclic
graph) where `C ⊆ V` is the set of Concept nodes and `E_p ⊆ E` is the set of
`prerequisite_of` edges.

**Invariant:** `G_p` must be acyclic. Validation: topological sort must succeed.

### Mastery Vector

Learner state is a vector `m ∈ [0,1]^|C|` where `m[c]` is the estimated mastery
of concept `c`. Each component has an associated uncertainty `σ[c]`.

**Accessibility gate:**
```
accessible(c) = ∀p ∈ prereqs(c): m[p] > θ
```
where `θ` is the mastery threshold (default 0.7).

### Adjacency Matrices (per relation type)

For each relation type `r ∈ R`, define adjacency matrix `A_r`:
```
A_r[i,j] = 1 if edge (i,j) has type r, else 0
```

Key matrices:
- `A_prereq`: prerequisite DAG — used for accessibility computation
- `A_cooccur`: co-occurrence (symmetric) — used for related concept suggestions
- `A_assess`: assessment → concept mapping — used for mastery update routing

### Information Gain (DOE)

The DOE engine selects the next concept `c*` to assess:
```
c* = argmax_{c ∈ accessible(C)} H(m[c]) - E[H(m[c] | outcome)]
```
where `H` is entropy of the mastery posterior. This maximizes expected reduction
in uncertainty across the mastery vector.

---

## Node Types

| Node Type | Description | Key Fields |
|-----------|-------------|------------|
| **Concept** | A learnable unit | id, domain, cefr_level, difficulty, prerequisites[], assessable_via[] |
| **LearnerState** | Mastery estimate per concept | concept_id, mastery ∈ [0,1], uncertainty, last_assessed, n_attempts |
| **Lesson** | A teaching unit | id, title, concepts[], modality, content, duration_minutes |
| **Assessment** | A test event | id, concept_id, modality, stimulus, expected, actual, score, timestamp |
| **VoiceEvent** | Audio capture with prosody | id, assessment_id, audio_path, transcription, pitch_contour, tempo, stress_accuracy, vowel_quality |
| **ExperimentTrial** | A DOE trial | id, concept_id, design_point, response_metric, information_gain, timestamp |
| **Session** | A study session | id, start_time, end_time, events[], concepts_practiced[], mastery_delta |

### Concept Domains

| Domain | Description | Examples |
|--------|-------------|---------|
| `vocabulary` | Words and phrases | greetings, numbers, food, travel |
| `grammar` | Morphosyntactic rules | ser/estar, preterite, subjunctive |
| `pronunciation` | Phonetic targets | vowels, rr trill, ñ, stress patterns |
| `listening` | Comprehension | word recognition, sentence parsing |
| `conversation` | Pragmatic competence | ordering food, asking directions |

---

## Edge Types

| Edge | From → To | Semantics |
|------|-----------|-----------|
| `prerequisite_of` | Concept → Concept | Must master source before target |
| `co_occurs_with` | Concept → Concept | Frequently learned together (symmetric) |
| `assesses` | Assessment → Concept | This test measures this concept |
| `covers` | Lesson → Concept | This lesson teaches this concept |
| `produces` | Assessment → VoiceEvent | Voice data captured during this assessment |
| `informs` | ExperimentTrial → LearnerState | Trial updates mastery estimate |
| `contains` | Session → Assessment | Assessment occurred in this session |
| `unlocks` | Concept → Concept | Mastery of source makes target accessible (derived from prerequisite DAG) |

---

## Invariants

1. The prerequisite subgraph `G_p` is a DAG — no cycles permitted
2. Every Concept has exactly one `cefr_level` ∈ {A1, A2, B1, B2, C1, C2}
3. Every Concept has at least one `assessable_via` modality ∈ {text, voice, interactive}
4. Every Assessment produces exactly one score ∈ [0,1]
5. Every VoiceEvent has a non-null `transcription` (Whisper always produces output)
6. LearnerState.mastery is updated only via Bayesian posterior update, never assigned directly
7. ExperimentTrial.information_gain is computed deterministically from pre/post uncertainty
8. All events produce telemetry — no silent state changes
9. Difficulty parameters are estimated from data, not assigned by LLM

---

## Voice Scoring Vector

Each VoiceEvent produces a multidimensional score:

```
voice_score = {
    transcription_accuracy: float,  # 1 - WER against expected text
    pitch_similarity: float,        # 1 - normalized DTW distance from reference F0
    tempo_ratio: float,             # learner_syllable_rate / native_syllable_rate
    stress_accuracy: float,         # fraction of correctly stressed syllables
    vowel_quality: float            # 1 - mean formant distance from Spanish targets
}
```

Composite voice score: weighted sum with domain-specific weights:
```
composite = 0.30 * transcription + 0.20 * pitch + 0.15 * tempo
          + 0.20 * stress + 0.15 * vowel_quality
```

---

## LLM/Deterministic Boundary

| Action | Who | Notes |
|--------|-----|-------|
| Generate curriculum YAML content | LLM | Subject to human review |
| Propose difficulty estimates | LLM | Initial only — overridden by IRT fit |
| Compute mastery update | Deterministic | Bayesian posterior from IRT model |
| Select next assessment | Deterministic | DOE argmax information gain |
| Score voice event | Deterministic | Whisper + Parselmouth pipeline |
| Compute information gain | Deterministic | Entropy reduction formula |
| Log telemetry | Deterministic | Every event, no exceptions |
