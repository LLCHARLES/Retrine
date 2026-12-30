<p align="right"><a href="faq.md">한국어</a> · <a href="faq.en.md">English</a> · <b>Čeština</b></p>

# Retrine: časté dotazy a řešení potíží

Odpovědi na časté dotazy a řešení potíží podle toho, co se děje. Úplný seznam funkcí a výchozí hodnoty všech nastavení najdeš v [Uživatelské příručce](user-guide.cs.md).

## Obsah

- [1. Instalace, podepsání a kompatibilita](#1-instalace-podepsání-a-kompatibilita)
- [2. Motivy, barvy, písma a vzhled](#2-motivy-barvy-písma-a-vzhled)
- [3. Texty, synchronizace, překlad a klíče API](#3-texty-synchronizace-překlad-a-klíče-api)
- [4. Karaoke, obraz v obraze, pohyblivý cover art a zvuk](#4-karaoke-obraz-v-obraze-pohyblivý-cover-art-a-zvuk)
- [5. Lišta panelů, Domů, interpret, hledání, fronta a nabídky](#5-lišta-panelů-domů-interpret-hledání-fronta-a-nabídky)
- [6. WireGuard / proxy a stahování v Pixie](#6-wireguard--proxy-a-stahování-v-pixie)
- [7. Záloha, obnovení, diagnostika a hlášení chyb](#7-záloha-obnovení-diagnostika-a-hlášení-chyb)

---

## 1. Instalace, podepsání a kompatibilita

### Které verze Spotify a iOS jsou podporované?

Retrine oficiálně podporuje dešifrované IPA verzí Spotify **9.1.90, 9.2.0, 9.2.2, 9.2.4, 9.2.6 a 9.2.10 (hlavní cíl)**. Verze mimo seznam se také spustí, ale v **Nastavení modu** se nahoře zobrazí upozornění a některé funkce můžou přestat fungovat.

- **Vlastní vzhled Spotify:** iOS 16.1 a novější
- **Živá aktivita a směrování přes WireGuard / proxy:** iOS 17 a novější
- **Karaoke a hudební haptika na pozadí:** iOS 18 a novější
- **Nový vzhled, cover art na celou zamykací obrazovku, Apple Translate a Apple Intelligence:** iOS 26 a novější

### Klepnutí na přehrávač na zamykací obrazovce neotevře Spotify

Když je v **Nastavení modu** nahoře **Zamykací obrazovka nemůže otevřít Spotify**, ID balíčku v IPA neodpovídá App ID v tvém podpisovém certifikátu. Klepni v tom upozornění na **Kopírovat ID balíčku** a podepiš IPA znovu s App ID, které odpovídá jejímu ID balíčku.

Ve Featheru zadej App ID do pole **Identifier** a **PPQ protection** nech vypnuté (PPQ přidá náhodný řetězec, kvůli kterému otevření ze zamykací obrazovky nefunguje). AltStore, SideStore a Sideloadly to nastaví samy.

### S bezplatným Apple ID narážím na limit App ID nebo se aplikace po 7 dnech neotevře

Podpis s bezplatným Apple ID platí **7 dní**. Kdy vyprší, zjistíš v **Nastavení modu → O aplikaci → Podepsáno do** (u profilů na 7 dní je to i nahoře v Nastavení modu). Podepiš aplikaci znovu dřív, než podpis vyprší.

Bezplatné účty mají pevný strop počtu App ID a každé rozšíření potřebuje vlastní, proto při sestavení zapni **Remove every app extension** (`NO_PLUGINS=1`). Spolu s rozšířeními zmizí i Živá aktivita, rozšíření pro Safari a akce sdílení **Otevřít v Retrine** a widget, Siri a rozšíření oznámení od Spotify.

### Proč po ručním vložení `.deb` chybí některé funkce?

Když je v **Nastavení modu** upozornění **Nainstalováno bez úprav aplikace**, tweak byl do aplikace vložený ručně a nejde o sestavenou IPA Retrine. Skleněná lišta panelů, Živá aktivita, hudební haptika na pozadí a hledání místních zařízení přes Connect potřebují úpravy přímo v IPA, takže vždycky sestav a nainstaluj celou IPA Retrine.

Do stejné IPA také nevkládej další tweak pro Spotify, mohlo by to způsobit zamrznutí při spuštění nebo konflikty textů. Když uvidíš upozornění na dvojitý tweak, sestav a podepiš IPA znovu jen s Retrine.

### Nový vzhled se na iOS starším než 26 sám vypnul

Na iOS starším než 26 Retrine prvních 15 sekund hlídá, jestli se Spotify spustí normálně. Když se spouštění zasekne, nebo když Spotify během těch prvních 15 sekund vynuceně ukončíš v přepínači aplikací, vrátí se při dalším spuštění Původní vzhled a zobrazí se **Nový vzhled se nespustil**.

Znovu ho zapneš v **Nastavení modu → Vzhled a navigace → Nový vzhled** potvrzením **Zapnout a restartovat**. Prvních 15 sekund pak Spotify vynuceně neukončuj. Na podporovaných zařízeních můžeš zkusit **Vzhled → Starší Liquid Glass**; na nepodporovaných je místo toho tmavé rozostření.

### Odkazy na Spotify v Safari se samy neotevřou v Retrine

Když tvoje sestavení obsahuje rozšíření, zapni v iOS v **Nastavení › Safari › Rozšíření** volbu **Otevřít v Retrine** a povol ji na `open.spotify.com`, `spotify.link` a `spotify.app.link`.

Při otevření přímé stránky skladby, alba, interpreta, playlistu, pořadu nebo epizody se rozšíření jednou samo pokusí přepnout do aplikace. Když Safari na stránce zůstane, nebo jde o krátké odkazy `spotify.link` / `spotify.app.link`, profil (`user`), `embed` nebo pozvánku do Jamu (`socialsession`), klepni vpravo dole na tlačítko **Otevřít v Retrine**.

---

## 2. Motivy, barvy, písma a vzhled

### Po změně nastavení se nic nestalo

Hodně nastavení vyžaduje **restart Spotify**: přepnutí Nového vzhledu, Značka uložení, Písmo, změny rozložení stránek Domů, Hledat, album, interpret a playlist, styl fronty, zapnutí textu v obraze, Bezeztrátové soubory, přepínače reklam, Předstírat Premium a telemetrie i zapnutí WireGuardu. Restart Spotify zavře; znovu ho otevři z plochy.

Naopak hned se projeví úpravy lišty panelů, Pozadí, většina barev zvýraznění a motivů, Označení explicitního obsahu, Čistit sdílené odkazy, vzhled textů, jejich zpoždění a automatický překlad, Zvukové efekty, Karaoke, Živá aktivita, Vibrace a Gesta AirPods.

### Po „Obnovit všechna nastavení“ jsou vypnuté i přepínače, které bývají zapnuté

Tak to má být. **Nastavení modu → O aplikaci → Obnovit všechna nastavení** vymaže všechny předvolby Retrine i přepsané příznaky a restartuje aplikaci do stavu, kdy je všechno vypnuté, aby nic neběželo, dokud si to znovu nezapneš. Zapni si funkce, které chceš, nebo znovu otevři **Nastavení modu → O aplikaci → Úvodní prohlídka**. Klíče API a položky v Klíčence se tímhle nesmažou.

### Některá nastavení z příručky ve svém zařízení nevidím

Některé řádky se zobrazí, jen když je podporuje tvoje zařízení, verze iOS, zapnutý vzhled nebo sestavení:

- **Starší Liquid Glass a Panely v barvě zvýraznění:** Jen v Novém vzhledu na iOS starším než 26.
- **Cover art vedle názvu:** Jen na iPadu a projeví se v širokých oknech.
- **Živá aktivita:** Jen na iOS 17 a novějším, a když z IPA chybí rozšíření, je tam `V této instalaci chybí`.
- **Clover, WireGuard a proxy, Stahování v Pixie:** Jen v sestaveních, která tyhle součásti obsahují.
- **Možnosti podle vzhledu:** Nastavení modu zobrazuje stránky pro vzhled, který je vybraný v `Nastavení modu → Nový vzhled`.

### Importované písmo se nenačetlo nebo tučný text vypadá jako obyčejný

**Nastavení modu → Vzhled → Písmo → Přidat soubor písma** přijímá soubory `.ttf`, `.otf`, `.ttc` a `.otc` (až 32 souborů / 64 MiB). Když smícháš soubory z více rodin písma nebo vybereš neplatný soubor, zobrazí se **Písmo se neimportovalo**.

Když se tučný text nebo kurzíva zobrazuje obyčejným řezem, byl importovaný jen jeden soubor. Při importu vyber najednou všechny tloušťky a řezy jedné rodiny a pak restartuj Spotify. Text, který kreslí přímo Spotify, může zůstat v původním písmu.

### Jak nastavím vlastní cover art alba a proč se video zkrátí na 30 sekund?

Podrž cover art libovolného alba a vyber **Automaticky**, **Další edice…** (animované edice z Apple Music od stejného interpreta a se stejným názvem), **Vybrat z Fotek…**, **Studio cover artů a log** nebo **Zrušit můj výběr**.

Z videa vybraného z Fotek se použije prvních **30 sekund** při 30 fps a z fotky se stane klip dlouhý 3 sekundy. Podržením záhlaví upravíš i záhlaví interpreta (smyčka bez zvuku do 30 s, ukládá se pro každý účet v tomto zařízení). Vlastní obrázky spravuješ a hromadně mažeš v **Vzhled → Studio cover artů a log**.

### Shadery Cloveru se najednou zastavily

Clover kvůli baterii a teplotě sám pozastaví vykreslování v **režimu nízké spotřeby** nebo při velkém zahřátí zařízení. Efekty se vrátí, až zařízení vychladne a režim nízké spotřeby bude vypnutý. Méně se bude zahřívat, když **Nastavení modu → Clover → Výkon** přepneš na `Úspora baterie` nebo `Vyvážený`. Shader Cloveru na zamykací obrazovce potřebuje iOS 26 nebo novější a po dobu, co je zapnutý, nahrazuje běžný cover art i text na zamykací obrazovce.

---

## 3. Texty, synchronizace, překlad a klíče API

### Texty se nenačtou nebo nesedí s hudbou

Nejdřív v **Nastavení modu → Texty → Zdroje** zkontroluj, že jsou zdroje zapnuté. Po čisté instalaci je zapnutá jen část v daném pořadí (`Importované texty → BiniLyrics → Open Lyrics → LyricsPlus → Musixmatch → LRCLIB` a k tomu regionální zdroj podle jazyka), ne všech 17 zdrojů najednou. V přehrávači Nového vzhledu otevři `⋯ → Zdroj textu` nebo **Hledat text** (LRCLIB / ALSong) a k současné skladbě vyber a připni jiný text.

Když sluchátka Bluetooth hrají pořád pozadu za textem, zvyš **Nastavení modu → Texty → Časování → Obecné zpoždění** (0 až 1000 ms). Pro jednu skladbu nebo konkrétní zařízení Bluetooth otevři v Novém vzhledu rohovou nabídku textu → **Synchronizace** a uprav `Tato skladba` nebo posun připojeného výstupu (±5000 ms). Obecné zpoždění, posun skladby a posun výstupu se sčítají.

### U některých skladeb nefunguje časování po slovech

Opravdová synchronizace po slovech potřebuje zdroj, který pro danou skladbu časování slov má. **Genius** nabízí jen text bez časování a **Bugs, Genie a ALSong** jen časování po řádcích.

Zkontroluj, že **Nastavení modu → Texty → Způsob dotazování a typy textů → Způsob dotazování** je nastavený na `Nejdřív časování slov` (výchozí). U skladeb časovaných po řádcích můžeš zapnout **Nastavení modu → Texty → Simulovat časování slov**, které postup slov odhadne; text z Genius bez časování ale synchronizovat neumí.

### Apple Translate nebo Apple Intelligence nepřekládá

`Překládat v iPhonu` i `Apple Intelligence` v **Nastavení modu → Texty → Překlad a AI** jsou ve výchozím stavu zapnuté, obojí ale potřebuje **iOS 26 nebo novější**.

- **Apple Translate:** V iOS si v **Nastavení › Aplikace › Přeložit › Jazyky** stáhni balíčky **obou** jazyků, zdrojového i cílového. Při ručním překladu ti stažení nabídne systém, automatický překlad si ale balíčky sám stáhnout neumí.
- **Apple Intelligence:** Potřebuje iOS 26 nebo novější a zařízení a cílový jazyk, pro které je jazykový model Applu k dispozici. Jinak automatický překlad přejde na další zapnutou službu.

### Jak nastavím klíče API a kde se ukládají?

Služby nastavíš v **Nastavení modu → Texty → Překlad a AI → Služby**. Překladač Google a Bing Translator žádný klíč nepotřebují (stačí je zapnout), pro DeepL, Gemini, Claude a služby kompatibilní s OpenAI potřebuješ vlastní.

- **DeepL:** Potřebuje klíč DeepL API (s předplatným na webu nesouvisí). Klíče s koncovkou `:fx` jdou automaticky na API Free, všechny ostatní na Pro.
- **Gemini / Claude:** Klíč API ulož na stránce dané služby a pak vyber **Model** (když se seznam modelů nenačte, použij **Zadat model**).
- **Kompatibilní s OpenAI:** Vyber předvolbu, nebo do pole **Adresa** zadej základní URL bez `/chat/completions`. Ulož klíč pro daného hostitele. Označení ` · bez klíče` znamená, že údaje chybí, ne že služba funguje bez klíče. Ověř to přes **Zkontrolovat připojení** a **Otestovat překlad**.

Všechny klíče API jsou uložené jen v **Klíčence** tvého iPhonu (po restartu jsou k dispozici od prvního odemknutí) a v exportu nastavení nikdy nejsou.

### Hromadný překlad se zastavil v půlce nebo skončil chybou

V Novém vzhledu použije `⋯ → Přeložit texty hromadně` u alb a playlistů **první dostupnou službu** z tvého pořadí překladačů a už uložené skladby přeskočí. Časté chyby:

- **Vyčerpaná kvóta nebo kredit:** Zkontroluj zůstatek nebo kvótu v účtu DeepL (456) nebo poskytovatele AI.
- **Překladač odmítl přístup:** Ověř klíč API a oprávnění účtu (401/403).
- **Služba je pořád zaneprázdněná:** Příliš mnoho požadavků (429); počkej a zkus to později.
- **Přístup ke Spotify není k dispozici:** Nejdřív přehraj nějakou skladbu online a pak to zkus znovu.
- **Překlady se nepodařilo zkontrolovat nebo uložit:** Odemkni iPhone, zkontroluj volné místo a zkus to znovu v **Nastavení modu → Texty → Překlad a AI → Uložené překlady**.

Při zrušení i při chybě zůstanou všechny už uložené překlady.

### Jaký je rozdíl mezi offline výslovností, výslovností přes AI, kulturními poznámkami a významem řádků?

- **Offline výslovnost (`Nastavení modu → Texty → Výslovnost`):** Funguje offline a bez klíče API. Když nastavíš `Písmo výslovnosti` na `Hangul`, čte offline japonštinu a čínštinu (a nahradí zvláštní volbu čtení japonštiny). Čtení nad japonskými znaky kandži zapneš zvlášť volbou `Furigana`.
- **Výslovnost přes AI a kulturní poznámky (`Překlad a AI`):** `Napsat výslovnost` a `Vysvětlit odkazy` v nabídce textu používají tvůj klíč Gemini, Claude nebo služby kompatibilní s OpenAI a výsledky ukládají ke skladbě. S volbou **Význam řádků**, která zobrazuje poznámky komunity z Genius, to nesouvisí.

---

## 4. Karaoke, obraz v obraze, pohyblivý cover art a zvuk

### Karaoke nemění zvuk nebo není k dispozici

**Nastavení modu → Karaoke** potřebuje **iOS 18 nebo novější** a stažený **Hlasový model** (`Nejlepší kvalita` asi 210 MB nebo `Lehký model` asi 31 MB). Dokud se model stahuje nebo načítá, zvuk se nemění.

- Na mobilních datech nebo v režimu nízké spotřeby dat stahování čeká, dokud ho nepovolíš.
- Karaoke zpracovává jen přehrávání v tomto zařízení. Přes AirPlay, při vzdáleném přehrávání přes Spotify Connect ani u obsahu, který není skladba, nefunguje.
- Oddělování pracuje s předstihem několika sekund, takže se změna hlasitosti vokálů může hned po spuštění nebo posunu trochu opozdit.

### Text v obraze se neotevře nebo se zastaví

Nejdřív zapni **Nastavení modu → Obraz v obraze → Text v obraze** a **restartuj Spotify**. Samotný přepínač okno neotevře; po restartu ho spusť z rohové nabídky textu (`Zobrazit v obraze`), v přehrávači přes `⋯ → Otevřít text v obraze`, nebo tlačítkem u textu v Původním vzhledu.

- Při spouštění nech Spotify v popředí (příprava trvá nejvýš 8 sekund).
- Když uvidíš `Text se nepodařilo načíst · Zkusit znovu` a **Otevři Spotify a zkus to znovu**, vrať se do Spotify a text se vyhledá znovu. `Žádný text není k dispozici` a `Tento text není synchronizovaný` znamenají, že text chybí nebo nemá časování.
- Zobrazuje překlad a výslovnost, které už existují, a nový překlad přes AI nespouští. Dokud je text v obraze zapnutý, Živá aktivita se neaktualizuje. Zavřením okna se přehrávání nezastaví.

### Můžu mít v obraze i videoklipy?

Ano, u videí, která připojíš. V přehrávači otevři `⋯ → Videoklip → Přidat video` (z Fotek nebo Souborů), klepni na **Přehrát na celé obrazovce** a pak na **Obraz v obraze**. Platí to pro připojená videa, ne pro nabídku Přepnout na video od Spotify, a nejde to zároveň s textem v obraze.

### Animovaný cover art se nepřehrává

1. V **Nastavení modu → Přehrávač** zkontroluj, že je pozadí nastavené na **Animované** (výchozí je `Barevné`).
2. V **Nastavení modu → Přehrávání a místní soubory** je volba **Stahovat v režimu nízké spotřeby dat** ve výchozím stavu vypnutá. Zapni ji, nebo vypni režim nízké spotřeby dat (až asi 7 MB na skladbu).
3. Na stejné stránce v části **Zdroje obrázků** zkontroluj, že jsou zapnuté `Spotify Canvas` a `Apple Music`.
4. Animovaná pozadí se zastaví při **omezení pohybu** v iOS, v **režimu nízké spotřeby**, při velkém zahřátí, nebo když hraje videoklip přímo od Spotify. Čtvercové animované cover arty se ve výchozím stavu přehrávají na místě cover artu alba.

### Zvukové efekty nic nemění nebo importovaná předvolba nemá správný zvuk

V **Nastavení modu → Zvukové efekty** zapni **obojí**: hlavní přepínač **Efekty** nahoře i každý modul, který chceš používat (výchozí u všech: vypnuto).

Při importu sdílené předvolby (`.retrine-preset.json`) jsou externí soubory pro **Konvolver** (IR), **ViPER DDC** a **Liveprog** uvedené jen názvem a nejsou její součástí. Odpovídající soubory `.wav`/`.flac`/`.irs`/`.vdc`/`.eel` importuj zvlášť do knihovny každého efektu.

### Nefungují místní soubory nebo bezeztrátový FLAC

Jsou to dvě různé funkce:

- **Místní soubory (`Nastavení modu → Přehrávání a místní soubory → Místní soubory`):** Použij `Importovat zvukové soubory` (soubory zkopíruje) a ve Spotify zapni jeho vlastní nastavení pro zobrazení zvukových souborů z tohoto zařízení. **Přímé přehrávání a řazení do fronty v Místní knihovně funguje jen ve Spotify 9.1.90 a 9.2.0**; ve verzi 9.2.6 a dalších sestaveních jde knihovnu jen procházet, takže importované skladby přehrávej z playlistu **Místní soubory** ve Spotify.
- **Bezeztrátové soubory (zapni a restartuj):** Stereo soubory FLAC nebo ALAC (`.flac`, `.m4a`, `.caf`; obyčejné AAC podporované není) vlož do `Soubory › Spotify › Lossless`. Když sedí název, délka i zvuk, soubor nahradí stream asi 4 s po spuštění nebo posunu. **Při karaoke a při jiné rychlosti než 1×** zůstane stream ze Spotify a označení `Kvalita zvuku` ukazuje vždycky stream ze Spotify, ne tvůj místní soubor.

### Hudební haptika iOS se na pozadí zastaví

**Nastavení modu → Vibrace → Hudební haptika** funguje, jen když je Spotify v popředí a hraje v tomto zařízení (ne přes Connect). Pro haptiku na pozadí zapni **Vibrace → Na pozadí** a ověř všechny čtyři požadavky:

1. **iOS 18 nebo novější**
2. **Plné sestavení IPA Retrine** (ne ručně vložený `.deb`)
3. V iOS zapnuté **Nastavení › Zpřístupnění › Hudební haptika**
4. Skladba, ke které má Apple haptickou stopu

---

## 5. Lišta panelů, Domů, interpret, hledání, fronta a nabídky

### V liště panelů zůstane zvlášť jen jeden panel nebo můj odkaz nejde použít

- **Jeden oddělený panel:** Na iOS starším než 26 se v Novém vzhledu zvlášť zobrazí jen **poslední viditelný panel** z části **Zvlášť, vpravo** (celé uložené pořadí zůstane).
- **Tento odkaz nejde použít:** Zobrazí se, když odkaz zadaný přes **Přidat panel** není platný odkaz pro sdílení ze Spotify ani adresa `spotify:`, nebo vede na stránku, kterou tvoje verze Spotify neumí otevřít.
- **Všechny panely skryté:** Když skryješ všechny panely, Retrine samo vrátí původní panely Spotify.

### V seznamu řad na domovské stránce je „Zatím žádná“ nebo zmizel Nejlepší výběr

**Nastavení modu → Domů → Řady** si pamatuje řady s hudbou, které se na domovské stránce objevily za posledních 30 dní. Než domovskou stránku poprvé otevřeš, je `Zatím žádná` v pořádku; jednou si ji projdi a seznam se naplní. Se změnou jazyka Spotify se změní i nadpisy řad, takže se seznam naplní znovu v novém jazyce.

Když chybí **Nejlepší výběr**, řada vybraná v **Zdroj karet** dnes na domovské stránce není. Podrž nadpis libovolné řady na domovské stránce a vyber `Použít pro Nejlepší výběr` nebo `Obnovit na První řadu`.

### V editoru nabídek chybí některé akce Spotify

**Nastavení modu → Vzhled → Nabídky** se položky samotného Spotify naučí, až když ve Spotify **danou nabídku `⋯` jednou otevřeš**.

U volby **Nabídka skladby** otevři `⋯` vedle skladby v albu nebo playlistu (nestačí nabídka v přehrávači). Blok `Možnosti Spotify` skrýt nejde, a když skryješ všechny řádky nabídky, zobrazí se původní nabídka Spotify.

### Smaže „Vymazat“ v historii fronty moji historii poslechu ve Spotify?

Ne. Klepnutí na **Vymazat** ve frontě ve stylu Apple Music v Novém vzhledu jen skryje položky zobrazené na té stránce (až 10 skladeb). Historie poslechu v účtu Spotify ani další skladby ve frontě se nezmění.

Změna stylu **Fronta** (`Spotify` / `Apple Music`) nebo volby **Nastavení modu → Retrine DJ → Fronta DJ** vyžaduje restart Spotify. Na iPadu ve dvou sloupcích je fronta vždycky v postranním sloupci.

### Klepnutí na cover art ho neotevře na celou obrazovku nebo se cover art při pozastavení zmenší

- **Cover art na celou obrazovku klepnutím:** I když je zapnuté **Nastavení modu → Přehrávač → Cover art na celou obrazovku klepnutím**, klepnutí si můžou vzít gesta nastavená v **Přehrávač → Gesta**. Ověříš to tak, že gesta vypneš.
- **Zmenšení při pozastavení:** V přehrávači Nového vzhledu volba **Nastavení modu → Přehrávač → Zmenšit cover art při pozastavení** (výchozí: zapnuto, hned) při pozastavení zmenší cover art na 80 % (při **omezení pohybu** v iOS zůstane v plné velikosti a ztmaví se). Po vypnutí zůstane v plné velikosti a neztmaví se.

### „Zobrazit vydání skladby“ nenašlo všechna alba, na kterých skladba je

**Zobrazit vydání skladby** (v nabídkách skladeb a v nabídce `⋯` přehrávače Nového vzhledu) prochází část **katalogu prvního interpreta na Spotify** a singly ostatních uvedených interpretů, ne úplně všechno. Když není k dispozici kód nahrávky, porovnává název a interpreta, takže některé kompilace nemusí najít.

---

## 6. WireGuard / proxy a stahování v Pixie

### Po zapnutí WireGuardu nebo proxy je provoz zablokovaný

Když tunel nebo proxy selže, Retrine hlídaný provoz Spotify zablokuje, aby se potichu nepřipojil napřímo. V upozornění **VPN v aplikaci není k dispozici** klepni na **Vypnout VPN v aplikaci** a restartuj Spotify, tím se běžný přístup vrátí.

Při hledání příčiny vypni systémovou VPN a v **Nastavení modu → WireGuard a proxy** použij **Zkontrolovat zemi a výstupní IP**, **Spustit diagnostiku připojení (DNS · HTTPS · 206)** a **Prohledat přenosové třídy této verze**.

### Je WireGuard / proxy VPN pro celé zařízení nebo ochrana proti úniku?

Ne. Směruje jen prověřené cesty Spotify a nejde ho brát jako bezpečnostní hranici. Relace na pozadí, přihlášení přes web, provoz před inicializací, místní sítě a přehrávání v jiných zařízeních přes Connect jdou mimo něj.

Dotazy na texty se řídí volbou **Požadavky na texty** (výchozí `Přes tunel`, hned). S volbou `Přímo jen u blokovaných zdrojů` (Genius) nebo `Všechny zdroje textů přímo` tito poskytovatelé uvidí tvoji skutečnou IP adresu a hledanou skladbu.

### Jaká omezení teď má stahování v Pixie?

Pixie je experimentální a jejím hlavním cílem je Spotify **9.2.10**. V této verzi je vyzkoušené stahování a přehrávání v režimu letadlo, neověřené zatím zůstává přehrávání offline po čerstvém spuštění, export a dlouhodobé obnovování offline licence.

- **Stáhnout album současné skladby** nejdřív uloží album do Tvojí knihovny a to tam zůstane, i když stažené soubory odebereš.
- Se zapnutou volbou **Přidávat jednotlivě stažené skladby do Oblíbených** (výchozí: vypnuto) se při zrušení nebo odebrání stažené skladby Líbí se mi nezruší.
- Automatické ukládání textů je ve výchozím stavu vypnuté; jestli chceš texty stažených skladeb ukládat automaticky, zapni **Stahování v Pixie → Stahování textů → Stahovat texty**.
- Vypnutím volby **Offline přístup** se (po potvrzení) smaže všechno stažené, a když ve Spotify nastavíš hodně malý limit mezipaměti, může Pixie skladby před exportem stahovat znovu.

---

## 7. Záloha, obnovení, diagnostika a hlášení chyb

### Co obsahuje „Exportovat nastavení“ a co ne?

**Nastavení modu → O aplikaci → Exportovat nastavení** vytvoří `spotifyglass-settings.json` s běžnými přepínači, číselnými hodnotami, rozloženími, uspořádáním nabídek, motivy, pořadím zdrojů, zadáním pro překlad, seznamy blokovaných a kompatibilními zvukovými předvolbami. Kvůli bezpečnosti a velikosti v něm **nejsou**:

- **Údaje z Klíčenky:** klíče Gemini, Claude, služeb kompatibilních s OpenAI, DeepL a Spicy Lyrics, ARL z Deezeru a profily a hesla WireGuard/proxy.
- **Citlivé položky a položky jen pro tuto instalaci:** vlastní základní URL pro OpenAI, vlastní servery SponsorBlock, posuny textu pro jednotlivá sluchátka, stav podpisu, aktualizací a úvodní prohlídky.
- **Média a data:** fotky na pozadí, vlastní cover arty a loga, importované soubory písma, místní zvuk, soubory stažené v Pixie, uložené texty, uložené překlady a historie poslechu.

Uložené překlady exportuješ zvlášť v **Texty → Překlad a AI → Uložené překlady** a historii poslechu v části **Statistiky poslechu**. Export nastavení může obsahovat seznamy blokovaných nebo vlastní zadání, takže ho před zveřejněním projdi.

### Sloučí „Importovat nastavení“ moje současná nastavení, nebo je přepíše?

**Nastavení modu → O aplikaci → Importovat nastavení** (JSON do 5 MB) **nahradí** současná nastavení, kterých se týká, a restartuje Spotify; co z nich v souboru chybí, se vrátí na výchozí. Výjimky: zvukové předvolby se sloučí podle názvu (importovaná přepíše tu se stejným názvem), a když ve starším souboru chybí úpravy obrázků, připnuté texty z LRCLIB/ALSong, rychlost a výška tónu pro skladby nebo úpravy vydání interpretů, zůstanou ty tvoje. U nečitelného nebo příliš velkého souboru se zobrazí **Toto není soubor s nastavením**.

### Co napsat do hlášení chyby?

Na [GitHub Issues](https://github.com/oneulddu/Retrine/issues/new/choose) otevři **Bug report**, popiš, jak chybu zopakovat, a přidej:

1. **Verze Retrine a Spotify:** Najdeš je v **Nastavení modu → O aplikaci** (`Verze` a `Spotify`).
2. **Verzi iOS, model zařízení a zapnutý vzhled (Nový, nebo Původní).**
3. **Diagnostiku nebo export nastavení:** Použij **Nastavení modu → O aplikaci → Podpora a diagnostika → Sdílet diagnostiku** (`retrine-diagnostics.txt`) nebo **Nahlásit problém** (umí i nahrávku obrazovky bez zvuku) a u chyb v konkrétním nastavení přilož **Exportovat nastavení** (`spotifyglass-settings.json`).

> **Kontrola soukromí před odesláním:** Diagnostika sama skryje známé klíče API a tajné údaje, **názvy skladeb** se v ní ale objevit můžou a záznamy z Pixie můžou obsahovat **URI skladeb a identifikátory zařízení**. Než soubory nahraješ do veřejného hlášení, projdi je.
