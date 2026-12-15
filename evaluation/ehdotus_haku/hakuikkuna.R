# Ehdotus: haku, joka poimii VAIN kyseisen muuttujan oman merkinnän haetusta pätkästä.
#
# Syy: hakumittaus (tulokset_haku) osoitti, että nykyinen haku löytää oikean pätkän
# kaikille 43 muuttujalle (nimi_osuma 43/43), mutta pätkä sisältää useita muuttujien
# merkintöjä, ja sd_retrieve_context() leikkaa jokaisen pätkän ALUSTA 600 merkkiä
# (max_chars = 600): näin malli saa usein vain edellisen muuttujan merkinnän.
#
# Tämä funktio: (1) hakee top_k_haku pätkää kyselyllä "nimi - label", (2) etsii
# pätkästä rivin "nimi - ..." ja ottaa tekstin sieltä seuraavan muuttujan otsikkoon
# asti (enintään max_chars), (3) palauttaa enintään top_k merkintää. Ei kielimallia.
# EI VIELÄ AJETTU. Rajoitus: merkintä voi katketa pätkän loppuun.

konteksti_ikkuna <- function(x, store, top_k_haku = 10, top_k = 2, max_chars = 1500) {
  stopifnot(inherits(x, "sd_summary"))
  nimet <- vapply(x$variables, function(v) v$name, "")
  labelit <- vapply(x$variables, function(v) if (is.null(v$label)) "" else v$label, "")
  seuraava_otsikko <- "\n\\s*[a-z][a-z0-9]* - [A-Z]"

  poimi <- function(nm, lab) {
    kysely <- if (nzchar(lab)) paste(nm, "-", lab) else nm
    h <- tryCatch(ragnar::ragnar_retrieve(store, kysely, top_k = top_k_haku),
                  error = function(e) NULL)
    if (is.null(h) || nrow(h) == 0) return(character(0))
    alku <- paste0("(?m)^\\s*", nm, " - ")
    merkinnat <- vapply(seq_len(nrow(h)), function(i) {
      t <- h$text[i]
      p <- regexpr(alku, t, perl = TRUE)
      if (p < 0) return(NA_character_)
      loppu_teksti <- sub("^\\s+", "", substring(t, p))   # alkutyhjät pois, ettei oma otsikko osu "seuraavana" otsikkona
      m <- gregexpr(seuraava_otsikko, loppu_teksti, perl = TRUE)[[1]]
      raja <- if (m[1] > 0) m[1] - 1 else nchar(loppu_teksti)
      lahde <- basename(as.character(h$origin[i]))
      sprintf("- (%s) %s", lahde, trimws(substr(loppu_teksti, 1, min(raja, max_chars))))
    }, character(1))
    head(unique(merkinnat[!is.na(merkinnat)]), top_k)
  }
  kaikki <- unlist(Map(poimi, nimet, labelit), use.names = FALSE)
  if (length(kaikki) == 0) return(NULL)
  paste(unique(kaikki), collapse = "\n\n")
}
