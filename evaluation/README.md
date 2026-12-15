# Evaluation materials for SurveyDokum

Scripts, run logs and generated texts behind the evaluation reported in
Valaste & Laiho-Kauranne, "From burden to backbone: Large language models for
survey data documentation" (manuscript in preparation for *IASSIST Quarterly*).
The evaluation uses the Finnish subset of European Social Survey round 11
(ESS11, integrated file edition 4.2, https://doi.org/10.21338/ess11e04_2) and a
local model run through Ollama (`gemma3:12b`, with a variant `gemma3-12b-16k`
that has a 16,384-token context window).

The folder keeps the layout in which the scripts were run: each script writes
to a results folder next to it, named in the script (`KANSIO`). Script and
folder names are in Finnish; comments are mostly in Finnish. After the runs,
local file paths in the scripts were replaced by placeholders (`path/to/...`,
marked `MUOKKAA`) and outdated header comments were corrected; the code itself
is unchanged. The scripts were written with the help of Claude (Anthropic)
and were reviewed and run by the authors.

## What is where

| Folder or script | Content |
|---|---|
| `arviointi_ESS11.R` -> `tulokset_ESS11/` | Phase 1: the whole codebook (44 variables) in one prompt, with and without retrieval, in Finnish and English, three runs each. |
| `tulokset_ESS11_vanha_katkaistu/` | The first, invalid Phase 1 run. The server's default 2,048-token context truncated the prompts silently. |
| `lisamittari_sanamuoto.R`, `roolivertailu_uusi.R` | Extra measure (share of retrieved wording in the text) and re-run of role detection against `ESS11_muuttujat.csv` (expected roles). |
| `arviointi_lisakoe.R` -> `tulokset_lisakoe/` | Phase 2, round 1: one call per variable with an enriched summary. |
| `ehdotus_haku/arviointi_lisakoe_ikkuna.R` -> `tulokset_lisakoe_ikkuna/` | Round 2: window retrieval that picks the variable's own entry. |
| `ehdotus_haku/hakuikkuna.R` | The window retrieval function that `arviointi_lisakoe_ikkuna.R` loads with `source()`. |
| `ehdotus_haku/arviointi_lisakoe_paketti.R` -> `tulokset_lisakoe_paketti/`, `tulokset_lisakoe_paketti2/` | Round 3 (package retrieval) and the final round (revised role rules). `tulokset_lisakoe_paketti2/` is the round reported in the article. |
| `ehdotus_haku/arviointi_lisakoe_gpu.R` -> `tulokset_lisakoe_gpu/` | Repeat on a second computer. The retrieval condition used the default retrieval settings, so only the condition without retrieval is a clean repeat. |
| `ehdotus_haku/arviointi_lisakoe_sv.R` -> `tulokset_lisakoe_sv/` | Swedish run of Phase 2. |
| `ehdotus_haku/haku_arviointi.R` -> `tulokset_haku/` | Measurement of retrieval quality (no language model). |
| `ihmisarviointi/` | Script that built the rating forms (`luo_lomakkeet.py`), the key that links blinded text identifiers to variable and condition (`rating_key.csv`), and the ratings and comments of the two raters (`human_ratings.csv`, anonymised as rater 1 and 2). |
| `rag_store/prototype_ragnar.R` | How the retrieval store (ragnar, DuckDB) was built from the ESS11 documents. |
| `ESS11_muuttujat.csv` | The 44 selected variables and their expected roles, written before any run. |

Each results folder holds `ajoloki.csv` (run log), `istunto.txt` (session
information, model identifiers), the generated texts (`v_*.txt` or
`vastaus_*.txt`), the prompts of the condition without retrieval
(`kehote_*_ei_rag_*.txt`) and the computed measures (`lisakoe_*.csv`,
`yhteenveto_laajennettu.txt`, `mittarit_*.csv`, `luvut_tarkistus.csv`).

## What is not included

- **ESS data.** The ESS11 file is not redistributed; download edition 4.2 from
  the ESS Data Portal. The scripts expect the Finnish subset
  (`cntry == "FI"`) as `ESS11_FI.Rda`.
- **ESS documentation and the retrieval store.** The eight ESS11 documents
  (source questionnaires and showcards, Finnish and Swedish national
  questionnaires and showcards, appendices A6 and A7) and the DuckDB store
  built from them are not included. Download the documents from the ESS
  website and rebuild the store with `rag_store/prototype_ragnar.R`
  (embedding model `embeddinggemma:300m`). The appendix A7 used is edition 4.1.
- **Retrieved passages.** Files with the text retrieved from the ESS
  documents (`konteksti_*`, `kehote_*_rag_*`) are left out.
- **Rating forms.** The Excel forms contain ESS documentation excerpts and are
  not included; the ratings are in `ihmisarviointi/human_ratings.csv`.

## Requirements

R, the SurveyDokum package (the version of the release that accompanies this
folder), `ellmer`, `ragnar`, `haven` and `devtools`; Ollama with the models
named above. Paths at the top of each script (package, store, results) must be
changed to your own.
