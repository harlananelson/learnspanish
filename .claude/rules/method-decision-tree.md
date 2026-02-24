# Method Decision Tree — Adaptive Learning Engine

## Level 0: What Is the System Doing?

```
System Action
├── Selecting next concept to assess → Section 1 (DOE Engine)
├── Updating learner mastery → Section 2 (IRT Engine)
├── Scheduling review → Section 3 (Spaced Repetition)
├── Scoring voice input → Section 4 (Voice Pipeline)
└── Presenting a lesson → Section 5 (Lesson Selection)
```

---

## Section 1: DOE Engine — Concept Selection

### Decision: Enough Data for Bayesian Selection?

```
Learner History
├── < 10 total assessments → Curriculum-ordered presentation (A1 → A2 → ...)
│                            Start with highest-priority accessible concept
├── 10-50 assessments → Simple uncertainty-based selection
│                        Pick accessible concept with highest uncertainty σ[c]
└── > 50 assessments → Full Bayesian DOE
                        Maximize expected information gain across mastery vector
```

### Full Bayesian DOE Algorithm

```
For each accessible concept c:
  1. Compute current posterior P(m[c] | data)
  2. For each possible outcome o ∈ {correct, partially_correct, incorrect}:
     a. Compute P(o | m[c], difficulty[c]) via IRT model
     b. Compute updated posterior P(m[c] | data, o)
     c. Compute entropy H(P(m[c] | data, o))
  3. Expected information gain = H(current) - E_o[H(updated)]
  4. Select c* = argmax(information_gain)
```

### Interleaving Rules (AC-004)

- After 3 consecutive assessments on concept `c`, force switch to a different concept
- Interleave vocabulary and grammar concepts within a session
- Mix text and voice modalities (AC-005)

---

## Section 2: IRT Engine — Mastery Update

### Model: 2-Parameter Logistic IRT

```
P(correct | θ, a, b) = 1 / (1 + exp(-a * (θ - b)))
```

Where:
- `θ` = learner ability (on this concept)
- `a` = discrimination parameter (how well this item distinguishes ability levels)
- `b` = difficulty parameter (item difficulty)

### Bayesian Update

Prior: `θ ~ Beta(α, β)` initialized from CEFR-based prior
Likelihood: Bernoulli(P(correct | θ, a, b))
Posterior: conjugate Beta update for binary outcomes

```
α_new = α + score
β_new = β + (1 - score)
mastery = α_new / (α_new + β_new)
uncertainty = sqrt(α_new * β_new / ((α_new + β_new)^2 * (α_new + β_new + 1)))
```

### Voice Assessment Scoring

Voice assessments produce a composite score ∈ [0,1] that feeds into the same
IRT update. The composite weights:
- 0.30 transcription accuracy
- 0.20 pitch similarity
- 0.15 tempo ratio
- 0.20 stress accuracy
- 0.15 vowel quality

---

## Section 3: Spaced Repetition — SM-2 Variant

### When to Schedule Review

After a concept reaches mastery > θ (default 0.7), schedule spaced reviews:

```
interval[0] = 1 day
interval[n] = interval[n-1] * ease_factor

ease_factor updated per review:
  ease = max(1.3, ease + 0.1 - (3 - quality) * (0.08 + (3 - quality) * 0.02))

where quality ∈ {0, 1, 2, 3} maps from score:
  score >= 0.9 → 3 (perfect)
  score >= 0.7 → 2 (good)
  score >= 0.5 → 1 (hard)
  score < 0.5  → 0 (fail) → reset interval to 1 day
```

### Integration with DOE

The DOE engine prioritizes concepts that are:
1. Due for spaced review AND uncertainty is high
2. Newly accessible (prerequisites just met)
3. High information gain (regardless of review schedule)

---

## Section 4: Voice Pipeline — Method Selection

### Transcription

| Audio Duration | Method | Notes |
|---------------|--------|-------|
| < 30 seconds | Whisper medium (GPU) | Best quality/speed tradeoff on RTX 2060 |
| 30-120 seconds | Whisper medium (GPU) | Still fast enough |
| > 120 seconds | Whisper small (GPU) | Trade quality for speed on longer audio |

### Prosody Analysis

```
Audio Input
├── Pitch extraction → Parselmouth (Praat) F0 contour
├── Syllable segmentation → librosa onset detection
├── Tempo calculation → syllable count / duration
├── Stress detection → amplitude envelope peaks
└── Formant analysis → Parselmouth formant tracking (F1, F2)
```

### Reference Comparison

Each assessable concept with `voice` modality has a reference audio.
Prosody comparison uses Dynamic Time Warping (DTW) on pitch contours
to handle timing differences between learner and reference.

---

## Section 5: Lesson Selection

```
Lesson Need
├── New concept introduction → Find lesson covering concept with lowest mastery
├── Review session → Spaced repetition queue (sorted by overdue + uncertainty)
├── Mixed session → Alternate: 2 new concepts, 1 review, 1 voice practice
└── Short session (< 10 min) → Review-only (spaced repetition queue)
```

### Session Structure (default ~20 minutes)

1. Warm-up: 2-3 review assessments from spaced repetition queue
2. New material: 1-2 concept introductions (lesson presentation)
3. Practice: 3-5 assessments on new + recent concepts (DOE-selected)
4. Voice: 2-3 voice assessments (pronunciation practice)
5. Cool-down: 1-2 easy review items (end on success)

---

## R Package Selection

| Component | Package | Justification |
|-----------|---------|---------------|
| Graph operations | tidygraph + igraph | Tidy API over igraph engine |
| Graph visualization | ggraph | ggplot2-compatible graph plots |
| Bayesian updates | Base R (conjugate Beta) | No heavy dependency for simple updates |
| Full IRT model fit | mirt (when N > 100) | Gold standard R IRT package |
| Telemetry storage | arrow | Parquet read/write |
| Voice bridge | reticulate | Call Python from R |
| Spaced repetition | Custom R | SM-2 is simple enough to implement directly |
| YAML curriculum | yaml | Parse curriculum files |
