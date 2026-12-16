<#
.SYNOPSIS
    Henter opdateret trafikinfo (vejarbejde og omkørsler) fra Nordjyllands Trafikselskab (NT),
    henter officielle Vidi-/HIM-kortlinks, geokoder præcise vejnavne via Photon (OpenStreetMap),
    og skriver data.js + geo_cache.json i projektets rodmappe.
    Virker både på Windows (PowerShell 5.1/7) og Linux/GitHub Actions (pwsh).
#>
[CmdletBinding()]
param(
    [switch]$OnlyWithinSchedule
)

$ErrorActionPreference = "Stop"
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir
$DataJsPath = Join-Path $RepoRoot "data.js"
$GeoCachePath = Join-Path $RepoRoot "geo_cache.json"

$Utf8NoBom = New-Object System.Text.UTF8Encoding $false

function Get-DanishNow {
    $utcNow = [DateTime]::UtcNow
    foreach ($tzId in @("Europe/Copenhagen", "Romance Standard Time")) {
        try {
            $tz = [TimeZoneInfo]::FindSystemTimeZoneById($tzId)
            return [TimeZoneInfo]::ConvertTimeFromUtc($utcNow, $tz)
        } catch {}
    }
    return (Get-Date)
}

function Write-Log {
    param([string]$Message)
    $ts = (Get-DanishNow).ToString("yyyy-MM-dd HH:mm:ss")
    Write-Host "[$ts DK] $Message"
}

$NowDk = Get-DanishNow

if ($OnlyWithinSchedule) {
    $hour = $NowDk.Hour
    if ($hour -lt 6 -or $hour -gt 17) {
        Write-Log "Uden for dansk tidsrum 06:00-17:59 (aktuel dansk tid: $($NowDk.ToString('HH:mm'))). Springer opdatering over."
        exit 0
    }
}

function Invoke-Utf8JsonGet {
    param(
        [string]$Url,
        [int]$TimeoutSec = 20
    )
    $wc = New-Object System.Net.WebClient
    $wc.Encoding = [System.Text.Encoding]::UTF8
    $wc.Headers.Add("Accept", "application/json")
    $wc.Headers.Add("Accept-Language", "da-DK")
    $wc.Headers.Add("User-Agent", "NT-Trafikinfo-Kort/1.0 (+https://github.com)")
    try {
        $bytes = $wc.DownloadData($Url)
        $text = [System.Text.Encoding]::UTF8.GetString($bytes)
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        return ($text | ConvertFrom-Json)
    } finally {
        $wc.Dispose()
    }
}

# Indbygget opslagstabel over nordjyske byer/steder -> Kommune & fallback-koordinater
$PlaceLookup = @(
    # Aalborg Kommune
    @{ name="Aalborg"; aliases=@("aalborg","ålborg"); kommune="Aalborg Kommune"; lat=57.0488; lon=9.9217 },
    @{ name="Aalborg (Scheelsminde)"; aliases=@("scheelsminde","nestorvej"); kommune="Aalborg Kommune"; lat=57.0185; lon=9.8990 },
    @{ name="Nørresundby"; aliases=@("nørresundby","noerresundby"); kommune="Aalborg Kommune"; lat=57.0617; lon=9.9242 },
    @{ name="Ferslev"; aliases=@("ferslev"); kommune="Aalborg Kommune"; lat=56.9525; lon=9.8958 },
    @{ name="Volsted"; aliases=@("volsted","voldsted"); kommune="Aalborg Kommune"; lat=56.9255; lon=9.8550 },
    @{ name="Dall Villaby"; aliases=@("dall villaby","dall"); kommune="Aalborg Kommune"; lat=56.9708; lon=9.8825 },
    @{ name="Svenstrup"; aliases=@("svenstrup"); kommune="Aalborg Kommune"; lat=56.9736; lon=9.8475 },
    @{ name="Godthåb"; aliases=@("godthåb","godthaab"); kommune="Aalborg Kommune"; lat=56.9589; lon=9.8086 },
    @{ name="Vårst"; aliases=@("vårst","vaarst"); kommune="Aalborg Kommune"; lat=56.9365; lon=10.0557 },
    @{ name="Gistrup"; aliases=@("gistrup"); kommune="Aalborg Kommune"; lat=56.9950; lon=9.9917 },
    @{ name="Klarup"; aliases=@("klarup"); kommune="Aalborg Kommune"; lat=57.0122; lon=10.0569 },
    @{ name="Storvorde"; aliases=@("storvorde"); kommune="Aalborg Kommune"; lat=57.0056; lon=10.0972 },
    @{ name="Fjellerad"; aliases=@("fjellerad"); kommune="Aalborg Kommune"; lat=56.9153; lon=10.0361 },
    @{ name="Gudumholm"; aliases=@("gudumholm"); kommune="Aalborg Kommune"; lat=56.9686; lon=10.1233 },
    @{ name="Mou"; aliases=@("mou"); kommune="Aalborg Kommune"; lat=56.9689; lon=10.2147 },
    @{ name="Hals"; aliases=@("hals"); kommune="Aalborg Kommune"; lat=56.9961; lon=10.3081 },
    @{ name="Gandrup"; aliases=@("gandrup"); kommune="Aalborg Kommune"; lat=57.0528; lon=10.1656 },
    @{ name="Vester Hassing"; aliases=@("vester hassing"); kommune="Aalborg Kommune"; lat=57.0658; lon=10.1264 },
    @{ name="Vodskov"; aliases=@("vodskov"); kommune="Aalborg Kommune"; lat=57.1056; lon=10.0256 },
    @{ name="Vestbjerg"; aliases=@("vestbjerg"); kommune="Aalborg Kommune"; lat=57.1319; lon=9.9675 },
    @{ name="Sulsted"; aliases=@("sulsted"); kommune="Aalborg Kommune"; lat=57.1619; lon=9.9572 },
    @{ name="Tylstrup"; aliases=@("tylstrup"); kommune="Aalborg Kommune"; lat=57.1903; lon=9.9511 },
    @{ name="Vadum"; aliases=@("vadum"); kommune="Aalborg Kommune"; lat=57.1167; lon=9.8583 },
    @{ name="Nibe"; aliases=@("nibe"); kommune="Aalborg Kommune"; lat=56.9817; lon=9.6392 },
    @{ name="Frejlev"; aliases=@("frejlev"); kommune="Aalborg Kommune"; lat=57.0064; lon=9.8167 },
    @{ name="Sønderholm"; aliases=@("sønderholm","soenderholm"); kommune="Aalborg Kommune"; lat=56.9978; lon=9.7611 },
    @{ name="Sebbersund"; aliases=@("sebbersund"); kommune="Aalborg Kommune"; lat=56.9683; lon=9.5667 },
    @{ name="Grindsted"; aliases=@("grindsted"); kommune="Aalborg Kommune"; lat=57.1317; lon=10.0686 },
    @{ name="Langholt"; aliases=@("langholt"); kommune="Aalborg Kommune"; lat=57.1114; lon=10.0972 },
    @{ name="Nøvling"; aliases=@("nøvling"); kommune="Aalborg Kommune"; lat=56.9675; lon=9.9467 },
    @{ name="Visse"; aliases=@("visse"); kommune="Aalborg Kommune"; lat=56.9906; lon=9.9453 },
    @{ name="Skalborg"; aliases=@("skalborg","city syd"); kommune="Aalborg Kommune"; lat=57.0086; lon=9.8822 },
    @{ name="Vejgaard"; aliases=@("vejgaard","vejgård"); kommune="Aalborg Kommune"; lat=57.0408; lon=9.9569 },
    @{ name="Hasseris"; aliases=@("hasseris"); kommune="Aalborg Kommune"; lat=57.0378; lon=9.8886 },
    @{ name="Gug"; aliases=@("gug"); kommune="Aalborg Kommune"; lat=57.0189; lon=9.9486 },
    @{ name="Lindholm"; aliases=@("lindholm"); kommune="Aalborg Kommune"; lat=57.0750; lon=9.9103 },

    # Frederikshavn Kommune
    @{ name="Frederikshavn"; aliases=@("frederikshavn","bangsbostrand","bangsbovej","houmøllersvej","møllehus alle","møllehus allé"); kommune="Frederikshavn Kommune"; lat=57.4407; lon=10.5366 },
    @{ name="Sæby"; aliases=@("sæby","saeby"); kommune="Frederikshavn Kommune"; lat=57.3319; lon=10.5225 },
    @{ name="Skagen"; aliases=@("skagen"); kommune="Frederikshavn Kommune"; lat=57.7209; lon=10.5839 },
    @{ name="Ålbæk"; aliases=@("ålbæk","aalbæk","aalbaek"); kommune="Frederikshavn Kommune"; lat=57.5944; lon=10.4150 },
    @{ name="Strandby"; aliases=@("strandby"); kommune="Frederikshavn Kommune"; lat=57.4914; lon=10.4969 },
    @{ name="Elling"; aliases=@("elling"); kommune="Frederikshavn Kommune"; lat=57.4847; lon=10.4619 },
    @{ name="Østervrå"; aliases=@("østervrå","oestervraa"); kommune="Frederikshavn Kommune"; lat=57.3450; lon=10.2400 },
    @{ name="Dybvad"; aliases=@("dybvad"); kommune="Frederikshavn Kommune"; lat=57.2747; lon=10.3514 },
    @{ name="Hørby"; aliases=@("hørby"); kommune="Frederikshavn Kommune"; lat=57.3106; lon=10.3653 },
    @{ name="Voerså"; aliases=@("voerså"); kommune="Frederikshavn Kommune"; lat=57.2117; lon=10.4892 },
    @{ name="Gærum"; aliases=@("gærum"); kommune="Frederikshavn Kommune"; lat=57.4028; lon=10.4317 },
    @{ name="Kvissel"; aliases=@("kvissel"); kommune="Frederikshavn Kommune"; lat=57.4667; lon=10.3867 },

    # Hjørring Kommune
    @{ name="Hjørring"; aliases=@("hjørring","hjoerring","thomas morilds vej","park vendia"); kommune="Hjørring Kommune"; lat=57.4642; lon=9.9823 },
    @{ name="Hirtshals"; aliases=@("hirtshals"); kommune="Hjørring Kommune"; lat=57.5881; lon=9.9592 },
    @{ name="Sindal"; aliases=@("sindal"); kommune="Hjørring Kommune"; lat=57.4706; lon=10.2031 },
    @{ name="Vrå"; aliases=@("vrå","vraa"); kommune="Hjørring Kommune"; lat=57.3547; lon=9.9403 },
    @{ name="Løkken"; aliases=@("løkken","loekken"); kommune="Hjørring Kommune"; lat=57.3711; lon=9.7136 },
    @{ name="Lønstrup"; aliases=@("lønstrup"); kommune="Hjørring Kommune"; lat=57.4731; lon=9.7972 },
    @{ name="Tårs"; aliases=@("tårs","taars"); kommune="Hjørring Kommune"; lat=57.3861; lon=10.1144 },
    @{ name="Bindslev"; aliases=@("bindslev"); kommune="Hjørring Kommune"; lat=57.5425; lon=10.2008 },
    @{ name="Tversted"; aliases=@("tversted"); kommune="Hjørring Kommune"; lat=57.5906; lon=10.1972 },
    @{ name="Tornby"; aliases=@("tornby"); kommune="Hjørring Kommune"; lat=57.5469; lon=9.9278 },
    @{ name="Astrup"; aliases=@("astrup"); kommune="Hjørring Kommune"; lat=57.4767; lon=10.0886 },

    # Brønderslev Kommune
    @{ name="Brønderslev"; aliases=@("brønderslev","broenderslev"); kommune="Brønderslev Kommune"; lat=57.2702; lon=9.9410 },
    @{ name="Hjallerup"; aliases=@("hjallerup"); kommune="Brønderslev Kommune"; lat=57.1650; lon=10.1415 },
    @{ name="Dronninglund"; aliases=@("dronninglund"); kommune="Brønderslev Kommune"; lat=57.1558; lon=10.2964 },
    @{ name="Asaa"; aliases=@("asaa","aså"); kommune="Brønderslev Kommune"; lat=57.1497; lon=10.4228 },
    @{ name="Klokkerholm"; aliases=@("klokkerholm"); kommune="Brønderslev Kommune"; lat=57.2244; lon=10.1564 },
    @{ name="Jerslev"; aliases=@("jerslev"); kommune="Brønderslev Kommune"; lat=57.2719; lon=10.1050 },
    @{ name="Flauenskjold"; aliases=@("flauenskjold"); kommune="Brønderslev Kommune"; lat=57.2467; lon=10.2414 },
    @{ name="Hallund"; aliases=@("hallund"); kommune="Brønderslev Kommune"; lat=57.2564; lon=10.0567 },
    @{ name="Øster Brønderslev"; aliases=@("øster brønderslev"); kommune="Brønderslev Kommune"; lat=57.2481; lon=10.0086 },
    @{ name="Agersted"; aliases=@("agersted"); kommune="Brønderslev Kommune"; lat=57.1967; lon=10.3367 },

    # Jammerbugt Kommune
    @{ name="Vester Hjermitslev"; aliases=@("vester hjermitslev","v. hjermitslev"); kommune="Jammerbugt Kommune"; lat=57.2850; lon=9.7592 },
    @{ name="Aabybro"; aliases=@("aabybro","åbybro"); kommune="Jammerbugt Kommune"; lat=57.1622; lon=9.7347 },
    @{ name="Pandrup"; aliases=@("pandrup"); kommune="Jammerbugt Kommune"; lat=57.2219; lon=9.6761 },
    @{ name="Kås"; aliases=@("kås","kaas"); kommune="Jammerbugt Kommune"; lat=57.2044; lon=9.6694 },
    @{ name="Saltum"; aliases=@("saltum"); kommune="Jammerbugt Kommune"; lat=57.2794; lon=9.6731 },
    @{ name="Blokhus"; aliases=@("blokhus"); kommune="Jammerbugt Kommune"; lat=57.2528; lon=9.5803 },
    @{ name="Hune"; aliases=@("hune"); kommune="Jammerbugt Kommune"; lat=57.2494; lon=9.6108 },
    @{ name="Brovst"; aliases=@("brovst"); kommune="Jammerbugt Kommune"; lat=57.0956; lon=9.5186 },
    @{ name="Fjerritslev"; aliases=@("fjerritslev"); kommune="Jammerbugt Kommune"; lat=57.0875; lon=9.2661 },
    @{ name="Biersted"; aliases=@("biersted"); kommune="Jammerbugt Kommune"; lat=57.1456; lon=9.8058 },
    @{ name="Nørhalne"; aliases=@("nørhalne"); kommune="Jammerbugt Kommune"; lat=57.1419; lon=9.8439 },
    @{ name="Gjøl"; aliases=@("gjøl"); kommune="Jammerbugt Kommune"; lat=57.0647; lon=9.6961 },
    @{ name="Birkelse"; aliases=@("birkelse"); kommune="Jammerbugt Kommune"; lat=57.1528; lon=9.6808 },
    @{ name="Halvrimmen"; aliases=@("halvrimmen"); kommune="Jammerbugt Kommune"; lat=57.1103; lon=9.4858 },
    @{ name="Skovsgård"; aliases=@("skovsgård","skovsgaard"); kommune="Jammerbugt Kommune"; lat=57.0964; lon=9.4422 },
    @{ name="Tranum"; aliases=@("tranum"); kommune="Jammerbugt Kommune"; lat=57.1447; lon=9.4436 },
    @{ name="Ingstrup"; aliases=@("ingstrup"); kommune="Jammerbugt Kommune"; lat=57.3114; lon=9.7114 },

    # Thisted Kommune
    @{ name="Thisted"; aliases=@("thisted","wilhelmsborgvej"); kommune="Thisted Kommune"; lat=56.9552; lon=8.6949 },
    @{ name="Thisted (Tilsted)"; aliases=@("tilsted","tilstedvej"); kommune="Thisted Kommune"; lat=56.9475; lon=8.6620 },
    @{ name="Hundborg"; aliases=@("hundborg"); kommune="Thisted Kommune"; lat=56.9269; lon=8.5083 },
    @{ name="Hanstholm"; aliases=@("hanstholm"); kommune="Thisted Kommune"; lat=57.1183; lon=8.6178 },
    @{ name="Hurup"; aliases=@("hurup"); kommune="Thisted Kommune"; lat=56.7492; lon=8.4192 },
    @{ name="Snedsted"; aliases=@("snedsted"); kommune="Thisted Kommune"; lat=56.8894; lon=8.5322 },
    @{ name="Klitmøller"; aliases=@("klitmøller"); kommune="Thisted Kommune"; lat=57.0419; lon=8.4836 },
    @{ name="Vorupør"; aliases=@("vorupør"); kommune="Thisted Kommune"; lat=56.9592; lon=8.3653 },
    @{ name="Sjørring"; aliases=@("sjørring"); kommune="Thisted Kommune"; lat=56.9483; lon=8.5900 },
    @{ name="Sennels"; aliases=@("sennels"); kommune="Thisted Kommune"; lat=56.9683; lon=8.7867 },
    @{ name="Nors"; aliases=@("nors"); kommune="Thisted Kommune"; lat=57.0222; lon=8.6161 },
    @{ name="Frøstrup"; aliases=@("frøstrup"); kommune="Thisted Kommune"; lat=57.0725; lon=8.9839 },
    @{ name="Østerild"; aliases=@("østerild"); kommune="Thisted Kommune"; lat=57.0339; lon=8.8764 },
    @{ name="Koldby"; aliases=@("koldby"); kommune="Thisted Kommune"; lat=56.8350; lon=8.5017 },
    @{ name="Bedsted"; aliases=@("bedsted"); kommune="Thisted Kommune"; lat=56.7981; lon=8.3997 },
    @{ name="Vestervig"; aliases=@("vestervig"); kommune="Thisted Kommune"; lat=56.7667; lon=8.3167 },
    @{ name="Agger"; aliases=@("agger"); kommune="Thisted Kommune"; lat=56.7747; lon=8.2414 },
    @{ name="Stenbjerg"; aliases=@("stenbjerg"); kommune="Thisted Kommune"; lat=56.9289; lon=8.3328 },

    # Morsø Kommune
    @{ name="Nykøbing Mors"; aliases=@("nykøbing mors","nykøbing m"); kommune="Morsø Kommune"; lat=56.7950; lon=8.8594 },
    @{ name="Erslev"; aliases=@("erslev"); kommune="Morsø Kommune"; lat=56.8336; lon=8.7656 },
    @{ name="Vils"; aliases=@("vils"); kommune="Morsø Kommune"; lat=56.7433; lon=8.7186 },
    @{ name="Øster Jølby"; aliases=@("øster jølby"); kommune="Morsø Kommune"; lat=56.8342; lon=8.7989 },
    @{ name="Karby"; aliases=@("karby"); kommune="Morsø Kommune"; lat=56.7278; lon=8.6003 },

    # Vesthimmerlands Kommune
    @{ name="Aars"; aliases=@("aars","års","gislumvej"); kommune="Vesthimmerlands Kommune"; lat=56.8031; lon=9.5169 },
    @{ name="Løgstør"; aliases=@("løgstør","loegstoer","aggersundvej"); kommune="Vesthimmerlands Kommune"; lat=56.9683; lon=9.2536 },
    @{ name="Farsø"; aliases=@("farsø","farsoe"); kommune="Vesthimmerlands Kommune"; lat=56.7744; lon=9.3408 },
    @{ name="Aalestrup"; aliases=@("aalestrup","ålestrup"); kommune="Vesthimmerlands Kommune"; lat=56.6939; lon=9.4939 },
    @{ name="Hornum"; aliases=@("hornum"); kommune="Vesthimmerlands Kommune"; lat=56.8425; lon=9.4239 },
    @{ name="Ranum"; aliases=@("ranum"); kommune="Vesthimmerlands Kommune"; lat=56.8975; lon=9.2281 },
    @{ name="Gedsted"; aliases=@("gedsted"); kommune="Vesthimmerlands Kommune"; lat=56.6956; lon=9.3361 },
    @{ name="Hvalpsund"; aliases=@("hvalpsund"); kommune="Vesthimmerlands Kommune"; lat=56.7019; lon=9.1806 },
    @{ name="Aggersund"; aliases=@("aggersund"); kommune="Vesthimmerlands Kommune"; lat=57.0014; lon=9.2939 },
    @{ name="Overlade"; aliases=@("overlade"); kommune="Vesthimmerlands Kommune"; lat=56.8669; lon=9.2950 },

    # Rebild Kommune
    @{ name="Støvring"; aliases=@("støvring","stoevring","høje støvring"); kommune="Rebild Kommune"; lat=56.8869; lon=9.8350 },
    @{ name="Skørping"; aliases=@("skørping","skoerping"); kommune="Rebild Kommune"; lat=56.8358; lon=9.8906 },
    @{ name="Terndrup"; aliases=@("terndrup"); kommune="Rebild Kommune"; lat=56.8197; lon=10.0497 },
    @{ name="Suldrup"; aliases=@("suldrup"); kommune="Rebild Kommune"; lat=56.8458; lon=9.6967 },
    @{ name="Nørager"; aliases=@("nørager"); kommune="Rebild Kommune"; lat=56.7017; lon=9.6350 },
    @{ name="Ravnkilde"; aliases=@("ravnkilde","tradsvejen"); kommune="Rebild Kommune"; lat=56.7558; lon=9.7523 },
    @{ name="Haverslev"; aliases=@("haverslev"); kommune="Rebild Kommune"; lat=56.7911; lon=9.6939 },
    @{ name="Bælum"; aliases=@("bælum"); kommune="Rebild Kommune"; lat=56.8469; lon=10.0681 },
    @{ name="Kongerslev"; aliases=@("kongerslev"); kommune="Rebild Kommune"; lat=56.8919; lon=10.1233 },
    @{ name="Øster Hornum"; aliases=@("øster hornum"); kommune="Rebild Kommune"; lat=56.9125; lon=9.7383 },

    # Mariagerfjord Kommune
    @{ name="Hobro"; aliases=@("hobro","amerikavej","mariagerfjord gymnasium"); kommune="Mariagerfjord Kommune"; lat=56.6431; lon=9.7903 },
    @{ name="Hadsund"; aliases=@("hadsund"); kommune="Mariagerfjord Kommune"; lat=56.7167; lon=10.1167 },
    @{ name="Arden"; aliases=@("arden"); kommune="Mariagerfjord Kommune"; lat=56.7689; lon=9.8617 },
    @{ name="Mariager"; aliases=@("mariager"); kommune="Mariagerfjord Kommune"; lat=56.6500; lon=9.9767 },
    @{ name="Assens"; aliases=@("assens"); kommune="Mariagerfjord Kommune"; lat=56.6789; lon=10.0456 },
    @{ name="Als"; aliases=@("als"); kommune="Mariagerfjord Kommune"; lat=56.7581; lon=10.2647 },
    @{ name="Øster Hurup"; aliases=@("øster hurup"); kommune="Mariagerfjord Kommune"; lat=56.8092; lon=10.2661 },
    @{ name="Valsgård"; aliases=@("valsgård"); kommune="Mariagerfjord Kommune"; lat=56.6661; lon=9.8406 },
    @{ name="Skelund"; aliases=@("skelund"); kommune="Mariagerfjord Kommune"; lat=56.7625; lon=10.1939 },
    @{ name="Veddum"; aliases=@("veddum"); kommune="Mariagerfjord Kommune"; lat=56.7747; lon=10.1753 },

    # Læsø Kommune
    @{ name="Byrum"; aliases=@("byrum","læsø"); kommune="Læsø Kommune"; lat=57.2564; lon=11.0011 },
    @{ name="Vesterø Havn"; aliases=@("vesterø"); kommune="Læsø Kommune"; lat=57.2917; lon=10.9231 },
    @{ name="Østerby Havn"; aliases=@("østerby havn"); kommune="Læsø Kommune"; lat=57.3197; lon=11.1183 }
)

# Indlæs geo-cache
$GeoCache = @{}
if (Test-Path $GeoCachePath) {
    try {
        $rawCache = [System.IO.File]::ReadAllText($GeoCachePath, [System.Text.Encoding]::UTF8)
        $parsedCache = $rawCache | ConvertFrom-Json
        if ($parsedCache) {
            foreach ($prop in $parsedCache.PSObject.Properties) {
                $GeoCache[$prop.Name] = $prop.Value
            }
        }
    } catch {
        Write-Log "Kunne ikke læse geo_cache.json, starter med tom cache."
    }
}

function Save-GeoCache {
    try {
        $ordered = [ordered]@{}
        foreach ($k in ($GeoCache.Keys | Sort-Object)) {
            $ordered[$k] = $GeoCache[$k]
        }
        $json = $ordered | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($GeoCachePath, $json, $Utf8NoBom)
    } catch {}
}

function Lookup-PhotonStreet {
    param(
        [string]$StreetName,
        [string]$CityHint,
        [double]$RefLat = 0,
        [double]$RefLon = 0
    )
    if ([string]::IsNullOrWhiteSpace($StreetName)) { return $null }
    $cleanStreet = $StreetName -replace '\bL\.?\s*P\.?\s+Houmøllersvej\b', 'L.P. Houmøllersvej'
    $cleanStreet = $cleanStreet -replace '\bAlle\b', 'Allé'
    $qText = if ($CityHint) { "$cleanStreet, $CityHint, Danmark" } else { "$cleanStreet, Nordjylland, Danmark" }
    $cacheKey = "photon:" + $qText.ToLower().Trim()
    if ($GeoCache.ContainsKey($cacheKey)) {
        return $GeoCache[$cacheKey]
    }

    $encoded = [System.Uri]::EscapeDataString($qText)
    $url = "https://photon.komoot.io/api/?q=$encoded&bbox=8.0,56.5,11.3,57.8&limit=5"

    $res = $null
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        try {
            Start-Sleep -Milliseconds $(if ($attempt -eq 1) { 350 } else { 1000 })
            $res = Invoke-Utf8JsonGet -Url $url -TimeoutSec 12
            break
        } catch {
            if ($attempt -eq 2) {
                Write-Log "Geokodning fejlede for '$qText': $($_.Exception.Message)"
                return $null
            }
        }
    }

    $features = @()
    if ($res -and $res.features) { $features = @($res.features) }
    foreach ($f in $features) {
        if (-not $f.geometry -or -not $f.geometry.coordinates) { continue }
        $lon = [double]$f.geometry.coordinates[0]
        $lat = [double]$f.geometry.coordinates[1]
        if ($lat -lt 56.5 -or $lat -gt 57.8 -or $lon -lt 8.0 -or $lon -gt 11.3) { continue }
        if ($RefLat -gt 0 -and $RefLon -gt 0) {
            $dLat = [Math]::Abs($lat - $RefLat)
            $dLon = [Math]::Abs($lon - $RefLon) * 0.55
            if ([Math]::Sqrt($dLat * $dLat + $dLon * $dLon) -gt 0.18) { continue }
        }
        $entry = @{
            lat = [Math]::Round($lat, 5)
            lon = [Math]::Round($lon, 5)
            vej = if ($f.properties.street) { "$($f.properties.street)" } elseif ($f.properties.name) { "$($f.properties.name)" } else { $cleanStreet }
            by  = if ($f.properties.city) { "$($f.properties.city)" } else { $CityHint }
        }
        $GeoCache[$cacheKey] = $entry
        return $entry
    }
    $GeoCache[$cacheKey] = $null
    return $null
}

function Extract-StreetCandidate {
    param([string]$Headline, [string]$Text, [string]$CityName)
    $combined = "$Headline`n$Text"
    $pattern = '(?:(?:[A-ZÆØÅ]\.?\s*[A-ZÆØÅ]\.?\s+)|(?:[A-ZÆØÅ][a-zæøå]+\s+))?[A-ZÆØÅ][a-zæøå]+(?:vejen|vej|gade|all[eé]|bakken|toften|vænget|parken|stien|torv|plads|stræde|boulevard|ringvej|byvej|skolevej)\b|[A-ZÆØÅ][a-zæøå]+\s+All[eé]\b|Høje\s+Støvring\b'
    $m = [regex]::Match($combined, $pattern)
    if ($m.Success) {
        $candidate = $m.Value.Trim()
        $stopPrefixes = @("Omkørsel", "På", "I", "Ved", "Fra", "Til", "Mod", "Rute", "Linje", "Stoppestedet", "Stoppestederne", "Scheelsminde")
        if ($CityName) {
            $cleanCity = ($CityName -replace '\s*\(.*\)$', '').Trim()
            if ($cleanCity) { $stopPrefixes += $cleanCity }
        }
        foreach ($pfx in $stopPrefixes) {
            $stripped = [regex]::Replace($candidate, "^" + [regex]::Escape($pfx) + "\s+", "", "IgnoreCase").Trim()
            if ($stripped.Length -ge 4 -and $stripped -notmatch '^(?:Vej|Gade|All[eé]|Byvej|Skolevej|Ringvej|Landevej)$') {
                $candidate = $stripped
            }
        }
        if ($candidate.Length -ge 4 -and $candidate -notmatch '^(?:Vej|Gade|All[eé])$') {
            return $candidate
        }
    }
    return $null
}

function Resolve-Location {
    param(
        [string]$Headline,
        [string]$ContentText,
        [array]$MatchedSchedules
    )
    $headLower = ($Headline -as [string]).ToLower()
    $bodyLower = ($ContentText -as [string]).ToLower()
    $routeCities = @()
    foreach ($s in $MatchedSchedules) {
        if ($s.cityName) { $routeCities += $s.cityName.ToLower() }
        if ($s.routeName) { $routeCities += $s.routeName.ToLower() }
    }
    $routeStr = ($routeCities -join " ")

    $found = @()
    $seenNames = @{}

    foreach ($tier in @($headLower, $bodyLower, $routeStr)) {
        if ([string]::IsNullOrWhiteSpace($tier)) { continue }
        foreach ($place in $PlaceLookup) {
            foreach ($alias in $place.aliases) {
                $pattern = "(?<![a-zæøå0-9])" + [regex]::Escape($alias) + "(?![a-zæøå0-9])"
                if ($tier -match $pattern) {
                    if (-not $seenNames.ContainsKey($place.name)) {
                        $seenNames[$place.name] = $true
                        $found += $place
                    }
                    break
                }
            }
        }
        if ($found.Count -gt 0 -and $tier -ne $routeStr) {
            break
        }
    }

    $primaryPlace = if ($found.Count -gt 0) { $found[0] } else { $null }
    $byer = @()
    if ($found.Count -gt 0) {
        $byer = @($found | Select-Object -First 2 | ForEach-Object { $_.name })
    }

    $kommune = if ($primaryPlace) { $primaryPlace.kommune } else { "Ukendt kommune" }
    $lat = if ($primaryPlace) { [double]$primaryPlace.lat } else { 57.0488 }
    $lon = if ($primaryPlace) { [double]$primaryPlace.lon } else { 9.9217 }

    $cityHint = if ($primaryPlace) { ($primaryPlace.name -replace '\s*\(.*\)$', '') } else { "" }
    $street = Extract-StreetCandidate -Headline $Headline -Text $ContentText -CityName $cityHint
    $geo = $null
    if ($street) {
        $refLat = if ($primaryPlace) { [double]$primaryPlace.lat } else { 0 }
        $refLon = if ($primaryPlace) { [double]$primaryPlace.lon } else { 0 }
        $geo = Lookup-PhotonStreet -StreetName $street -CityHint $cityHint -RefLat $refLat -RefLon $refLon
    }

    if ($geo) {
        $lat = [double]$geo.lat
        $lon = [double]$geo.lon
    }

    if ($byer.Count -eq 0) {
        $byer = @("Nordjylland")
    }

    $spotLabel = if ($street) { "$($byer[0]) – $street" } else { $byer[0] }
    $spotKey = (("$($byer[0])-$street").ToLower() -replace '[^a-zæøå0-9]+', '-').Trim('-')
    $areaQuery = if ($street) { "$street, $($byer[0] -replace '\s*\(.*\)$',''), Danmark" } else { "$($byer[0] -replace '\s*\(.*\)$',''), Danmark" }

    return @{
        kommune   = $kommune
        byer      = @($byer)
        lat       = [Math]::Round($lat, 5)
        lon       = [Math]::Round($lon, 5)
        street    = $street
        spotKey   = $spotKey
        spotLabel = $spotLabel
        areaQuery = $areaQuery
    }
}

function Format-IsoDate {
    param($Value)
    if ($null -eq $Value -or [string]::IsNullOrWhiteSpace("$Value")) { return "" }
    if ($Value -is [DateTime]) { return $Value.ToString("yyyy-MM-dd") }
    try {
        return ([DateTime]::Parse("$Value", [System.Globalization.CultureInfo]::InvariantCulture)).ToString("yyyy-MM-dd")
    } catch {
        return "$Value"
    }
}

function Format-IsoDateTime {
    param($Value)
    if ($null -eq $Value -or [string]::IsNullOrWhiteSpace("$Value")) { return "" }
    if ($Value -is [DateTime]) { return $Value.ToString("yyyy-MM-ddTHH:mm:ss") }
    try {
        return ([DateTime]::Parse("$Value", [System.Globalization.CultureInfo]::InvariantCulture)).ToString("yyyy-MM-ddTHH:mm:ss")
    } catch {
        return "$Value"
    }
}

function Format-DkDate {
    param($Iso)
    if ($null -eq $Iso -or [string]::IsNullOrWhiteSpace("$Iso")) { return "" }
    if ($Iso -is [DateTime]) { return $Iso.ToString("dd.MM.yyyy") }
    try {
        return ([DateTime]::Parse("$Iso", [System.Globalization.CultureInfo]::InvariantCulture)).ToString("dd.MM.yyyy")
    } catch {
        return "$Iso"
    }
}

function Build-VidiMapUrl {
    param([string]$TokenBase64)
    if ([string]::IsNullOrWhiteSpace($TokenBase64)) { return $null }
    try {
        $bytes = [Convert]::FromBase64String($TokenBase64)
        $jsonStr = [System.Text.Encoding]::UTF8.GetString($bytes)
        $obj = $jsonStr | ConvertFrom-Json
        if ($obj.id -and $obj.config) {
            $hostUrl = if ($obj.host) { ($obj.host -replace ':$', '') } else { "https://nt.vidi.gc2.io" }
            $db = if ($obj.database) { $obj.database } else { "nt" }
            return "$hostUrl/app/$db/?config=$($obj.config)&state=$($obj.id)&tmpl=embed.tmpl&sea=none&his=none&leg=true&lay=none&bac=true&ful=true&abo=none&loc=none&res=none&mea=none&cle=none&box=none&sig=none&bur=&scr=inline&bra=none&tog=none&notracking=false&dps=1"
        }
    } catch {}
    return $null
}

# --- Hovedkørsel ---
$ModuleId = "c8733849-1d8e-4040-9eab-70e358becbf4"
$BaseApi = "https://appnt.gold.extension.gopublic.dk/api/$ModuleId/trafikinfo"

Write-Log "Starter opdatering fra NT Trafikinfo API..."

try {
    $schedules = @(Invoke-Utf8JsonGet -Url "$BaseApi/schedules")
    $updates = @(Invoke-Utf8JsonGet -Url "$BaseApi/service-updates")
    Write-Log "Hentet $($updates.Count) trafikmeldinger og $($schedules.Count) ruter."
} catch {
    Write-Log "FEJL ved hentning fra NT API: $($_.Exception.Message)"
    exit 1
}

$ScheduleBySid = @{}
foreach ($s in $schedules) {
    if ($s.sid -and -not $ScheduleBySid.ContainsKey($s.sid)) {
        $ScheduleBySid[$s.sid] = $s
    }
}

$RelevantUpdates = @()
foreach ($u in $updates) {
    $cat = "$($u.category)"
    $catGroup = "$($u.categoryGroup)"
    $cause = "$($u.cause)"
    $headline = "$($u.headline)"
    $content = "$($u.contentText)"

    $isRoadworkOrDetour = (
        $catGroup -match "Omkørs" -or
        $cat -match "Omkørs|Vejarbejde|Stoppested" -or
        $cause -match "vej|arbejd|spær" -or
        $headline -match "omkørsel|vejarbejde|kloak|spærret|nedlagt" -or
        $content -match "vejarbejde|kloak\s*arbejde|kloakarbejde|spærres|spærret"
    )
    if ($isRoadworkOrDetour) {
        $RelevantUpdates += $u
    }
}

Write-Log "Fandt $($RelevantUpdates.Count) relevante vejarbejde-/omkørselsmeldinger."

$Items = @()
foreach ($u in $RelevantUpdates) {
    $sids = @()
    if ($u.affectedSchedules) {
        $sids = @($u.affectedSchedules.Split(",") | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
    }
    $matchedSchedules = @()
    $routeNums = @()
    $seenRoutes = @{}
    foreach ($sid in $sids) {
        if ($ScheduleBySid.ContainsKey($sid)) {
            $sch = $ScheduleBySid[$sid]
            $matchedSchedules += $sch
            if ($sch.routeNumber -and -not $seenRoutes.ContainsKey($sch.routeNumber)) {
                $seenRoutes[$sch.routeNumber] = $true
                $routeNums += "$($sch.routeNumber)"
            }
        }
    }

    $interactiveMapUrl = $null
    $staticMapUrl = $null
    $extraLinks = @()

    if ($u.historyReference) {
        try {
            $dm = Invoke-Utf8JsonGet -Url "$BaseApi/detour-maps/$($u.historyReference)" -TimeoutSec 12
            if ($dm) {
                if ($dm.token) {
                    $interactiveMapUrl = Build-VidiMapUrl -TokenBase64 $dm.token
                } elseif ($dm.maps -and $dm.maps.Count -gt 0 -and $dm.maps[0].token) {
                    $interactiveMapUrl = Build-VidiMapUrl -TokenBase64 $dm.maps[0].token
                }
            }
        } catch {}

        try {
            $hl = Invoke-Utf8JsonGet -Url "$BaseApi/him-links/$($u.historyReference)" -TimeoutSec 12
            if ($hl -and $hl.links) {
                foreach ($lnk in $hl.links) {
                    if ($lnk.url) {
                        if (-not $staticMapUrl -and $lnk.url -match "vidi\.gc2\.io") {
                            $staticMapUrl = $lnk.url
                        }
                        $extraLinks += @{
                            label = if ($lnk.label) { "$($lnk.label)" } else { "Åbn link" }
                            url   = "$($lnk.url)"
                        }
                    }
                }
            }
        } catch {}
    }

    if ($u.attachedFileUrl) {
        $extraLinks += @{
            label = if ($u.attachedFileLinkText) { "$($u.attachedFileLinkText)" } else { "Vedhæftet fil" }
            url   = "$($u.attachedFileUrl)"
        }
    }

    $cleanText = ("$($u.contentText)" -replace "\r\n", " " -replace "\n", " " -replace "\s{2,}", " ").Trim()
    $loc = Resolve-Location -Headline "$($u.headline)" -ContentText $cleanText -MatchedSchedules $matchedSchedules

    $startIso = Format-IsoDate $u.periodOfValidityStartDate
    $endIso = Format-IsoDate $u.periodOfValidityEndDate
    $startDk = Format-DkDate $u.periodOfValidityStartDate
    $endDk = Format-DkDate $u.periodOfValidityEndDate
    $dateLabel = if ($startDk -and $endDk -and $startDk -ne $endDk) { "$startDk – $endDk" } elseif ($startDk) { $startDk } else { "" }

    $createdIso = if ($u.createDate) { Format-IsoDateTime $u.createDate } else { $startIso }
    $createdDk = ""
    if ($u.createDate) {
        try {
            $dtCreated = if ($u.createDate -is [DateTime]) { $u.createDate } else { [DateTime]::Parse("$($u.createDate)", [System.Globalization.CultureInfo]::InvariantCulture) }
            $createdDk = $dtCreated.ToString("dd.MM.yyyy kl. HH:mm")
        } catch {}
    }

    $Items += [ordered]@{
        id               = "$($u.id)"
        historyReference = "$($u.historyReference)"
        title            = "$($u.headline)".Trim()
        kommune          = $loc.kommune
        byer             = @($loc.byer)
        lat              = $loc.lat
        lon              = $loc.lon
        spotKey          = $loc.spotKey
        spotLabel        = $loc.spotLabel
        areaQuery        = $loc.areaQuery
        startDate        = $startIso
        endDate          = $endIso
        dateLabel        = $dateLabel
        createDate       = $createdIso
        createDateLabel  = $createdDk
        cause            = "$($u.cause)"
        routes           = @($routeNums)
        info             = $cleanText
        mapUrl           = $interactiveMapUrl
        staticMapUrl     = $staticMapUrl
        extraLinks       = @($extraLinks)
    }
}

$Items = @($Items | Sort-Object -Property @{ Expression = { $_.createDate }; Descending = $true }, @{ Expression = { $_.startDate }; Descending = $true })

Save-GeoCache

$Payload = [ordered]@{
    updatedAt      = $NowDk.ToString("yyyy-MM-ddTHH:mm:ss")
    updatedAtLabel = $NowDk.ToString("dd.MM.yyyy kl. HH:mm")
    sourceUrl      = "https://www.ntrejse.dk/trafikinfo"
    scheduleWindow = "06:00 - 17:00 dansk tid (hver time)"
    totalCount     = $Items.Count
    items          = @($Items)
}

$JsonPayload = $Payload | ConvertTo-Json -Depth 8
$JsContent = "// Automatisk genereret af scripts/opdater_data.ps1 ($($Payload.updatedAtLabel) DK)`r`nwindow.NT_TRAFIKINFO_DATA = $JsonPayload;`r`n"
[System.IO.File]::WriteAllText($DataJsPath, $JsContent, $Utf8NoBom)

$withMap = @($Items | Where-Object { $_.mapUrl -or $_.staticMapUrl }).Count
Write-Log "Færdig! Skrev $($Items.Count) opslag ($withMap med NT-kortlink) til data.js."
