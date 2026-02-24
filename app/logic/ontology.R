box::use(
  tidygraph[as_tibble, activate, filter, mutate],
  igraph[neighbors, V, ego, topo_sort],
  dplyr[filter, pull, tibble, left_join, arrange, desc],
)

#' Get accessible concepts: those whose prerequisites are all mastered above threshold
#' @export
get_accessible_concepts <- function(concept_graph, learner_state, threshold = 0.7) {
  nodes <- as_tibble(concept_graph, active = "nodes")
  edges <- as_tibble(concept_graph, active = "edges")

  # Get mastery lookup
  mastery_lookup <- stats::setNames(learner_state$mastery, learner_state$concept_id)

  accessible <- vapply(nodes$id, \(concept_id) {
    # Find prerequisites (edges where 'to' matches this concept)
    prereq_edges <- edges[edges$to == which(nodes$id == concept_id), , drop = FALSE]

    if (nrow(prereq_edges) == 0) {
      return(TRUE)
    }

    prereq_ids <- nodes$id[prereq_edges$from]
    all(mastery_lookup[prereq_ids] >= threshold, na.rm = TRUE)
  }, logical(1))

  nodes$id[accessible]
}

#' Get concepts ordered by topological sort (respects prerequisites)
#' @export
get_topological_order <- function(concept_graph) {
  ig <- tidygraph::as.igraph(concept_graph)
  order <- topo_sort(ig, mode = "out")
  V(ig)$id[order]
}

#' Get concept details by ID
#' @export
get_concept <- function(concept_graph, concept_id) {
  nodes <- as_tibble(concept_graph, active = "nodes")
  nodes[nodes$id == concept_id, ]
}

#' Get prerequisite concept IDs for a given concept
#' @export
get_prerequisites <- function(concept_graph, concept_id) {
  nodes <- as_tibble(concept_graph, active = "nodes")
  edges <- as_tibble(concept_graph, active = "edges")

  target_idx <- which(nodes$id == concept_id)
  prereq_edges <- edges[edges$to == target_idx, , drop = FALSE]
  nodes$id[prereq_edges$from]
}

#' Get concepts that this concept unlocks
#' @export
get_dependents <- function(concept_graph, concept_id) {
  nodes <- as_tibble(concept_graph, active = "nodes")
  edges <- as_tibble(concept_graph, active = "edges")

  source_idx <- which(nodes$id == concept_id)
  dependent_edges <- edges[edges$from == source_idx, , drop = FALSE]
  nodes$id[dependent_edges$to]
}
