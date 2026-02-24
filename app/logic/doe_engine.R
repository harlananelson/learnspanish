box::use(
  dplyr[filter, arrange, desc, slice_head, tibble, mutate, left_join],
)

box::use(
  app/logic/ontology,
  app/logic/irt_engine,
)

#' Select the next concept to assess using the DOE strategy
#'
#' Strategy adapts based on amount of data:
#' - < 10 assessments: curriculum order
#' - 10-50: uncertainty-based
#' - > 50: full Bayesian information gain
#'
#' @param concept_graph The concept tidygraph
#' @param learner_state Current learner state
#' @param mastery_threshold Threshold for prerequisite mastery (default 0.7)
#' @param recent_concepts Vector of recently assessed concept IDs (for interleaving)
#' @return concept_id of the selected concept
#' @export
select_next_concept <- function(concept_graph,
                                learner_state,
                                mastery_threshold = 0.7,
                                recent_concepts = character(0)) {
  total_attempts <- sum(learner_state$n_attempts)
  accessible <- ontology$get_accessible_concepts(
    concept_graph, learner_state, mastery_threshold
  )

  if (length(accessible) == 0) {
    # Nothing accessible — lower threshold and try again
    accessible <- ontology$get_accessible_concepts(
      concept_graph, learner_state, threshold = 0.0
    )
  }

  # Filter out recently assessed concepts (interleaving rule AC-004)
  if (length(recent_concepts) >= 3) {
    last_3 <- utils::tail(recent_concepts, 3)
    if (length(unique(last_3)) == 1) {
      accessible <- setdiff(accessible, last_3[1])
    }
  }

  # Filter to accessible concepts in learner_state
  candidates <- learner_state[learner_state$concept_id %in% accessible, ]

  if (nrow(candidates) == 0) {
    return(learner_state$concept_id[1])
  }

  if (total_attempts < 10) {
    # Phase 1: Curriculum order — pick first accessible unmastered concept
    topo_order <- ontology$get_topological_order(concept_graph)
    unmastered <- candidates$concept_id[candidates$mastery < mastery_threshold]
    ordered <- intersect(topo_order, unmastered)
    if (length(ordered) > 0) return(ordered[1])
    return(candidates$concept_id[1])
  }

  if (total_attempts < 50) {
    # Phase 2: Uncertainty-based — pick highest uncertainty
    candidates <- arrange(candidates, desc(uncertainty))
    return(candidates$concept_id[1])
  }

  # Phase 3: Full Bayesian DOE — maximize information gain
  select_by_information_gain(candidates, concept_graph)
}

#' Select concept that maximizes expected information gain
#' @export
select_by_information_gain <- function(candidates, concept_graph) {
  nodes <- tidygraph::as_tibble(concept_graph, active = "nodes")

  gains <- vapply(seq_len(nrow(candidates)), \(i) {
    concept_id <- candidates$concept_id[i]
    alpha <- candidates$alpha[i]
    beta <- candidates$beta[i]
    difficulty <- nodes$difficulty[nodes$id == concept_id]
    if (length(difficulty) == 0) difficulty <- 0.5

    current_mastery <- alpha / (alpha + beta)

    # Current entropy
    h_current <- irt_engine$beta_entropy(alpha, beta)

    # P(correct) from IRT
    p_correct <- irt_engine$prob_correct(current_mastery, difficulty)

    # Expected entropy after correct response
    h_correct <- irt_engine$beta_entropy(alpha + 1, beta)

    # Expected entropy after incorrect response
    h_incorrect <- irt_engine$beta_entropy(alpha, beta + 1)

    # Expected information gain
    h_current - (p_correct * h_correct + (1 - p_correct) * h_incorrect)
  }, double(1))

  candidates$concept_id[which.max(gains)]
}

#' Generate a design point summary for telemetry
#' @export
make_design_point <- function(concept_id, learner_state, selection_method) {
  row <- learner_state[learner_state$concept_id == concept_id, ]

  list(
    concept_id = concept_id,
    mastery_before = row$mastery,
    uncertainty_before = row$uncertainty,
    selection_method = selection_method,
    timestamp = Sys.time()
  )
}
