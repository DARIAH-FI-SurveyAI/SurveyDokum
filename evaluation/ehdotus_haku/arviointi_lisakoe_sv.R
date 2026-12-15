# =============================================================================
# Lisäkoe D (ruotsi): kuten arviointi_lisakoe_paketti.R, mutta tekstit kirjoitetaan RUOTSIKSI
# (KIELET <- "sv", molemmat ehdot). Tulokset kansioon tulokset_lisakoe_sv.
# Huom: laskettu yhteenveto (format(yhteenveto)) on suomenkielinen, joten malli lukee
# suomenkielisen yhteenvedon ja kirjoittaa ruotsia. Haettu konteksti on A7-liitteen
# englanninkielinen merkintä; ruotsinkielistä lomaketta ei haeta (ks. README/muistiinpanot).
# Lisäkoe C (pakettihaku): kuten arviointi_lisakoe_ikkuna.R, mutta konteksti haetaan
# paketin omalla funktiolla sd_retrieve_context(own_entry = TRUE, skip_empty = TRUE)
# (vain RAG-ehto). Tulokset kansioon tulokset_lisakoe_paketti.
# Savutesti prtvtdat-tapaukselle: MUUTTUJAT_VALINTA <- c("prtvtdat", "trstprl", "rlgblg")
# Lisäkoe: muuttujakohtainen generointi + laajennettu yhteenveto (ESS11 FI)
#
# Tila: ajettu artikkelia varten. Aja ensin savutesti (ks. alla), sitten koko ajo.
#
# Miksi: ensimmäisessä arvioinnissa (koko dokumentaatio yhdellä kehotteella)
#   - RAG-ajoissa malli kuvasi vain 12-18 muuttujaa 44:stä,
#   - haettua kontekstia ei käytetty ja osa siitä oli epäolennaista
#     (esim. Ukrainan painotusmaininta),
#   - tukemattomat luvut olivat lähes aina mallin itse laskemia prosentteja.
# Tässä: (a) yksi muuttuja per kutsu, jolloin kehote on lyhyt ja kontekstina
# on vain kyseisen muuttujan haetut pätkät, (b) yhteenvedossa ovat valmiit
# prosentit ja arvoselitteet (sd_summarise(enrich = TRUE)).
#
# Edellytys: SurveyDokumin summarise.R on päivitetty (sd_summarise(x, enrich))
#   ja paketti on ladattu uudelleen (devtools::document(); load_all()).
# Käynnistä R uudelleen ennen ajoa. Malli: gemma3-12b-16k (Ollama).
# Savutesti: MUUTTUJAT_RAJAUS <- 3; KIELET <- "fi"; EHDOT <- c("ei_rag","rag")
# =============================================================================
devtools::load_all("path/to/SurveyDokum")   # MUOKKAA: paketin polku
library(ellmer)

# --- Asetukset -----------------------------------------------------------------
MALLI       <- "gemma3-12b-16k"
KIELET      <- c("sv")
EHDOT       <- c("ei_rag", "rag")
N_AJOT      <- 1
LAMPOTILA   <- 0.3
NUM_CTX     <- 16384
#NUM_CTX <- 4096
SIEMEN      <- 2026
TOP_K       <- 2
STORE_POLKU <- "path/to/ess11_prototyyppi.ragnar.duckdb"   # MUOKKAA: RAG-tietokannan polku
KANSIO      <- "tulokset_lisakoe_sv"
MUUTTUJAT_RAJAUS  <- NA            # esim. 3 = vain kolme ensimmäistä (savutesti)
MUUTTUJAT_VALINTA <- NULL          # esim. c("prtvtdat", "trstprl", "rlgblg") savutestiin
# Savutesti: MUUTTUJAT_VALINTA <- c("trstprl", "rlgblg", "gndr"); sitten NULL
#MUUTTUJAT_VALINTA <- c("trstprl", "rlgblg", "gndr")

dir.create(KANSIO, showWarnings = FALSE)
options(ellmer_timeout_s = 3600)

stopifnot("Päivitä ensin summarise.R (puuttuu argumentti enrich)" =
            "enrich" %in% names(formals(sd_summarise)),
          "Päivitä ensin rag.R (puuttuu own_entry/skip_empty)" =
            all(c("own_entry", "skip_empty") %in% names(formals(sd_retrieve_context))))

# --- Yhteiset apufunktiot samasta lähteestä kuin ensimmäinen arviointi -----
# (ei ajeta koko skriptiä, vain funktiomäärittelyt: luokittelu pysyy samana)
.lahde <- parse("arviointi_ESS11.R", encoding = "UTF-8")
for (e in .lahde) {
  if (is.call(e) && identical(e[[1]], as.name("<-")) && is.name(e[[2]]) &&
      as.character(e[[2]]) %in% c("kirjoita", "lue", "poimi_luvut",
                                  "luokittele_luvut", "johdetut_luvut")) eval(e)
}

# --- Aineisto ja yhteenveto ------------------------------------------------------
muuttujat <- read.csv("ESS11_muuttujat.csv", stringsAsFactors = FALSE, encoding = "UTF-8")
load("ESS11_FI.Rda")
aineisto <- SurveyDokum:::new_sd_data(ESS11_FI[muuttujat$muuttuja])
aineisto$data <- haven::zap_labels(haven::zap_label(aineisto$data))   # labelit jo metassa
aineisto <- SurveyDokum:::sd_detect_roles(aineisto)
yhteenveto <- sd_summarise(aineisto, enrich = TRUE)
kirjoita(format(yhteenveto), file.path(KANSIO, "yhteenveto_laajennettu.txt"))

roolit <- unlist(aineisto$meta$roles)
MUUTTUJAT <- names(yhteenveto$variables)
MUUTTUJAT <- MUUTTUJAT[unname(roolit[MUUTTUJAT]) != "id"]   # tunnisteesta ei ole mitään sanottavaa
if (!is.null(MUUTTUJAT_VALINTA)) MUUTTUJAT <- intersect(MUUTTUJAT_VALINTA, MUUTTUJAT)
if (!is.na(MUUTTUJAT_RAJAUS)) MUUTTUJAT <- head(MUUTTUJAT, MUUTTUJAT_RAJAUS)

osayhteenveto <- function(nm) {
  structure(list(variables = yhteenveto$variables[nm], paradata = yhteenveto$paradata,
                 enriched = yhteenveto$enriched), class = "sd_summary")
}

# --- Kehotteet -------------------------------------------------------------------
JARJ_KEHOTE <- list(
  fi = paste("Olet asiantuntija kyselytutkimusdatan dokumentoinnissa.",
             "Kirjoitat selkeitä, ammattimaisia dokumentaatioita suomeksi.",
             "Käytät sinulle annettuja tilastotietoja sellaisenaan",
             "\u2014 älä keksi uusia lukuja."),
  en = paste("You are an expert in survey research data documentation.",
             "You write clear, professional documentation in English.",
             "You use the statistics given to you as-is",
             "-- you do not invent new figures."),
  sv = paste("Du är expert på dokumentation av enkätforskningsdata.",
             "Du skriver tydlig, professionell dokumentation på svenska.",
             "Du använder den statistik du får som den är",
             "-- du hittar inte på nya siffror.")
)
OHJE <- list(
  fi = paste0(
    "Alla on tilastot yhdestä kyselyaineiston muuttujasta. Kirjoita siitä lyhyt (2-4 virkettä) ",
    "ammattimainen kuvaus suomeksi: mitä muuttuja mittaa, mitkä ovat vastausvaihtoehdot ja ",
    "jakauma sekä puuttuvien arvojen määrä.\n",
    "Käytä VAIN annettuja tilastoja ja arvoselitteitä: älä laske uusia lukuja äläkä keksi ",
    "selitteitä koodeille, joille niitä ei ole annettu.\n",
    "Jos taustamateriaali sisältää tämän muuttujan virallisen kysymyssanamuodon, käytä sitä ",
    "kuvaamaan, mitä kysytään. Ohita taustamateriaali, joka koskee muita muuttujia tai muita maita."),
  en = paste0(
    "Below are statistics for one variable of a survey dataset. Write a short (2-4 sentences) ",
    "professional description of it in English: what it measures, the response options and ",
    "their distribution, and the number of missing values.\n",
    "Use ONLY the statistics and value labels provided: do not compute new figures and do not ",
    "invent labels for codes that have none.\n",
    "If the background material contains the official question wording of this variable, use it ",
    "to describe what is asked. Ignore background material about other variables or other countries."),
  sv = paste0(
    "Nedan finns statistik för en variabel i ett enkätdataset. Skriv en kort (2-4 meningar) ",
    "professionell beskrivning på svenska: vad variabeln mäter, vilka svarsalternativ som finns ",
    "och hur de fördelar sig samt antalet saknade värden.\n",
    "Använd ENDAST den statistik och de värdeetiketter som getts: räkna inte ut nya tal och ",
    "hitta inte på etiketter för koder som saknar sådana.\n",
    "Om bakgrundsmaterialet innehåller den officiella frågeformuleringen för denna variabel, ",
    "använd den för att beskriva vad som frågas. Bortse från bakgrundsmaterial som gäller ",
    "andra variabler eller andra länder.")
)

store <- ragnar::ragnar_store_connect(STORE_POLKU)   # hakua tarvitaan myös ei_rag-ehdon vertailuun

# --- Ajo ------------------------------------------------------------------------
ajoloki <- file.path(KANSIO, "ajoloki.csv")
ruudukko <- expand.grid(kieli = KIELET, ehto = EHDOT, ajo = seq_len(N_AJOT),
                        stringsAsFactors = FALSE)
kaikkia <- nrow(ruudukko) * length(MUUTTUJAT); tehty <- 0; t_alku <- Sys.time()

for (i in seq_len(nrow(ruudukko))) {
  kieli <- ruudukko$kieli[i]; ehto <- ruudukko$ehto[i]; ajo <- ruudukko$ajo[i]
  for (nm in MUUTTUJAT) {
    id <- sprintf("%s_%s_ajo%d__%s", kieli, ehto, ajo, nm)
    polku <- file.path(KANSIO, paste0("v_", id, ".txt"))
    tehty <- tehty + 1
    if (file.exists(polku)) next
    osa <- osayhteenveto(nm)
    konteksti_ref <- sd_retrieve_context(osa, store, top_k = TOP_K,
                                         own_entry = TRUE, skip_empty = TRUE)   # aina talteen
    konteksti <- if (ehto == "rag") konteksti_ref else NULL
    kehote <- sd_build_prompt(osa, instructions = OHJE[[kieli]], language = kieli, context = konteksti)

    chat <- ellmer::chat_ollama(system_prompt = JARJ_KEHOTE[[kieli]], model = MALLI,
              params = ellmer::params(temperature = LAMPOTILA, seed = SIEMEN + ajo, num_ctx = NUM_CTX))
    t0 <- Sys.time()
    teksti <- chat$chat(kehote, echo = "none")
    sek <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
    tok <- tryCatch(chat$get_tokens(), error = function(e) NULL)
    tok_in  <- if (!is.null(tok) && "input"  %in% names(tok)) sum(tok$input,  na.rm = TRUE) else NA
    tok_out <- if (!is.null(tok) && "output" %in% names(tok)) sum(tok$output, na.rm = TRUE) else NA

    kirjoita(kehote, file.path(KANSIO, paste0("kehote_", id, ".txt")))
    kirjoita(konteksti_ref, file.path(KANSIO, paste0("konteksti_ref_", id, ".txt")))
    kirjoita(teksti, polku)
    rivi <- data.frame(id = id, kieli = kieli, ehto = ehto, ajo = ajo, muuttuja = nm,
                       rooli = unname(roolit[nm]), kehote_merkkeja = nchar(kehote),
                       konteksti_merkkeja = if (is.null(konteksti)) 0L else nchar(konteksti),
                       tokenit_sisaan = tok_in, tokenit_ulos = tok_out, sekuntia = round(sek))
    write.table(rivi, ajoloki, sep = ",", row.names = FALSE,
                col.names = !file.exists(ajoloki), append = file.exists(ajoloki))
    kulunut <- as.numeric(difftime(Sys.time(), t_alku, units = "mins"))
    message(sprintf("%d/%d  %s  (%.0f s; kulunut %.0f min, arvio jäljellä %.0f min)",
                    tehty, kaikkia, id, sek, kulunut, kulunut / tehty * (kaikkia - tehty)))
  }
}

kirjoita(c(tryCatch(system2("ollama", "list", stdout = TRUE), error = function(e) "ollama list ei onnistunut"),
           "", capture.output(sessionInfo())), file.path(KANSIO, "istunto.txt"))

# --- Mittarit ---------------------------------------------------------------------
sanat <- function(x) { x <- tolower(paste(x, collapse = " ")); x <- gsub("[^\\p{L}\\p{N}]+", " ", x, perl = TRUE)
                       s <- strsplit(trimws(x), " +")[[1]]; s[nzchar(s)] }
ngr <- function(s, n = 4) if (length(s) < n) character(0) else
  unique(vapply(seq_len(length(s) - n + 1), function(i) paste(s[i:(i + n - 1)], collapse = " "), ""))

loki <- read.csv(ajoloki, stringsAsFactors = FALSE)
rivit <- lapply(seq_len(nrow(loki)), function(k) {
  r <- loki[k, ]
  osa <- osayhteenveto(r$muuttuja)
  vastaus   <- lue(file.path(KANSIO, paste0("v_", r$id, ".txt")))
  kehote    <- lue(file.path(KANSIO, paste0("kehote_", r$id, ".txt")))
  konteksti <- lue(file.path(KANSIO, paste0("konteksti_ref_", r$id, ".txt")))
  v <- luokittele_luvut(vastaus, format(osa), johdetut_luvut(osa), if (r$ehto == "rag") konteksti else "")
  if (nrow(v) > 0) { v$id <- r$id; v$muuttuja <- r$muuttuja
    v$ymparisto <- vapply(v$token, function(t) { p <- regexpr(t, vastaus, fixed = TRUE)
                          substr(vastaus, max(1, p - 40), p + nchar(t) + 40) }, character(1)) }
  # "uusi teksti" = sanajonot, joita ei ole kehotteessa ilman kontekstia; konteksti poistetaan kehotteesta
  pohja <- if (r$ehto == "rag") sub("TAUSTA-AINEISTO.*?TILASTOTIEDOT:", "TILASTOTIEDOT:", kehote) else kehote
  pohja <- sub("BACKGROUND MATERIAL.*?STATISTICS:", "STATISTICS:", pohja)
  pohja <- sub("BAKGRUNDSMATERIAL.*?STATISTIK:", "STATISTIK:", pohja)
  uudet <- setdiff(ngr(sanat(vastaus)), ngr(sanat(pohja)))
  rx <- paste0("(?<![[:alnum:]_])", r$muuttuja, "(?![[:alnum:]_])")
  m <- data.frame(id = r$id, kieli = r$kieli, ehto = r$ehto, ajo = r$ajo, muuttuja = r$muuttuja,
                  rooli = r$rooli, sanoja = length(sanat(vastaus)), lukuja = nrow(v),
                  tukematon = sum(v$luokka == "tukematon"),
                  uusia_ngrammeja = length(uudet),
                  osuus_kontekstista = if (length(uudet)) mean(uudet %in% ngr(sanat(konteksti))) else NA,
                  konteksti_sisaltaa_muuttujan = grepl(rx, konteksti, perl = TRUE),
                  toisen_maan_maininta = grepl("Ukrain", vastaus))
  list(m = m, v = v)
})
mm <- do.call(rbind, lapply(rivit, `[[`, "m"))
vv <- do.call(rbind, Filter(function(x) nrow(x) > 0, lapply(rivit, `[[`, "v")))
write.csv(mm, file.path(KANSIO, "lisakoe_muuttujittain.csv"), row.names = FALSE)
if (!is.null(vv)) write.csv(vv[vv$luokka == "tukematon", ], file.path(KANSIO, "lisakoe_luvut_tarkistus.csv"), row.names = FALSE)

ehd <- aggregate(cbind(sanoja, lukuja, tukematon, toisen_maan_maininta, konteksti_sisaltaa_muuttujan) ~ kieli + ehto,
                 data = mm, FUN = sum)
ehd$muuttujia <- as.vector(table(paste(mm$kieli, mm$ehto))[paste(ehd$kieli, ehd$ehto)])
ehd$osuus_tukematon <- round(ehd$tukematon / ehd$lukuja, 3)
ehd$osuus_kontekstista_ka <- round(tapply(mm$osuus_kontekstista, paste(mm$kieli, mm$ehto), mean, na.rm = TRUE)[paste(ehd$kieli, ehd$ehto)], 4)
write.csv(ehd, file.path(KANSIO, "lisakoe_ehdoittain.csv"), row.names = FALSE)
print(ehd)
message("Valmis. Tulokset kansiossa ", KANSIO)
