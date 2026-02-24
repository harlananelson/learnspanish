box::use(
  yaml[read_yaml],
  jsonlite[fromJSON, toJSON],
  arrow[read_parquet, write_parquet],
  tidygraph[tbl_graph, as_tbl_graph],
  igraph[graph_from_data_frame, is_dag],
  dplyr[tibble, bind_rows, filter, mutate, left_join],
  rlang[`%||%`],
)

#' Initialize app data: load concept graph + learner state
#' @export
initialize <- function(curriculum_dir = "data/curriculum",
                       state_path = "data/learner_state.parquet") {
  concept_graph <- load_concept_graph(curriculum_dir)
  learner_state <- load_or_create_learner_state(concept_graph, state_path)

  list(
    concept_graph = concept_graph,
    learner_state = learner_state
  )
}

#' Load all curriculum YAML files and build the concept graph (tidygraph)
#' @export
load_concept_graph <- function(curriculum_dir = "data/curriculum") {
  yml_files <- list.files(curriculum_dir, pattern = "\\.yml$", full.names = TRUE)

  if (length(yml_files) == 0) {
    cli::cli_abort("No curriculum YAML files found in {.path {curriculum_dir}}")
  }

  # Parse all concepts from all YAML files
  all_concepts <- list()
  for (f in yml_files) {
    parsed <- read_yaml(f)
    if (!is.null(parsed$concepts)) {
      all_concepts <- c(all_concepts, parsed$concepts)
    }
  }

  # Build node table
  nodes <- tibble(
    id = vapply(all_concepts, \(x) x$id, character(1)),
    domain = vapply(all_concepts, \(x) x$domain, character(1)),
    cefr = vapply(all_concepts, \(x) x$cefr, character(1)),
    difficulty = vapply(all_concepts, \(x) x$difficulty, double(1)),
    title = vapply(all_concepts, \(x) x$title, character(1)),
    description = vapply(all_concepts, \(x) x$description %||% "", character(1)),
    assessable_via = lapply(all_concepts, \(x) x$assessable_via %||% list("text")),
    vocabulary = lapply(all_concepts, \(x) x$vocabulary %||% list()),
    examples = lapply(all_concepts, \(x) x$examples %||% list())
  )

  # Build edge table (prerequisite_of edges)
  edge_list <- list()
  for (concept in all_concepts) {
    if (length(concept$prerequisites) > 0) {
      for (prereq in concept$prerequisites) {
        edge_list <- c(edge_list, list(tibble(
          from = prereq,
          to = concept$id,
          type = "prerequisite_of"
        )))
      }
    }
  }

  if (length(edge_list) > 0) {
    edges <- bind_rows(edge_list)
  } else {
    edges <- tibble(from = character(0), to = character(0), type = character(0))
  }

  # Validate: prerequisite references must exist in nodes
  missing_prereqs <- setdiff(edges$from, nodes$id)
  if (length(missing_prereqs) > 0) {
    cli::cli_warn("Prerequisite concepts not found: {.val {missing_prereqs}}")
  }

  # Filter to valid edges only
  edges <- filter(edges, from %in% nodes$id, to %in% nodes$id)

  # Build igraph and validate DAG
  # Note: graph_from_data_frame renames the first column (id) to "name".
  # We rename it back so all downstream code can use nodes$id consistently.
  if (nrow(edges) > 0) {
    ig <- graph_from_data_frame(edges, directed = TRUE, vertices = nodes)
    if (!is_dag(ig)) {
      cli::cli_abort("Concept prerequisite graph contains cycles — must be a DAG")
    }
    # Restore 'id' as a vertex attribute (igraph consumed it as 'name')
    igraph::V(ig)$id <- igraph::V(ig)$name
    graph <- as_tbl_graph(ig)
  } else {
    graph <- tbl_graph(nodes = nodes, edges = edges, directed = TRUE)
  }

  graph
}

#' Load existing learner state or create fresh state
#' @export
load_or_create_learner_state <- function(concept_graph, state_path) {
  if (file.exists(state_path)) {
    state <- read_parquet(state_path)
    return(state)
  }

  # Fresh learner state: all concepts at mastery 0, high uncertainty
  node_data <- tidygraph::as_tibble(concept_graph, active = "nodes")

  state <- tibble(
    concept_id = node_data$id,
    mastery = rep(0.0, nrow(node_data)),
    uncertainty = rep(1.0, nrow(node_data)),
    alpha = rep(1.0, nrow(node_data)),
    beta = rep(1.0, nrow(node_data)),
    n_attempts = rep(0L, nrow(node_data)),
    last_assessed = rep(as.POSIXct(NA), nrow(node_data)),
    ease_factor = rep(2.5, nrow(node_data)),
    next_review = rep(as.POSIXct(NA), nrow(node_data))
  )

  state
}

#' Save learner state to parquet
#' @export
save_learner_state <- function(state, state_path = "data/learner_state.parquet") {
  write_parquet(state, state_path)
}
