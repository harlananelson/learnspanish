box::use(
  shiny[isolate],
  arrow[write_parquet, read_parquet, open_dataset],
  dplyr[tibble, bind_rows],
  jsonlite[toJSON],
  rlang[`%||%`],
)

#' Log a telemetry event to the session's parquet file
#'
#' Events are accumulated in memory and flushed to disk periodically
#' and on session end.
#'
#' @param event_type One of: assessment, lesson_view, voice_attempt, navigation, session_start, session_end
#' @param data Named list of event-specific fields
#' @param session_log Reactive list holding the current session's events
#' @export
log_event <- function(event_type, data, session_log) {
  event <- tibble(
    timestamp = Sys.time(),
    session_id = data$session_id %||% "unknown",
    event_type = event_type,
    concept_id = data$concept_id %||% NA_character_,
    modality = data$modality %||% NA_character_,
    response_time_ms = data$response_time_ms %||% NA_integer_,
    score = data$score %||% NA_real_,
    mastery_before = data$mastery_before %||% NA_real_,
    mastery_after = data$mastery_after %||% NA_real_,
    information_gain = data$information_gain %||% NA_real_,
    voice_transcription_accuracy = data$voice_transcription_accuracy %||% NA_real_,
    voice_pitch_similarity = data$voice_pitch_similarity %||% NA_real_,
    voice_tempo_ratio = data$voice_tempo_ratio %||% NA_real_,
    voice_stress_accuracy = data$voice_stress_accuracy %||% NA_real_,
    voice_vowel_quality = data$voice_vowel_quality %||% NA_real_,
    selection_method = data$selection_method %||% NA_character_,
    details = as.character(toJSON(data$details %||% list(), auto_unbox = TRUE))
  )

  current <- session_log()
  session_log(bind_rows(current, event))
}

#' Flush session events to parquet file
#'
#' @param session_log Either a reactiveVal (read via isolate) or a plain tibble
#' @export
flush_to_disk <- function(session_log, telemetry_dir = "data/telemetry") {
  # Support both reactiveVal and plain tibble — isolate() allows
  # reading reactive values outside a reactive context (e.g. onStop)
  events <- tryCatch(
    isolate(session_log()),
    error = \(e) {
      if (is.data.frame(session_log)) session_log else NULL
    }
  )

  if (is.null(events) || nrow(events) == 0) return(invisible(NULL))

  if (!dir.exists(telemetry_dir)) dir.create(telemetry_dir, recursive = TRUE)

  # File named by date and session
  session_id <- events$session_id[1]
  date_str <- format(Sys.Date(), "%Y-%m-%d")
  filename <- paste0(date_str, "_", session_id, ".parquet")
  filepath <- file.path(telemetry_dir, filename)

  # Append to existing file if present

  if (file.exists(filepath)) {
    existing <- read_parquet(filepath)
    events <- bind_rows(existing, events)
  }

  write_parquet(events, filepath)
  invisible(filepath)
}

#' Read all telemetry data as a single tibble
#' @export
read_all_telemetry <- function(telemetry_dir = "data/telemetry") {
  if (!dir.exists(telemetry_dir)) return(tibble())

  files <- list.files(telemetry_dir, pattern = "\\.parquet$", full.names = TRUE)

  if (length(files) == 0) return(tibble())

  open_dataset(telemetry_dir) |>
    dplyr::collect()
}
