box::use(
  shiny[...],
  bslib[page_navbar, nav_panel, nav_spacer, nav_item, bs_theme],
)

box::use(
  ./logic/data_loader,
  ./view/lesson,
  ./view/assessment,
  ./view/voice_practice,
  ./view/progress,
  ./view/observatory,
)

#' @export
ui <- function(id) {
  ns <- NS(id)

  page_navbar(
    id = ns("navbar"),
    title = "LearnSpanish",
    theme = bs_theme(
      version = 5,
      bootswatch = "flatly",
      primary = "#c0392b",
      secondary = "#f39c12",
      "navbar-bg" = "#c0392b"
    ),
    header = tags$head(
      tags$style(HTML("
        .value-box .value-box-value { font-size: 1.8rem; }
        .card { margin-bottom: 1rem; }
        .sidebar { background-color: #fdf2e9; }
      ")),
      # JavaScript for MediaRecorder (voice capture)
      tags$script(src = "static/voice_recorder.js")
    ),

    nav_panel(
      title = "Lesson",
      icon = icon("book-open"),
      lesson$ui(ns("lesson"))
    ),

    nav_panel(
      title = "Practice",
      icon = icon("pen-to-square"),
      assessment$ui(ns("assessment"))
    ),

    nav_panel(
      title = "Voice",
      icon = icon("microphone"),
      voice_practice$ui(ns("voice_practice"))
    ),

    nav_panel(
      title = "Progress",
      icon = icon("chart-line"),
      progress$ui(ns("progress"))
    ),

    nav_spacer(),

    nav_panel(
      title = "Observatory",
      icon = icon("satellite-dish"),
      observatory$ui(ns("observatory"))
    ),

    nav_item(
      actionButton(ns("stop_app"), "Stop App",
                   class = "btn btn-outline-light btn-sm",
                   icon = icon("power-off"))
    )
  )
}

#' @export
server <- function(id) {
  moduleServer(id, function(input, output, session) {

    message("[main] Server starting for session: ", session$token)

    # Load concept graph and learner state at startup
    message("[main] Loading concept graph and learner state...")
    app_data <- tryCatch({
      result <- data_loader$initialize()
      nodes <- tidygraph::as_tibble(result$concept_graph, active = "nodes")
      message("[main] Concept graph loaded: ", nrow(nodes), " concepts")
      message("[main] Learner state loaded: ", nrow(result$learner_state), " rows")
      message("[main] CEFR levels: ", paste(unique(nodes$cefr), collapse = ", "))
      result
    }, error = \(e) {
      message("[main] ERROR loading data: ", conditionMessage(e))
      stop(e)
    })

    # Shared reactive: current learner state (updated by assessment + voice modules)
    learner_state <- reactiveVal(app_data$learner_state)

    # Wire all modules with shared state
    message("[main] Wiring lesson module...")
    tryCatch(
      lesson$server("lesson",
        concept_graph = app_data$concept_graph,
        learner_state = learner_state
      ),
      error = \(e) message("[main] ERROR in lesson module: ", conditionMessage(e))
    )

    message("[main] Wiring assessment module...")
    tryCatch(
      assessment$server("assessment",
        concept_graph = app_data$concept_graph,
        learner_state = learner_state
      ),
      error = \(e) message("[main] ERROR in assessment module: ", conditionMessage(e))
    )

    message("[main] Wiring voice_practice module...")
    tryCatch(
      voice_practice$server("voice_practice",
        concept_graph = app_data$concept_graph,
        learner_state = learner_state
      ),
      error = \(e) message("[main] ERROR in voice_practice module: ", conditionMessage(e))
    )

    message("[main] Wiring progress module...")
    tryCatch(
      progress$server("progress",
        concept_graph = app_data$concept_graph,
        learner_state = learner_state
      ),
      error = \(e) message("[main] ERROR in progress module: ", conditionMessage(e))
    )

    message("[main] Wiring observatory module...")
    tryCatch(
      observatory$server("observatory",
        concept_graph = app_data$concept_graph,
        learner_state = learner_state
      ),
      error = \(e) message("[main] ERROR in observatory module: ", conditionMessage(e))
    )

    message("[main] All modules wired successfully")

    # Stop App button
    observeEvent(input$stop_app, {
      message("[main] Stop App clicked — shutting down")
      stopApp()
    })
  })
}
