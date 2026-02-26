"""
Voice analysis pipeline for LearnSpanish.

Transcription: OpenAI Whisper (local, GPU-accelerated)
Prosody analysis: Parselmouth (Praat) + librosa

Runs on the Linux backend (RTX 2060 GPU).
Called from R via reticulate.
"""

import numpy as np
import subprocess
import tempfile
import os
import warnings

warnings.filterwarnings("ignore", category=FutureWarning)
warnings.filterwarnings("ignore", category=UserWarning)


def ensure_wav(audio_path: str) -> str:
    """Convert audio to WAV (16kHz mono PCM) if not already WAV format.

    Browsers send WebM/Opus via MediaRecorder. Parselmouth and librosa
    require proper WAV files. Uses ffmpeg for conversion.

    Returns path to a WAV file (either original or a temp conversion).
    """
    # Quick check: try reading the RIFF header
    try:
        with open(audio_path, "rb") as f:
            header = f.read(4)
        if header == b"RIFF":
            return audio_path  # already WAV
    except (IOError, OSError):
        pass

    # Convert to WAV using ffmpeg
    wav_path = audio_path.rsplit(".", 1)[0] + "_converted.wav"
    try:
        subprocess.run(
            [
                "ffmpeg", "-y", "-i", audio_path,
                "-ar", "16000", "-ac", "1", "-f", "wav", wav_path,
            ],
            capture_output=True,
            check=True,
            timeout=30,
        )
        return wav_path
    except (subprocess.CalledProcessError, FileNotFoundError) as e:
        raise RuntimeError(
            f"Failed to convert audio to WAV. Is ffmpeg installed? Error: {e}"
        )

# Lazy-load heavy modules to avoid startup penalty
_whisper_model = None


def _get_whisper_model(model_name="medium"):
    """Load Whisper model on first use (cached thereafter)."""
    global _whisper_model
    if _whisper_model is None:
        import whisper

        _whisper_model = whisper.load_model(model_name)
    return _whisper_model


def transcribe(audio_path: str, model_name: str = "medium") -> dict:
    """Transcribe audio using Whisper.

    Returns dict with 'text', 'segments', 'language'.
    """
    model = _get_whisper_model(model_name)
    result = model.transcribe(audio_path, language="es")
    return {
        "text": result["text"].strip(),
        "segments": result.get("segments", []),
        "language": result.get("language", "es"),
    }


def compute_wer(reference: str, hypothesis: str) -> float:
    """Compute Word Error Rate between reference and hypothesis."""
    ref_words = reference.lower().strip().split()
    hyp_words = hypothesis.lower().strip().split()

    if len(ref_words) == 0:
        return 0.0 if len(hyp_words) == 0 else 1.0

    # Levenshtein distance on word level
    d = np.zeros((len(ref_words) + 1, len(hyp_words) + 1), dtype=int)
    for i in range(len(ref_words) + 1):
        d[i][0] = i
    for j in range(len(hyp_words) + 1):
        d[0][j] = j

    for i in range(1, len(ref_words) + 1):
        for j in range(1, len(hyp_words) + 1):
            if ref_words[i - 1] == hyp_words[j - 1]:
                d[i][j] = d[i - 1][j - 1]
            else:
                d[i][j] = min(
                    d[i - 1][j] + 1,  # deletion
                    d[i][j - 1] + 1,  # insertion
                    d[i - 1][j - 1] + 1,  # substitution
                )

    return d[len(ref_words)][len(hyp_words)] / len(ref_words)


def extract_pitch(audio_path: str) -> np.ndarray:
    """Extract F0 (pitch) contour using Parselmouth (Praat)."""
    import parselmouth

    snd = parselmouth.Sound(audio_path)
    pitch = snd.to_pitch(time_step=0.01)
    pitch_values = pitch.selected_array["frequency"]
    # Replace unvoiced frames (0) with NaN
    pitch_values[pitch_values == 0] = np.nan
    return pitch_values


def compute_pitch_similarity(learner_pitch: np.ndarray,
                             reference_pitch: np.ndarray) -> float:
    """Compute pitch contour similarity using DTW on F0 values.

    Returns similarity score in [0, 1] (1 = identical contours).
    """
    # Remove NaN values
    lp = learner_pitch[~np.isnan(learner_pitch)]
    rp = reference_pitch[~np.isnan(reference_pitch)]

    if len(lp) < 3 or len(rp) < 3:
        return 0.5  # insufficient data

    # Normalize pitch contours to zero mean, unit variance
    lp = (lp - np.mean(lp)) / (np.std(lp) + 1e-8)
    rp = (rp - np.mean(rp)) / (np.std(rp) + 1e-8)

    # Simple DTW
    n, m = len(lp), len(rp)
    dtw_matrix = np.full((n + 1, m + 1), np.inf)
    dtw_matrix[0, 0] = 0

    for i in range(1, n + 1):
        for j in range(1, m + 1):
            cost = abs(lp[i - 1] - rp[j - 1])
            dtw_matrix[i, j] = cost + min(
                dtw_matrix[i - 1, j],
                dtw_matrix[i, j - 1],
                dtw_matrix[i - 1, j - 1],
            )

    dtw_distance = dtw_matrix[n, m] / max(n, m)

    # Convert distance to similarity (0 to 1)
    similarity = max(0, 1 - dtw_distance / 3.0)
    return float(similarity)


def compute_tempo(audio_path: str) -> float:
    """Estimate speaking tempo as syllables per second.

    Uses librosa onset detection as a proxy for syllable boundaries.
    """
    import librosa

    y, sr = librosa.load(audio_path, sr=16000)
    duration = len(y) / sr

    if duration < 0.5:
        return 0.0

    # Onset detection as syllable proxy
    onset_frames = librosa.onset.onset_detect(y=y, sr=sr, units="frames")
    n_syllables = max(1, len(onset_frames))

    return n_syllables / duration


def analyze_stress(audio_path: str, expected_text: str) -> float:
    """Analyze stress placement accuracy.

    Compares amplitude envelope peaks against expected stress positions.
    This is a simplified version — full implementation would use
    forced alignment.

    Returns stress accuracy in [0, 1].
    """
    import librosa

    y, sr = librosa.load(audio_path, sr=16000)

    # Compute RMS energy envelope
    rms = librosa.feature.rms(y=y, frame_length=512, hop_length=256)[0]

    if len(rms) < 5:
        return 0.5

    # Find energy peaks (potential stressed syllables)
    from scipy.signal import find_peaks

    peaks, properties = find_peaks(rms, distance=10, prominence=0.01)

    # Count expected stressed syllables from text (words with accent marks
    # or default stress rules)
    import re

    words = expected_text.strip().split()
    expected_stresses = sum(
        1 for w in words if re.search(r"[áéíóú]", w) or len(w) > 2
    )

    if expected_stresses == 0:
        return 0.5

    # Score based on how close the number of detected peaks matches expected
    ratio = min(len(peaks), expected_stresses) / max(len(peaks), expected_stresses)
    return float(ratio)


def analyze_vowels(audio_path: str) -> float:
    """Analyze vowel quality by checking formant values against Spanish targets.

    Spanish vowel targets (approximate, in Hz):
      /a/: F1=750, F2=1250
      /e/: F1=450, F2=1900
      /i/: F1=300, F2=2300
      /o/: F1=450, F2=900
      /u/: F1=300, F2=700

    Returns vowel quality score in [0, 1].
    """
    import parselmouth

    snd = parselmouth.Sound(audio_path)
    formants = snd.to_formant_burg(time_step=0.025)

    n_frames = formants.get_number_of_frames()
    if n_frames < 3:
        return 0.5

    # Extract F1 and F2 across frames
    f1_values = []
    f2_values = []
    for i in range(1, n_frames + 1):
        t = formants.get_time_from_frame_number(i)
        f1 = formants.get_value_at_time(1, t)
        f2 = formants.get_value_at_time(2, t)
        if not np.isnan(f1) and not np.isnan(f2) and f1 > 0 and f2 > 0:
            f1_values.append(f1)
            f2_values.append(f2)

    if len(f1_values) < 3:
        return 0.5

    f1_arr = np.array(f1_values)
    f2_arr = np.array(f2_values)

    # Spanish vowel targets
    targets = {
        "a": (750, 1250),
        "e": (450, 1900),
        "i": (300, 2300),
        "o": (450, 900),
        "u": (300, 700),
    }

    # For each frame, find the closest vowel target
    distances = []
    for f1, f2 in zip(f1_arr, f2_arr):
        min_dist = float("inf")
        for _, (t_f1, t_f2) in targets.items():
            dist = np.sqrt((f1 - t_f1) ** 2 + (f2 - t_f2) ** 2)
            min_dist = min(min_dist, dist)
        distances.append(min_dist)

    # Average distance — normalize to [0, 1]
    avg_dist = np.mean(distances)
    quality = max(0, 1 - avg_dist / 1000)
    return float(quality)


def analyze_recording(
    audio_path: str,
    expected_text: str,
    reference_audio_path: str = None,
    whisper_model: str = "medium",
) -> dict:
    """Full voice analysis pipeline.

    Returns dict with all metrics and composite score.
    """
    # Check file isn't empty
    file_size = os.path.getsize(audio_path)
    if file_size < 100:
        raise RuntimeError(
            f"Audio file too small ({file_size} bytes) — recording may have failed"
        )

    # Convert browser audio (WebM/Opus) to WAV if needed
    wav_path = ensure_wav(audio_path)

    # 1. Transcription (Whisper handles many formats, but use wav for consistency)
    transcription_result = transcribe(wav_path, whisper_model)
    transcription = transcription_result["text"]
    wer = compute_wer(expected_text, transcription)
    transcription_accuracy = max(0, 1 - wer)

    # 2. Pitch analysis
    learner_pitch = extract_pitch(wav_path)
    if reference_audio_path is not None:
        ref_wav = ensure_wav(reference_audio_path)
        reference_pitch = extract_pitch(ref_wav)
        pitch_similarity = compute_pitch_similarity(learner_pitch, reference_pitch)
    else:
        # Without reference, use pitch range and stability as proxy
        valid_pitch = learner_pitch[~np.isnan(learner_pitch)]
        if len(valid_pitch) > 3:
            cv = np.std(valid_pitch) / (np.mean(valid_pitch) + 1e-8)
            # Spanish has moderate pitch variation; penalize extremes
            pitch_similarity = max(0, 1 - abs(cv - 0.15) / 0.3)
        else:
            pitch_similarity = 0.5

    # 3. Tempo
    NATIVE_SPANISH_TEMPO = 6.5  # syllables/second (average)
    learner_tempo = compute_tempo(wav_path)
    tempo_ratio = learner_tempo / NATIVE_SPANISH_TEMPO if NATIVE_SPANISH_TEMPO > 0 else 1.0

    # 4. Stress
    stress_accuracy = analyze_stress(wav_path, expected_text)

    # 5. Vowel quality
    vowel_quality = analyze_vowels(wav_path)

    # Composite score
    tempo_score = max(0, 1 - abs(1 - tempo_ratio))
    composite = (
        0.30 * transcription_accuracy
        + 0.20 * pitch_similarity
        + 0.15 * tempo_score
        + 0.20 * stress_accuracy
        + 0.15 * vowel_quality
    )

    # Clean up converted file if we created one
    if wav_path != audio_path and os.path.exists(wav_path):
        os.unlink(wav_path)

    return {
        "transcription": transcription,
        "transcription_accuracy": float(transcription_accuracy),
        "pitch_similarity": float(pitch_similarity),
        "tempo_ratio": float(tempo_ratio),
        "stress_accuracy": float(stress_accuracy),
        "vowel_quality": float(vowel_quality),
        "composite_score": float(composite),
        "details": {
            "wer": float(wer),
            "learner_tempo_sps": float(learner_tempo),
            "native_tempo_sps": float(NATIVE_SPANISH_TEMPO),
            "whisper_language": transcription_result.get("language", "es"),
        },
    }
