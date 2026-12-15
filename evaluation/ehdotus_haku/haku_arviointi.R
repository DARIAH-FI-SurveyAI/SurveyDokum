# =============================================================================
# Hakulaadun mittaus (EI kutsu kielimallia; vain haku). Aja PAPERI-projektissa.
#
# Tila: ajettu artikkelia varten. Ei muuta pakettia eikä RAG-varastoa; vain lukee.
# Aja tuoreessa R-istunnossa (DuckDB-yhteysongelma).
#
# Kysymys: palauttaako haku muuttujalle sen omaa dokumentaatiota? Vertailtavat
# strategiat (jokaisella palautetaan enintään 2 pätkää, kuten arvioinnissa):
#   nykyinen    = ragnar_retrieve("nimi - label", top_k = 2)   [sd_retrieve_context]
#   nimi        = ragnar_retrieve("nimi", top_k = 2)
#   bm25_nimi   = ragnar_retrieve_bm25("nimi", top_k = 2)
#   suodatus    = haetaan top_k = 10 ("nimi - label"), pidetään vain pätkät, joissa
#                 muuttujan nimi esiintyy sanana; otetaan ensimmäiset 2
#   suodatus_a7 = kuten suodatus, mutta A7-liitteen (muuttujakuvaukset) pätkät ensin
#
# Mittarit (ei kielimallia; ne ovat KARKEITA lähimittareita):
#   nimi_osuma    = jokin palautetuista pätkistä sisältää muuttujan nimen sanana
#   kysymys_osuma = nimen jälkeen 500 merkin sisällä esiintyy sana "Question"
#                   (A7-liitteen kuvauksessa kysymysteksti)
# Huom: kansallisissa kyselylomakkeissa muuttujilla on kohtakoodi (esim. B6),
# ei muuttujanimeä, joten nämä mittarit koskevat lähinnä A7-liitettä.
# =============================================================================
devtools::load_all("path/to/SurveyDokum")   # MUOKKAA: paketin polku
library(ragnar)

STORE_POLKU <- "path/to/ess11_prototyyppi.ragnar.duckdb"   # MUOKKAA: RAG-tietokannan polku
KANSIO <- "tulokset_haku"
dir.create(KANSIO, showWarnings = FALSE)

muuttujat <- read.csv("ESS11_muuttujat.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
load("ESS11_FI.Rda")
aineisto <- SurveyDokum:::new_sd_data(ESS11_FI[muuttujat$muuttuja])
nimet <- setdiff(muuttujat$muuttuja, "idno")
labelit <- vapply(nimet, function(nm) { l <- aineisto$meta$labels[[nm]]; if (is.null(l)) "" else l }, "")

store <- ragnar_store_connect(STORE_POLKU)

sanana <- function(nimi) paste0("(?<![[:alnum:]_])", nimi, "(?![[:alnum:]_])")
sisaltaa_nimen <- function(teksti, nimi) grepl(sanana(nimi), teksti, perl = TRUE)
kysymys_nimen_jalkeen <- function(teksti, nimi) {
  p <- regexpr(sanana(nimi), teksti, perl = TRUE)
  if (p < 0) return(FALSE)
  grepl("Question", substr(teksti, p, p + 500), fixed = TRUE)
}
turvallinen <- function(expr) tryCatch(expr, error = function(e) NULL)

hae <- list(
  nykyinen = function(nm, lab) ragnar_retrieve(store, if (nzchar(lab)) paste(nm, "-", lab) else nm, top_k = 2),
  nimi     = function(nm, lab) ragnar_retrieve(store, nm, top_k = 2),
  bm25_nimi = function(nm, lab) ragnar_retrieve_bm25(store, nm, top_k = 2),
  suodatus = function(nm, lab) {
    h <- ragnar_retrieve(store, if (nzchar(lab)) paste(nm, "-", lab) else nm, top_k = 10)
    h <- h[sisaltaa_nimen(h$text, nm), , drop = FALSE]
    head(h, 2)
  },
  suodatus_a7 = function(nm, lab) {
    h <- ragnar_retrieve(store, if (nzchar(lab)) paste(nm, "-", lab) else nm, top_k = 10)
    h <- h[sisaltaa_nimen(h$text, nm), , drop = FALSE]
    a7 <- grepl("a7", basename(as.character(h$origin)), ignore.case = TRUE)
    head(h[order(!a7), , drop = FALSE], 2)
  }
)

rivit <- list(); otos <- character()
for (nm in nimet) {
  lab <- labelit[[nm]]
  for (strat in names(hae)) {
    h <- turvallinen(hae[[strat]](nm, lab))
    n <- if (is.null(h)) NA_integer_ else nrow(h)
    texts <- if (is.null(h) || n == 0) character(0) else h$text
    rivit[[length(rivit) + 1]] <- data.frame(
      muuttuja = nm, strategia = strat, osumia = n,
      nimi_osuma = any(vapply(texts, sisaltaa_nimen, logical(1), nimi = nm)),
      kysymys_osuma = any(vapply(texts, kysymys_nimen_jalkeen, logical(1), nimi = nm)),
      lahteet = paste(unique(basename(as.character(if (is.null(h)) character(0) else h$origin))), collapse = "; "),
      merkkeja = sum(nchar(texts)), stringsAsFactors = FALSE)
    if (nm %in% head(nimet, 8) && strat %in% c("nykyinen", "suodatus_a7") && length(texts)) {
      otos <- c(otos, sprintf("\n===== %s | %s =====", nm, strat),
                vapply(seq_along(texts), function(i) sprintf("--- osuma %d (%s) ---\n%s", i,
                        basename(as.character(h$origin[i])), substr(texts[i], 1, 700)), ""))
    }
  }
  message("valmis: ", nm)
}
tulos <- do.call(rbind, rivit)
write.csv(tulos, file.path(KANSIO, "haku_vertailu_muuttujittain.csv"), row.names = FALSE)
writeLines(otos, file.path(KANSIO, "haku_otos_tarkistettavaksi.txt"), useBytes = TRUE)

yht <- do.call(rbind, lapply(split(tulos, tulos$strategia), function(d) data.frame(
  strategia = d$strategia[1], muuttujia = nrow(d),
  nimi_osuma = sum(d$nimi_osuma), kysymys_osuma = sum(d$kysymys_osuma),
  osuus_nimi = round(mean(d$nimi_osuma), 2), osuus_kysymys = round(mean(d$kysymys_osuma), 2),
  keskim_osumia = round(mean(d$osumia, na.rm = TRUE), 2), keskim_merkkeja = round(mean(d$merkkeja)))))
write.csv(yht, file.path(KANSIO, "haku_vertailu_yhteenveto.csv"), row.names = FALSE)
print(yht, row.names = FALSE)
message("Valmis. Tulokset kansiossa ", KANSIO, ". Lue myös haku_otos_tarkistettavaksi.txt.")
