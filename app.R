# LearnSpanish — Adaptive Spanish Teaching System
# Launch with: rhino::app()
# LAN access: options(shiny.host = "0.0.0.0", shiny.port = 3838)

options(
  shiny.host = "0.0.0.0",
  shiny.port = 3838L,
  shiny.reactlog = TRUE
)

# Graceful shutdown on SIGINT/SIGTERM
if (.Platform$OS.type == "unix") {
  later::later(\() NULL, 0)
}

cat("Press Ctrl+C or run stopApp() to stop the server\n")
rhino::app()
