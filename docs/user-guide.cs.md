<p align="right"><a href="user-guide.md">한국어</a> · <a href="user-guide.en.md">English</a> · <b>Čeština</b></p>

# Uživatelská příručka Retrine

Retrine je open source rozšíření pro Spotify na iOS. Přidává nový vzhled ve stylu Liquid Glass, synchronizované texty z více zdrojů s překladem a Karaoke, zvukové efekty, cover art na celou zamykací obrazovku, Živou aktivitu a ovládání soukromí. Rychlé odpovědi a řešení potíží najdeš v [Častých dotazech a řešení potíží](faq.cs.md).

> **Poznámka:** Retrine nikdy nevydává hotové IPA ani balíčky. Vlastní IPA si sestavíš a podepíšeš z dešifrované kopie podporované verze Spotify přes GitHub Actions nebo na Macu či Linuxu. Postup je v [README.cs.md](../README.cs.md#vlastní-sestavení).

## Obsah

- [1. Začínáme a kompatibilita](#1-začínáme-a-kompatibilita)
- [2. Vzhled a navigace](#2-vzhled-a-navigace)
- [3. Nastavení obrazovek](#3-nastavení-obrazovek)
- [4. Přehrávač](#4-přehrávač)
- [5. Texty, překlad a AI](#5-texty-překlad-a-ai)
- [6. Zvuk a přehrávání](#6-zvuk-a-přehrávání)
- [7. Mimo Spotify a zařízení](#7-mimo-spotify-a-zařízení)
- [8. Soukromí, síť a stahování](#8-soukromí-síť-a-stahování)
- [9. Pokročilé a informace](#9-pokročilé-a-informace)

---

## 1. Začínáme a kompatibilita

### Podporované verze a požadavky

Retrine oficiálně podporuje dešifrované IPA verzí Spotify **9.1.90, 9.2.0, 9.2.2, 9.2.4, 9.2.6 a 9.2.10 (hlavní cíl)**. Verze mimo seznam se také spustí, ale v Nastavení modu se nahoře zobrazí upozornění a některé funkce nemusí fungovat správně.

- **Vlastní vzhled Spotify:** iOS 16.1 a novější
- **Živá aktivita a směrování přes WireGuard / proxy:** iOS 17 a novější
- **Karaoke (ztišení vokálů) a hudební haptika na pozadí:** iOS 18 a novější
- **Nový vzhled, cover art na celou zamykací obrazovku, Apple Translate a Apple Intelligence:** iOS 26 a novější

### Instalace, ID balíčku a rozšíření pro Safari

Sestavení přes GitHub Actions má ve výchozím stavu ID `app.retrine.player` a nainstaluje se vedle oficiálního Spotify. Sestavení na Macu má výchozí ID `com.spotify.client` a s podpisem na toto ID oficiální Spotify nahradí. Různá ID balíčku bere iOS jako různé aplikace, takže se mezi nimi přihlášení, nastavení ani stažené skladby samy nepřenesou.

- ID balíčku v IPA musí vždycky odpovídat App ID v tvém podpisovém certifikátu. Ve Featheru zadej App ID do pole **Identifier** a **PPQ protection** nech vypnuté.
- Podpis s bezplatným Apple ID platí 7 dní a počet App ID je hodně omezený, takže s bezplatným účtem budeš většinou muset při sestavení zapnout odebrání rozšíření. Spolu s nimi zmizí i Živá aktivita, rozšíření pro Safari a widgety, Siri a rozšíření oznámení od Spotify.
- **Rozšíření pro Safari (Otevřít v Retrine):** Když sestavení rozšíření obsahuje, otevři v iOS **Nastavení › Safari › Rozšíření**, zapni **Otevřít v Retrine** a povol ho na `open.spotify.com`, `spotify.link` a `spotify.app.link`.

### Úvodní prohlídka a otevření Nastavení modu

Krátce po prvním zobrazení domovské stránky se otevře **Úvodní prohlídka**. Na iOS 26 a novějším je předvybraný **Nový** vzhled, na starším iOS **Původní**. Volba **Bez reklam** je ve výchozím stavu zapnutá. Když ji vypneš, po restartu se vypnou Skrýt reklamy, Skrýt nabídky Premium a Předstírat Premium. Když ji znovu zapneš, zapnou se všechny tři volby. Pokud ji nezměníš, jednotlivá nastavení zůstanou zachována. SponsorBlock se zapíná zvlášť a ve výchozím stavu je vypnutý.

**Nastavení modu** (otevře hlavní obrazovku nastavení **Retrine**) najdeš třemi způsoby:

1. V liště panelů **podrž Domů**.
2. Otevři postranní panel (ikona profilu) a klepni na první řádek, **Nastavení modu**.
3. Otevři nastavení samotného Spotify a úplně dole klepni na **Nastavení modu**.

V Novém vzhledu je pole pro hledání v nastavení nejdřív schované nad seznamem; zobrazíš ho potažením dolů. Hledání zná klíčová slova i korejské počáteční souhlásky a pamatuje si až 6 stránek v části **Nedávno otevřené**. Nastavení označená jako vyžadující restart se projeví, až když Spotify zavřeš a znovu otevřeš.

### Přehled hlavní nabídky Nastavení modu

Nad šesti hlavními částmi se zobrazují případná upozornění na podpis nebo prostředí. Podmíněné řádky uvidíš, jen když je podporuje tvoje sestavení nebo verze iOS.

| Část | Stránky |
|---|---|
| **Vzhled a navigace** | Nový vzhled · Vzhled · Lišta panelů |
| **Obrazovky** | Domů · Hledání a knihovna · Přehrávač · Texty · Clover (sestavení s Cloverem) · Alba · Interpreti · Playlisty · Retrine DJ · Podcasty |
| **Zvuk, přehrávání a vibrace** | Zvukové efekty · Karaoke · Pódium · AutoMix · Přehrávání a místní soubory · Vibrace |
| **Mimo Spotify a zařízení** | Zamykací obrazovka · Živá aktivita (iOS 17 a novější) · Obraz v obraze · Gesta AirPods · Webové ovládání · Rozpoznávání hudby · Společný poslech |
| **Soukromí, síť a stahování** | Premium, reklamy a soukromí · WireGuard a proxy (sestavení s WireGuardem) · Stahování v Pixie (sestavení s Pixie) |
| **Další** | Laboratoř · Statistiky poslechu · Klíče API · Všechny příznaky · O aplikaci |

---

## 2. Vzhled a navigace

### Přepínání mezi Novým a Původním vzhledem

**Cesta:** `Nastavení modu → Vzhled a navigace → Nový vzhled` (výchozí: vypnuto, je potřeba restart)

- **Nový vzhled (zapnuto):** Používá rozhraní Liquid Glass z iOS 26 se skleněnou lištou panelů, miniaturním přehrávačem, texty ve stylu Apple Music a jednoduššími stránkami Domů, Hledat, Knihovna, album, interpret a playlist.
- **Původní vzhled (vypnuto):** Nechá rozhraní samotného Spotify a přidá k němu úpravy, například skrývání prvků, barevný přechod na domovské stránce, AMOLED pozadí a vlastní barvu zvýraznění.
- **Starší než iOS 26:** V řádku je `Na iOS <verze> nevyzkoušeno` a zapnutí je potřeba potvrdit volbou **Zapnout a restartovat**. Výchozí je tmavé rozostření a na podporovaných zařízeních je navíc přepínač **Vzhled → Starší Liquid Glass** (výchozí: vypnuto, restart). Když se Spotify do 15 sekund normálně nespustí, při dalším spuštění se samo vrátí k Původnímu vzhledu a Nový vzhled vypne.

### Vzhled: společné možnosti

**Cesta:** `Nastavení modu → Vzhled`

Nový a Původní vzhled mají každý svoje nastavení, tyhle možnosti ale fungují v obou:

- **Pozadí** (výchozí `Výchozí`, projeví se hned): Pozadí stránek k procházení nastavíš na `Výchozí`, `Jednobarevné` (na začátku `#283448`), `Vlastní fotka` nebo `Cover art hrající skladby`. S pozadím přehrávače na celou obrazovku to nesouvisí.
- **Barvy textu v seznamu skladeb** (projeví se hned): `Barva názvu skladby` a `Barva jména interpreta` nastavíš na `Výchozí` nebo `Vlastní`. Jednotlivé skladby a alba můžeš obarvit i z jejich nabídek (celkem až 500).
- **Barva hromadného výběru** (výchozí `Podle zvýraznění`): Barva označených položek při hromadném výběru.
- **Stránky a značky → Označení tarifu** (výchozí `Výchozí`, projeví se hned): Označení tarifu v profilu nastavíš na `Výchozí`, `Vlastní` (až 64 znaků s vlastní barvou pozadí a textu) nebo `Skrytý`. Mění jen vzhled, ne tvoje předplatné.
- **Písmo a ikona aplikace → Písmo** (je potřeba restart): V Novém vzhledu je výchozí `San Francisco`, v Původním výchozí písmo Spotify. Vybereš si z vestavěných písem, rodin nainstalovaných v iOS, 16 **bezplatných písem** ke stažení (9 korejských, 7 latinkových), nebo zvol **Přidat soubor písma** (`.ttf`, `.otf`, `.ttc`, `.otc`, až 32 souborů / 64 MiB). Aby zůstalo zachované i tučné písmo a kurzíva, vyber najednou soubory všech řezů jedné rodiny.
- **Písmo a ikona aplikace → Ikona aplikace** (projeví se hned): Vyhledáš a přepneš výchozí ikonu a 48 alternativních.
- **Studio cover artů a log:** Tady hledáš, filtruješ a hromadně mažeš vlastní cover arty alb, loga alb, loga interpretů a cover arty složek, které přidáš podržením cover artu alba, jména interpreta nebo přes nabídku složky. Na výběr je 6 efektů obrázku (`Původní`, `Čistý stín`, `Jemná záře`, `Skleněný odstín`, `Jemná viněta`, `Černobílý kontrast`) a měřítko 0,5 až 2×.

### Vzhled: možnosti Nového a Původního vzhledu

**Cesta:** `Nastavení modu → Vzhled`

**Jen Nový vzhled:**

- **Zvýraznění:** `Zdroj barvy zvýraznění` (výchozí `Vybraná` / `Automatická`), `Předvolba barvy zvýraznění` (výchozí `Vlastní` `#37F200`, `Spotify`, `Apple Music`) a výběr `Barva zvýraznění` s naposledy použitými. `Automatická` se řídí otevřenou stránkou a cover artem hrající skladby.
- **Sklo a pohyb:** `Materiál skla` (výchozí `Normální` / `Čiré`, restart), `Odstín skla` (výchozí `Žádný` / `Světlý` / `Tmavý` / `Zvýraznění`, restart), `Odezva skla na dotyk` (výchozí: zapnuto, restart), `Pohyb` (výchozí `Standardní` / `Svižný` / `Omezený`, hned) a `Haptická odezva` (výchozí `Standardní` / `Jemná` / `Vypnuto`, hned). Omezení pohybu v iOS a režim nízké spotřeby animace vždycky zmírní.
- **Motiv → Vybrat nebo upravit motiv** (výchozí `Výchozí tmavý`, hned): Vyber `Výchozí tmavý`, `Světlý`, `Zabarvení podle cover artu`, nebo si přes **Duplikovat motiv** vytvoř až 16 vlastních motivů (název do 40 znaků) a uprav v nich 6 druhů barev pro všechny stránky, Domů, Knihovnu, stránky detailů a Přehrávač. Přejetím po barvě ji vrátíš na zděděnou.
- **Stránky a značky:** `Značka uložení` (výchozí `Od Spotify` / `Jen fajfka` / `Tečka` / `Srdce`, restart), `Označení explicitního obsahu` (výchozí `Od Spotify` / `E` / `19` / `Skryto`, hned), `Tlačítka akcí v záhlaví` (výchozí `Sklo` / `Ploché`, hned), `Název stránky při posouvání` (zapnuto, hned), `Přehrát v barvě stránky` (zapnuto, restart), `Hrající skladba v barvě stránky` (zapnuto, hned) a `Cover art vedle názvu` (jen iPad, projeví se v širokých oknech, zapnuto, hned). `Animovat cover arty na liště a v seznamech`, `Animované sloupce v seznamech`, `Rozostřit cover arty při posouvání` a `Otevírat stránky z cover artu` jsou ve výchozím stavu vypnuté.

**Jen Původní vzhled:** `AMOLED pozadí` (vypnuto, restart), `Předvolba barvy zvýraznění` (výchozí `Spotify` `#1ED760`, restart), `Barva zvýraznění` (restart) a `Skrýt označení explicitního obsahu` (vypnuto, hned). Barevný přechod na domovské stránce Původního vzhledu je v **Obrazovky → Domů**.

### Úprava nabídek

**Cesta:** `Nastavení modu → Vzhled → Nabídky` (projeví se hned)

Upravíš nabídky `⋯` u skladeb, alb a playlistů (v obou vzhledech; rozložení pro alba a playlisty se ukládá pro každý vzhled zvlášť) a v přehrávači Nového vzhledu.

- **Jak se objeví položky Spotify:** Jednotlivé akce Spotify se v editoru zobrazí, až když **danou nabídku `⋯` jednou otevřeš**. U nabídky skladby otevři `⋯` vedle skladby v albu nebo playlistu.
- **Úpravy:** Nabídky přehrávače, alb a playlistů v Novém vzhledu mají tři části (`Hlavní nabídka`, `Více`, `Skryté`; přepínáš je klepnutím). Ostatní nabídky mají `Hlavní nabídka` a `Skryté`. Pořadí změníš tažením; blok `Možnosti Spotify` skrýt nejde. Výchozí stav vrátíš klepnutím na **Obnovit výchozí** vpravo nahoře.
- **Další přepínače:** `Zobrazit ikony v nabídce` (jen Nový vzhled, výchozí: zapnuto) a `Album v nabídkách skladeb` (oba vzhledy, výchozí: vypnuto).
- **Zobrazit vydání skladby:** Najdeš ho v nabídkách skladeb (oba vzhledy) a v nabídce přehrávače Nového vzhledu; projde část katalogu prvního interpreta na Spotify a singly ostatních uvedených interpretů a najde další vydání, na kterých skladba je.

### Lišta panelů

**Cesta:** `Nastavení modu → Lišta panelů` (všechny změny se projeví hned)

Nový a Původní vzhled mají každý svůj seznam panelů. **Přidat panel** nabízí 17 připravených (Domů, Hledat, Tvoje knihovna, Oblíbené skladby, Playlisty, Alba, Interpreti, Podcasty, Audioknihy, Stažené, Tvoje epizody, Procházet, Novinky, Vytvořeno pro tebe, Koncerty, Fronta, Vytvořit) a k tomu odkazy pro sdílení ze Spotify a adresy `spotify:`.

- **Lišta panelů v Novém vzhledu:** Má živý náhled a k tomu `Vlastní lišta panelů` (výchozí: zapnuto; po vypnutí se zobrazí panely Spotify a tvůj seznam zůstane uložený), `Ikony a názvy` / `Jen ikony` (výchozí `Ikony a názvy`), `Symboly Apple` (zapnuto), `Panely v barvě zvýraznění` (jen starší než iOS 26, vypnuto), `Ztmavení pod lištou` (zapnuto; rozostření 0 %, ztmavení 50 %, výška 88 pt), `Shader lišty panelů` (sestavení s Cloverem, vypnuto), `Vibrovat při přepínání panelů` (zapnuto, řídí se volbou Vibrace › Ovládání), `Otevřít klávesnici v Hledat` (vypnuto) a `Odstín skla` (výchozí `Výchozí`).
- **Uspořádání panelů v Novém vzhledu:** Panely přetahuj mezi částmi **Hlavní lišta** a **Zvlášť, vpravo**. Klepnutím na název panelu upravíš popisek, ikonu, odkaz nebo umístění a klepnutím na fajfku ho zobrazíš nebo skryješ. Když skryješ všechny, vrátí se původní panely Spotify. Na iOS starším než 26 stojí zvlášť jen **poslední viditelný panel** oddělené skupiny, celé pořadí ale zůstane uložené.
- **Lišta panelů v Původním vzhledu:** `Vlastní navigační lišta` (zapnuto), seznam, ve kterém pořadí měníš tažením a panely skrýváš klepnutím, `Přidat panel…`, `Oddělené panely` (přepínač pro každý panel, ve výchozím stavu všechny vypnuté) a `Použít pořadí Spotify`.

---

## 3. Nastavení obrazovek

### Domů

**Cesta:** `Nastavení modu → Domů` (většina změn vyžaduje restart)

- **Domů v Novém vzhledu:** `Vzhled domovské stránky` (zapnuto), `Skleněné zkratky` (zapnuto), `Nejlepší výběr` (zapnuto), `Zdroj karet` (výchozí `První řada`), `Barva za Nejlepším výběrem` (zapnuto), `Zobrazit nadpis Nejlepšího výběru` (vypnuto), `Barva hrající skladby` (vypnuto), `Zkratky` (zobrazeno), `Podcasty a audioknihy` (zobrazeno, hned), `Tlačítko Sledované` (vypnuto, hned), `Název zůstává při posouvání` (vypnuto), `Návrhy skladeb` (vypnuto), `Ukázky videí a playlistů` (vypnuto) a `Plynoucí pozadí` (vypnuto, hned; `Rychlost pohybu` výchozí `Normální`, `Pulzovat do rytmu` vypnuto).
- **Řady:** V seznamu **Řady** jsou řady s hudbou, které se na domovské stránce objevily za posledních 30 dní, a každá má svůj přepínač. Podržením nadpisu řady na domovské stránce vybereš **Použít pro Nejlepší výběr**, **Obnovit na První řadu** nebo **Skrýt řadu**. V pátek má okraj tlačítka v záhlaví domovské stránky automaticky barvy podle cover artu New Music Friday (jinak je růžový a fialový).
- **Domů v Původním vzhledu:** `Barevný přechod` (`Zobrazit` vypnuto; 8 barev, 3 intenzity, 4 výšky), `Obnovit potažením` (vypnuto) a část `Skrýt na domovské stránce` (`Filtry`, `Mřížka zkratek`, `Propagační karty`, `Karty s ukázkami`, vše vypnuto). Nastavení karty DJ je v obou vzhledech v **Obrazovky → Retrine DJ**.

### Hledání a knihovna

**Cesta:** `Nastavení modu → Hledání a knihovna` (je potřeba restart)

- **Oba vzhledy:** `Zobrazit počty přehrání na Spotify` pro `Výsledky hledání`, `Oblíbené skladby` a `Oblíbené skladby podle interpreta` (vše vypnuto) a `Připnout hledání a řazení` (vypnuto). V **Oblíbených skladbách** klepni na **Vybrat** a označíš víc skladeb najednou (vybrat všechny nebo viditelné, zrušit výběr, přidat do playlistu, přidat do fronty, odebrat z Oblíbených skladeb).
- **Abecední rejstřík a vlastní filtry** (ve výchozím stavu vypnuté): V Novém vzhledu otevři **Playlisty** nebo **Playlisty → Oblíbené skladby**, v Původním vzhledu **Hledání a knihovna**. Rejstřík zapni pro každý seznam zvlášť a znovu ho otevři. Klepnutím nebo tažením přejdeš na název (`#` pro čísla a symboly). V Oblíbených skladbách přidej přes `+` nebo tlačítko filtru žánr či náladu a potvrď službu a počet skladeb. Apple Intelligence pracuje v zařízení. Cloudová služba dostane název filtru, názvy skladeb a interprety a může účtovat poplatky. Další klepnutí prověří jen nové skladby. Podržením filtr přejmenuješ, spustíš novou analýzu nebo ho odstraníš.
- **Jen Nový vzhled:** `Skrýt v Hledání` (`Řady videí` a `Všechno ostatní` jsou ve výchozím stavu skryté; karty kategorií zůstanou), `Tónované sklo` (zapnuto), `Kódy Spotify` (vypnuto, přidá do záhlaví tlačítko skeneru), `Barva nejlepšího výsledku` (zapnuto), `Kompaktní knihovna` (vypnuto, místo filtrů zobrazí nabídku řazení a zobrazení), `Stažené singly` (vypnuto, přidá vedle Playlistů a Alb filtr Singly; EP zůstanou v Albech), `Barva hrající skladby` (vypnuto), `Cover art Oblíbených skladeb` (výchozí `Výchozí`, 4 styly, hned), `Hledat v playlistech a Oblíbených skladbách potažením dolů` (zapnuto) a společné ovládání volby `Plynoucí pozadí`.
- **Jen Původní vzhled:** `Skrýt řadu videí v Hledání` (vypnuto) a 7 volitelných přepínačů příznaků Knihovny (vše vypnuto).

### Alba, interpreti a playlisty

**Cesta:** `Nastavení modu → Alba` / `Interpreti` / `Playlisty` (je potřeba restart)

Alba i playlisty mají vlastní `Styl záhlaví`: `Klasické` (výchozí), `Kulaté` nebo `Vedle sebe`. Rozložení cover artu, barva stránky podle cover artu a `Cover art s CD` patří ke stylu Klasické. U alb zapni `Cover art s CD` (výchozí: vypnuto) a vybereš si `Vzhled disku` (výchozí `Cover art`, `Barva alba`, `Stříbrný` nebo `Žádný`), `Vysunout disk při otevření` a `Odlesky při naklonění` (obojí zapnuto) nebo `Animovaný cover art na disku` (vypnuto). Klepnutím na vysunutý disk ho roztočíš nebo zvětšíš, klepnutím na obal CD zobrazíš cover art.

- **Alba (Nový vzhled):** `Rozložení cover artu` (výchozí `Karta` / `Celá obrazovka`; `Barva stránky podle cover artu` je u celé obrazovky vypnuté), `Obrázek interpreta` (zapnuto), `Přesunout tlačítko Stáhnout do nabídky ⋯` (vypnuto), `Odpočet do vydání alba` (zapnuto), `Stručné údaje o albu` (vypnuto), `Animované cover arty` (zapnuto, asi 5 MB na každý, v režimu nízké spotřeby se nehýbou), `Text o albu` (výchozí `Pod skladbami` / `Pod tlačítkem Přehrát` / `Vypnuto`), `Žánr alba` (vypnuto), `Hledat ve skladbách potažením dolů` (zapnuto), `Zobrazit tlačítko vyhledávání` (vypnuto), `Čísla skladeb` (vypnuto), `Počty přehrání` (výchozí `V řádku` / `V nabídce` / `Vypnuto`) a `Zdroj počtů` (výchozí `Tvoje přehrání` / `Přehrání na Spotify`). Přepínače pro prvky v dolní části stránky jsou ve výchozím stavu nastavené na skrytí (když Spotify není v angličtině, platí `Všechno ostatní`).
- **Doporučená alba** (Nový vzhled, ve výchozím stavu vypnuto): Místo návrhů Spotify se pod skladbami zobrazí alba a EP z rádia alba. Pokud zaznamenáváš přehrání, Retrine upřednostní interprety, které posloucháš, a vynechá už přehraná alba.
- **Podržení cover artu alba:** Vyber `Automaticky`, `Další edice…` (animované cover arty z Apple Music od stejného interpreta a se stejným názvem), `Vybrat z Fotek…` (fotka nebo video do 30 s), `Studio cover artů a log`, nebo `Zrušit můj výběr`. Se zapnutou volbou **Předstírat Premium** je v nabídce alba `⋯` i **Přidat do fronty**.
- **Interpreti (Nový vzhled):** `Používat loga z Apple Music` (zapnuto; logo nahradíš podržením jména nebo loga), `Animovaný obrázek interpreta` (zapnuto), `Styl záhlaví` (výchozí `Klasický` / `Portrét` / `Kruh`), `Efekt loga` (výchozí `Vypnuto`; deset efektů Metal kreslených v zařízení, projeví se bez restartu), `Reaguje na naklonění` (zapnuto, potřebuje efekt loga; při omezení pohybu, v režimu nízké spotřeby nebo při přehřátí se nehýbe), `Kulaté Přehrát u interpreta` / `Vyříznuté Přehrát` / `Přehrát v barvě zvýraznění` (vše vypnuto), `Fotka interpreta` (výchozí je jen Spotify; Apple Music jde přidat), `Barva stránky podle fotky` (vypnuto), `Měsíční posluchači v části O interpretovi` (vypnuto), `Srdce jako ikona Sledovat` (vypnuto), `Videa` a `Panely Hudba, Video a Merch` (ve výchozím stavu skryté) a `Výběr interpreta` / `Odpočet do vydání` / `O interpretovi` (ve výchozím stavu zobrazené). Patří sem i **Skrytá vydání**, hledání v diskografii (`Vydání, skladba, interpret, rok nebo typ`, včetně skladeb a spolupracujících či hostujících interpretů), vlastní fotka nebo video v záhlaví interpreta (podrž záhlaví, smyčka bez zvuku do 30 s), počet nejhranějších skladeb v části **Populární** (podle Spotify nebo 1 až 10) a skrytí počtů přehrání.
- V úplné diskografii interpreta klepni na překrývající se obdélníky a **zkontroluj duplicity a kompilace**. Předem se vyberou jen kopie se stejnými nahrávkami. Přes ⓘ si prohlédni skladby, uprav výběr a potvrď skrytí. Vydání můžeš obnovit v části **Skrytá vydání**. U kompilací uvidíš skladby interpreta. ★ označuje ty, které na jeho ostatních vydáních mimo kompilace nenajdeš ani mezi skrytými. Ve vyhledávání můžeš pokračovat nebo zopakovat neúspěšné dotazy.
- **Playlisty (Nový vzhled):** `Rozložení cover artu` (výchozí `Celá obrazovka`), `Otevřít cover art klepnutím` (zapnuto), `Animované cover arty` (zapnuto; podržením cover artu vybereš fotku nebo video), `Autor a délka` (zapnuto), `Obrázek autora` (zapnuto), `Popis` (zapnuto), `Zobrazit počty přehrání na Spotify` (vypnuto), `Tlačítka úprav` (skryto), `Doporučené skladby` (zobrazeno) a `Seřadit a Mix` (zapnuto). V nabídkách alb a playlistů `⋯` je **Přeložit texty hromadně**.
- **Původní vzhled (alba, interpreti, playlisty):** Nabízí pozadí z cover artu, přepínače pro skrytí prvků záhlaví a stránky, hledání ve skladbách alba a počty přehrání (většina je ve výchozím stavu vypnutá).

### Clover (shadery Metal)

**Cesta:** `Nastavení modu → Clover` (jen sestavení s Cloverem, projeví se hned)

Přímo v zařízení kompiluje shadery Metal a WGSL pro přehrávač, texty, lištu panelů (potřebuje Nový vzhled) a zamykací obrazovku (potřebuje iOS 26 nebo novější).

- **Ovládání:** `Zapnout Clover` (vypnuto), `Výkon` (výchozí `Automaticky`, `Úspora baterie` 20 fps/40 %, `Vyvážený` 30 fps/55 %, `Kvalita` 60 fps/100 %), `Jasná místa v HDR` (vypnuto, na podporovaných displejích), `Shader přehrávače` / `Shader textu` / `Shader na zamykací obrazovce` (výchozí u všech `Vypnuto`), `Upravit vybraný shader`, `Importovat shader ze Souborů` (ZIP s konceptem WGSL, JSON z Workshopu nebo zdrojový soubor Metal; do 8 MB) a `Znovu prohledat knihovnu`.
- **Zamykací obrazovka a omezení výkonu:** Shadery na zamykací obrazovce umí smyčku dlouhou 6 sekund nebo volbu `Synchronizovaná karta na zamykací obrazovce` a po dobu, co jsou zapnuté, nahrazují běžný cover art i text na zamykací obrazovce. V režimu nízké spotřeby a při velkém zahřátí zařízení se efekty samy pozastaví.

---

## 4. Přehrávač

### Pozadí přehrávače (Nový vzhled)

**Cesta:** `Nastavení modu → Přehrávač` (nahoře živý náhled, projeví se hned) nebo v přehrávači `⋯ → Pozadí`

V části **Za přehrávačem** vyber `Cover art` (výchozí), `Černá` (`Čistě černé`) nebo `Tvoje fotka`. S volbou `Cover art` máš na výběr pět stylů:

| Styl | Jak se chová a co jde nastavit |
|---|---|
| **Statické** | Rozostřený cover art alba drží na místě. |
| **Barevné** (výchozí) | Barvy vybrané z cover artu se pomalu přelévají. |
| **Tekuté** | Rozostřený cover art plyne a při pozastavení se zastaví. Možnosti: `Styl` (výchozí `Plynulé` přes GPU / `Lehké`), `Rychlost` (100 %), `Zvlnění` (100 %), `Rozostření` (24), `Sytost` (110 %), `Jas` (100 %), `Zrno` (100 %, jen Plynulé) a `Obnovit`. |
| **Animované** | Přehrává Canvas ze Spotify nebo animované cover arty alb z Apple Music. Nastavíš, co se ukáže, když klip chybí: `Skladba bez klipu` (výchozí `Tekuté`, dál Statické, Barevné, Cover art na celou obrazovku a Vizualizér), a volbu `Nechat pozadí nehybné` (vypnuto). Pořadí zdrojů změníš v **Přehrávání a místní soubory → Zdroje obrázků**. |
| **Vizualizér** | Čtyři styly, které reagují na zvuk (**Kopce** výchozí, **Sloupce**, **Mlhovina**, **Halo**), a tři podle synchronizovaného textu (**Text**, **Plakát**, **Střih**). `Střídat styly` a `Ignorovat varování před přehřátím` jsou ve výchozím stavu vypnuté. |

Když je v přehrávači Nového vzhledu zapnutá volba `Zmenšit cover art při pozastavení` (výchozí: zapnuto, hned), cover art se při pozastavení zmenší na 80 % (při omezení pohybu v iOS zůstane v plné velikosti a ztmaví se). Po vypnutí zůstane na 100 % a neztmaví se.

### Ovládání, tlačítka, režim na šířku a fronta

**Cesta:** `Nastavení modu → Přehrávač`

- **Ovládání v Novém vzhledu:** `Sklo v záhlaví` (zapnuto, horní ovládání AI DJ), `Odkud se přehrává` (výchozí: **vypnuto**), `Hlasitost` (zapnuto, restart), `Barva podle cover artu` (vypnuto, restart), `Řádek textu` (vypnuto, restart; výchozí velikost 19 pt), `Zmenšit cover art při pozastavení` (zapnuto, hned), `CD u cover artu` (vypnuto), `Zjednodušit názvy skladeb` (vypnuto), `Přetáčení číslic času` (zapnuto, restart), `Tlačítko přidání` (výchozí `Vypnuto` / hvězdička, Spotify, srdce; restart), `Skrýt tlačítko Nelíbí se mi` (vypnuto), `Skrýt tlačítko AI chatu` (vypnuto), `Ikony aplikace Hudba` (zapnuto), `Ikony výstupu zvuku` (zapnuto), `Obarvit tlačítko zařízení` (zapnuto), `Stránky a přehrávač podcastů` (zapnuto, restart) a `Zavírání přehrávače jako v Hudbě` (vypnuto, restart).
- **Tlačítka a prvky v Novém vzhledu:** V části `Tlačítka` (restart) jsou `Náhodné přehrávání` a `Opakovat` ve výchozím stavu zobrazené a `Video` (Přepnout na video) skryté. V části `Prvky přehrávače` nastavíš `Pole hledání ve frontě`, `Tlačítko možností textu` a `Čas při posouvání textu` na `Sklo` (výchozí), `Bez skla` nebo `Skryto`.
- **Přehrávač na šířku (Nový vzhled, jen iPhone):** `Přehrávač na šířku` (výchozí: vypnuto) dovolí otočení na šířku i se zavřeným textem a má volby `Tlačítko 1` / `Tlačítko 2`, `Rozložení` (`Vedle sebe` výchozí / `Kino`), `Umístění cover artu v režimu Vedle sebe` (`Vlevo` výchozí / `Vpravo`), `Zobrazit hodiny`, `Průběh přehrávání`, `Zobrazit text, když je k dispozici`, `Nechat obrazovku při přehrávání zapnutou` a `Skrýt ovládání jen klepnutím` (výchozí u všech: vypnuto).
- **Fronta:** `Fronta` má v Novém vzhledu výchozí hodnotu `Spotify`. S volbou `Apple Music` (je potřeba restart) se fronta otevře uvnitř přehrávače a má náhodné přehrávání, opakování, časovač spánku, AutoMix a úchyty pro změnu pořadí (na iPadu ve dvou sloupcích je fronta vždycky vedle cover artu). `Zobrazit ve frontě nedávno přehrané skladby` (zapnuto, až 10 skladeb) přidá tlačítko **Vymazat**, které položky jen skryje na této stránce a historii poslechu ve Spotify nemění.
- **Oznámení „Přidáno do fronty“ (oba vzhledy):** Styl (výchozí `Výchozí` / `Kompaktní` / `Vypnuto`), `Doba zobrazení` (výchozí `Výchozí` / 1 až 3 s) a `Zavřít přejetím dolů` (vypnuto).

### Miniaturní přehrávač, gesta, rychlost a výška tónu, kvalita zvuku

**Cesta:** `Nastavení modu → Přehrávač`

- **Miniaturní přehrávač v Novém vzhledu:** `Minimalizovat při posouvání` (zapnuto), `Rozbalit při posouvání nahoru` (jen starší než iOS 26, zapnuto), `Tlačítko zařízení při minimalizaci` (vypnuto), `Interpret pod názvem při minimalizaci` (vypnuto), `Interpreti` (výchozí `Všichni` / `Hlavní interpret` / `Žádní`), `Tlačítko Další` (zapnuto), `Tvar cover artu` (výchozí `Kruh` / `Zaoblený čtverec`), `Odstín skla` (výchozí `Výchozí` / `Barva podle cover artu` / `Vlastní`), `Tlačítko zařízení` (výchozí: **vypnuto**), `Skrýt ukazatel průběhu` (vypnuto), `Pruh „Posloucháš na zařízení“` (zapnuto) a `Tlačítko Líbí se mi` (vypnuto, restart).
- **Přehrávač v Původním vzhledu:** Má části `Miniaturní přehrávač`, `Fronta a zařízení`, `Obrazovka přehrávače` (pozadí z cover artu, skleněná tlačítka v záhlaví, vypnutí Canvasu a další), `Skrýt karty pod přehrávačem` a `Skrýt v přehrávači` (výchozí u všech: vypnuto, doporučuje se restart).
- **Gesta (oba vzhledy):** `Dvojité klepnutí na přehrávač` (výchozí: vypnuto) nastavuje `Rozdělení` (výchozí `Tři sloupce` / `Dva sloupce` / `Tři krát tři`), `Krok posunu` (výchozí 10 s) a akci pro každou zónu. `Podržením okraje změníš rychlost` (výchozí: zapnuto, 2×; na výběr 1,5×/2×/3×) dočasně zrychlí přehrávání, dokud držíš levou nebo pravou třetinu cover artu.
- **Klepnutí na cover art a kvalita zvuku (oba vzhledy):** `Cover art na celou obrazovku klepnutím` (výchozí: zapnuto; neplatí, když klepnutí patří nastavenému gestu) a `Kvalita zvuku` (výchozí: vypnuto, hned; pod ukazatelem průběhu zobrazí označení a klepnutím na něj uvidíš vzorkovací frekvenci a zdroj. I se zapnutými Bezeztrátovými soubory ukazuje stream ze Spotify).
- **Pamatovat rychlost a výšku tónu (oba vzhledy, výchozí: zapnuto):** V přehrávači otevři `⋯ → Rychlost, výška tónu a dozvuk` a uprav rychlost (0,5 až 2×), výšku tónu (−12 až +12 půltónů), dozvuk (0 až 100 %), `Výška tónu podle rychlosti` (zapnuto) a `Zachovat rychlost a výšku tónu pro skladbu` (až 200 uložených skladeb).

---

## 5. Texty, překlad a AI

### Vzhled textu, styly a zobrazení

**Cesta:** `Nastavení modu → Texty` (vzhled, výslovnost, furigana, zpoždění a automatický překlad se projeví hned)

Stránka textů v Novém vzhledu má nahoře živý náhled s pěti **předvolbami rozložení**: `Apple Music` (výchozí: 34 pt, 24 pt, 100 %, 100 %, 100 %), `Velký`, `Kompaktní`, `Klidný` a `Živý`. V **Upravit → Doladit vzhled** doladíš velikost textu (22 až 40 pt), řádkování (12 až 40 pt), rozostření, záři a vlnu (0 až 200 %), `Pozice zpívaného řádku`, `Okolní řádky`, měřítko `V přehrávači` / `Na šířku a celá obrazovka` a `Pohyb slov`.

- **Styly textu** (Nový vzhled, výchozí `Apple Music`): Na kartách s živou ukázkou vyber `Apple Music`, `Polární záře`, `Neon`, `Třpyt` nebo `Obrys`.
- **Barvy textu** (Nový vzhled, výchozí `Výchozí`): Vyber `Vše bílé`, `Vlastní barvy` (sólo, hlavní a druhý hlas v duetu, doprovodné vokály) nebo `Barva podle cover artu`. Další přepínače: `Zvýraznit rýmy` (vypnuto) a `Studium slovíček` (vypnuto; s nastavenou AI jí odesílá jednotlivé řádky).
- **Velikost podle typu textu** (Nový vzhled): Tažením změníš, co má být nejvýraznější (`Text skladby`, `Výslovnost`, `Překlad`), a u každého nastavíš velikost (80 až 130 %), tloušťku a jas (40 až 140 %).
- **Přepínače zobrazení (Nový vzhled):** `Simulovat časování slov` (vypnuto, u textu časovaného po řádcích odhadne pohyb slov), `Výslovnost` (vypnuto), `Písmo výslovnosti` (výchozí `Latinka` / `Hangul`; Hangul čte japonštinu a čínštinu offline a nahrazuje čtení japonštiny), `Čtení japonštiny` (výchozí `Romaji` / `Hiragana`), `Furigana` (vypnuto, čtení nad znaky kandži), `Nechat obrazovku zapnutou` (zapnuto), `Plynulý text (120 Hz)` (zapnuto), `Pojmenovat pauzy` (vypnuto), `Doprovodné vokály až na jejich místě` (vypnuto), `Zvýraznění při klepnutí` (zapnuto), `Skrýt ovládání` (výchozí `Všechno` / `Vypnuto` / `Ponechat název`), `Ponechat mikrofon` (zapnuto), `Text za mikrofonem` (vypnuto) a `Text na šířku` (zapnuto).
- **Zobrazení v Původním vzhledu:** `Skleněný text` (výchozí: vypnuto, doporučuje se restart).
- **Posun klepnutím (Nový vzhled):** Klepni na synchronizovaný (časovaný) řádek textu a přehrávání skočí přesně tam. Funguje to samo a nemá to žádný přepínač (u textu bez časování se nic neposune). `Zvýraznění při klepnutí` (výchozí: zapnuto) ovládá jen bliknutí za řádkem, na který klepneš; po vypnutí posun klepnutím funguje dál. Klepnutí na `Řádek textu` pod cover artem v přehrávači otevře text a neposouvá.
- **Sdílení a význam řádků (Nový vzhled):** Podrž libovolný řádek a vyber `Kopírovat`, `Sdílet` nebo `Sdílet jako kartu` (až 6 řádků, volitelně s výslovností). `Význam řádků` (výchozí `Vypnuto` / `Od interpreta` / `Interpret a redakce` / `Všichni`) zobrazuje poznámky z Genius a s volbou Vysvětlit odkazy od AI nesouvisí.

### Časování a synchronizace

**Cesta:** `Nastavení modu → Texty → Časování → Obecné zpoždění` (oba vzhledy, výchozí `0 ms`, hned)

- **Obecné zpoždění:** 0 až 1000 ms po 25 ms; kladné hodnoty zobrazí text později a vyrovnají zpoždění zvuku přes Bluetooth.
- **Synchronizace pro skladbu a zařízení (Nový vzhled):** V rohové nabídce textu otevři **Synchronizace** a posuň `Tato skladba` (až 500 uložených skladeb) a připojená sluchátka nebo reproduktor o −5000 až +5000 ms po 10 ms nebo 100 ms. Výsledný posun je `obecné zpoždění + posun skladby + posun výstupního zařízení`.

### 17 zdrojů textů, ukládání offline a import

**Cesta:** `Nastavení modu → Texty → Zdroje` / `Offline a importované texty`

Retrine zná 17 zdrojů a po čisté instalaci je zapne v pořadí **Importované texty → BiniLyrics → Open Lyrics → LyricsPlus → Musixmatch → (Spicy Lyrics / Deezer, když jsou nastavené) → LRCLIB → (Genie pro korejštinu / PetitLyrics pro japonštinu / KuGou pro čínštinu)**. Zapnout a přeskládat můžeš i Unison, NetEase, Bugs, ALSong, QQ Music a Genius. Genius nemá časování; Bugs, Genie a ALSong mají jen časování po řádcích.

- **Způsob dotazování a typy textů:** `Způsob dotazování` má výchozí hodnotu **Nejdřív časování slov** (až 3 zdroje souběžně s ohledem na pořadí), dál nabízí `Popořadě` (`Upřednostnit časování po slovech` výchozí: vypnuto) a `Všechny najednou`. Typ u každého zdroje je ve výchozím stavu `Všechny` (jde vybrat i `Jen synchronizované` nebo `Jen synchronizované po slovech`). `Texty ke každé skladbě` je ve výchozím stavu zapnuté, `Zobrazit zdroj` (Nový vzhled) vypnuté.
- **Účty zdrojů:** V části `Účty zdrojů` zadáš údaje pro Spicy Lyrics (veřejný klíč) nebo Deezer (ARL).
- **Změna zdroje a hledání pro současnou skladbu (Nový vzhled):** V přehrávači přes `⋯ → Zdroj textu` nebo v textu přes `Synchronizace` změníš zdroj, případně přes **Hledat text** (LRCLIB / ALSong) najdeš text a připneš ho (zpátky ho vrátíš volbou `Automaticky`).
- **Offline a import:** `Ukládat texty pro poslech offline` (výchozí: zapnuto, až 1000 záznamů / 30 MiB) a `Ukládat texty ke stahování v Pixie` (výchozí: vypnuto). V části `Importované soubory s texty` importuješ nebo vložíš soubory `.lrc`, `.ttml`, `.xml` nebo `.txt` (do 1 MB).

### Přehled překladu a AI

**Cesta:** `Nastavení modu → Texty → Překlad a AI` (v obou vzhledech; označené položky jen v Novém vzhledu)

| Část | Možnosti a výchozí hodnoty |
|---|---|
| **Automatický překlad** | `Jazyk překladu` (výchozí `Jakýkoli · jazyk iPhonu`, 30 jazyků), `Automatický překlad` (vypnuto; zapnutím se zapne i zobrazení překladu), `Pořadí překladačů` (jde přeskládat), `Překládat každou skladbu` (Nový vzhled, vypnuto), `Vymazat pravidla jazyků…` (Nový vzhled), `Překládat názvy skladeb` (Nový vzhled, vypnuto) |
| **Služby** | `Zadání pro překlad` (do 4000 znaků, platí pro překlad textů přes Gemini, Claude a služby kompatibilní s OpenAI), `Překládat v iPhonu` (zapnuto), `Apple Intelligence` (zapnuto), `Gemini`, `Claude`, `Kompatibilní s OpenAI`, `Klíč API pro DeepL`, `Bing Translator` (vypnuto), `Překladač Google` (vypnuto) |
| **Možnosti a úložiště** | `Výslovnost od AI` (Nový vzhled, výchozí `Písmo mého jazyka` / `Latinka` / `IPA`), `Kulturní poznámky` (Nový vzhled, vypnuto), `Uložené překlady` (export JSON/ZIP, import, obnovení, smazání) |

- **Výchozí pořadí automatického překladu:** `Apple Translate → Bing Translator → Překladač Google → DeepL → Gemini → Claude → Tvoje AI služba (Kompatibilní s OpenAI) → Apple Intelligence`. Nenastavené a nepodporované služby se přeskočí a k další službě jdou jen řádky, které ještě chybí.
- **Překládat názvy skladeb:** Odesílá jen název a interpreta. Nejdřív zkusí Apple Translate v zařízení a pak první zapnutou online službu v pořadí `Bing → Google → DeepL → Gemini → Claude → Kompatibilní s OpenAI` (Apple Intelligence nepoužívá).
- **Pravidla jazyků (Nový vzhled):** V rohové nabídce textu otevři `Jazyk skladby → Zapamatovat pro jazyk: <jazyk>` a zobrazení překladu a výslovnosti se uloží pro každý jazyk zvlášť.

### Překladače a nastavení klíčů API

Všechny klíče API jsou uložené jen v Klíčence tvého iPhonu a do zálohy nastavení se nikdy neexportují.

- **Apple Translate (`Překládat v iPhonu`, výchozí: zapnuto, bez klíče):** Na **iOS 26 a novějším** běží celý v zařízení. V iOS si v **Nastavení › Aplikace › Přeložit › Jazyky** stáhni balíček zdrojového i cílového jazyka, aby automatický překlad fungoval bez dotazů.
- **Apple Intelligence (výchozí: zapnuto, bez klíče):** Na **iOS 26 a novějším** běží celá v zařízení, pokud je k dispozici systémový jazykový model a cílový jazyk.
- **Překladač Google a Bing Translator (výchozí: vypnuto, bez klíče):** Po zapnutí odesílají text na svoje veřejné webové adresy.
- **DeepL (`Klíč API pro DeepL`):** Zadej svůj klíč DeepL API (s předplatným na webu DeepL nesouvisí). Klíče s koncovkou `:fx` použijí automaticky adresu Free, všechny ostatní Pro.
- **Gemini:** Ulož klíč API z Google AI Studio a pak vyber `Model` (hledáním nebo ručním zadáním), úroveň `Přemýšlení` (výchozí `Nízké`) a `Časový limit` (výchozí 120 s).
- **Claude:** Ulož klíč API z Claude Console a vyber `Model`.
- **Kompatibilní s OpenAI:** V poli `Služba` vyber předvolbu (OpenAI, OpenRouter, Groq, Perplexity, Pollinations nebo Vlastní), nebo do pole `Adresa` zadej základní URL (bez `/chat/completions`). Ulož `Klíč API` pro daného hostitele, vyber `Model` a všechno ověř přes **Zkontrolovat připojení** a **Otestovat překlad**.
- **Výslovnost přes AI, kulturní poznámky a hromadný překlad (Nový vzhled):** `Napsat výslovnost` a `Vysvětlit odkazy` v nabídce textu používají tvůj klíč Gemini, Claude nebo služby kompatibilní s OpenAI. `⋯ → Přeložit texty hromadně` u alb a playlistů použije první dostupnou službu z tvého pořadí překladačů a už uložené skladby přeskočí.

---

## 6. Zvuk a přehrávání

### Zvukové efekty (ekvalizér, AutoEq, Konvolver a Liveprog)

**Cesta:** `Nastavení modu → Zvukové efekty` (oba vzhledy, všechny změny se projeví hned)

Hlavní přepínač **Efekty** i přepínače všech 11 modulů jsou ve výchozím stavu **vypnuté**. **Řízení výstupu** (`Výstupní zesílení` `0 dB`, `Práh limiteru` `-0.3 dB`, `Doběh limiteru` `100 ms`, `Vyvážení` `Na střed`) platí vždy, když je zapnutý hlavní přepínač.

- **11 modulů efektů:** `Vícepásmový kompandér` (7 pásem, doběh `0.2 s`), `Zesílení basů` (nejvyšší zesílení `6 dB`), `Ekvalizér` (15 pásem ±12 dB, 12 vestavěných křivek), `Grafický ekvalizér` (textový editor), `Konvolver` (impulzní odezvy `.wav`/`.flac`/`.irs`, 3 režimy optimalizace), `ViPER DDC` (`.vdc`), `Liveprog` (skripty `.eel`), `Dozvuk` (9 místností, výchozí `Deska` na 50 %), `Rozšíření sterea` (výchozí 120 %), `Crossfeed` (výchozí `700 Hz, 4.5 dB` a 2 předvolby) a `Analogové modelování` (buzení `4 dB`).
- **Předvolby:** 7 vestavěných předvoleb, vlastní si uložíš, sdílíš (`.retrine-preset.json`, do 256 KB) a importuješ. Načtením předvolby se v případě potřeby zapne hlavní přepínač. Externí soubory IR/DDC/EEL jsou v ní uvedené jen názvem a musíš je importovat zvlášť.
- **Sluchátka (AutoEq):** Vyhledej špuntová sluchátka, sluchátka přes hlavu nebo pecky. Použije se korekce přes Grafický ekvalizér a profil se zapamatuje pro každé výstupní zařízení.

### Karaoke (ztišení vokálů a Spatial voice)

**Cesta:** `Nastavení modu → Karaoke` (oba vzhledy, iOS 18 a novější, hned)

Přímo v zařízení odděluje vokály pomocí AI a zvládá výstup 44,1, 48, 88,2 a 96 kHz. Přes AirPlay ani při vzdáleném přehrávání přes Spotify Connect nefunguje.

- **Hlavní ovládání:** `Karaoke` (výchozí: vypnuto), `Přepínat z textu skladby` (jen Nový vzhled, výchozí: zapnuto) a posuvník `Vokály` (výchozí hodnota nechá 15 % vokálů; vlevo vokály zmizí, uprostřed je původní mix, vpravo zůstanou jen vokály).
- **Hlasové modely:** Vyber si **Nejlepší kvalita** (Mel-Band RoFormer, asi 210 MB, výchozí), **Lehký model** (Mini-BS-RoFormer-18M, asi 31 MB), **Nástroje** (SCNet, asi 22 MB), **Kombinovaný** (Nejlepší kvalita a Nástroje, asi 232 MB) nebo **SingSix** (BS-RoFormer SW, asi 159 MB, iOS 18+). Stahování přes mobilní data nebo v režimu nízké spotřeby dat musíš potvrdit.
- **Mix a pódium:** SingSix oddělí zpěv, bicí, basu, kytaru a klavír. Zbytek najdeš v partu **Ostatní**. Na pódiu s party oddělenými pomocí AI můžeš všech šest partů rozmístit a míchat zvlášť. Modely Nástroje a Kombinovaný mají na pódiu čtyři party a kytaru a klavír odhadují z frekvenčních pásem v partu Ostatní. Režim frekvenčních pásem má vždy čtyři party.
- **Spatial voice:** Pro sluchátka se sledováním pohybu hlavy (AirPods Pro, AirPods 3 a novější, AirPods Max) nastavíš `Spatial voice` (vypnuto), `vzdálenost` (1,5 m), `Místnost` (25 %), `návrat dopředu` (5 s) a `šířku nástrojů` (110 %). Potřebuje povolený přístup k Pohybu a kondici, a když je v iOS zapnuté Spatialize Stereo, dá mu přednost.
- **Pokročilé:** `Běží na` (výchozí `Automaticky`, začne na procesoru a mezitím připraví Neural Engine / `Jen procesor`), `Připravit po aktualizacích` (zapnuto), `Ignorovat varování před přehřátím` (vypnuto) a `Ignorovat varování o paměti` (vypnuto).

### AutoMix

**Cesta:** `Nastavení modu → AutoMix` (oba vzhledy, hned)

Na jedné stránce spravuje nastavení Automixu a prolínání ve Spotify (potřebuje Premium nebo Předstírat Premium).

- **Možnosti:** `AutoMix` (výchozí: vypnuto), `Styl` (výchozí `Sladění do rytmu` / `Prolínání` / `V zařízení`), `Délka prolnutí` (1 až 12 s; převezme současnou délku ze Spotify, jinak 5 s), `Přechody v ukazateli průběhu` (vypnuto), `Přechody ve frontě` (vypnuto) a `Cover art se hýbe s mixem` (vypnuto).
- **Přechody podle skladeb** (ve stylu `V zařízení` standardně zapnuté) vybírají podle rytmu, tóniny a zpěvu začátek, délku a efekt přechodu. `Délka prolnutí` se použije jen bez údajů o skladbě. Uložené přechody mají přednost.
- **Nejlepší mix** najdeš u všech stylů tady i v nabídce `⋯` přehrávače v Novém vzhledu. Seřadí následující skladby z playlistu nebo alba podle tempa a tóniny a pokud možno prostřídá interprety. Ručně přidané skladby zůstanou na začátku fronty. Playlist se nezmění. Přehrávej na tomto zařízení mimo Jam a režim DJ.
- Vypnutím volby `AutoMix` se vrátí předchozí nastavení přechodů ve Spotify. `Sladění do rytmu` funguje u podporovaných playlistů Spotify; u vlastních playlistů musíš navíc zapnout Mix ve frontě nebo v nabídce playlistu `⋯`.

### Přehrávání a místní soubory, bezeztrátový FLAC a statistiky poslechu

**Cesta:** `Nastavení modu → Přehrávání a místní soubory` / `Statistiky poslechu` (oba vzhledy)

- **Pravidla přehrávání:** `Zůstat pozastaveno při přeskočení` (vypnuto, jen v tomto zařízení), `Postupné ztišení časovače spánku` (výchozí `30 s` / vypnuto, 10 s, 1 min, 2 min), `Blokovaní interpreti` (`Přeskakovat blokované interprety` vypnuto, `Hlavní interpret` nebo `Hlavní nebo hostující`) a `Blokované skladby` (v přehrávači `⋯ → Zablokovat tuto skladbu`; po 5 přeskočeních za 10 s přestane přeskakovat, aby se nezacyklilo).
- **Místní soubory:** `Importovat zvukové soubory` zkopíruje soubory do Místních souborů ve Spotify a zobrazíš si je v částech `Importované soubory` a `Místní knihovna`. Aby byly vidět, zapni ve Spotify jeho vlastní nastavení pro zvuk ze zařízení. **Přímé přehrávání a řazení do fronty v Místní knihovně funguje jen ve Spotify 9.1.90 a 9.2.0**; ve verzi 9.2.6 a dalších sestaveních jde knihovnu jen procházet, takže importované soubory přehrávej z Místních souborů ve Spotify. Údaje nebo cover art upravíš v přehrávači přes `⋯ → Upravit údaje`, samotný soubor se nezmění.
- **Bezeztrátové soubory** (výchozí: vypnuto, je potřeba restart): Stereo soubory FLAC nebo ALAC (`.flac`, `.m4a`, `.caf`, ne AAC) vlož do `Soubory › Spotify › Lossless`. Když sedí název, délka i zvuk, asi 4 s po spuštění nebo posunu převezme přehrávání tvůj místní soubor a Spotify dál streamuje. Při karaoke a při jiné rychlosti než 1× zůstane stream ze Spotify.
- **Data a načítání napřed:** `Načítat napřed` (zapnuto; pozastaví se v režimu nízké spotřeby, při velkém zahřátí, offline a v režimu nízké spotřeby dat), `Stahovat v režimu nízké spotřeby dat` (vypnuto, až asi 7 MB na skladbu kvůli animovaným cover artům) a `Zdroje obrázků` (cover art alba má výchozí pořadí `Spotify Canvas → Apple Music`; fotka interpreta jen `Spotify`).
- **Statistiky poslechu:** `Zaznamenávat přehrání` (zapnuto; počítá se po 30 s nebo po polovině kratší skladby) zůstává v zařízení a nabízí grafy za týden, měsíc a rok, série, přehled podle hodin, souhrn a import, export a mazání dat v JSON/ZIP.

---

## 7. Mimo Spotify a zařízení

### Zamykací obrazovka

**Cesta:** `Nastavení modu → Zamykací obrazovka` (oba vzhledy)

- **Widget (všechny verze iOS):** `Text na zamykací obrazovce` (vypnuto, doporučuje se restart; místo interpreta zobrazí současný řádek textu), `Řádek textu` (výchozí `Originál` / `Překlad`) a `Tlačítka Líbí se mi a Nelíbí se mi` (nenastaveno; se zapnutou volbou `Přepínat hvězdičkou` je vypnuté a zamčené).
- **Cover art na celou obrazovku (iOS 26 a novější):** `Cover art na celou obrazovku` (výchozí `Vypnuto` / `Pohyblivý cover art` / `Text` / `Každá skladba` / `Pohyblivý cover art s textem`), `Styl textu` (výchozí `Statický` / `Animovaný`), 6 možností v části `Rozložení` (výchozí `Vlevo`, `Na střed`, `Plakát`, `Zprávy`, `Vinyl`, `Přes cover art`), 5 možností v části `Pozadí` (výchozí `Rozostřený cover art alba`, ztmavení 45 %, rozostření 60), `Velikost textu skladby na zamykací obrazovce` (výchozí `Střední`), `Překlady` (vypnuto), `Ponechat ve widgetu původní cover art` (vypnuto; platí i pro Ovládací centrum a Dynamic Island) a `Přepínat hvězdičkou` (vypnuto; hvězdička ve widgetu přepíná pohyblivý cover art a text). Zapnutý shader Cloveru na zamykací obrazovce tohle všechno nahradí.

### Živá aktivita

**Cesta:** `Nastavení modu → Živá aktivita` (oba vzhledy, iOS 17 a novější, hned)

Zobrazuje živé údaje o přehrávání na zamykací obrazovce a v Dynamic Islandu (na iOS 18 a novějším i v chytré sadě Apple Watch, na iOS 26 a novějším i v CarPlay).

- **Možnosti:** `Živá aktivita` (vypnuto), `Co zobrazit` (výchozí `Text` / `Fronta` / `Nabídka ovládání`), volby jen pro text `Když chybí text` (výchozí `Poznámka` / `Skladba`), `Zarovnání` (výchozí `Na střed`), `Překlady` (vypnuto) a `Velikost textu v Živé aktivitě` (výchozí `Střední`). Volby karty jsou `Cover art` (zapnuto), `Barvy` (výchozí `Spotify` / `Cover art` / `Prosté`), `Ukazatel průběhu` (zapnuto) a `Označení explicitního obsahu` (vypnuto).
- Potřebuje IPA sestavenou i s rozšířeními. U sestavení bez rozšíření (`NO_PLUGINS=1`), ručně vloženého `.deb` a v LiveContaineru se zobrazí `V této instalaci chybí`. Dokud je zapnutý text v obraze, Živá aktivita se neaktualizuje.

### Obraz v obraze (text a vlastní videoklip)

**Cesta (text v obraze):** `Nastavení modu → Obraz v obraze` → **Text v obraze** (oba vzhledy)

- **Možnosti:** `Text v obraze` (vypnuto, **je potřeba restart**), `Poměr stran` (výchozí `Čtverec` 640×640 / `Na šířku` 800×450 / `Na výšku` 480×720), `Cover art a údaje o skladbě` (zapnuto), `Zarovnání textu` (výchozí `Na střed`), `Písmo` (výchozí `Písmo aplikace`), `Velikost a tloušťka textu` (originál 40 / výslovnost 26 / překlad 26) a 5 možností v části `Pozadí` (výchozí `Ostrý cover art alba`, ztmavení 45 %). Změny rozložení, textu a pozadí se projeví hned.
- **Spuštění:** Po zapnutí a restartu spusť obraz v obraze z rohové nabídky textu (`Zobrazit v obraze`), v přehrávači přes `⋯ → Otevřít text v obraze`, nebo tlačítkem u textu v Původním vzhledu. Zobrazuje výslovnost a překlad, které už existují, a nový překlad přes AI nespouští.
- **Vlastní videoklip v obraze:** Video ke skladbě připojíš v přehrávači přes `⋯ → Videoklip → Přidat video` (Fotky nebo Soubory). Pak klepni na **Přehrát na celé obrazovce** a na **Obraz v obraze**. Platí jen pro videa, která připojíš (ne pro nabídku Přepnout na video od Spotify), a nejde to zároveň s textem v obraze.

### Gesta AirPods a vibrace

**Cesta:** `Nastavení modu → Gesta AirPods` / `Vibrace` (oba vzhledy, hned)

- **Gesta AirPods:** `Gesta hlavou` (vypnuto), `Dvojité kývnutí` (výchozí `Líbí se mi`, jen přidává, nikdy neodebírá), `Zavrtění hlavou` (výchozí `Další skladba`), `Zvuk při rozpoznání` (zapnuto), `Citlivost` (100 %, rozsah 50 až 200 %) a k tomu `Naučit svoje gesta`, `Vyzkoušet` a `Zapomenout naučené`. Potřebuje AirPods Pro, AirPods 3 a novější, AirPods Max nebo podporovaná sluchátka Beats a povolený přístup k Pohybu a kondici.
- **Vibrace:** `Ovládání` (zapnuto, síla 100 %), `Hudební haptika` (vypnuto, síla 100 %, `Řídí se podle` výchozí `Všechno` / `Rytmus` / `Basy`; funguje, když je Spotify v popředí a hraje v tomto zařízení) a `Na pozadí` (vypnuto, iOS 18 a novější; potřebuje v iOS **Nastavení › Zpřístupnění › Hudební haptika**, plné sestavení IPA Retrine a skladbu s haptickou stopou od Applu).

---

## 8. Soukromí, síť a stahování

### Premium, reklamy a soukromí

**Cesta:** `Nastavení modu → Premium, reklamy a soukromí` (oba vzhledy; většina přepínačů vyžaduje restart, `Čistit sdílené odkazy` platí hned)

- **Reklamy a Premium:** `Skrýt reklamy` (zapnuto), `Skrýt nabídky Premium` (zapnuto) a `Předstírat Premium` (zapnuto). Pro blokování zvukových reklam mezi skladbami je potřeba `Předstírat Premium`. `Předstírat Premium` zpřístupní SongDNA, u alb `Přidat do fronty`, přehrávání a náhodné přehrávání na přání, náhodné přehrávání a opakování u rádií a prolínání/AutoMix. Neodemkne to, co hlídá server (DJ, přehrávání offline a kvalitu zvuku u bezplatných účtů), a hrozí při něm vynucené odhlášení (se skutečným účtem Premium ho nepotřebuješ).
- **Soukromí:** `Blokovat telemetrii` (výchozí: **zapnuto**, restart) a `Čistit sdílené odkazy` (výchozí: **zapnuto**, hned; odebere `si`, `nd`, `context` a `utm_*` a nechá pozvánky ke spolupráci `pt`). Patří sem i podstránky `Příznaky reklam a nabídek Premium` a `Statistiky blokování`.
- **SponsorBlock (jen podcasty, `Nastavení modu → Podcasty`):** `Přeskakovat části podcastů` (vypnuto). Sponzoři, Vlastní propagace a Výzvy k interakci mají výchozí hodnotu `Přeskočit automaticky`; ostatních 6 kategorií `Vypnuto`. Nastavíš nejkratší délku úseku (výchozí 1 s), respektování ručního posunu, vibraci při přeskočení, značky na ukazateli průběhu (vše zapnuto) a server HTTPS (`https://sponsor.ajay.app`). Odesílá jen prvních 5 šestnáctkových znaků otisku SHA-256 z ID epizody, nikdy ne celé ID ani údaje o účtu.

### WireGuard a proxy

**Cesta:** `Nastavení modu → WireGuard a proxy` (sestavení s WireGuardem, iOS 17 a novější)

> **Upozornění:** Není to VPN pro celé zařízení ani neprůstřelná ochrana proti úniku. Směruje a hlídá jen prověřené cesty Spotify; nepokrývá relace na pozadí, přihlášení přes web, provoz před inicializací, místní sítě ani přehrávání v jiných zařízeních přes Connect.

- **Nastavení:** (1) `Importovat soubor .conf` / `Importovat ze schránky` (WireGuard: jeden `[Peer]`, `AllowedIPs = 0.0.0.0/0`, povinné `DNS`, nejvýš 64 KB), nebo nastav proxy `HTTP`, `HTTPS` či `SOCKS5` → (2) při nastavování proxy nebo změně režimu klepni na **Uložit tento typ připojení** → (3) zapni **Používat toto připojení v aplikaci** (výchozí: vypnuto) → (4) Spotify úplně zavři a znovu otevři.
- **Požadavky na texty (hned):** `Přes tunel` (výchozí), `Přímo jen u blokovaných zdrojů` (Genius) nebo `Všechny zdroje textů přímo`. V přímém režimu tito poskytovatelé uvidí tvoji skutečnou IP adresu a hledanou skladbu.
- **Diagnostika a obnovení:** Nabízí `Zkontrolovat zemi a výstupní IP`, `Spustit diagnostiku připojení (DNS · HTTPS · 206)`, `Prohledat přenosové třídy této verze` a `Kopírovat diagnostiku` (citlivé údaje jsou skryté; před testem vypni systémovou VPN). Když se po chybě provoz zablokuje, zvol v upozornění **Vypnout VPN v aplikaci** a restartuj Spotify.

### Stahování v Pixie (experimentální)

**Cesta:** `Nastavení modu → Stahování v Pixie` → **Správce stahování Pixie** (sestavení s Pixie)

Hlavním cílem je Spotify 9.2.10, kompatibilní jsou i verze 9.1.90, 9.2.0, 9.2.2, 9.2.4 a 9.2.6. Dlouhodobé obnovování offline licence zatím není ověřené.

- **Stahování a export:** `Stáhnout současnou skladbu`, `Stáhnout album současné skladby` (uloží album do Tvojí knihovny a nechá ho tam i po odebrání stažených souborů), `Přidávat jednotlivě stažené skladby do Oblíbených` (vypnuto), `Offline přístup` (při vypnutí se zeptá, jestli smazat všechno stažené), `Skrýt Offline zálohu` (vypnuto), `Stažené skladby` (procházení a export) a `Použít formát Ogg` (vypnuto = M4A). V nabídkách skladeb `⋯` přibude i `Stáhnout` a u interpreta můžeš ke stažení označit víc položek najednou.
- **Stahování textů:** Zapni `Stahování textů → Stahovat texty` (výchozí: vypnuto) a ke staženým skladbám se budou ukládat i texty; k těm dřív staženým je doplníš přes `Stáhnout chybějící texty`.
- **Řešení potíží:** Zobrazuje kvóty, offline zařízení a diagnostické záznamy (vypnuto; můžou obsahovat URI skladeb a identifikátory zařízení, před sdílením je proto projdi).

---

## 9. Pokročilé a informace

### Laboratoř, DJ a Všechny příznaky

**Cesta:** `Nastavení modu → Laboratoř` / `Retrine DJ` / `Všechny příznaky` (je potřeba restart)

- **DJ:** `Fronta DJ` (zapnuto, restart), `Tlačítko Další DJ set` (zapnuto, hned), `Akce tlačítka Další DJ set` (výchozí `Přeskočit na další část od DJ` / `Nechat vybrat DJ (požadavek)`), `Karta DJ` (zobrazeno; v Původním vzhledu navíc `Tlačítko DJ` a `Odznak beta u DJ`) a přepínače Laboratoře (`automatický mix` a `automatický mix v kontextové nabídce`, obojí vypnuto). *(DJ hlídá server Spotify a potřebuje skutečný účet Premium; na bezplatném účtu nefunguje ani s volbou `Předstírat Premium`.)*
- **Laboratoř:** Dobrovolné přepínače (výchozí u všech: vypnuto) pro experimentální příznaky Spotify, například označení AI, AI chat (Martini), místní soubory z aplikace Soubory, ukazatel průběhu ve widgetu, příznaky časovače spánku, hru Had a komentáře k podcastům (dostupnost se liší podle verze Spotify).
- **Všechny příznaky:** Tabulka s hledáním, ve které přepíšeš příznaky vzdálené konfigurace Spotify (výchozí `Auto`, `Vypnuto`, `Zapnuto` nebo vlastní hodnota).

### Mod (aktualizace, jazyk, úložiště, záloha, diagnostika a obnovení)

**Cesta:** `Nastavení modu → O aplikaci`

- **Informace a aktualizace:** `Aktualizace` (`Zkontrolovat teď`, `Všechna vydání`, `Přidat zdroj aplikace` pro SideStore/AltStore/Feather/RyukSign, `Kontrolovat automaticky` výchozí: zapnuto, `Zobrazit beta verze` u stabilní verze vypnuto / u beta verze zapnuto; výsledek se drží 6 hodin), `Verze`, verze `Spotify`, `Podepsáno do`, `GitHub`, `Licence`, `Co je nového` a `Úvodní prohlídka`.
- **Jazyk** (je potřeba restart): Výchozí je `Podle systému` a na výběr je 8 jazyků (English, 한국어, Español, Tiếng Việt, Русский, 简体中文, Čeština, Українська).
- **Úložiště:** `Zobrazit limit velikosti mezipaměti` (zapnuto, restart), `Otevřít nastavení úložiště Spotify` a správa uložených cover artů, vlastních obrázků, uložených textů, uložených překladů a historie poslechu.
- **Export a import nastavení:** Exportuje `spotifyglass-settings.json` (import do 5 MB). Import nahradí současná nastavení, kterých se týká, a restartuje aplikaci (co v souboru chybí, se vrátí na výchozí; zvukové předvolby se sloučí podle názvu). **Neobsahuje klíče API a položky Klíčenky, nastavení WireGuardu/proxy, vlastní základní URL pro AI, média, písma, stažené skladby, uložené texty a překlady ani historii poslechu.**
- **Podpora a diagnostika:** `Nabízet hlášení chyby po snímku obrazovky` (vypnuto), `Sdílet diagnostiku` (`retrine-diagnostics.txt`; známé tajné údaje jsou skryté, názvy skladeb se ale objevit můžou) a `Nahlásit problém` (text a nahrávka obrazovky bez zvuku).
- **Obnovení:** **Obnovit všechna nastavení** vymaže předvolby i přepsané příznaky a restartuje aplikaci do stavu, kdy je všechno vypnuté (i to, co je jinak ve výchozím stavu zapnuté), ale **položky Klíčenky nechá**. **Smazat uložené klíče** odebere klíče API, ARL a profily, přihlašovací údaje a nastavení připojení WireGuard/proxy, a když bylo některé z těch připojení zapnuté, restartuje Spotify (ostatní nastavení Retrine zůstanou).
