box::use(
  dplyr[filter, mutate, tibble],
)

#' Update learner state after an assessment using Bayesian Beta-Bernoulli update
#'
#' @param learner_state Current learner state tibble
#' @param concept_id Concept that was assessed
#' @param score Assessment score in [0, 1]
#' @return Updated learner state tibble
#' @export
update_mastery <- function(learner_state, concept_id, score) {
  row_idx <- which(learner_state$concept_id == concept_id)

  if (length(row_idx) == 0) {
    cli::cli_warn("Concept {.val {concept_id}} not found in learner state")
    return(learner_state)
  }

  # Bayesian update: Beta(alpha, beta) posterior
  alpha_old <- learner_state$alpha[row_idx]
  beta_old <- learner_state$beta[row_idx]

  alpha_new <- alpha_old + score
  beta_new <- beta_old + (1 - score)

  mastery_new <- alpha_new / (alpha_new + beta_new)
  uncertainty_new <- sqrt(
    alpha_new * beta_new /
    ((alpha_new + beta_new)^2 * (alpha_new + beta_new + 1))
  )

  learner_state$alpha[row_idx] <- alpha_new
  learner_state$beta[row_idx] <- beta_new
  learner_state$mastery[row_idx] <- mastery_new
  learner_state$uncertainty[row_idx] <- uncertainty_new
  learner_state$n_attempts[row_idx] <- learner_state$n_attempts[row_idx] + 1L
  learner_state$last_assessed[row_idx] <- Sys.time()

  learner_state
}

#' Compute probability of correct response given mastery and difficulty (2PL IRT)
#'
#' @param mastery Learner mastery estimate (theta)
#' @param difficulty Item difficulty (b)
#' @param discrimination Item discrimination (a), default 1.0
#' @return Probability of correct response
#' @export
prob_correct <- function(mastery, difficulty, discrimination = 1.0) {
  1 / (1 + exp(-discrimination * (mastery - difficulty)))
}

#' Compute entropy of a Beta distribution
#' @export
beta_entropy <- function(alpha, beta) {
  if (alpha <= 0 || beta <= 0) return(0)
  lbeta_val <- lbeta(alpha, beta)
  lbeta_val - (alpha - 1) * digamma(alpha) - (beta - 1) * digamma(beta) +
    (alpha + beta - 2) * digamma(alpha + beta)
}

#' Estimate learning rate from assessment history
#'
#' Fits a simple exponential learning curve to mastery progression.
#' Returns the rate parameter lambda.
#' @param mastery_history Vector of mastery values over time
#' @return Estimated learning rate (higher = faster learner)
#' @export
estimate_learning_rate <- function(mastery_history) {
  if (length(mastery_history) < 3) {
    return(NA_real_)
  }

  n <- length(mastery_history)
  t <- seq_len(n)

  # Fit: mastery(t) = 1 - exp(-lambda * t)
  # Linearize: log(1 - mastery) = -lambda * t
  capped <- pmin(mastery_history, 0.99)
  y <- log(1 - capped)

  fit <- stats::lm.fit(cbind(1, t), y)
  lambda <- -fit$coefficients[2]

  max(0, lambda)
}
