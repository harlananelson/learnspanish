box::use(
  shiny[...],
  bslib[layout_sidebar, sidebar, card, card_header, card_body, value_box,
        layout_column_wrap],
  ggplot2[ggplot, aes, geom_line, geom_point, geom_bar, geom_histogram,
          theme_minimal, labs, scale_x_datetime, scale_color_manual,
          facet_wrap],
  dplyr[filter, mutate, arrange, group_by, summarize, n, count, desc],
  tidyr[pivot_longer],
  htmltools[tags, tagList],
)

box::use(
  ../logic/telemetry,
)

#' @export
ui <- function(id) {
  ns <- NS(id)

  layout_column_wrap(
    width = 1,

    layout_column_wrap(
      width = 1/4,
      value_box(
        title = "Total Sessions",
        value = textOutput(ns("total_sessions")),
        showcase = icon("calendar"),
        theme = "primary"
      ),
      value_box(
        title = "Total Assessments",
        value = textOutput(ns("total_assessments")),
        showcase = icon("pen-to-square"),
        theme = "info"
      ),
      value_box(
        title = "Voice Attempts",
        value = textOutput(ns("voice_attempts")),
        showcase = icon("microphone"),
        theme = "danger"
      ),
      value_box(
        title = "Avg Score",
        value = textOutput(ns("avg_score")),
        showcase = icon("chart-line"),
        theme = "success"
      )
    ),

    card(
      card_header("Learning Velocity (Concepts Mastered Over Time)"),
      card_body(
        plotOutput(ns("velocity_plot"), height = "300px")
      )
    ),

    layout_column_wrap(
      width = 1/2,

      card(
        card_header("Score Distribution"),
        card_body(
          plotOutput(ns("score_distribution"), height = "250px")
        )
      ),

      card(
        card_header("Assessment Modality Breakdown"),
        card_body(
          plotOutput(ns("modality_breakdown"), height = "250px")
        )
      )
    ),

    card(
      card_header("Voice Metrics Over Time"),
      card_body(
        plotOutput(ns("voice_metrics_plot"), height = "300px")
      )
    ),

    card(
      card_header("DOE Selection Method Distribution"),
      card_body(
        plotOutput(ns("doe_methods"), height = "250px")
      )
    )
  )
}

#' @export
server <- function(id, concept_graph, learner_state) {
  moduleServer(id, function(input, output, session) {

    # Load all telemetry data
    all_telemetry <- reactive({
      invalidateLater(30000)
      telemetry$read_all_telemetry()
    })

    output$total_sessions <- renderText({
      data <- all_telemetry()
      if (nrow(data) == 0) return("0")
      length(unique(data$session_id))
    })

    output$total_assessments <- renderText({
      data <- all_telemetry()
      if (nrow(data) == 0) return("0")
      sum(data$event_type == "assessment", na.rm = TRUE)
    })

    output$voice_attempts <- renderText({
      data <- all_telemetry()
      if (nrow(data) == 0) return("0")
      sum(data$event_type == "voice_attempt", na.rm = TRUE)
    })

    output$avg_score <- renderText({
      data <- all_telemetry()
      if (nrow(data) == 0) return("--")
      scores <- data$score[!is.na(data$score)]
      if (length(scores) == 0) return("--")
      paste0(round(mean(scores) * 100), "%")
    })

    output$velocity_plot <- renderPlot({
      data <- all_telemetry()
      req(nrow(data) > 0)

      assessments <- filter(data, event_type %in% c("assessment", "voice_attempt"))
      req(nrow(assessments) > 0)

      assessments <- arrange(assessments, timestamp)
      assessments$cumulative_mastered <- cumsum(
        !is.na(assessments$mastery_after) & assessments$mastery_after >= 0.7
      )

      ggplot(assessments, aes(x = timestamp, y = cumulative_mastered)) +
        geom_line(color = "#2c3e50", linewidth = 1) +
        geom_point(color = "#c0392b", size = 2) +
        labs(
          title = "Concepts Reaching Mastery Over Time",
          x = "Time",
          y = "Cumulative Mastered Concepts"
        ) +
        theme_minimal(base_size = 12)
    })

    output$score_distribution <- renderPlot({
      data <- all_telemetry()
      req(nrow(data) > 0)

      scores <- data[!is.na(data$score), ]
      req(nrow(scores) > 0)

      ggplot(scores, aes(x = score)) +
        geom_histogram(bins = 20, fill = "#3498db", color = "white") +
        labs(
          title = "Assessment Score Distribution",
          x = "Score",
          y = "Count"
        ) +
        theme_minimal(base_size = 12)
    })

    output$modality_breakdown <- renderPlot({
      data <- all_telemetry()
      req(nrow(data) > 0)

      modality_counts <- data |>
        filter(!is.na(modality)) |>
        count(modality)
      req(nrow(modality_counts) > 0)

      ggplot(modality_counts, aes(x = modality, y = n, fill = modality)) +
        geom_bar(stat = "identity") +
        labs(
          title = "Assessments by Modality",
          x = "Modality",
          y = "Count"
        ) +
        theme_minimal(base_size = 12) +
        ggplot2::theme(legend.position = "none")
    })

    output$voice_metrics_plot <- renderPlot({
      data <- all_telemetry()
      req(nrow(data) > 0)

      voice <- filter(data, event_type == "voice_attempt")
      req(nrow(voice) > 0)

      # Reshape voice metrics for faceted plot
      voice_long <- pivot_longer(
        voice,
        cols = c(voice_transcription_accuracy, voice_pitch_similarity,
                 voice_stress_accuracy, voice_vowel_quality),
        names_to = "metric",
        values_to = "value",
        names_prefix = "voice_"
      )
      voice_long <- filter(voice_long, !is.na(value))

      ggplot(voice_long, aes(x = timestamp, y = value, color = metric)) +
        geom_line() +
        geom_point(size = 2) +
        facet_wrap(~metric, scales = "free_y") +
        labs(
          title = "Voice Metrics Over Time",
          x = "Time",
          y = "Score"
        ) +
        theme_minimal(base_size = 11) +
        ggplot2::theme(legend.position = "none")
    })

    output$doe_methods <- renderPlot({
      data <- all_telemetry()
      req(nrow(data) > 0)

      methods <- data |>
        filter(!is.na(selection_method)) |>
        count(selection_method)
      req(nrow(methods) > 0)

      ggplot(methods, aes(x = stats::reorder(selection_method, -n), y = n,
                          fill = selection_method)) +
        geom_bar(stat = "identity") +
        ggplot2::coord_flip() +
        labs(
          title = "DOE Selection Method Usage",
          x = "Method",
          y = "Count"
        ) +
        theme_minimal(base_size = 12) +
        ggplot2::theme(legend.position = "none")
    })
  })
}
