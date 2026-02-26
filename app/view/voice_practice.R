box::use(
  shiny[...],
  bslib[layout_sidebar, sidebar, card, card_header, card_body, value_box,
        layout_column_wrap],
  tidygraph[as_tibble],
  dplyr[tibble],
  jsonlite[base64_dec],
  htmltools[tags, HTML, tagList],
)

box::use(
  ../logic/ontology,
  ../logic/doe_engine,
  ../logic/irt_engine,
  ../logic/spaced_rep,
  ../logic/telemetry,
  ../logic/data_loader,
  ../logic/voice_analyzer,
)

#' @export
ui <- function(id) {
  ns <- NS(id)

  layout_sidebar(
    sidebar = sidebar(
      title = "Voice Practice",
      width = 300,
      value_box(
        title = "Pronunciation",
        value = textOutput(ns("pronunciation_score")),
        showcase = icon("microphone"),
        theme = "danger"
      ),
      hr(),
      p(class = "text-muted", "Speak the phrase shown. Your pronunciation will be
        analyzed for accuracy, pitch, tempo, and stress patterns.")
    ),

    layout_column_wrap(
      width = 1,

      card(
        card_header("Say This Phrase"),
        card_body(
          div(
            class = "text-center py-4",
            h2(textOutput(ns("prompt_text"))),
            p(class = "text-muted", textOutput(ns("prompt_translation")))
          ),
          hr(),

          # Recording controls (JavaScript-driven)
          div(
            class = "text-center",
            actionButton(ns("record_btn"), "Record",
                        class = "btn-danger btn-lg mx-2",
                        icon = icon("microphone")),
            actionButton(ns("stop_btn"), "Stop",
                        class = "btn-secondary btn-lg mx-2",
                        icon = icon("stop")),
            actionButton(ns("next_btn"), "Next Phrase",
                        class = "btn-primary btn-lg mx-2",
                        icon = icon("forward"))
          ),

          # Hidden input for receiving audio data from JavaScript
          tags$input(type = "hidden", id = ns("audio_data"), value = ""),

          # Recording status
          div(
            class = "text-center mt-3",
            textOutput(ns("recording_status"))
          )
        )
      ),

      card(
        card_header("Pronunciation Feedback"),
        card_body(
          uiOutput(ns("voice_feedback"))
        )
      )
    )
  )
}

#' @export
server <- function(id, concept_graph, learner_state) {
  moduleServer(id, function(input, output, session) {

    session_id <- paste0("v_", format(Sys.time(), "%Y%m%d_%H%M%S"))
    session_log <- reactiveVal(tibble())
    current_prompt <- reactiveVal(NULL)
    voice_result <- reactiveVal(NULL)
    is_recording <- reactiveVal(FALSE)

    # Select a voice-assessable concept
    select_voice_concept <- function() {
      state <- learner_state()
      accessible <- ontology$get_accessible_concepts(concept_graph, state)

      nodes <- as_tibble(concept_graph, active = "nodes")
      voice_concepts <- nodes[
        nodes$id %in% accessible &
        vapply(nodes$assessable_via, \(x) "voice" %in% x, logical(1)),
      ]

      if (nrow(voice_concepts) == 0) return(NULL)

      # Pick one with moderate mastery (zone of proximal development)
      concept_states <- state[state$concept_id %in% voice_concepts$id, ]
      zpd <- concept_states[
        concept_states$mastery >= 0.3 & concept_states$mastery <= 0.8,
      ]

      if (nrow(zpd) > 0) {
        chosen_id <- zpd$concept_id[sample.int(nrow(zpd), 1)]
      } else {
        chosen_id <- voice_concepts$id[sample.int(nrow(voice_concepts), 1)]
      }

      concept <- ontology$get_concept(concept_graph, chosen_id)
      examples <- concept$examples[[1]]
      vocab <- concept$vocabulary[[1]]

      # Pool all prompts: examples (say the Spanish) + vocabulary (say the word)
      prompts <- list()
      for (ex in examples) {
        prompts <- c(prompts, list(list(text = ex$expected, translation = ex$stimulus)))
      }
      for (v in vocab) {
        prompts <- c(prompts, list(list(text = v$word, translation = v$translation)))
      }

      if (length(prompts) > 0) {
        chosen <- prompts[[sample.int(length(prompts), 1)]]
        prompt_text <- chosen$text
        prompt_translation <- chosen$translation
      } else {
        prompt_text <- concept$title
        prompt_translation <- concept$description
      }

      list(
        concept_id = chosen_id,
        prompt_text = prompt_text,
        prompt_translation = prompt_translation,
        concept = concept
      )
    }

    # Initialize with first prompt
    observe({
      if (is.null(current_prompt())) {
        prompt <- select_voice_concept()
        if (!is.null(prompt)) {
          message("[voice] Initial prompt: '", prompt$prompt_text,
                  "' (concept: ", prompt$concept_id, ")")
          current_prompt(prompt)
        } else {
          message("[voice] No voice-assessable concepts accessible")
        }
      }
    })

    # Next phrase
    observeEvent(input$next_btn, {
      prompt <- select_voice_concept()
      if (!is.null(prompt)) {
        current_prompt(prompt)
        voice_result(NULL)
      }
    })

    # Record button — sends JS message to start recording
    observeEvent(input$record_btn, {
      message("[voice] Recording started")
      is_recording(TRUE)
      session$sendCustomMessage("startRecording", list(inputId = session$ns("audio_data")))
    })

    # Stop button — sends JS message to stop recording
    observeEvent(input$stop_btn, {
      is_recording(FALSE)
      session$sendCustomMessage("stopRecording", list())
    })

    # When audio data arrives from JavaScript
    observeEvent(input$audio_data, {
      req(nchar(input$audio_data) > 0)
      req(current_prompt())

      prompt <- current_prompt()

      # Decode base64 audio and save to temp file
      audio_bytes <- base64_dec(input$audio_data)
      # Browser MediaRecorder sends WebM/Opus — save with correct extension.
      # Python ensure_wav() converts to PCM WAV via ffmpeg before analysis.
      temp_audio <- tempfile(fileext = ".webm")
      writeBin(audio_bytes, temp_audio)

      # Analyze voice (calls Python pipeline)
      message("[voice] Analyzing audio: ", temp_audio,
              " (", file.size(temp_audio), " bytes)",
              " expected: '", prompt$prompt_text, "'")
      tryCatch({
        result <- voice_analyzer$analyze_voice(
          audio_path = temp_audio,
          expected_text = prompt$prompt_text
        )
        message("[voice] Analysis complete — composite: ", round(result$composite_score, 3))
        voice_result(result)

        # Update mastery with composite score
        state <- learner_state()
        state <- irt_engine$update_mastery(state, prompt$concept_id, result$composite_score)
        state <- spaced_rep$update_schedule(state, prompt$concept_id, result$composite_score)
        learner_state(state)
        data_loader$save_learner_state(state)

        # Log telemetry
        telemetry$log_event("voice_attempt", list(
          session_id = session_id,
          concept_id = prompt$concept_id,
          modality = "voice",
          score = result$composite_score,
          voice_transcription_accuracy = result$transcription_accuracy,
          voice_pitch_similarity = result$pitch_similarity,
          voice_tempo_ratio = result$tempo_ratio,
          voice_stress_accuracy = result$stress_accuracy,
          voice_vowel_quality = result$vowel_quality
        ), session_log)

      }, error = \(e) {
        message("[voice] ERROR in analysis: ", conditionMessage(e))
        voice_result(list(
          error = TRUE,
          message = conditionMessage(e)
        ))
      })

      # Clean up temp file
      unlink(temp_audio)
    })

    # Flush telemetry on session end
    onStop(\() {
      telemetry$flush_to_disk(session_log)
    })

    # Outputs
    output$prompt_text <- renderText({
      prompt <- current_prompt()
      if (is.null(prompt)) return("Loading...")
      prompt$prompt_text
    })

    output$prompt_translation <- renderText({
      prompt <- current_prompt()
      if (is.null(prompt)) return("")
      paste0("(", prompt$prompt_translation, ")")
    })

    output$recording_status <- renderText({
      if (is_recording()) "Recording..." else "Ready"
    })

    output$pronunciation_score <- renderText({
      result <- voice_result()
      if (is.null(result) || isTRUE(result$error)) return("--")
      paste0(round(result$composite_score * 100), "%")
    })

    output$voice_feedback <- renderUI({
      result <- voice_result()

      if (is.null(result)) {
        return(tags$p(class = "text-muted", "Record a phrase to see feedback"))
      }

      if (isTRUE(result$error)) {
        return(tags$div(class = "alert alert-danger", result$message))
      }

      score_bar <- function(label, value) {
        pct <- round(value * 100)
        color <- if (pct >= 80) "bg-success" else if (pct >= 50) "bg-warning" else "bg-danger"
        tags$div(
          class = "mb-2",
          tags$label(paste0(label, ": ", pct, "%")),
          tags$div(
            class = "progress",
            tags$div(
              class = paste("progress-bar", color),
              style = paste0("width: ", pct, "%"),
              role = "progressbar"
            )
          )
        )
      }

      tagList(
        tags$div(class = "mb-3",
          tags$strong("You said: "),
          tags$span(result$transcription)
        ),
        score_bar("Transcription Accuracy", result$transcription_accuracy),
        score_bar("Pitch Similarity", result$pitch_similarity),
        score_bar("Tempo", max(0, 1 - abs(1 - result$tempo_ratio))),
        score_bar("Stress Accuracy", result$stress_accuracy),
        score_bar("Vowel Quality", result$vowel_quality),
        tags$hr(),
        tags$div(
          class = "text-center",
          tags$h4(paste0("Overall: ", round(result$composite_score * 100), "%"))
        )
      )
    })
  })
}
