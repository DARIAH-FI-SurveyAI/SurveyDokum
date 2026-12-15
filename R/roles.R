#' Detect variable roles heuristically
#'
#' Guesses a role for each variable in an `sd_data` object, based on
#' simple rules (data type, value range, name pattern, cardinality). This
#' is a heuristic starting point, not a guarantee — always check the
#' result and correct individual variables with `sd_set_role()` where the
#' guess is wrong.
#'
#' Roles used elsewhere in the package: `"id"`, `"likert"`, `"nominal"`,
#' `"continuous"`, `"date"`, `"text"`, `"weight"`, `"unknown"`.
#'
#' The heuristic, checked in this order for each variable:
#' \describe{
#'   \item{date}{Column class is `Date`, `POSIXct` or `POSIXt`.}
#'   \item{id}{Variable name matches `id`/`tunnus` (whole word or suffix,
#'     e.g. `vastaaja_id`), OR every non-missing value is unique and there
#'     are more than 10 respondents.}
#'   \item{weight}{Variable name matches `paino`/`weight`/`wt` (whole word
#'     or suffix) or ends in `paino`/`weight`/`wght` (e.g. `anweight`,
#'     `pspwght`), and the variable is numeric.}
#'   \item{nominal (binary)}{Numeric with exactly two distinct whole-number
#'     values (e.g. a yes/no or 1/2 coded variable).}
#'   \item{likert}{Numeric, whole-number values, 2–11 distinct values, and
#'     a value range of 10 or less. This is a common shape for
#'     Likert/ordinal scales, but it also matches other small-range counts
#'     (e.g. number of children) — check the result. A scale is also
#'     recognised when at most two stray codes (e.g. a leftover `55` or
#'     `99` that has not been set to missing) lie outside an otherwise
#'     11-point range that holds at least 95 % of the values.}
#'   \item{nominal (labelled codes)}{Numeric, whole-number values with 12
#'     or more distinct values, of which at least 80 % have a value label
#'     (e.g. party or denomination codes).}
#'   \item{continuous}{Any other numeric variable.}
#'   \item{text}{Character/factor where more than half the values are
#'     unique, or the average value length is over 30 characters — a
#'     proxy for open-ended text.}
#'   \item{nominal}{Any other character, factor, or logical variable.}
#'   \item{unknown}{Anything not covered above.}
#' }
#'
#' @section Recommended order:
#' Run `sd_set_missing()` *before* `sd_detect_roles()` whenever your data
#' uses sentinel missing-value codes (e.g. `99`, `-9`). Otherwise a
#' sentinel code widens a variable's apparent value range — a 1–5 Likert
#' item with a handful of `99`s looks like it ranges from 1 to 99, and
#' gets classified as `"continuous"` instead of `"likert"`.
#'
#' @section Known limits:
#' A fully labelled variable with three or more categories (e.g. "yes",
#' "no", "not eligible") cannot be told apart from a short ordinal scale
#' by its labels, and a count with a small range (e.g. household size)
#' looks like a Likert item. Correct such cases with `sd_set_role()`.
#'
#' @param x An `sd_data` object.
#' @return The same `sd_data` object, with `meta$roles` filled in.
#' @export
#'
#' @examples
#' \dontrun{
#' aineisto <- sd_read("survey_data.csv")
#' aineisto <- sd_detect_roles(aineisto)
#' print(aineisto)
#' }
sd_detect_roles <- function(x) {
  if (!is_sd_data(x)) {
    stop("`x` ei ole sd_data-olio (ks. sd_read()).", call. = FALSE)
  }

  data <- x$data
  roles <- vapply(
    names(data),
    function(nm) sd_detect_role_(data[[nm]], nm, x$meta$value_labels[[nm]]),
    character(1)
  )
  names(roles) <- names(data)

  x$meta$roles <- roles

  role_counts <- table(roles)
  yhteenveto <- paste0(
    "  ", names(role_counts), ": ", as.integer(role_counts),
    collapse = "\n"
  )
  message(
    "Roolit päätelty ", length(roles), " muuttujalle:\n",
    yhteenveto,
    "\nTämä on heuristiikka, ei varma totuus — ",
    "tarkista tulos ja korjaa tarvittaessa sd_set_role():lla."
  )

  x
}

# Yhden muuttujan roolin päättely.
sd_detect_role_ <- function(col, name, value_labels = NULL) {
  # haven_labelled-sarakkeille ei voi laskea (vctrs-aritmetiikka kaatuu), joten
  # roolia paatellaan pelkista arvoista; selitteet tulevat value_labels-argumentista.
  if (inherits(col, "haven_labelled")) {
    attributes(col) <- NULL
  }
  valid <- col[!is.na(col)]
  n_unique <- length(unique(valid))
  n_valid <- length(valid)

  if (inherits(col, c("Date", "POSIXct", "POSIXt"))) {
    return("date")
  }

  # Huom: pelkkä "kaikki arvot uniikkeja" ei riitä id-tunnisteeksi, koska
  # se pätee lähes aina myös jatkuville muuttujille (esim. tulot, mitatut
  # arvot) ja vapaalle tekstille. Nimettömälle sarakkeelle vaaditaan siksi
  # kokonaislukuarvot, jotta uniikkius on oikeasti merkki juoksevasta
  # tunnisteesta eikä vain mittaustarkkuudesta.
  id_pattern <- "(^|_)(id|tunnus)$"
  valid_int <- is.numeric(col) && n_valid > 0 && all(valid == round(valid))
  looks_like_id <- grepl(id_pattern, name, ignore.case = TRUE) ||
    (n_valid > 10 && n_unique == n_valid && valid_int)
  if (looks_like_id) {
    return("id")
  }

  weight_pattern <- "(^|_)(paino|weight|wt)$|(paino|weight|wght)$"
  if (grepl(weight_pattern, name, ignore.case = TRUE) && is.numeric(col)) {
    return("weight")
  }

  if (is.logical(col)) {
    return("nominal")
  }

  if (is.numeric(col)) {
    if (n_valid == 0) {
      return("unknown")
    }
    kokonaisluku <- all(valid == round(valid))
    vaihteluvali <- max(valid) - min(valid)
    # Kaksiarvoinen muuttuja (kylla/ei, 1/2) on luokitteleva, ei Likert.
    if (kokonaisluku && n_unique == 2) {
      return("nominal")
    }
    if (kokonaisluku && n_unique >= 2 && n_unique <= 11 && vaihteluvali <= 10) {
      return("likert")
    }
    if (kokonaisluku && sd_likert_with_stray_codes_(valid)) {
      return("likert")
    }
    # Monta koodia, joista useimmilla on arvoselite (esim. puolue- tai
    # uskontokoodit): luokitteleva, vaikka koodit ovat numeroita.
    if (kokonaisluku && n_unique >= 12 && sd_mostly_labelled_(valid, value_labels)) {
      return("nominal")
    }
    return("continuous")
  }

  if (is.character(col) || is.factor(col)) {
    if (n_valid == 0) {
      return("unknown")
    }
    merkkijonot <- as.character(valid)
    keskipituus <- mean(nchar(merkkijonot))
    osuus_uniikkeja <- n_unique / n_valid
    if (osuus_uniikkeja > 0.5 || keskipituus > 30) {
      return("text")
    }
    return("nominal")
  }

  "unknown"
}

# TRUE, jos lahes kaikki arvot (>= 95 %) mahtuvat 11 pisteen asteikolle ja
# sen ulkopuolella on vain 1-2 yksittaista koodia (esim. 55 tai 99, jota ei ole
# asetettu puuttuvaksi). Kokonaisluvut oletetaan tarkistetuiksi kutsujassa.
sd_likert_with_stray_codes_ <- function(valid) {
  koodit <- sort(unique(valid))
  if (length(koodit) < 4 || length(koodit) > 13) {
    return(FALSE)
  }
  osuudet <- vapply(koodit, function(s) mean(valid >= s & valid <= s + 10), numeric(1))
  i <- which.max(osuudet)
  ikkuna <- koodit[koodit >= koodit[i] & koodit <= koodit[i] + 10]
  ulkona <- setdiff(koodit, ikkuna)
  osuudet[i] >= 0.95 && length(ikkuna) >= 3 && length(ulkona) >= 1 && length(ulkona) <= 2
}

# TRUE, jos vahintaan 80 % havaituista koodeista on arvoselite.
sd_mostly_labelled_ <- function(valid, value_labels) {
  if (is.null(value_labels) || length(value_labels) == 0) {
    return(FALSE)
  }
  koodit <- unique(valid)
  mean(as.character(koodit) %in% as.character(unname(value_labels))) >= 0.8
}

#' Manually set the role of one variable
#'
#' Overrides the role of a single variable in an `sd_data` object, e.g.
#' after inspecting the result of `sd_detect_roles()` and finding a
#' mistake.
#'
#' @param x An `sd_data` object.
#' @param var Name of the variable to set the role for.
#' @param role One of `"id"`, `"likert"`, `"nominal"`, `"continuous"`,
#'   `"date"`, `"text"`, `"weight"`, or `"unknown"`.
#'
#' @return The same `sd_data` object, with the role for `var` updated.
#' @export
#'
#' @examples
#' \dontrun{
#' aineisto <- sd_set_role(aineisto, "tyovuodet", "continuous")
#' }
sd_set_role <- function(x, var, role) {
  if (!is_sd_data(x)) {
    stop("`x` ei ole sd_data-olio (ks. sd_read()).", call. = FALSE)
  }

  sallitut_roolit <- c(
    "id", "likert", "nominal", "continuous",
    "date", "text", "weight", "unknown"
  )
  role <- match.arg(role, sallitut_roolit)

  if (!var %in% names(x$data)) {
    stop("Muuttujaa '", var, "' ei löydy datasta.", call. = FALSE)
  }

  x$meta$roles[[var]] <- role
  x
}

#' Define sentinel missing-value codes
#'
#' Survey data often encodes missing responses with sentinel numeric or
#' text codes (e.g. `99`, `-9`, `"En osaa sanoa"`) instead of a true
#' missing value. `sd_set_missing()` records these codes in
#' `meta$missing_codes` and replaces matching values with `NA` in the
#' data itself, so that later pipeline steps (e.g. `sd_summarise()`)
#' compute correct statistics.
#'
#' @section Always name `vars` explicitly:
#' Leaving `vars` as `NULL` applies `codes` to *every* variable in the
#' data — including id, weight, and date columns. This is risky: an id
#' variable coded `1:200` legitimately contains the value `99`, and a
#' blanket `sd_set_missing(x, codes = 99)` would silently turn that
#' respondent's id into `NA`. In practice, always list the specific
#' variables where the sentinel code is meaningful (typically your
#' substantive survey items), e.g.
#' `vars = c("tt1", "tt2", "tt3")` — never rely on the "apply to
#' everything" default. If variable roles have already been set (see
#' `sd_detect_roles()`), leaving `vars` as `NULL` at least skips
#' variables with role `"id"` automatically and a warning is raised —
#' but this is a safety net, not a substitute for naming `vars`.
#'
#' @param x An `sd_data` object.
#' @param codes Either a vector of codes to apply to `vars` (e.g.
#'   `c(99, -9)`), or a named list mapping variable names to their own
#'   codes (e.g. `list(tt1 = c(99, -9), avoin_palaute = "")`) — in which
#'   case `vars` is ignored.
#' @param vars Character vector of variable names to apply `codes` to.
#'   `NULL` (the default) applies to every variable in the data except
#'   those already known to have role `"id"` — see the warning above.
#'   Ignored when `codes` is a named list.
#'
#' @return The same `sd_data` object, with matching values in the data
#'   replaced by `NA` and `meta$missing_codes` updated.
#' @export
#'
#' @examples
#' \dontrun{
#' # Suositeltu: nimeä muuttujat aina eksplisiittisesti
#' aineisto <- sd_set_missing(aineisto, codes = c(99, -9),
#'                             vars = c("tt1", "tt2", "tt3"))
#'
#' # Eri koodit eri muuttujille:
#' aineisto <- sd_set_missing(aineisto, codes = list(
#'   tt1 = c(99, -9),
#'   avoin_palaute = ""
#' ))
#' }
sd_set_missing <- function(x, codes, vars = NULL) {
  if (!is_sd_data(x)) {
    stop("`x` ei ole sd_data-olio (ks. sd_read()).", call. = FALSE)
  }

  if (is.list(codes)) {
    if (is.null(names(codes)) || any(names(codes) == "")) {
      stop(
        "Kun `codes` on lista, sen jokaisella alkiolla pitää olla muuttujan nimi.",
        call. = FALSE
      )
    }
    koodikartta <- codes
  } else {
    if (is.null(vars)) {
      vars <- names(x$data)
      id_muuttujat <- names(x$meta$roles)[x$meta$roles == "id"]
      ohitetut <- intersect(vars, id_muuttujat)
      if (length(ohitetut) > 0) {
        vars <- setdiff(vars, ohitetut)
        message(
          "Ohitetaan tunnistemuuttujat (rooli \"id\") automaattisesti: ",
          paste(ohitetut, collapse = ", ")
        )
      }
      warning(
        "`vars` ei ole annettu — koodit (", paste(codes, collapse = ", "),
        ") sovelletaan KAIKKIIN muihin muuttujiin (", length(vars), " kpl). ",
        "Anna `vars` eksplisiittisesti, ettei koodi vahingossa poista ",
        "oikeita arvoja (esim. tunnisteen tai painon sattumalta samaa arvoa).",
        call. = FALSE
      )
    }
    koodikartta <- rep(list(codes), length(vars))
    names(koodikartta) <- vars
  }

  tuntemattomat <- setdiff(names(koodikartta), names(x$data))
  if (length(tuntemattomat) > 0) {
    stop(
      "Muuttujia ei löydy datasta: ", paste(tuntemattomat, collapse = ", "),
      call. = FALSE
    )
  }

  for (nm in names(koodikartta)) {
    osumat <- x$data[[nm]] %in% koodikartta[[nm]]
    x$data[[nm]][osumat] <- NA
    x$meta$missing_codes[[nm]] <- unique(c(x$meta$missing_codes[[nm]], koodikartta[[nm]]))
  }

  x
}
