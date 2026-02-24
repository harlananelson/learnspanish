box::use(
  shiny[...],
  bslib[layout_sidebar, sidebar, card, card_header, card_body, value_box,
        layout_column_wrap],
  dplyr[filter, arrange, mutate],
  glue[glue],
  htmltools[tags, HTML, tagList],
)

box::use(
  app/logic/ontology,
)

#' @export
ui <- function(id) {
  ns <- NS(id)

  layout_sidebar(
    sidebar = sidebar(
      title = "Lesson",
      width = 300,
      selectInput(ns("cefr_filter"), "Level", choices = c("A1", "A2", "B1")),
      selectInput(ns("domain_filter"), "Domain",
        choices = c("All", "vocabulary", "grammar", "pronunciation", "conversation")
      ),
      actionButton(ns("next_lesson"), "Next Lesson", class = "btn-primary w-100 mt-3")
    ),

    layout_column_wrap(
      width = 1,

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
      if (length(accessible) > 0 && is.null(current_concept())) {
        current_concept(accessible[1])
      }
    })

    # Next lesson button
    observeEvent(input$next_lesson, {
      state <- learner_state()
      accessible <- ontology$get_accessible_concepts(concept_graph, state)

      cefr_val <- input$cefr_filter
      domain_val <- input$domain_filter

      nodes <- tidygraph::as_tibble(concept_graph, active = "nodes")
      candidates <- nodes[nodes$id %in% accessible, ]

      if (cefr_val != "All") {
        candidates <- candidates[candidates$cefr == cefr_val, ]
      }
      if (domain_val != "All") {
        candidates <- candidates[candidates$domain == domain_val, ]
      }

      if (nrow(candidates) > 0) {
        current_concept(candidates$id[1])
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
