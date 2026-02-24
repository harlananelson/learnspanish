box::use(
  reticulate[py_run_string, py_available],
  jsonlite[fromJSON, toJSON],
  rlang[`%||%`],
)

# Path to the Python voice pipeline script
VOICE_PIPELINE_PATH <- "python/voice_pipeline.py"

#' Analyze a voice recording: transcription + prosody metrics
#'
#' Calls the Python voice pipeline via reticulate.
#' Requires: whisper, parselmouth, librosa, soundfile, numpy
#'
#' @param audio_path Path to the .wav audio file
#' @param expected_text Expected transcription for comparison
#' @param reference_audio_path Optional path to native speaker reference audio
#' @param whisper_model Whisper model size (default "medium")
#' @return Named list with transcription and voice metrics
#' @export
analyze_voice <- function(audio_path,
                          expected_text,
                          reference_audio_path = NULL,
                          whisper_model = "medium") {
  if (!py_available(initialize = TRUE)) {
    cli::cli_abort("Python is not available. Voice analysis requires a Python environment with whisper, parselmouth, and librosa.")
  }

  if (!file.exists(audio_path)) {
    cli::cli_abort("Audio file not found: {.path {audio_path}}")
  }

  # Build Python call with safe JSON escaping
  audio_json <- toJSON(audio_path, auto_unbox = TRUE)
  text_json <- toJSON(expected_text, auto_unbox = TRUE)
  ref_json <- if (is.null(reference_audio_path)) "None" else toJSON(reference_audio_path, auto_unbox = TRUE)
  model_json <- toJSON(whisper_model, auto_unbox = TRUE)

  py_run_string(paste0("
import sys
sys.path.insert(0, '.')
from python.voice_pipeline import analyze_recording
result = analyze_recording(
    audio_path=", audio_json, ",
    expected_text=", text_json, ",
    reference_audio_path=", ref_json, ",
    whisper_model=", model_json, "
)
  "))

  # Get the result from Python
  result <- reticulate::py$result

  # Convert to R list
  list(
    transcription = result$transcription %||% "",
    transcription_accuracy = result$transcription_accuracy %||% 0.0,
    pitch_similarity = result$pitch_similarity %||% 0.0,
    tempo_ratio = result$tempo_ratio %||% 1.0,
    stress_accuracy = result$stress_accuracy %||% 0.0,
    vowel_quality = result$vowel_quality %||% 0.0,
    composite_score = result$composite_score %||% 0.0,
    details = result$details %||% list()
  )
}

#' Compute composite voice score from individual metrics
#' @export
composite_voice_score <- function(transcription_accuracy,
                                  pitch_similarity,
                                  tempo_ratio,
                                  stress_accuracy,
                                  vowel_quality) {
  # Normalize tempo_ratio to [0,1] — 1.0 is perfect, deviation penalized
  tempo_score <- max(0, 1 - abs(1 - tempo_ratio))

  0.30 * transcription_accuracy +
    0.20 * pitch_similarity +
    0.15 * tempo_score +
    0.20 * stress_accuracy +
    0.15 * vowel_quality
}
