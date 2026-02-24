box::use(
  dplyr[filter, arrange, mutate, tibble],
)

#' Update spaced repetition schedule after an assessment (SM-2 variant)
#'
#' @param learner_state Current learner state
#' @param concept_id Concept that was assessed
#' @param score Assessment score in [0, 1]
#' @return Updated learner state with new ease_factor and next_review
#' @export
update_schedule <- function(learner_state, concept_id, score) {
  row_idx <- which(learner_state$concept_id == concept_id)

  if (length(row_idx) == 0) return(learner_state)

  ease <- learner_state$ease_factor[row_idx]
  n_attempts <- learner_state$n_attempts[row_idx]

  # Map score to quality (0-3)
  quality <- if (score >= 0.9) {
    3L
  } else if (score >= 0.7) {
    2L
  } else if (score >= 0.5) {
    1L
  } else {
    0L
  }

  # Update ease factor
  ease_new <- max(1.3, ease + 0.1 - (3 - quality) * (0.08 + (3 - quality) * 0.02))

  # Compute interval
  if (quality == 0) {
    # Failed — reset to 1 day
    interval_days <- 1
  } else {
    # Successful review — increase interval
    review_number <- max(1, n_attempts - 1)
    if (review_number == 1) {
      interval_days <- 1
    } else if (review_number == 2) {
      interval_days <- 3
    } else {
      interval_days <- round(3 * ease_new^(review_number - 2))
    }
  }

  # Cap at 180 days

  interval_days <- min(interval_days, 180)

  learner_state$ease_factor[row_idx] <- ease_new
  learner_state$next_review[row_idx] <- Sys.time() + (interval_days * 86400)

  learner_state
}

#' Get concepts due for review, ordered by most overdue first
#' @export
get_review_queue <- function(learner_state, mastery_threshold = 0.7) {
  now <- Sys.time()

  # Only concepts that have been assessed and have a review scheduled
  reviewed <- learner_state[
    !is.na(learner_state$next_review) & learner_state$n_attempts > 0,
  ]

  # Filter to due items

  due <- reviewed[reviewed$next_review <= now, ]

  if (nrow(due) == 0) return(due)

  # Order by most overdue
  due$overdue_hours <- as.numeric(difftime(now, due$next_review, units = "hours"))
  due <- arrange(due, dplyr::desc(overdue_hours))

  due
}
