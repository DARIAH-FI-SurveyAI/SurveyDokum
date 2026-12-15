# ============================================================
# RAG-prototyyppi SurveyDokumia varten: ragnar + ESS11-aineisto
# ============================================================
# Tarkoitus: testata ragnar-paketin koko putkea (PDF -> markdown ->
# chunkit -> tietovarasto -> haku) muutamalla ESS Round 11 -dokumentilla,
# ennen kuin haku kytketään SurveyDokumin Ollama-agenttiin.
#
# AJA TAMA SKRIPTI RSTUDIOSSA TALLA KONEELLA (ei pilvessa) - tarvitsee
# paikallisen R:n ja paikallisen Ollama-palvelimen.
#
# --- Ennakkovaatimukset (aja kerran ennen skriptia) --------------------
# install.packages("ragnar")     # CRAN; tuo mukanaan mm. duckdb-riippuvuuden
# install.packages("pdftools")   # varavaihtoehto PDF-lukuun, ks. alla
#
# Ollama-terminaalissa (tai komentoriviltä):
#   ollama pull embeddinggemma:300m
#   # varmista etta Ollama-palvelin on kaynnissa (oletusosoite
#   # http://localhost:11434) - jos kaytat toista embedding-mallia,
#   # vaihda "model ="-rivi alla vastaavaksi.

library(ragnar)

# --- 0. PDF -> Markdown: kaksi vaihtoehtoa ---------------------------------
# VAIHTOEHTO A (ragnarin oma read_as_markdown()): kayttaa MarkItDownia,
#   joka lataa erillisen Python-ymparistoen (uv:n kautta) ensimmaisella
#   kaytolla. Tuottaa parhaan tuloksen (sailyttaa otsikkorakenteen), mutta
#   kaatui Windowsilla Python-moduulin lataukseen (todennakoisesti
#   Windowsin/virustorjunnan estama natiivikirjasto, esim. onnxruntime).
#
# VAIHTOEHTO B (varavaihtoehto, pdftools): ei tarvitse erillista Python-
#   ymparistoa lainkaan, koska pdftools tulee valmiiksi kaannettyna R-paketin
#   mukana. Tuottaa raakaa tekstia sivu kerrallaan (ei otsikkorakennetta),
#   mutta riittaa hyvin protoiluun ja koko ragnar-putken testaamiseen.
use_markitdown <- FALSE

# Poistaa toistuvat sivun ylä-/alatunnisteet (esim. "European Social Survey",
# dokumentin nimi, versiotieto) seka pelkat sivunumerorivit, jotka muuten
# paatyisivat kohinana chunkkien tekstiin. Toimii yleisesti, koska se ei
# etsi tiettya tekstia vaan riveja jotka TOISTUVAT samanlaisina useimpien
# sivujen alussa/lopussa.
strip_repeated_headers_footers <- function(pages, n_lines = 2, threshold = 0.5, prefix_len = 30) {
  split_pages <- strsplit(pages, "\n")
  n <- length(split_pages)

  get_candidates <- function(lines) {
    lines <- trimws(lines)
    lines <- lines[lines != ""]
    if (length(lines) == 0) return(character())
    unique(c(utils::head(lines, n_lines), utils::tail(lines, n_lines)))
  }
  candidate_lines <- unlist(lapply(split_pages, get_candidates))

  # Tapaus A: koko rivi toistuu identtisena (esim. lyhyt tunniste/sivunumero)
  line_counts <- table(candidate_lines)
  repeated_lines <- names(line_counts[line_counts >= threshold * n])

  # Tapaus B: rivin ALKUOSA (esim. "Codebook ESS11 - integrated file, edition
  # 4.1") toistuu, vaikka loppuosa vaihtelee osioittain (esim. "Main data
  # variables" vs. jokin muu osion nimi). Naita ei koko-rivi-vertailu loyda.
  prefixes <- substr(candidate_lines, 1, prefix_len)
  prefixes <- prefixes[nchar(trimws(prefixes)) >= 10]
  prefix_counts <- table(prefixes)
  repeated_prefixes <- names(prefix_counts[prefix_counts >= threshold * n])

  vapply(split_pages, function(lines) {
    trimmed <- trimws(lines)
    keep <- !trimmed %in% repeated_lines
    if (length(repeated_prefixes) > 0) {
      keep <- keep & !(substr(trimmed, 1, prefix_len) %in% repeated_prefixes)
    }
    # pelkat sivunumerorivit, esim "12", "Page 12", "12/48", "2 of 551"
    keep <- keep & !grepl("^(page\\s*)?[0-9]{1,4}(\\s*(/|of)\\s*[0-9]{1,4})?$", trimmed, ignore.case = TRUE)
    paste(lines[keep], collapse = "\n")
  }, character(1))
}

read_pdf_fallback <- function(path) {
  pages <- pdftools::pdf_text(path)
  pages <- strip_repeated_headers_footers(pages)
  txt <- paste(pages, collapse = "\n\n---\n\n")
  MarkdownDocument(txt, origin = path)
}

read_one_pdf <- function(path) {
  if (use_markitdown) read_as_markdown(path) else read_pdf_fallback(path)
}

# --- 1. Tiedostot -------------------------------------------------------
folder <- "C:\\Users\\maria\\TEMP\\RAG_testaus"
pdf_files <- list.files(folder, pattern = "\\.pdf$", full.names = TRUE)
pdf_files  # tarkista etta kaikki 8 ESS11-tiedostoa loytyvat

# --- 2. PDF -> Markdown ---------------------------------------------------
markdown_docs <- lapply(pdf_files, read_one_pdf)
names(markdown_docs) <- basename(pdf_files)

# Pikatarkistus: nayta yhden tiedoston alku, jotta nakee meniko muunnos jarkevasti
cat(substr(markdown_docs[[1]], 1, 1500))

# --- 3.-4. Tietovarasto: rakenna VAIN jos sita ei viela ole -----------------
# store_path osoittaa levylle tallennettuun DuckDB-tiedostoon. Jos tiedosto
# on jo olemassa (eli olet ajanut taman skriptin kerran onnistuneesti),
# YHDISTETAAN vain siihen (ragnar_store_connect()) - EI rakenneta uudelleen,
# koska embeddaus-looppi on hidas eika sita kannata toistaa turhaan.
#
# Jos haluat rakentaa tietovaraston tyhjasta uudelleen (esim. vaihdoit
# embedding-mallia tai lisasit PDF:ia kansioon), poista tai nimea uudelleen
# ess11_prototyyppi.ragnar.duckdb -tiedosto ennen ajoa, tai aseta
# force_rebuild <- TRUE alle.
#
# Absoluuttinen polku RAG_testaus-kansioon - talle EI vaikuta se, mika
# RStudio-projekti/tyohakemisto sattuu olemaan aktiivisena.
store_path <- file.path(folder, "ess11_prototyyppi.ragnar.duckdb")
force_rebuild <- FALSE

if (file.exists(store_path) && !force_rebuild) {
  message("Loydetty olemassa oleva tietovarasto, yhdistetaan siihen (ei rakenneta uudelleen): ", store_path)
  store <- ragnar_store_connect(store_path)
} else {
  message("Rakennetaan tietovarasto tyhjasta: ", store_path)
  store <- ragnar_store_create(
    location = store_path,
    embed = embed_ollama(model = "embeddinggemma:300m"),
    overwrite = TRUE,
    title = "ESS11-prototyyppi"
  )

  # HUOM: store@version == 2 tekee otsikkokontekstin lisayksen chunkkien
  # tekstiin automaattisesti insert-vaiheessa. Jos chunkit ensin yhdistetaan
  # usealta dokumentilta yhdeksi data.frameksi (esim. do.call(rbind, ...)),
  # tama automatiikka rikkoutuu ja tulee virhe:
  #   "modifying chunks$text is not supported with store@version == 2"
  # Siksi jokainen dokumentti pilkotaan JA lisataan omana kutsunaan, tuoreena
  # markdown_chunk()-tuloksena, eika chunkkeja yhdistella etukateen.
  for (doc_name in names(markdown_docs)) {
    message("Chunkataan ja lisataan: ", doc_name)
    chunks <- markdown_chunk(markdown_docs[[doc_name]])
    ragnar_store_insert(store, chunks)
  }

  ragnar_store_build_index(store)
}

# --- 5. Kokeile hakua -------------------------------------------------------
# Vertaa: tuleeko relevantteja paloja, loytyvatko FI/SV/EN-versiot,
# osuvatko showcardien vastausvaihtoehdot kysymysten yhteyteen?
#
# HUOM: ragnar_retrieve() palauttaa tibblen, jossa text-sarake typistyy
# tulostuksessa lyhyeksi. Kayta alla olevaa print_ragnar_hits()-apufunktiota
# nahdaksesi koko chunkin tekstin.
print_ragnar_hits <- function(hits) {
  for (i in seq_len(nrow(hits))) {
    row <- hits[i, ]
    cat(sprintf("--- osuma %d/%d: %s  (merkit %s-%s) ---\n",
                i, nrow(hits), basename(row$origin), row$start, row$end))
    cat(row$text, "\n\n")
  }
}

hits1 <- ragnar_retrieve(store, "Miten poliittista luottamusta mitataan ESS:ssa?", top_k = 5)
print_ragnar_hits(hits1)

hits2 <- ragnar_retrieve(store, "vastausvaihtoehdot institutionaaliseen luottamukseen liittyvissa kysymyksissa")
print_ragnar_hits(hits2)

hits3 <- ragnar_retrieve(store, "trust in political parties response categories")
print_ragnar_hits(hits3)

# Halutessasi voit myos avata koko tibblen RStudion Viewer-ikkunaan, jossa
# nakee jokaisen solun sisallon klikkaamalla: View(hits1)

# --- 6. Visuaalinen tarkastelu (valinnainen) --------------------------------
# Avaa interaktiivisen selainkatselimen chunkkeihin ja hakuihin:
# ragnar_store_inspect(store)

# --- 7. Lisaa DDI Alliance -sivuja mukaan -----------------------------------
# Rajattu tarkoituksella muutamaan valittuun sivuun (ei koko sivuston
# crawlausta) - tavoite on kohdennettu DDI-Codebook-terminologia, joka on
# suoraan relevanttia SurveyDokumin codebook-tyyppiselle dokumentaatiolle.
# install.packages("rvest")  # tarvitaan varapolkuun, jos ei jo asennettu

ddi_urls <- c(
  "DDI-Codebook (yleiskuvaus)"        = "https://ddialliance.org/ddi-codebook",
  "Getting Started with DDI-Codebook" = "https://ddialliance.org/getting-started-ddi-c"
)

# Sama kahden vaihtoehdon periaate kuin PDF:ille (ks. kohta 0): jos
# read_as_markdown(url) kaatuu samaan Windows/Python-ongelmaan kuin PDF:ien
# kanssa, kaytetaan rvest-varapolkua, joka ei tarvitse Python-ymparistoa.
read_html_fallback <- function(url) {
  page <- rvest::read_html(url)
  main_node <- rvest::html_element(page, "main")
  if (length(main_node) == 0 || is.na(main_node)) main_node <- page
  txt <- rvest::html_text2(main_node)
  MarkdownDocument(txt, origin = url)
}

read_one_url <- function(url) {
  if (use_markitdown) read_as_markdown(url) else read_html_fallback(url)
}

for (label in names(ddi_urls)) {
  url <- ddi_urls[[label]]
  message("Haetaan ja lisataan: ", label, " (", url, ")")
  doc <- read_one_url(url)
  chunks <- markdown_chunk(doc)
  ragnar_store_insert(store, chunks)
}

ragnar_store_build_index(store)

# Kokeile hakua DDI-sisaltoon liittyen (vertaa: tuleeko oikeasti ddialliance.org
# -peraisia paloja, vai onko sisalto liian ohutta/navigaatiokohinaista?):
print_ragnar_hits(ragnar_retrieve(store, "What is a controlled vocabulary in DDI codebook documentation?"))
print_ragnar_hits(ragnar_retrieve(store, "DDI Codebook variable documentation elements"))

# --- Seuraavat askeleet, kun tama toimii -----------------------------------
# - Kun Python/MarkItDown-ongelma on ratkaistu, kokeile use_markitdown <- TRUE
#   ja vertaa tuloksia - otsikkorakenteen sailyttava chunkkaus on todennakoisesti
#   parempi lopulliseen kayttoon.
# - Kytke ellmer-chattiin: ragnar_register_tool_retrieve(chat, store)
