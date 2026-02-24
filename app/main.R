box::use(
  shiny[...],
  bslib[page_navbar, nav_panel, nav_spacer, bs_theme],
)

box::use(
  app/logic/data_loader,
  app/view/lesson,
  app/view/assessment,
  app/view/voice_practice,
  app/view/progress,
  app/view/observatory,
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
    )
  )
}

#' @export
server <- function(id) {
  moduleServer(id, function(input, output, session) {

    # Load concept graph and learner state at startup
    app_data <- data_loader$initialize()

    # Shared reactive: current learner state (updated by assessment + voice modules)
    learner_state <- reactiveVal(app_data$learner_state)

    # Wire all modules with shared state
    lesson$server("lesson",
      concept_graph = app_data$concept_graph,
      learner_state = learner_state
    )

    assessment$server("assessment",
      concept_graph = app_data$concept_graph,
      learner_state = learner_state
    )

    voice_practice$server("voice_practice",
      concept_graph = app_data$concept_graph,
      learner_state = learner_state
    )

    progress$server("progress",
      concept_graph = app_data$concept_graph,
      learner_state = learner_state
    )

    observatory$server("observatory",
      concept_graph = app_data$concept_graph,
      learner_state = learner_state
    )
  })
}
