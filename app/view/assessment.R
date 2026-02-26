box::use(
  shiny[...],
  bslib[layout_sidebar, sidebar, card, card_header, card_body, value_box,
        layout_column_wrap],
  dplyr[tibble],
  htmltools[tags, HTML, tagList],
)

box::use(
  ../logic/ontology,
  ../logic/doe_engine,
  ../logic/irt_engine,
  ../logic/spaced_rep,
  ../logic/telemetry,
  ../logic/data_loader,
)

#' @export
ui <- function(id) {
  ns <- NS(id)

  layout_sidebar(
    sidebar = sidebar(
      title = "Practice",
      width = 300,
      value_box(
        title = "Current Mastery",
        value = textOutput(ns("current_mastery")),
        showcase = icon("brain"),
        theme = "primary"
      ),
      value_box(
        title = "Streak",
        value = textOutput(ns("streak_count")),
        showcase = icon("fire"),
        theme = "warning"
      ),
      hr(),
      actionButton(ns("skip_concept"), "Skip", class = "btn-outline-secondary w-100")
    ),

    layout_column_wrap(
      width = 1,

      card(
        card_header(textOutput(ns("assessment_header"))),
        card_body(
          # Stimulus display
          div(
            class = "text-center py-4",
            h2(textOutput(ns("stimulus_text")))
          ),

          # Response input and buttons
          div(
            class = "py-3",
            textInput(ns("response"), "Your answer:", width = "100%",
                      placeholder = "Type your answer in Spanish..."),
            div(
              class = "d-flex gap-2 mt-2",
              actionButton(ns("submit_answer"), "Submit",
                          class = "btn-success flex-grow-1"),
              actionButton(ns("next_question"), "Next Question",
                          class = "btn-primary flex-grow-1",
                          icon = icon("arrow-right"))
            )
          ),

          # Feedback
          uiOutput(ns("feedback_display"))
        )
      ),

      card(
        card_header("Session Progress"),
        card_body(
          uiOutput(ns("session_stats"))
        )
      )
    )
  )
}

#' @export
server <- function(id, concept_graph, learner_state) {
  moduleServer(id, function(input, output, session) {

    # Session state
    session_id <- paste0("s_", format(Sys.time(), "%Y%m%d_%H%M%S"))
    session_log <- reactiveVal(tibble())
    recent_concepts <- reactiveVal(character(0))
    current_assessment <- reactiveVal(NULL)
    scored <- reactiveVal(FALSE)
    streak <- reactiveVal(0L)
    session_correct <- reactiveVal(0L)
    session_total <- reactiveVal(0L)
    # Drives auto-advance: increment to trigger next question
    advance_trigger <- reactiveVal(0L)

    # Auto-start first question when module loads
    observe({
      if (is.null(current_assessment())) {
        message("[assessment] Auto-presenting first question")
        present_next_assessment()
      }
    }) |> bindEvent(learner_state(), once = TRUE)

    # Skip
    observeEvent(input$skip_concept, {
      present_next_assessment()
    })

    # Next Question button
    observeEvent(input$next_question, {
      present_next_assessment()
    })

    # Auto-advance observer — fires when advance_trigger changes
    observeEvent(advance_trigger(), {
      req(advance_trigger() > 0L)
      present_next_assessment()
    })

    present_next_assessment <- function() {
      state <- isolate(learner_state())

      message("[assessment] DOE selecting next concept (n_attempts total: ",
              sum(state$n_attempts), ")")
      concept_id <- doe_engine$select_next_concept(
        concept_graph, state,
        recent_concepts = isolate(recent_concepts())
      )
      message("[assessment] DOE selected: ", concept_id)

      concept <- ontology$get_concept(concept_graph, concept_id)
      examples <- concept$examples[[1]]
      vocab <- concept$vocabulary[[1]]

      # Pool all prompts: examples + vocabulary translations
      prompts <- list()
      for (ex in examples) {
        prompts <- c(prompts, list(list(stimulus = ex$stimulus, expected = ex$expected)))
      }
      for (v in vocab) {
        prompts <- c(prompts, list(list(stimulus = v$translation, expected = v$word)))
      }

      if (length(prompts) > 0) {
        example <- prompts[[sample.int(length(prompts), 1)]]
      } else {
        example <- list(
          stimulus = paste("Translate:", concept$title),
          expected = ""
        )
      }

      current_assessment(list(
        concept_id = concept_id,
        concept = concept,
        stimulus = example$stimulus,
        expected = example$expected,
        start_time = Sys.time()
      ))

      scored(FALSE)
      updateTextInput(session, "response", value = "")
    }

    # Submit answer
    observeEvent(input$submit_answer, {
      req(current_assessment())
      req(nchar(input$response) > 0)

      assessment <- current_assessment()
      response <- tolower(trimws(input$response))
      expected <- tolower(trimws(assessment$expected))
      already_scored <- scored()

      # If already scored, let user practice-correct without re-scoring
      if (already_scored) {
        is_correct_now <- (response == expected)
        if (is_correct_now) {
          current_assessment(utils::modifyList(assessment, list(
            response = input$response,
            score = assessment$score,
            corrected = TRUE,
            expected_answer = assessment$expected_answer
          )))
          showNotification("Got it! Click Next Question to continue.",
                          type = "message", duration = 2)
        } else {
          showNotification(
            paste0("Not quite. Expected: ", assessment$expected_answer),
            type = "warning", duration = 3)
        }
        return()
      }

      message("[assessment] Answer submitted: '", response, "' expected: '", expected, "'")
      # Simple scoring: exact match = 1.0, partial = 0.5, wrong = 0.0
      score <- if (response == expected) {
        1.0
      } else if (grepl(expected, response, fixed = TRUE) ||
                 grepl(response, expected, fixed = TRUE)) {
        0.5
      } else {
        0.0
      }

      # Update mastery
      state <- learner_state()
      mastery_before <- state$mastery[state$concept_id == assessment$concept_id]

      state <- irt_engine$update_mastery(state, assessment$concept_id, score)
      state <- spaced_rep$update_schedule(state, assessment$concept_id, score)

      mastery_after <- state$mastery[state$concept_id == assessment$concept_id]

      learner_state(state)
      message("[assessment] Score: ", score, " | mastery: ",
              round(mastery_before, 3), " -> ", round(mastery_after, 3))

      # Save state to disk
      data_loader$save_learner_state(state)

      # Update session tracking
      recent <- c(recent_concepts(), assessment$concept_id)
      recent_concepts(recent)

      session_total(session_total() + 1L)
      if (score >= 0.7) {
        streak(streak() + 1L)
        session_correct(session_correct() + 1L)
      } else {
        streak(0L)
      }

      # Log telemetry
      response_time <- as.numeric(difftime(Sys.time(), assessment$start_time, units = "secs")) * 1000
      telemetry$log_event("assessment", list(
        session_id = session_id,
        concept_id = assessment$concept_id,
        modality = "text",
        response_time_ms = as.integer(response_time),
        score = score,
        mastery_before = mastery_before,
        mastery_after = mastery_after,
        selection_method = if (sum(state$n_attempts) < 10) "curriculum" else
                          if (sum(state$n_attempts) < 50) "uncertainty" else "bayesian_doe"
      ), session_log)

      # Mark as scored
      scored(TRUE)

      # Store result for feedback display
      current_assessment(utils::modifyList(assessment, list(
        response = input$response,
        score = score,
        expected_answer = assessment$expected
      )))

      # Correct: auto-advance after brief feedback via reactive trigger
      if (score >= 0.9) {
        later::later(\() {
          advance_trigger(isolate(advance_trigger()) + 1L)
        }, delay = 1.5)
      }
    })

    # Flush telemetry on session end
    onStop(\() {
      telemetry$flush_to_disk(session_log)
    })

    # Outputs
    output$assessment_header <- renderText({
      assessment <- current_assessment()
      if (is.null(assessment)) return("Loading...")
      concept <- assessment$concept
      paste0(concept$title, " (", concept$cefr, ")")
    })

    output$stimulus_text <- renderText({
      assessment <- current_assessment()
      if (is.null(assessment)) return("")
      assessment$stimulus
    })

    output$current_mastery <- renderText({
      assessment <- current_assessment()
      if (is.null(assessment)) return("--")
      state <- learner_state()
      m <- state$mastery[state$concept_id == assessment$concept_id]
      paste0(round(m * 100), "%")
    })

    output$streak_count <- renderText({
      paste0(streak())
    })

    output$feedback_display <- renderUI({
      assessment <- current_assessment()
      req(!is.null(assessment$score))

      if (isTRUE(assessment$corrected)) {
        tags$div(class = "alert alert-success mt-3",
                 icon("check-circle"),
                 " Correct! Click ", tags$strong("Next Question"), " to continue.")
      } else if (assessment$score >= 0.9) {
        tags$div(class = "alert alert-success mt-3",
                 icon("check-circle"), " Correct!")
      } else if (assessment$score >= 0.5) {
        tags$div(class = "alert alert-warning mt-3",
                 icon("exclamation-triangle"),
                 " Close! Expected: ", tags$strong(assessment$expected_answer),
                 tags$br(),
                 tags$small(class = "text-muted",
                   "Try typing the correct answer, or click Next Question."))
      } else {
        tags$div(class = "alert alert-danger mt-3",
                 icon("times-circle"),
                 " Expected: ", tags$strong(assessment$expected_answer),
                 tags$br(),
                 tags$small(class = "text-muted",
                   "Try typing the correct answer, or click Next Question."))
      }
    })

    output$session_stats <- renderUI({
      total <- session_total()
      correct <- session_correct()
      accuracy <- if (total > 0) round(correct / total * 100) else 0

      tags$div(
        tags$p(paste0("Questions: ", total)),
        tags$p(paste0("Correct: ", correct)),
        tags$p(paste0("Accuracy: ", accuracy, "%")),
        tags$p(paste0("Best streak: ", streak()))
      )
    })
  })
}
