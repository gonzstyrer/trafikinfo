# NT Trafikinfo – Offentligt kort over vejarbejde & omkørsler

Offentlig, søgbar kortvisning over aktuelle vejarbejder og omkørsler fra [Nordjyllands Trafikselskab](https://www.ntrejse.dk/trafikinfo) – opdateres automatisk i skyen **1 gang i timen kl. 06:00–17:00 (dansk tid)** via GitHub Actions og udgives gratis på **GitHub Pages** uden login.

## Funktioner
- **Søgbar på kommune & by:** Filtrér på nordjyske kommuner og byer, fritekst (vej, stoppested, rute) eller opslag med officielt NT-kortlink.
- **Interaktivt kort:** Præcise vej-markeringer med klikbare popups, rutenumre, periode og direkte links til NT's egne kort (`nt.vidi.gc2.io`) samt Google Maps.
- **Automatisk opdatering:** GitHub Actions henter nye data hver time kl. 06:05–17:05 dansk tid (håndterer automatisk sommer-/vintertid), og åbne browserfaner genindlæser automatisk `data.js` hvert 5. minut.

## Sådan udgiver du på GitHub Pages (3 trin)

1. **Opret et nyt _Public_ repository på GitHub** (f.eks. `trafikinfo-git`) og upload/push alle filerne fra denne mappe til branchen `main`.
2. **Aktivér GitHub Pages:**
   - Gå til **Settings → Pages** i dit GitHub-repository.
   - Under **Build and deployment → Source**, vælg **GitHub Actions**.
3. **Kør første opdatering:**
   - Gå til fanen **Actions → Opdater NT Trafikinfo & udgiv til GitHub Pages → Run workflow**.
   - Efter ca. 30 sekunder er siden live og offentligt tilgængelig på:
     `https://<dit-brugernavn>.github.io/<repo-navn>/`

## Filer i projektet
- `index.html` – Selve kort- og søgesiden
- `data.js` – De seneste trafikdata (opdateres automatisk hver time)
- `geo_cache.json` – Cache af vej-koordinater (holder opdateringer hurtige)
- `scripts/opdater_data.ps1` – Henter data fra NT API + geokoder nye veje
- `.github/workflows/opdater-nt.yml` – GitHub Actions tidsplan (kl. 06–17 dansk tid) og Pages-udgivelse
