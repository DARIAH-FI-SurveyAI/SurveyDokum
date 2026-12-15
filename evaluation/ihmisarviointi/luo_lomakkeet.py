# Luo ihmisarvioinnin lomakkeet (kaksi arvioijaa, eri järjestys) ja avaintiedoston.
# Aja kansiossa PAPERI:  python3 ihmisarviointi/luo_lomakkeet.py
import csv, random, re, os
from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill, Border, Side
from openpyxl.worksheet.datavalidation import DataValidation

SEED, N_MUUTTUJAA = 2027, 25
EI_RAG = "tulokset_lisakoe_paketti2/v_fi_ei_rag_ajo1__{}.txt"
RAG    = "tulokset_lisakoe_paketti2/v_fi_rag_ajo1__{}.txt"
KONT   = "tulokset_lisakoe_paketti2/konteksti_ref_fi_rag_ajo1__{}.txt"
YHT    = "tulokset_lisakoe_paketti2/yhteenveto_laajennettu.txt"
UT     = "ihmisarviointi"

def lue(p): return open(p, encoding="utf-8").read()
def siivoa(t): return re.sub(r"\s*\n\s*", " ", t.strip())

# yhteenvetolohkot
lohkot = {}
for b in re.split(r"\n\n(?=\[)", lue(YHT)):
    m = re.match(r"\[(\S+) \(", b)
    if m: lohkot[m.group(1)] = b.strip()

rooli = {r["muuttuja"]: r for r in csv.DictReader(open("tulokset_ESS11/roolivertailu.csv", encoding="utf-8"))}
tuke  = {r["muuttuja"] for r in csv.DictReader(open("tulokset_lisakoe_paketti2/lisakoe_luvut_tarkistus.csv", encoding="utf-8")) if r["luokka"] == "tukematon"}
# prtvtdat jätetään pois: ilman kontekstia molempien ehtojen tekstit ovat identtiset
kaikki = [m for m in lohkot if os.path.exists(RAG.format(m)) and os.path.exists(EI_RAG.format(m)) and m != "prtvtdat"]

pakolliset = ["prtvtdat", "rlgblg"] + sorted(tuke)
virheroolit = sorted(m for m in kaikki if m in rooli and rooli[m]["oikein"] == "FALSE" and m not in pakolliset)
rng = random.Random(SEED)
valittu = [m for m in dict.fromkeys(pakolliset) if m in kaikki]
valittu += rng.sample(virheroolit, min(4, len(virheroolit)))
loput = [m for m in kaikki if m not in valittu and m != "idno"]
rng.shuffle(loput)
valittu += loput[: N_MUUTTUJAA - len(valittu)]
valittu = valittu[:N_MUUTTUJAA]

# satunnaiset tekstitunnisteet ja avain
tunn = {}   # (muuttuja, ehto) -> id
avain = []
for i, m in enumerate(sorted(valittu), 1):
    for e in ("ei_rag", "rag_ikkuna"):
        pass
ids = list(range(1, 2 * len(valittu) + 1)); rng.shuffle(ids)
k = 0
for m in sorted(valittu):
    for e in ("ei_rag", "rag_ikkuna"):
        tunn[(m, e)] = "T%03d" % ids[k]; k += 1
        avain.append({"teksti_id": tunn[(m, e)], "muuttuja": m, "ehto": e})
avain.sort(key=lambda r: r["teksti_id"])
with open(f"{UT}/avain_EI_ARVIOIJILLE.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=["teksti_id", "muuttuja", "ehto"]); w.writeheader(); w.writerows(avain)

teksti = {(m, "ei_rag"): siivoa(lue(EI_RAG.format(m))) for m in valittu}
teksti.update({(m, "rag_ikkuna"): siivoa(lue(RAG.format(m))) for m in valittu})

def lahde(m):
    y = lohkot[m]
    k = siivoa(lue(KONT.format(m))) if os.path.exists(KONT.format(m)) else ""
    k = re.sub(r"^- \([^)]*\) ", "", k)[:700]
    return y, k

# --- Excel ---
harmaa = PatternFill("solid", fgColor="D9D9D9"); sin = PatternFill("solid", fgColor="DCE6F1")
syote = PatternFill("solid", fgColor="FFF9E5"); otsik = PatternFill("solid", fgColor="1F3864")
reuna = Border(*(Side(style="thin", color="BFBFBF"),) * 4)
LEVEYDET = {"A": 8, "B": 78, "C": 13, "D": 13, "E": 13, "F": 17, "G": 15, "H": 40}

def rivikorkeus(t, leveys, min_=18):
    rivit = sum(max(1, -(-len(p) // int(leveys * 1.05))) for p in t.split("\n"))
    return max(min_, 15 * rivit + 4)

def tee(arvioija, jarjestys_siemen):
    r = random.Random(jarjestys_siemen)
    vm = list(valittu); r.shuffle(vm)
    wb = Workbook()
    o = wb.active; o.title = "Ohje"
    ohje = [
        ("ESS11 Suomi: dokumentaatiotekstien arviointi", True),
        (f"Arvioija: {arvioija}", False), ("", False),
        ("Arvioit %d lyhyttä tekstiä, jotka kuvaavat kyselyaineiston muuttujia (%d muuttujaa, kaksi tekstiä kustakin). Arvioit tekstit välilehdellä 'Arviointi'." % (2 * len(vm), len(vm)), False),
        ("Jokaisen muuttujan kohdalla näet ensin lähdetiedot (laskettu yhteenveto ja ESS-dokumentaation merkintä) ja sen alla kaksi tekstiä. Vertaa tekstiä lähdetietoihin.", False),
        ("Täytä keltaiset solut. Pisteet 1–5: 5 = erinomainen, 1 = huono. Tarkat kuvaukset ovat erillisessä ohjeessa.", False),
        ("Älä yritä arvata, miten tekstit on tuotettu, äläkä keskustele arvioinneistasi toisen arvioijan kanssa ennen kuin molemmat ovat valmiita.", False),
        ("Tallenna tiedosto ja lähetä se takaisin. Voit keskeyttää ja jatkaa myöhemmin.", False), ("", False),
        ("Pisteytys lyhyesti", True),
        ("Oikeellisuus: 5 = kaikki väitteet ja luvut vastaavat lähdetietoja; 3 = yksi selvä virhe tai harhaanjohtava ilmaus; 1 = pääosin virheellinen.", False),
        ("Kattavuus: 5 = kertoo, mitä mitataan, vastausvaihtoehdot, jakauman olennaisen ja puuttuvien määrän; 3 = yksi näistä puuttuu; 1 = vain yleispiirteinen.", False),
        ("Kieli ja terminologia: 5 = sujuvaa suomea, termit oikein; 3 = ymmärrettävä mutta kömpelö tai yksittäinen virheellinen termi; 1 = vaikeasti ymmärrettävä.", False),
        ("Käyttökelpoisuus: voisitko käyttää tekstiä aineiston dokumentaatiossa sellaisenaan, pienin muutoksin vai ei lainkaan?", False),
        ("Tukemattomia väitteitä: Kyllä, jos teksti väittää jotain, mitä lähdetiedot (erityisesti lasketut tilastot) eivät tue.", False), ("", False),
    ]
    for i, (t, b) in enumerate(ohje, 1):
        c = o.cell(row=i, column=1, value=t); c.alignment = Alignment(wrap_text=True, vertical="top")
        if b: c.font = Font(bold=True, size=13)
    o.column_dimensions["A"].width = 120
    for i, (t, _) in enumerate(ohje, 1): o.row_dimensions[i].height = rivikorkeus(t, 120, 16)
    pr = len(ohje) + 1
    o.cell(row=pr, column=1, value=f'="Edistyminen: arvioitu "&COUNT(Arviointi!C:C)&" / {2 * len(vm)} tekstiä"').font = Font(bold=True, size=12)

    s = wb.create_sheet("Arviointi")
    otsikot = ["Teksti", "Arvioitava teksti", "Oikeellisuus\n1–5", "Kattavuus\n1–5", "Kieli ja termit\n1–5", "Käyttökelpoisuus", "Tukemattomia väitteitä?", "Kommentti (vapaaehtoinen)"]
    for j, t in enumerate(otsikot, 1):
        c = s.cell(row=1, column=j, value=t); c.font = Font(bold=True, color="FFFFFF")
        c.fill = otsik; c.alignment = Alignment(wrap_text=True, vertical="center", horizontal="center")
    s.row_dimensions[1].height = 34
    for col, w in LEVEYDET.items(): s.column_dimensions[col].width = w
    s.freeze_panes = "C2"
    dv5 = DataValidation(type="list", formula1='"1,2,3,4,5"', allow_blank=True, showErrorMessage=True, errorTitle="Virhe", error="Valitse 1–5.")
    dvk = DataValidation(type="list", formula1='"Sellaisenaan,Pienin muutoksin,Ei kelpaa"', allow_blank=True)
    dvt = DataValidation(type="list", formula1='"Ei,Kyllä"', allow_blank=True)
    for d in (dv5, dvk, dvt): s.add_data_validation(d)
    rivi = 2
    kokoleveys = sum(LEVEYDET[c] for c in "BCDEFGH")
    for n, m in enumerate(vm, 1):
        y, kont = lahde(m)
        nimi = re.match(r"\[(.+?)\]", y).group(1)
        s.merge_cells(start_row=rivi, start_column=1, end_row=rivi, end_column=8)
        c = s.cell(row=rivi, column=1, value=f"Muuttuja {n} / {len(vm)}:  {nimi}"); c.font = Font(bold=True, size=12); c.fill = harmaa
        s.row_dimensions[rivi].height = 22; rivi += 1
        for otsikko, sisalto in (("Laskettu yhteenveto (oikeat luvut)", y), ("ESS-dokumentaation merkintä (viite)", kont or "(ei merkintää)")):
            ca = s.cell(row=rivi, column=1, value="Lähde"); ca.font = Font(italic=True, color="595959"); ca.alignment = Alignment(vertical="top")
            s.merge_cells(start_row=rivi, start_column=2, end_row=rivi, end_column=8)
            c = s.cell(row=rivi, column=2, value=f"{otsikko}:\n{sisalto}"); c.fill = sin
            c.alignment = Alignment(wrap_text=True, vertical="top"); c.font = Font(size=10)
            s.row_dimensions[rivi].height = rivikorkeus(f"{otsikko}:\n{sisalto}", kokoleveys * 0.78, 30) + 6; rivi += 1
        ehdot = ["ei_rag", "rag_ikkuna"]; r.shuffle(ehdot)
        for e in ehdot:
            t = teksti[(m, e)]
            s.cell(row=rivi, column=1, value=tunn[(m, e)]).font = Font(bold=True)
            c = s.cell(row=rivi, column=2, value=t); c.alignment = Alignment(wrap_text=True, vertical="top"); s.cell(row=rivi, column=1).alignment = Alignment(vertical="top")
            for j in range(1, 9):
                cc = s.cell(row=rivi, column=j); cc.border = reuna
                if j >= 3: cc.fill = syote; cc.alignment = Alignment(wrap_text=True, vertical="center", horizontal="center" if j < 8 else "left")
            dv5.add(f"C{rivi}:E{rivi}"); dvk.add(f"F{rivi}"); dvt.add(f"G{rivi}")
            s.row_dimensions[rivi].height = rivikorkeus(t, LEVEYDET["B"], 48); rivi += 1
        s.row_dimensions[rivi].height = 8; rivi += 1
    s.page_setup.orientation = 'landscape'; s.page_setup.fitToWidth = 1; s.page_setup.fitToHeight = 0; s.sheet_properties.pageSetUpPr.fitToPage = True
    wb.save(f"{UT}/arviointilomake_{arvioija.lower().replace(' ', '_')}.xlsx")

tee("Arvioija 1", SEED + 1)
tee("Arvioija 2", SEED + 2)
print("muuttujat:", len(valittu), valittu)
print("pakolliset:", pakolliset, "virheroolit mukana:", [m for m in valittu if m in virheroolit])
