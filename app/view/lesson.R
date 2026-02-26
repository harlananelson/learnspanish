box::use(
  shiny[...],
  bslib[layout_sidebar, sidebar, card, card_header, card_body, value_box,
        layout_column_wrap],
  tidygraph[as_tibble],
  dplyr[filter, arrange, mutate],
  glue[glue],
  htmltools[tags, HTML, tagList],
)

box::use(
  ../logic/ontology,
)

#' @export
ui <- function(id) {
  ns <- NS(id)

  layout_sidebar(
    sidebar = sidebar(
      title = "Lesson",
      width = 300,
      selectInput(ns("cefr_filter"), "Level", choices = c("A1")),
      selectInput(ns("domain_filter"), "Domain",
        choices = c("All", "vocabulary", "grammar", "pronunciation", "conversation")
      ),
      actionButton(ns("next_lesson"), "Next Lesson", class = "btn-primary w-100 mt-3")
    ),

    layout_column_wrap(
      width = 1,

      tags$div(
        class = "alert alert-info d-flex align-items-center mb-3",
        role = "alert",
        icon("circle-info", class = "me-2 fs-5"),
        tags$div(
          tags$strong("How it works: "),
          "Read the lesson below, then go to ",
          tags$strong("Practice"), " to test yourself with text prompts, or ",
          tags$strong("Voice"), " to practice pronunciation. ",
          "Use ", tags$strong("Next Lesson"), " in the sidebar to browse concepts."
        )
      ),

      card(
        card_header("Current Concept"),
        card_body(
          h3(textOutput(ns("concept_title"))),
          p(class = "text-muted", textOutput(ns("concept_meta"))),
          hr(),
          div(
            class = "fs-5",
            uiOutput(ns("concept_description"))
          )
        )
      ),

      card(
        card_header("Examples"),
        card_body(
          uiOutput(ns("examples_display"))
        )
      ),

      card(
        card_header("Vocabulary"),
        card_body(
          uiOutput(ns("vocabulary_display"))
        )
      )
    )
  )
}

#' @export
server <- function(id, concept_graph, learner_state) {
  moduleServer(id, function(input, output, session) {

    # Current concept being displayed
    current_concept <- reactiveVal(NULL)

    # Initialize with first accessible concept
    observe({
      state <- learner_state()
      accessible <- ontology$get_accessible_concepts(concept_graph, state)
      message("[lesson] Accessible concepts: ", length(accessible),
              " — ", paste(accessible[seq_len(min(5, length(accessible)))], collapse = ", "))
      if (length(accessible) > 0 && is.null(current_concept())) {
        message("[lesson] Setting initial concept: ", accessible[1])
        current_concept(accessible[1])
      }
    })

    # Track lesson index per filter combo to cycle through candidates
    lesson_index <- reactiveVal(1L)

    # Reset index when filters change
    observeEvent(list(input$cefr_filter, input$domain_filter), {
      lesson_index(1L)
    })

    # Next lesson button
    observeEvent(input$next_lesson, {
      state <- learner_state()
      accessible <- ontology$get_accessible_concepts(concept_graph, state)

      cefr_val <- input$cefr_filter
      domain_val <- input$domain_filter

      nodes <- as_tibble(concept_graph, active = "nodes")
      candidates <- nodes[nodes$id %in% accessible, ]

      if (cefr_val != "All") {
        candidates <- candidates[candidates$cefr == cefr_val, ]
      }
      if (domain_val != "All") {
        candidates <- candidates[candidates$domain == domain_val, ]
      }

      if (nrow(candidates) > 0) {
        idx <- lesson_index()
        # Wrap around to beginning when we reach the end
        if (idx > nrow(candidates)) idx <- 1L
        message("[lesson] Next lesson: ", candidates$id[idx], " (",
                idx, "/", nrow(candidates),
                " filtered: cefr=", cefr_val, " domain=", domain_val, ")")
        current_concept(candidates$id[idx])
        lesson_index(idx + 1L)
      } else {
        message("[lesson] No candidates after filtering: cefr=", cefr_val,
                " domain=", domain_val)
        showNotification(
          paste0("No ", cefr_val, " concepts available yet. ",
                 "Master prerequisites first or select a different level."),
          type = "warning",
          duration = 5
        )
      }
    })

    # Render concept details
    concept_data <- reactive({
      req(current_concept())
      ontology$get_concept(concept_graph, current_concept())
    })

    output$concept_title <- renderText({
      req(concept_data())
      concept_data()$title
    })

    output$concept_meta <- renderText({
      req(concept_data())
      d <- concept_data()
      paste0("Level: ", d$cefr, " | Domain: ", d$domain,
             " | Difficulty: ", round(d$difficulty, 2))
    })

    output$concept_description <- renderUI({
      req(concept_data())
      tags$p(concept_data()$description)
    })

    output$examples_display <- renderUI({
      req(concept_data())
      examples <- concept_data()$examples[[1]]

      if (length(examples) == 0) {
        return(tags$p(class = "text-muted", "No examples available"))
      }

      example_items <- lapply(examples, \(ex) {
        tags$div(
          class = "mb-3 p-3 border rounded",
          tags$div(class = "fw-bold", ex$stimulus),
          tags$div(class = "text-success mt-1", ex$expected)
        )
      })

      tagList(example_items)
    })

    output$vocabulary_display <- renderUI({
      req(concept_data())
      vocab <- concept_data()$vocabulary[[1]]

      if (length(vocab) == 0) {
        return(tags$p(class = "text-muted", "No vocabulary for this concept"))
      }

      vocab_items <- lapply(vocab, \(v) {
        tags$div(
          class = "d-flex justify-content-between p-2 border-bottom",
          tags$span(class = "fw-bold", v$word),
          tags$span(class = "text-muted", v$translation)
        )
      })

      tagList(vocab_items)
    })
  })
}
