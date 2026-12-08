# Design guidelines pro AI projekty – bez AI slopu

> Kopie skillu `~/.claude/skills/hezkee-anti-slop/SKILL.md` (ten je hlavní – měň ho tam).
> Do jiných nástrojů vlož celé do `CLAUDE.md` / `AGENTS.md` / system promptu.

## MANDATORY GATES – not advice

Loading this skill is not following it. Each gate below has an **output that must appear in your reply**.
Writing UI code before Gates 1 and 2 are visible in the conversation is a violation. If the user later says
the design is bad or generic, you skipped a gate – say which one.

**Gate 0 – Context.** Read the existing code, design tokens/theme, real data shape and current screens
(screenshot them if the app runs). An existing design system is extended, never replaced by a new look.

**Gate 1 – Design spec (in the reply, before code).** Fill every line:
- Look: one sentence. · Signature element: one.
- Tokens: ground, surfaces, text/muted, ONE accent, font roles (display/text/mono), radius, easings – or "existing: …".
- Hierarchy: the ONE primary thing on this screen, then attention order 2 → 3.
- States to design: empty · loading · error · 1 item · typical · heavy (100+ rows / long text).
Unknowns become a stated assumption or a `[placeholder]` – never invented data.

**Gate 2 – Generic-baseline test (in the reply, before code).**
Write "The default AI version of this screen would be:" + 3–5 concrete bullets
(e.g. "4 equal KPI cards with icon circles, line chart, table, left sidebar, 'Welcome back 👋'").
Then "Mine differs by:" + at least 3 differences that come from THIS product's users, data or brand –
structure and hierarchy, not just colour. Can't name 3? Redesign before coding.

**Gate 3 – Build order.** Tokens → components → screen. Every section checked against §2 (banned) and,
for apps, §12 (dashboards). Motion only per §6.

**Gate 4 – Verify real states (screenshots, not imagination).** Render at 1440 px and 375 px and look at:
the EMPTY state with the user's real (often empty) data, loading, error, and a heavy state.
Never verify only with seeded demo data. Critique each screenshot against §2/§12, fix, re-check.

**Gate 5 – Honest hand-off.** List: gates passed, rules bent (and why), what was not verified.
Never call it done if Gate 4 did not run.

**Redo rule.** "It looks bad / generic" → do not tweak colours. Go back to Gate 1–2 and change structure and hierarchy.

Reply in the user's language; the rule text below is Czech but applies to any language.

---

## 0. Co je AI slop (a proč vzniká)

AI slop = design, který vypadá „hotově“, ale nic neříká. Vzniká, když model sáhne po **průměru všeho, co viděl**:
generický hero s gradientem, tři stejné karty s ikonkou, Inter, fialová, „Unlock your potential“, smyšlené statistiky.

Protilék není „víc efektů“, ale **rozhodnutí**: jedna konkrétní značka, jeden pojmenovatelný vzhled,
každý prvek má práci. Když neumíš říct, proč tam prvek je, smaž ho.

---

## 1. Než začneš kreslit

1. **Pojmenuj vzhled jednou větou.** Např. „tmavý fintech, jedna elektrická limetka, embosované UI střepy, živý blob maskot“.
   Když to nejde říct jednou větou, ještě nemáš směr.
2. **Reference = studuj principy, nekopíruj.** U konkurence si zapiš *co funguje* (maskot, který putuje sekcemi; scroll rámy; fintech písmo)
   a pak vše převeď do vlastního: jiná barva, jiné jméno, jiný tvar maskota, jiné texty. Nikdy nepřebírej logo, copy ani přesné barvy.
3. **Napiš předpoklady jedním řádkem** a začni. Otázky na publikum/tón až nad prvním výstupem.
4. **Chybějící fakta = viditelný placeholder** `[Projekt 02]`, `[IČO]`, `[měsíc]`. Nikdy nevymýšlej čísla, klienty, recenze, loga.
5. **Najdi reálný materiál.** Než uděláš fake case study, podívej se do projektu – v Hezkee ležela skutečná appka (Kalorie)
   se screenshoty a živou URL. Jeden skutečný projekt > tři vymyšlené.

---

## 2. Zakázaný seznam (tell-tale znaky slopu)

**Vizuál**
- ❌ Fialovo-modré gradientové „washe“ přes celé pozadí, mesh gradient bloby bez důvodu
- ❌ Inter / Roboto / Arial / system-ui jako jediné písmo „protože je bezpečné“
- ❌ Emoji jako ikony (🚀✨💡), ✨ jako symbol AI
- ❌ Glassmorphism na všem, stín na všem, rámeček na všem
- ❌ Karty s barevným levým borderem jako jediný akcent
- ❌ Tři stejné feature karty (ikona + nadpis + 2 řádky) jako výplň sekce
- ❌ Víc než 1–2 akcentní barvy; akcenty bez rozdílu ve světlosti
- ❌ Stock 3D ilustrace, generické „AI mozky“, roboti s úsměvem
- ❌ Animace na všem, bounce na všem, parallax, který nic neukazuje

**Copy**
- ❌ „Unlock / Elevate / Revolutionize / Seamless / Next-level / Empower“
- ❌ Smyšlené statistiky („500+ spokojených klientů“), testimonials, loga firem
- ❌ Lorem ipsum, „Your text here“
- ❌ Copy, která by fungovala pro jakoukoli firmu na světě

**Struktura**
- ❌ Hero vycentrovaný + gradient + dvě tlačítka + screenshot dashboardu
- ❌ Sekce, které existují jen proto, že „landing page je má“ (FAQ bez otázek, pricing bez cen)

---

## 3. Vizuální systém (minimum, které vždy nadefinuj)

Vše jako **tokeny** (CSS proměnné), nikdy natvrdo rozházené hexy.

| Token | Pravidlo | Hezkee příklad |
|---|---|---|
| Ground | 1 podklad, ne čistě #000 | `#0B0B0D` |
| Surface 1–3 | 2–3 stupně vrstev | `#111114 / #16161A / #1C1C21` |
| Text / muted | muted pořád ≥ 4.5:1 | `#F4F4EF / #A9A9B2` |
| Accent | **jeden**, výrazný, používaný šetrně | Volt `#C8FF2E` |
| Alert | jen pro chyby/stavy | `#FF9B6B` |
| Písma | 2–3 s jasnou rolí | Unbounded (display) · Geist (text) · Geist Mono (labely, čísla) |
| Easing | pojmenované křivky | spring `cubic-bezier(.3,1.5,.5,1)` · glide `(.2,.9,.3,1)` |
| Radius | 2–3 hodnoty, konzistentně | 14 / 22 / 28 / pill |

**Podpisový prvek.** Každý projekt potřebuje 1 vizuální „podpis“, který se opakuje. V Hezkee:
embosované a vyřezané (carved) tmavé UI střepy – `inset` stíny místo plochých karet. Jeden podpis > deset nápadů.

**Kontrast střídej scénami, ne náhodně.** Tmavý web → jedna světlá „papírová“ sekce (manifest) → limetkové CTA.
Střídání musí kopírovat příběh stránky.

---

## 4. Copy a tón

- Piš jako člověk s názorem: „AI používám jako nástroj. Ne jako náhradu za vkus.“
- Konkrétní > obecné: „Vyfotíš talíř… a AI to rozloží na položky“ místo „AI-powered nutrition tracking“.
- Krátké věty, žádné buzzwordy, žádné vykřičníky ve všem.
- Maskot smí mít humor („Ještě jednou a začnu účtovat.“), web jako celek zůstává věcný.
- Lokalizace: v češtině nedělitelná mezera po jednopísmenných předložkách/spojkách (`A&nbsp;fungujou`), správné uvozovky „…“, `–` pomlčka.
- Chybové hlášky lidsky: „Jak ti mám říkat?“ místo „Field is required“.

---

## 5. Maskot / postava značky

Maskot není dekorace. **Je to UI komponenta se stavy.**

1. **Jednoduchý tvar + oči.** Žádná ústa, ruce, detaily. Výraz dělají oči (pilulky, oblouky ^^, tečky, X, čárky).
2. **Každý stav má práci v UI:**
   | Stav | Kdy | Pohyb |
   |---|---|---|
   | idle | výchozí | dýchá, mrká, oči sledují kurzor |
   | curious | hover na obsahu | oči se natočí k obsahu |
   | happy | klik, úspěch, odeslání | squash & stretch |
   | thinking | loading, generování | tečky místo očí (náhrada spinneru) |
   | error | validace | oranžová + krátké otřesení |
   | sleep | 404, nečinnost 25 s | šedý, zZz, klikem se probudí |
3. **Živý obrys:** tělo jako SVG cesta přes 9 bodů, poloměr každého bodu na dvou pomalých sinusovkách s vlastní fází
   → Catmull-Rom → Bézier. Amplituda podle nálady (klid ~7 %, chyba ~11 %, spánek 3 %) a rychlosti letu.
   Stín a glow přes `filter: drop-shadow`, aby kopírovaly tvar.
4. **Putování sekcemi:** jeden `position: fixed` maskot + v každé sekci prázdná „kotva“ (`data-blik`), která určuje místo a velikost.
   Maskot sedí na kotvě, **skáče až v posledním úseku** před další kotvou (oblouk `sin(πt)`), zpožděně sleduje cíl (lerp),
   natahuje se ve směru pohybu (squash & stretch z rychlosti), při doskoku se zmáčkne a promluví.
5. **Bubliny jsou kontextové** – text podle sekce/vybrané služby/kroku. Na světlém podkladu tmavá bublina.
6. **Maskot reaguje na uživatele:** šťouchnutí (stupňující se hlášky), kurzor, nečinnost, chyba ve formuláři.

---

## 6. Motion – pravidla

1. **Motion vysvětluje, nezdobí.** Každá animace odpovídá na otázku: co se změnilo, kam se dívat, co se stalo po akci.
2. **Animuj jen `transform` a `opacity`** (+ výjimečně `clip-path`). Žádné animace `width/top/left` v loopu.
3. **Jedna `requestAnimationFrame` smyčka** pro celou stránku, ne smyčka na komponentu.
4. **Plynulost z lerpu:** `cur += (target - cur) * (1 - 0.00035 ** dt)` – frame-rate nezávislé zpoždění = „živost“.
5. **Spring na objekty (maskot, tlačítka), glide na panely, linear na datové toky.**
6. **`prefers-reduced-motion`**: maskot nepřelétá, jen se přepne; scroll efekty ve finálním stavu; nic nebliká.
7. **Hover efekty vypni na dotyku** (`@media (hover: none)`), magnetická tlačítka jen s kurzorem.
8. **Nikdy neunášej scroll** (žádný scroll-jacking, žádné smooth-scroll knihovny měnící rychlost kolečka).

### Scroll efekty – načasování (nejčastější chyba!)

❌ Špatně: progress od chvíle, kdy horní hrana prvku *dotkne spodku viewportu* → efekt je napůl hotový, než ho člověk uvidí.
✅ Správně: oddělené `--in` / `--out`, které běží jen když je obsah opravdu na obrazovce:

```js
function enterExit(r, vh) {
  const span  = clamp(r.height * 0.5 + vh * 0.2, vh * 0.3, vh * 0.55);
  const enter = clamp((vh * 0.85 - r.top) / span);      // start: horní hrana na 85 % výšky
  const exit  = clamp((r.bottom - vh * 0.1) / (vh * 0.45)); // konec: spodní hrana odchází nahoru
  return [enter, exit];
}
```
Ověřeno: horní hrana na 85 % → 0 %, na 60 % → 45 %, na 35 % → 91 %.
Reveal přes IntersectionObserver s `rootMargin: '0px 0px -22% 0px'`.

### Katalog efektů, které fungovaly

| Efekt | Pravidlo |
|---|---|
| Samokreslicí bordery | SVG `rect` s `pathLength=1`, `stroke-dashoffset = 1 - in`; rozměry nastavuj JS přes ResizeObserver (ne CSS geometrii – Safari) |
| Panel z rámečku do full-bleed | `clip-path: inset(calc((1-e)*6vw) round …)`, `e = min(in, out)` – otevírá se při příchodu, zavírá při odchodu |
| Pinned scrollytelling | sticky `100vh` uvnitř sekce `~320vh`; **jen desktop** (`min-width: 861px and min-height: 640px`), na mobilu klikací seznam |
| Změna pozadí po sekcích | `data-bg` na sekcích, blend kolem středu viewportu; jemné tóny (`#0B0B0D → #0E1208`), ne duha |
| Kinetická typografie | 2 řádky outline textu, protisměrně `translateX` podle `--p` |
| Parallax | max ±120 px, různé rychlosti vrstev, jen tam, kde je co ukázat (telefony s produktem) |
| Slova nadpisu | split na slova, `translateY(105%) → 0`, stagger 70 ms |

---

## 7. Interaktivita, která dává hodnotu

- **Formulář jako zážitek, ne překážka:** poptávka, která živě generuje náhled identity (paleta, písma, maskot v barvách, ukázka UI).
  Uživatel odchází s něčím (stažení `tokens.css`, kopírování hexu klikem).
- **Okamžitá zpětná vazba:** progress „X % hotovo“, validace s osobností, maskot reaguje.
- **Funkční i bez backendu:** endpoint v configu; když chybí, fallback na předvyplněný `mailto:`.
- **Mobilní mini-náhled:** když je živý náhled pod formulářem, na mobilu plovoucí lišta s náhledem, která zmizí, když je velký náhled vidět.
- **Všechno ovladatelné klávesnicí:** reálné `<button>`, `<a href>`, `<label>`, `role="tablist"` + šipky, `aria-pressed`, `aria-live` pro bubliny.

---

## 8. Mobile – povinná kontrola (375 × 812)

1. `document.documentElement.scrollWidth === innerWidth` – žádné vodorovné přetečení. Dekorativní glow/bloby se rády vylijí.
   Pojistka: `html, body { overflow-x: clip; }` + menší dekorace.
2. Postava/hlavní vizuál **nad zlomem** – na mobilu přehoď pořadí (stage nad text), zmenši výšku scény.
3. Nadpisy se vejdou: `clamp()` s rozumným minimem (h2 ~26–34 px, h1 ~34–44 px). Zkontroluj nejdelší slovo.
4. Hlavní CTA na celou šířku, tap targety ≥ 44 px.
5. Pinned sekce vypni, hover efekty vypni, filtry odlehči (jen jeden `drop-shadow`).
6. Fixní prvky respektují `env(safe-area-inset-bottom)`.
7. Kotvy maskota nesmí mít `display: none` (rect 0×0 → maskot zmizí) – na mobilu je přesuň, neschovávej.

---

## 9. Gotchas z praxe (bugy, které se reálně staly)

| Bug | Příčina | Oprava |
|---|---|---|
| Děkovná karta vidět před odesláním | `display:flex` přebije atribut `hidden` | `[hidden]{display:none !important}` globálně |
| Efekty „za půlkou“, než je vidět | progress od spodní hrany viewportu | `--in/--out` (viz výše) |
| Maskot odletí z pinned sekce moc brzy | hold jako % segmentu | cestuj jen v posledních `min(span·0.78, 0.5·vh)` px před další kotvou |
| Maskot „nepřistál“ a nepromluvil | test `t === 0 \|\| t === 1` | přistání = vzdálenost od kotvy < 30 % velikosti a nízká rychlost |
| Hero text na startu poloprůhledný | exit efekt navázaný na `--p`, který v klidu > 0.5 | exit počítej z `scrollY / heroHeight` |
| Bublina neviditelná na světlé sekci | stejná barva bubliny a podkladu | `data-blik-bubble="dark"` na kotvě |
| CTA kotva nikdy nedosažena | dvě kotvy těsně u konce stránky | poslední kotva = CTA, footer bez kotvy |
| Bublina visí u spodní hrany | maskot je mimo obrazovku | schovej bublinu, když je maskot mimo viewport |

**Testování v headless/skrytém panelu:** skrytý prohlížeč škrtí `requestAnimationFrame` a CSS přechody →
screenshot hned po skoku ukáže „rozbitý“ stav. Čti hodnoty přes JS, scrolluj s `behavior: 'instant'`
(`scroll-behavior: smooth` jinak programový scroll nedoběhne) a screenshot opakuj.

---

## 10. Checklist před nasazením

- [ ] Gate 1 (spec) a Gate 2 (generic-baseline test) jsou vidět v konverzaci PŘED kódem
- [ ] Jedna věta popisuje vzhled; podpisový prvek je jasný
- [ ] Nic ze zakázaného seznamu (§2)
- [ ] Žádná vymyšlená čísla/klienti; placeholdery buď vyplněné, nebo vědomě ponechané a nahlášené
- [ ] Kontrast textu ≥ 4.5:1 (i muted, i na akcentu)
- [ ] 375 px: bez přetečení, nadpisy se vejdou, CTA na šířku, postava nad zlomem
- [ ] 1440 px: scroll efekty startují až při viditelnosti, pinned sekce drží, maskot přistává a mluví na každé kotvě
- [ ] `prefers-reduced-motion` otestováno
- [ ] Klávesnice: Tab projde vším, focus je vidět, taby jdou šipkami
- [ ] Prázdný, loading, chybový a „těžký“ stav ověřeny screenshotem s reálnými daty (ne jen demo)
- [ ] Aplikace/dashboard: projde §12 (jedna hlavní věc, žádné 4 stejné KPI karty, prázdný stav = onboarding)
- [ ] Konzole bez chyb, `npm run build` projde, 404 stránka existuje
- [ ] Deploy jako **samostatný** projekt (nepřepsat jiný projekt ve stejné složce)

---

## 11. Šablona promptu pro nový projekt

```
Vytvoř [typ projektu] pro [kdo / co nabízí].
Reference (studuj principy, nekopíruj): [URL]. Líbí se mi na ní: [konkrétně].
Značka: [jméno nebo „navrhni 6–8 jmen s významem, plusy a minusy“].
Postava/maskot: [ano/ne, jednoduchý tvar + stavy navázané na UI].
Hlavní interakce, která dává hodnotu: [např. formulář, který generuje náhled].
Reálné podklady: [cesty ke screenshotům, odkazy, data] – nic nevymýšlej, chybějící = [placeholder].
Řiď se AI-DESIGN-GUIDELINES.md. Začni jednou větou popisující vzhled, pak stav předpoklady a stav.
Před předáním ověř desktop 1440 a mobil 375 v prohlížeči.
```

---

## 12. Aplikace a dashboardy (tady slop vzniká nejčastěji)

**Dashboard slop – nikdy:**
- ❌ Řada 4 stejných KPI karet s ikonou v barevném kolečku a sparkline v každé
- ❌ „Welcome back, Jan 👋“ jako hlavní nadpis
- ❌ Graf/donut jen proto, že dashboard „má mít graf“ – a hlavně graf s nulovými daty
- ❌ Všechno v kartách se stínem, všechno stejná váha, žádný jasný „hlavní“ prvek
- ❌ Levý sidebar pro 3 sekce, avatar stacky, gradientní karty
- ❌ Ověřování jen se smyšlenými demo daty, která uživatel nikdy neuvidí

**Pravidla:**
1. **Jedna hlavní věc na obrazovku.** Jedno číslo nebo jedna akce dominuje velikostí; zbytek je podřízený.
   Hierarchie přes velikost, váhu a mezery – ne přes další a další krabice.
2. **Prázdný stav je první obrazovka nového uživatele → navrhni ho jako onboarding:** co to je, jedna jasná akce,
   náznak, jak to bude vypadat naplněné (ghost/skeleton), případně postava značky. Nikdy prázdné grafy a nuly v kartách.
3. **Seskupuj podle úkolu uživatele, ne podle typu dat.** „Co mám dnes udělat“ > „Statistiky / Grafy / Tabulky“.
4. **Navigace:** do 5 sekcí top bar nebo (mobil) spodní tab bar; sidebar až když je obsahu opravdu hodně.
5. **Čísla:** `font-variant-numeric: tabular-nums`, jednotky, změna s kontextem („+12 % proti minulému týdnu“), lidská data („včera“).
6. **Tabulky:** čísla zarovnaná doprava, sticky hlavička, akce řádku na hover a vždy viditelné na dotyku, rozumná hustota.
7. **Loading = skeleton ve tvaru obsahu**, ne spinner uprostřed. Optimistické updaty u rychlých akcí.
8. **Chyby inline u příčiny + akce k nápravě**, ne toast „Something went wrong“.
9. **Značka v appce šetrně:** akcent jen na primární akci, progres a stav; maskot/postava jen v prázdném, úspěšném,
   chybovém a loading stavu – ne na každé kartě.
10. **Mikrointerakce potvrzují změnu** (fajfka, počítadlo, posun do seznamu) do ~300 ms.
11. **Mobil první u appek:** palcová zóna dole, primární akce v dosahu palce, žádné hover-only ovládání.
