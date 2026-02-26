box::use(
  shiny[...],
  bslib[layout_sidebar, sidebar, card, card_header, card_body, value_box,
        layout_column_wrap],
  tidygraph[as_tibble],
  ggplot2[ggplot, aes, geom_tile, geom_text, scale_fill_gradient2,
          theme_minimal, labs, coord_fixed, theme, element_text, element_blank],
  dplyr[filter, mutate, arrange, left_join, group_by, summarize, n, desc],
  htmltools[tags, tagList],
)

box::use(
  ../logic/irt_engine,
)

#' @export
ui <- function(id) {
  ns <- NS(id)

  layout_column_wrap(
    width = 1,

    layout_column_wrap(
      width = 1/3,
      value_box(
        title = "Concepts Mastered",
        value = textOutput(ns("mastered_count")),
        showcase = icon("graduation-cap"),
        theme = "success"
      ),
      value_box(
        title = "Total Concepts",
        value = textOutput(ns("total_count")),
        showcase = icon("book"),
        theme = "primary"
      ),
      value_box(
        title = "Learning Rate",
        value = textOutput(ns("learning_rate")),
        showcase = icon("chart-line"),
        theme = "info"
      )
    ),

    card(
      card_header("Mastery by Concept"),
      card_body(
        plotOutput(ns("mastery_heatmap"), height = "500px")
      )
    ),

    card(
      card_header("Mastery by Domain"),
      card_body(
        plotOutput(ns("domain_progress"), height = "300px")
      )
    )
  )
}

#' @export
server <- function(id, concept_graph, learner_state) {
  moduleServer(id, function(input, output, session) {

    # Combine concept metadata with learner state
    combined_data <- reactive({
      state <- learner_state()
      nodes <- as_tibble(concept_graph, active = "nodes")

      left_join(
        state,
        nodes[, c("id", "domain", "cefr", "difficulty", "title")],
        by = c("concept_id" = "id")
      )
    })

    output$mastered_count <- renderText({
      state <- learner_state()
      sum(state$mastery >= 0.7)
    })

    output$total_count <- renderText({
      state <- learner_state()
      nrow(state)
    })

    output$learning_rate <- renderText({
      state <- learner_state()
      assessed <- state[state$n_attempts > 0, ]

      if (nrow(assessed) < 3) return("--")

      mastery_values <- sort(assessed$mastery)
      rate <- irt_engine$estimate_learning_rate(mastery_values)

      if (is.na(rate)) return("--")
      paste0(round(rate, 3), "/session")
    })

    output$mastery_heatmap <- renderPlot({
      data <- combined_data()
      req(nrow(data) > 0)

      data <- arrange(data, cefr, domain, desc(mastery))

      # Truncate long titles
      data$label <- dplyr::if_else(nchar(data$title) > 25L,
                                   paste0(substr(data$title, 1, 22), "..."),
                                   data$title)

      ggplot(data, aes(x = domain, y = stats::reorder(label, mastery),
                       fill = mastery)) +
        geom_tile(color = "white", linewidth = 0.5) +
        geom_text(aes(label = paste0(round(mastery * 100), "%")),
                  size = 3, color = "black") +
        scale_fill_gradient2(
          low = "#e74c3c", mid = "#f39c12", high = "#27ae60",
          midpoint = 0.5, limits = c(0, 1),
          name = "Mastery"
        ) +
        labs(
          title = "Concept Mastery Heatmap",
          x = "Domain",
          y = "Concept"
        ) +
        theme_minimal(base_size = 12) +
        theme(
          axis.text.y = element_text(size = 8),
          panel.grid = element_blank()
        )
    })

    output$domain_progress <- renderPlot({
      data <- combined_data()
      req(nrow(data) > 0)

      domain_summary <- data |>
        group_by(domain) |>
        summarize(
          avg_mastery = mean(mastery, na.rm = TRUE),
          n_concepts = n(),
          n_mastered = sum(mastery >= 0.7),
          .groups = "drop"
        )

      ggplot(domain_summary, aes(x = stats::reorder(domain, avg_mastery),
                                  y = avg_mastery, fill = avg_mastery)) +
        ggplot2::geom_col() +
        geom_text(aes(label = paste0(n_mastered, "/", n_concepts)),
                  hjust = -0.2, size = 4) +
        scale_fill_gradient2(
          low = "#e74c3c", mid = "#f39c12", high = "#27ae60",
          midpoint = 0.5, limits = c(0, 1)
        ) +
        ggplot2::coord_flip() +
        ggplot2::scale_y_continuous(limits = c(0, 1.1)) +
        labs(
          title = "Average Mastery by Domain",
          x = "Domain",
          y = "Average Mastery",
          fill = "Mastery"
        ) +
        theme_minimal(base_size = 12)
    })
  })
}
