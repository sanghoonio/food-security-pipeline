# transform.R — pure transformation helpers shared by the extractors.
#
# Contract: every function here is a pure function of its inputs (no I/O, no HTTP).
# Keeping the analytics separate from the fetching makes each step testable and
# keeps the extract_*.R files short.

suppressPackageStartupMessages({
  library(dplyr)
})

# trailing_anomaly(): deviation of each value from the mean of the preceding
# `window` values (same series). Used for the daily weather signal: a simple,
# daily-updating "how far from the recent normal" number. Positive = wetter/
# hotter than the recent trend. NA until a full window is available.
# NOTE: this is a trailing-window deviation, not a multi-decade climatological
# normal (that would need the ERA5 archive). Documented as a limitation.
trailing_anomaly <- function(x, window = 30) {
  n <- length(x)
  out <- rep(NA_real_, n)
  for (i in seq_len(n)) {
    if (i > window) {
      out[i] <- x[i] - mean(x[(i - window):(i - 1)], na.rm = TRUE)
    }
  }
  out
}

# seasonal_effect(): average month-of-year deviation from the overall mean,
# estimated on one window of log prices. Months with fewer than `min_obs`
# observations get 0, so a thin window degrades to "no adjustment" rather than
# to a noisy one. Returns a vector named "1".."12".
seasonal_effect <- function(logprice, moy, min_obs = 3) {
  eff <- stats::setNames(rep(0, 12), as.character(1:12))
  gm  <- mean(logprice, na.rm = TRUE)
  if (!is.finite(gm)) return(eff)
  for (m in unique(moy)) {
    v <- logprice[moy == m]
    v <- v[!is.na(v)]
    if (length(v) >= min_obs) eff[as.character(m)] <- mean(v) - gm
  }
  eff
}

# price_anomaly_z(): ALPS-style price anomaly — how far the current price sits
# above its own normal, in standard deviations.
#
# Two choices here both mirror WFP ALPS, and both matter:
#
#  * `window` must span a full price cycle (5 years by default, set in
#    config.yaml). A short window measures *momentum*, not *level*: a price
#    rebounding off a trough then scores higher than the same series at its
#    historical peak, which inverts the alert exactly when it matters most.
#    Rice did this — $494 read "Crisis" while the $660 all-time high read
#    "Normal". See README "Known limitations".
#  * `deseasonalize` removes the average month-of-year effect before comparing,
#    so a routine harvest-season price move is not read as a shock. ALPS
#    de-seasonalises by regression; the simpler month-of-year mean used here
#    lands within a few percent of a 20-year estimate on these series.
#
# Works in log space: prices are positive and their seasonality is
# multiplicative. NA until a full window is available, and NA when the baseline
# has no variation at all (e.g. an administratively fixed price).
price_anomaly_z <- function(price, month, window = 60, deseasonalize = TRUE) {
  n   <- length(price)
  out <- rep(NA_real_, n)
  moy <- as.integer(format(as.Date(month), "%m"))
  lp  <- ifelse(!is.na(price) & price > 0, log(price), NA_real_)

  for (i in seq_len(n)) {
    if (i <= window || is.na(lp[i])) next
    idx  <- (i - window):(i - 1)
    base <- lp[idx]
    if (sum(!is.na(base)) < 2) next

    cur <- lp[i]
    if (deseasonalize) {
      eff  <- seasonal_effect(base, moy[idx])
      base <- base - eff[as.character(moy[idx])]
      cur  <- cur  - eff[as.character(moy[i])]
    }
    s <- stats::sd(base, na.rm = TRUE)
    if (is.na(s) || s == 0) next
    out[i] <- (cur - mean(base, na.rm = TRUE)) / s
  }
  out
}

# alps_label(): map a z-score to WFP ALPS-style bands so Tableau can colour it.
# Thresholds are the published ALPS alert phases (Normal / Stress / Alert /
# Crisis). NA in (no baseline yet, or a flat baseline) stays NA out — callers
# must not ship an unlabelled band silently; extract_prices.R warns on any.
alps_label <- function(z) {
  cut(z,
      breaks = c(-Inf, 0.25, 1, 2, Inf),
      labels = c("Normal", "Stress", "Alert", "Crisis"),
      right = FALSE)
}

# classify_trend(): compare a current value to a previous one and label the
# direction. Used for the IPC improving/worsening flag (Q1). `higher_is_worse`
# lets the same helper serve metrics where up is bad (food insecurity) or good.
classify_trend <- function(current, previous, higher_is_worse = TRUE) {
  if (is.na(current) || is.na(previous)) return(NA_character_)
  if (current == previous) return("stable")
  worse <- if (higher_is_worse) current > previous else current < previous
  if (worse) "worsening" else "improving"
}
