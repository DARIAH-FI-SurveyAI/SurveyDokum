#' Retrieve RAG background context for a dataset's variables
#'
#' For each variable in `x`, searches `store` (a connected ragnar
#' `RagnarStore`, e.g. via `ragnar::ragnar_store_connect()`, built from
#' your own reference material) using the variable's name and label as
#' the query, and formats the retrieved chunks into a text block citing
#' their source. Meant to be passed as the `context` argument to
#' `sd_build_prompt()` / `sd_build_roxygen_prompt()`, or simply via the
#' `store` argument of `sd_document()` / `sd_generate_roxygen()`, which
#' call this automatically.
#'
#' RAG support in SurveyDokum is deliberately a thin, optional layer:
#' this function only *consumes* a store you have already built with
#' \pkg{ragnar} from whatever reference material you choose (survey
#' methodology glossaries, controlled vocabularies, prior codebooks,
#' house style guides, ...) -- SurveyDokum does not build or ship one
#' for you. See the "Using RAG with SurveyDokum" vignette for a
#' worked-through recipe with \pkg{ragnar}.
#'
#' @param x An `sd_data` object (see `sd_read()`) or an already-computed
#'   `sd_summary` object (see `sd_summarise()`).
#' @param store A connected ragnar `RagnarStore` (see
#'   `ragnar::ragnar_store_connect()` / `ragnar::ragnar_store_create()`),
#'   or `NULL` (the default) to skip retrieval entirely and return
#'   `NULL` -- this is what lets `store` stay an optional argument
#'   throughout the rest of the package.
#' @param top_k Number of chunks retrieved per variable (with
#'   `own_entry = TRUE`: number of entries kept per variable).
#' @param max_chars Truncates each retrieved chunk or entry to this many
#'   characters before including it, so a handful of long reference
#'   entries don't dominate the prompt. `NULL` (the default) means 600
#'   characters, or 1500 when `own_entry = TRUE`.
#' @param own_entry Logical. Reference documents such as codebook
#'   appendices put the entries of many variables into one chunk, and a
#'   chunk cut to its first `max_chars` characters then often holds the
#'   *neighbouring* variable's entry. With `own_entry = TRUE`, each
#'   retrieved chunk is searched for the line that starts the variable's
#'   own entry (`entry_start`), and only the text from there up to the
#'   next entry heading (`entry_end`) is used; chunks that do not hold
#'   the variable's entry are dropped. `FALSE` (the default) keeps the
#'   earlier behaviour.
#' @param top_k_search With `own_entry = TRUE`, how many chunks are
#'   retrieved and searched for each variable's entry (the entries are
#'   then cut down to `top_k`).
#' @param entry_start,entry_end Perl-style regular expressions used when
#'   `own_entry = TRUE`. `entry_start` must contain `\%s`, which is
#'   replaced by the (regex-escaped) variable name; the default matches a
#'   line starting `name - ` (the layout of ESS codebook appendices).
#'   `entry_end` matches the start of the next entry, the default being
#'   a line starting `othername - Capital`.
#' @param skip_empty Logical. If `TRUE` (the default), no background
#'   material is retrieved for variables that have no valid values in
#'   the data (all missing). For such a variable the computed summary
#'   says there is nothing to describe, and reference material about the
#'   variable's *possible* codes would make a model describe values the
#'   data do not contain. The rule is applied in code, not in the prompt.
#'
#' @return A single character string formatted for inclusion in a
#'   prompt (one bullet per retrieved chunk, source in parentheses), or
#'   `NULL` if `store` is `NULL` or nothing was retrieved.
#' @export
#'
#' @examples
#' \dontrun{
#' store <- ragnar::ragnar_store_connect("oma_rag_store.ragnar.duckdb")
#' aineisto <- sd_read("survey_data.csv")
#' tausta <- sd_retrieve_context(aineisto, store)
#' cat(tausta)
#'
#' # Kaytossa sd_generate_roxygen()/sd_document() kautta:
#' sd_generate_roxygen(aineisto, "survey_data", store = store)
#' }
sd_retrieve_context <- function(x, store = NULL, top_k = 2, max_chars = NULL,
                                own_entry = FALSE, top_k_search = 10,
                                entry_start = "(?m)^\\s*%s - ",
                                entry_end = "\\n\\s*[A-Za-z][A-Za-z0-9_.]* - [A-Z]",
                                skip_empty = TRUE) {
  if (is.null(store)) {
    return(NULL)
  }
  if (!requireNamespace("ragnar", quietly = TRUE)) {
    stop(
      "Tama toiminto vaatii ragnar-paketin: install.packages(\"ragnar\")",
      call. = FALSE
    )
  }
  if (is.null(max_chars)) {
    max_chars <- if (isTRUE(own_entry)) 1500 else 600
  }

  if (is_sd_data(x)) {
    nimet <- names(x$data)
    labelit <- vapply(nimet, function(nm) {
      l <- x$meta$labels[[nm]]
      if (is.null(l)) "" else l
    }, character(1))
    tyhja <- vapply(nimet, function(nm) all(is.na(x$data[[nm]])), logical(1))
  } else if (inherits(x, "sd_summary")) {
    nimet <- vapply(x$variables, function(v) v$name, character(1))
    labelit <- vapply(x$variables, function(v) {
      if (is.null(v$label)) "" else v$label
    }, character(1))
    tyhja <- vapply(x$variables, function(v) {
      !is.null(v$n_valid) && v$n_valid == 0
    }, logical(1))
  } else {
    stop(
      "`x` pitaa olla sd_data- tai sd_summary-olio (ks. sd_read(), sd_summarise()).",
      call. = FALSE
    )
  }

  if (isTRUE(skip_empty) && length(nimet) > 0) {
    nimet <- nimet[!tyhja]
    labelit <- labelit[!tyhja]
  }

  if (length(nimet) == 0) {
    return(NULL)
  }

  kyselyt <- ifelse(nzchar(labelit), paste(nimet, "-", labelit), nimet)

  if (isTRUE(own_entry)) {
    rivit <- unlist(Map(
      function(nm, kysely) {
        sd_own_entries_(
          store, nm, kysely, top_k = top_k, top_k_search = top_k_search,
          max_chars = max_chars, entry_start = entry_start, entry_end = entry_end
        )
      },
      nimet, kyselyt
    ), use.names = FALSE)
    if (length(rivit) == 0) {
      return(NULL)
    }
    return(paste(unique(rivit), collapse = "\n\n"))
  }

  osumat <- lapply(kyselyt, function(kysely) {
    tryCatch(
      ragnar::ragnar_retrieve(store, kysely, top_k = top_k),
      error = function(e) {
        warning(
          "RAG-haku epaonnistui kyselylla \"", kysely, "\": ",
          conditionMessage(e),
          call. = FALSE
        )
        NULL
      }
    )
  })
  osumat <- do.call(rbind, osumat)

  if (is.null(osumat) || nrow(osumat) == 0) {
    return(NULL)
  }

  # Sama chunk voi osua usean muuttujan kyselyyn -- nayta vain kerran.
  osumat <- osumat[!duplicated(osumat$text), , drop = FALSE]

  rivit <- sprintf(
    "- (%s) %s",
    basename(as.character(osumat$origin)),
    substr(trimws(osumat$text), 1, max_chars)
  )
  paste(rivit, collapse = "\n\n")
}

# Hakee muuttujan oman merkinnan: pyytaa top_k_search chunkia, etsii
# chunkista rivin, jolta merkinta alkaa, ja ottaa tekstin sielta seuraavan
# merkinnan otsikkoon asti. Palauttaa merkitsemattoman character-vektorin
# (tyhja, jos merkintaa ei loydy).
sd_own_entries_ <- function(store, nimi, kysely, top_k, top_k_search,
                            max_chars, entry_start, entry_end) {
  haku <- tryCatch(
    ragnar::ragnar_retrieve(store, kysely, top_k = top_k_search),
    error = function(e) {
      warning(
        "RAG-haku epaonnistui kyselylla \"", kysely, "\": ",
        conditionMessage(e),
        call. = FALSE
      )
      NULL
    }
  )
  if (is.null(haku) || nrow(haku) == 0) {
    return(character(0))
  }
  alku <- sprintf(entry_start, gsub("([][{}()+*^$|\\\\?.])", "\\\\\\1", nimi))
  merkinnat <- vapply(seq_len(nrow(haku)), function(i) {
    teksti <- haku$text[i]
    p <- regexpr(alku, teksti, perl = TRUE)
    if (p < 0) {
      return(NA_character_)
    }
    # Alkutyhjat pois, jottei merkinnan oma otsikko osu "seuraavana" otsikkona.
    loppu <- sub("^\\s+", "", substring(teksti, p))
    m <- gregexpr(entry_end, loppu, perl = TRUE)[[1]]
    raja <- if (m[1] > 0) m[1] - 1 else nchar(loppu)
    sprintf(
      "- (%s) %s",
      basename(as.character(haku$origin[i])),
      trimws(substr(loppu, 1, min(raja, max_chars)))
    )
  }, character(1))
  utils::head(unique(merkinnat[!is.na(merkinnat)]), top_k)
}
