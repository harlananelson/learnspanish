# E2E test: app starts, all nav tabs render
# Requires: shinytest2, chromote, chromium (from nix flake)

library(shinytest2)

test_that("App starts and all nav tabs are present", {
  # Launch the Rhino app from project root
  app <- AppDriver$new(
    app_dir = here::here(),
    name = "learnspanish",
    timeout = 30000,
    load_timeout = 30000,
    height = 900,
    width = 1200
  )
  on.exit(app$stop(), add = TRUE)

  # Wait for app to stabilize

  app$wait_for_idle(timeout = 15000)

  # Verify the page title
  title <- app$get_js("document.title")
  expect_true(grepl("LearnSpanish", title, ignore.case = TRUE))

  # Verify all 5 nav tabs exist in the DOM
  # Rhino wraps everything in an "app" module, so navbar id is "app-navbar"
  nav_tabs <- app$get_js(
    "Array.from(document.querySelectorAll('.navbar-nav .nav-link')).map(el => el.textContent.trim())"
  )
  expect_true("Lesson" %in% nav_tabs)
  expect_true("Practice" %in% nav_tabs)
  expect_true("Voice" %in% nav_tabs)
  expect_true("Progress" %in% nav_tabs)
  expect_true("Observatory" %in% nav_tabs)

  # Default tab (Lesson) should be active
  active_tab <- app$get_js(
    "document.querySelector('.navbar-nav .nav-link.active')?.textContent.trim()"
  )
  expect_equal(active_tab, "Lesson")
})

test_that("Practice tab loads and shows assessment UI", {
  app <- AppDriver$new(
    app_dir = here::here(),
    name = "learnspanish-practice",
    timeout = 30000,
    load_timeout = 30000,
    height = 900,
    width = 1200
  )
  on.exit(app$stop(), add = TRUE)

  app$wait_for_idle(timeout = 15000)

  # Click the Practice tab
  app$click(selector = ".navbar-nav .nav-link:nth-child(2)")
  app$wait_for_idle(timeout = 5000)

  # The assessment module should have rendered a "Start Practice" button
  has_start_btn <- app$get_js(
    "document.querySelector('#app-assessment-start_practice') !== null"
  )
  expect_true(has_start_btn)
})

test_that("Progress tab loads and shows mastery display", {
  app <- AppDriver$new(
    app_dir = here::here(),
    name = "learnspanish-progress",
    timeout = 30000,
    load_timeout = 30000,
    height = 900,
    width = 1200
  )
  on.exit(app$stop(), add = TRUE)

  app$wait_for_idle(timeout = 15000)

  # Click the Progress tab
  app$click(selector = ".navbar-nav .nav-link:nth-child(4)")
  app$wait_for_idle(timeout = 5000)

  # Should have some content rendered (value boxes or cards)
  has_content <- app$get_js(
    "document.querySelectorAll('.value-box, .card').length > 0"
  )
  expect_true(has_content)
})
