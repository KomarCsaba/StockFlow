# StockFlow

Webalapú készlet- és rendeléskezelő ERP kis- és középvállalkozásoknak.
**Perl 5 (Mojolicious) backend · PostgreSQL · Next.js frontend.**

A StockFlow belső vállalatirányítási felület: termékek, több raktár készlete,
vevői rendelések és üzleti partnerek központi kezelése. A teljes üzleti logika
Perlben, PostgreSQL-tranzakciókra építve készül; a Next.js kizárólag a
felhasználói felületért felel.

> Portfólióprojekt. Minden adat fiktív.

![Dashboard](docs/screenshots/dashboard.png)

| Rendelések | Rendelés részletei |
| --- | --- |
| ![Rendelések](docs/screenshots/orders.png) | ![Teljesített rendelés előzményekkel](docs/screenshots/order-detail.png) |
| **Raktárak** | **Kimutatások** |
| ![Raktárak](docs/screenshots/warehouses.png) | ![Kimutatások](docs/screenshots/reports.png) |

## Architektúra

```
Böngésző ──► Next.js (3000) ──/api/*──► Mojolicious API (3001) ──► PostgreSQL
              UI, nincs üzleti logika     Controller → Service → Repository
```

- **Azonos origin:** a böngésző csak a Next.js-sel beszél, az `/api/*` kéréseket
  a Next.js továbbítja a Perl API-nak. Így a session cookie first-party marad.
- **Session:** aláírt, `HttpOnly`, `SameSite=Lax` cookie (élesben `Secure`),
  Argon2id jelszó-hash. A session a `users.session_version` révén visszavonható
  (lásd lent a felhasználókezelésnél).
- **CSRF:** minden állapotmódosító kérésnek (a belépést is beleértve) `X-CSRF-Token`
  fejlécben kell visszaküldenie a sessionhöz kötött tokent, amelyet a
  `GET /api/v1/auth/csrf` ad; belépéskor a token rotálódik.
- **Jogosultság:** három szerepkör rangsorban (`viewer` < `staff` < `admin`); az
  útvonalak minimális szerepkörét az `App.pm` rögzíti, az ellenőrzést a
  `Controller::Security` végzi minden kérésnél. A frontend jogosultság-kezelése
  csak a felületet igazítja, a döntés mindig a backendé.
- **Egységes hibaformátum** minden `/api` válaszban:
  `{"error": {"code": "validation_failed", "message": "...", "details": {...}}}`
- **Rétegek:** a Controller fogadja a HTTP-kérést, a Service tartalmazza az
  üzleti szabályokat, a Repository paraméterezett SQL-t futtat (nincs ORM).
  Az üzleti logika így a webes rétegtől függetlenül tesztelhető.

### Eligazodás a kódban

Egy kérés útja, például `POST /api/v1/orders/42/confirm`:

1. `backend/lib/StockFlow/App.pm` – az útvonal és a szükséges szerepkör
   (`$staff->post(...)`), előtte a CSRF-ellenőrzés.
2. `Controller/Order.pm` – kibontja a kérést, meghívja a service-t, és JSON-t ad vissza.
3. `Service/OrderService.pm` – az állapotgép és a készletfoglalás szabályai, egy
   tranzakcióban (`$db->txn`), a zárolási sorrend leírásával a fájl elején.
4. `Repository/OrderRepository.pm`, `Repository/StockRepository.pm` – paraméterezett SQL.
5. `StockFlow::Error` – az üzleti hibák (`409 invalid_transition`, `422 validation_failed` …)
   az `App.pm` hibakezelőjében alakulnak egységes JSON-válasszá.

Új funkciónál általában ugyanez a sorrend: migráció (`backend/migrations/`), repository,
service, controller, útvonal az `App.pm`-ben, teszt a `backend/t/` alatt, végül a
frontendben típus (`frontend/src/types/api.ts`) és komponens (`frontend/src/components/`).

## Adatbázis

A séma sima SQL-migrációkból épül fel (`backend/migrations/NNN_*.sql`); minden
migráció saját tranzakcióban fut, advisory lock védi a párhuzamos futtatástól.

| Tábla                | Feladat                                                  |
| -------------------- | -------------------------------------------------------- |
| `users`              | Felhasználók és szerepkörök (admin / staff / viewer)     |
| `categories`         | Termékkategóriák                                         |
| `products`           | Termékek törzsadatai, archiválással                      |
| `partners`           | Vevők és beszállítók                                     |
| `warehouses`         | Raktárak                                                 |
| `stock_balances`     | Aktuális és foglalt készlet termékenként és raktáranként |
| `stock_movements`    | Fizikai készletmozgások, módosíthatatlan napló           |
| `sales_orders`       | Vevői rendelések állapotgéppel                           |
| `sales_order_items`  | Rendelési tételek                                        |
| `stock_reservations` | Rendelésekhez tartozó készletfoglalások                  |
| `audit_events`       | Felhasználói és üzleti események naplója                 |

Az adatbázis maga is őrzi a legfontosabb szabályokat, nem csak az alkalmazás:

- `CHECK (quantity_reserved <= quantity_on_hand)`: nem lehet túlfoglalni,
  és a készlet nem mehet negatívba.
- A `stock_movements` csak bővíthető: `UPDATE`/`DELETE` triggerrel tiltva,
  hibát külön `correction` mozgás javít, ami hivatkozik az eredetire.
- A mozgás előjele a típushoz kötött (bevételezés +, kiadás −), az áthelyezés
  két lába közös `transfer_group` azonosítót kap.
- Hivatkozott terméket idegen kulcs véd a fizikai törléstől (archiválás van).
- Rendelési tételenként legfeljebb egy aktív foglalás (részleges egyedi index).
- A tételsor összege generált oszlop (`quantity * unit_price`).
- A sessionök visszavonásához a `users.session_version` oszlop szolgál (006-os migráció).

A pénzösszegek `NUMERIC(14,2)` típusúak, és a JSON-ban stringként utaznak,
így soha nem mennek át lebegőpontos kerekítésen.

## Gyors indítás

### Egy paranccsal (Docker)

```bash
docker compose up --build
```

Ezután nyisd meg a http://localhost:3000 címet, és lépj be: `admin@stockflow.local` / `demo1234`.
A Compose elindítja a PostgreSQL-t, a Perl API-t (Mojolicious prefork szerver, induláskor
lefuttatja a migrációkat, és üres adatbázisba betölti a demóadatokat) és a Next.js
felületet (standalone szerver). Éles használatnál állítsd be a `STOCKFLOW_SECRET`
környezeti változót, HTTPS mögött pedig a `STOCKFLOW_SECURE_COOKIES=1`-et.
Az adatok a `pgdata` kötetben maradnak meg; tiszta lap: `docker compose down --volumes`.

### Fejlesztői környezet

Előfeltételek: Perl 5.36+, PostgreSQL 16 (vagy Docker), Node.js 22.

```bash
# 1. Adatbázis (Dockerrel; vagy hozz létre kézzel stockflow és stockflow_test adatbázist)
docker compose up -d postgres

# 2. Backend
cd backend
cpanm --installdeps .          # Mojolicious, DBI, DBD::Pg, Crypt::Argon2, Test2::Suite
export STOCKFLOW_DATABASE_URL=postgresql://stockflow:stockflow@localhost:5432/stockflow
bin/stockflow migrate          # séma
bin/stockflow seed --reset     # fiktív demóadatok
bin/stockflow daemon -l http://127.0.0.1:3001

# 3. Frontend (új terminálban)
cd frontend
npm install
npm run dev                    # http://localhost:3000
```

### Demó felhasználók

Jelszó mindegyikhez: `demo1234`

| E-mail                       | Szerepkör   | Jogosultság                              |
| ---------------------------- | ----------- | ---------------------------------------- |
| `admin@stockflow.local`      | Admin       | Teljes hozzáférés                        |
| `munkatars@stockflow.local`  | Munkatárs   | Termékek, készlet és rendelések kezelése |
| `megtekinto@stockflow.local` | Megtekintő  | Kizárólag olvasás                        |

A seed determinisztikus: 3 raktár (Budapest, Debrecen, Szeged), 23 aktív és
1 archivált termék, 12 partner, ~90 napnyi rendelési előzmény minden állapotban,
raktárközi áthelyezés és egy korrekcióval javított hibás bevételezés. A commit
előtt ellenőrzi, hogy a készletnapló összege termékenként és raktáranként egyezik
a fizikai készlettel, a foglalt mennyiség pedig az aktív foglalások összegével.

### Környezeti változók

| Változó | Hol | Jelentés |
| --- | --- | --- |
| `STOCKFLOW_DATABASE_URL` | API, E2E | PostgreSQL-kapcsolat (alapból `postgresql://stockflow:stockflow@localhost:5432/stockflow`) |
| `STOCKFLOW_TEST_DATABASE_URL` | backendtesztek | Eldobható tesztadatbázis; a tesztek teljesen törlik |
| `STOCKFLOW_SECRET` | API | A session cookie aláírókulcsa; production módban kötelező |
| `STOCKFLOW_SECURE_COOKIES` | API | `1`: a cookie `Secure` jelzőt kap (production módban ez az alapértelmezés) |
| `STOCKFLOW_SEED_DEMO` | Docker | `1`: induláskor demóadat üres adatbázisba |
| `STOCKFLOW_ARGON2_MEMORY` | API, tesztek | Argon2id memóriaköltség (alapból `64M`, a tesztekben `1M`) |
| `STOCKFLOW_API_ORIGIN` | frontend build | A Perl API címe a Next.js proxy számára (alapból `http://127.0.0.1:3001`), build időben rögzül |
| `E2E_START_SERVERS`, `E2E_BASE_URL`, `PW_CHROMIUM_EXECUTABLE` | Playwright | Lásd `frontend/playwright.config.ts` |

## API

| Metódus | Végpont               | Jogosultság | Leírás                             |
| ------- | --------------------- | ----------- | ---------------------------------- |
| GET     | `/api/v1/health`      | nyilvános   | API és adatbázis állapota          |
| GET     | `/api/v1/auth/csrf`   | nyilvános   | CSRF-token a sessionhöz            |
| POST    | `/api/v1/auth/login`  | nyilvános   | Belépés (e-mail + jelszó)          |
| POST    | `/api/v1/auth/logout` | nyilvános   | Kilépés                            |
| GET     | `/api/v1/auth/me`     | viewer+     | A bejelentkezett felhasználó       |
| GET     | `/api/v1/categories`  | viewer+     | Kategóriák, aktív termékszámmal    |
| POST    | `/api/v1/categories`  | staff+      | Új kategória                       |
| GET     | `/api/v1/products`    | viewer+     | Keresés, szűrés, rendezés, lapozás |
| GET     | `/api/v1/products/:id` | viewer+    | Termék raktáronkénti készlettel    |
| GET     | `/api/v1/products/:id/movements` | viewer+ | A termék készletmozgásai     |
| POST    | `/api/v1/products`    | staff+      | Új termék                          |
| PATCH   | `/api/v1/products/:id` | staff+     | Termék módosítása (részleges)      |
| POST    | `/api/v1/products/:id/archive` | staff+ | Archiválás                     |
| POST    | `/api/v1/products/:id/unarchive` | staff+ | Visszaállítás                |
| DELETE  | `/api/v1/products/:id` | staff+     | Törlés, csak előzmény nélkül       |
| GET     | `/api/v1/partners`    | viewer+     | Keresés, típus- és állapotszűrés, rendezés |
| GET     | `/api/v1/partners/:id` | viewer+    | Partner rendelési statisztikával   |
| POST    | `/api/v1/partners`    | staff+      | Új partner                         |
| PATCH   | `/api/v1/partners/:id` | staff+     | Partner módosítása                 |
| POST    | `/api/v1/partners/:id/archive` | staff+ | Archiválás                     |
| POST    | `/api/v1/partners/:id/unarchive` | staff+ | Visszaállítás                |
| DELETE  | `/api/v1/partners/:id` | staff+     | Törlés, csak előzmény nélkül       |
| GET     | `/api/v1/warehouses`  | viewer+     | Raktárak készlet- és értékösszesítővel |
| GET     | `/api/v1/warehouses/:id/stock` | viewer+ | Egy raktár készlete (fizikai / foglalt / szabad) |
| GET     | `/api/v1/stock/movements` | viewer+ | Készletnapló: keresés, raktár-, típus- és dátumszűrés |
| POST    | `/api/v1/stock/receipts` | staff+   | Bevételezés több tétellel, opcionális beszállítóval |
| POST    | `/api/v1/stock/transfers` | staff+  | Raktárközi áthelyezés több tétellel |
| POST    | `/api/v1/stock/movements/:id/corrections` | staff+ | Hibás bevételezés korrekciója |
| GET     | `/api/v1/orders`      | viewer+     | Keresés, állapot- és raktárszűrés, állapotonkénti darabszám |
| GET     | `/api/v1/orders/:id`  | viewer+     | Rendelés tételekkel, foglalásokkal, előzményekkel és a megengedett műveletekkel |
| POST    | `/api/v1/orders`      | staff+      | Új rendelés (piszkozat) |
| PATCH   | `/api/v1/orders/:id`  | staff+      | Piszkozat módosítása (a tételeket egyben cseréli) |
| POST    | `/api/v1/orders/:id/confirm` | staff+ | Visszaigazolás: készletfoglalás minden tételre |
| POST    | `/api/v1/orders/:id/start` | staff+ | Komissiózás indítása |
| POST    | `/api/v1/orders/:id/fulfil` | staff+ | Teljesítés: a lefoglalt készlet kiadása |
| POST    | `/api/v1/orders/:id/cancel` | staff+ | Visszavonás, a foglalások felszabadítása |
| DELETE  | `/api/v1/orders/:id`  | staff+      | Piszkozat törlése |
| PATCH   | `/api/v1/auth/me`     | viewer+     | Saját név módosítása |
| POST    | `/api/v1/auth/password` | viewer+   | Saját jelszó cseréje (a többi session megszűnik) |
| GET     | `/api/v1/users`       | admin       | Felhasználók keresése |
| POST    | `/api/v1/users`       | admin       | Új felhasználó |
| PATCH   | `/api/v1/users/:id`   | admin       | Név, e-mail, szerepkör, letiltás |
| POST    | `/api/v1/users/:id/password` | admin | Új jelszó beállítása |
| GET     | `/api/v1/dashboard?days=7\|30\|90` | viewer+ | KPI-k, napi bevétel, legutóbbi rendelések, alacsony készlet |
| GET     | `/api/v1/reports/sales` | viewer+   | Értékesítés időszakra (`date_from`, `date_to` vagy `days`, `warehouse_id`), összevetés az előző időszakkal, toplisták |
| GET     | `/api/v1/reports/inventory` | viewer+ | Készletérték raktáranként és kategóriánként, alacsony készletű termékek |
| GET     | `/api/v1/reports/sales/export` | viewer+ | Termékenkénti értékesítés CSV-ben |
| GET     | `/api/v1/reports/low-stock/export` | viewer+ | Alacsony készletű termékek CSV-ben |

A terméklista paraméterei: `q`, `category_id`, `status` (`active`/`archived`/`all`),
`stock_status` (`in_stock`/`low`/`out_of_stock`), `sort`, `order`, `page`, `per_page`.
A rendezhető oszlopok fehérlistán vannak, a keresőszó `LIKE`-helyettesítő karakterei escape-elve.

**Üzleti szabályok (Perlben, `ProductService`, `PartnerService`, `InventoryService`, `OrderService`):**

- Amíg a termékre nem hivatkozik készletmozgás vagy rendelés, törölhető és a cikkszáma is módosítható.
  Utána a cikkszám rögzül, és csak archiválni lehet.
- Nyitott (piszkozat, visszaigazolt, teljesítés alatti) rendelésen szereplő termék nem archiválható.
- Archivált termék nem szerkeszthető, előbb vissza kell állítani.
- **Partnerek:** magyar adószám-formátum ellenőrzése (`12345678-1-12`), egyedi adószám;
  akinek már van vevői rendelése, nem lehet csak beszállító; nyitott rendeléssel nem archiválható;
  rendelés vagy bevételezés után csak archiválható.
- **Készlet:** egy bevételezés vagy áthelyezés minden tétele egyetlen tranzakcióban fut, vagy
  mind sikerül, vagy egyik sem. Az érintett `stock_balances` sorokat (termék, raktár) sorrendben
  `SELECT … FOR UPDATE`-tel zárolja, így két párhuzamos művelet nem kerülhet holtpontba.
- Áthelyezni csak a szabad (nem foglalt) készletet lehet; hiánynál a válasz tételenként megmondja,
  mennyi a kért és a szabad mennyiség. Az áthelyezés két lába közös `transfer_group` azonosítót kap.
- A készletnapló csak bővíthető (adatbázis-trigger tiltja a módosítást és törlést). Hibás
  bevételezést korrekciós tétel javít, ami hivatkozik az eredetire, és nem lehet nagyobb a még
  korrigálható mennyiségnél.
- A `t/70-inventory.t` valódi párhuzamossági tesztet futtat: két folyamat egyszerre próbál 7–7
  darabot áthelyezni 10 szabadból; pontosan az egyik sikerül, 3 darab marad.
- **Rendelések:** `piszkozat → visszaigazolt → (teljesítés alatt) → teljesített`, visszavonni a
  teljesítésig lehet. Csak a piszkozat szerkeszthető és törölhető; nem engedett átmenetre 409
  `invalid_transition` a válasz. A végösszeget az adatbázis számolja a tételekből.
- Visszaigazoláskor a rendelés raktárában minden tétel szabad készletét lefoglalja, egyben vagy
  egyáltalán nem. Teljesítéskor a foglalás `consumed` lesz, a készlet csökken, és tételenként egy
  kiadás kerül a naplóba; visszavonáskor a foglalás `released`, a készlet nem mozdul.
- Zárolási sorrend minden műveletben: előbb a rendelés sora, aztán a készletsorok
  (termék, raktár) sorrendben. Így egy rendelést pontosan egyszer lehet teljesíteni vagy
  visszavonni, és két rendelés nem foglalhatja le ugyanazt a készletet.
- A `t/80-orders.t` három valódi párhuzamossági tesztet futtat külön folyamatokban: két
  visszaigazolás 7–7 darabra 10 szabadból (az egyik `insufficient_stock`), kétszeri egyidejű
  teljesítés (egy kiadás lesz), valamint egyidejű teljesítés és visszavonás (pontosan az egyik nyer).
  Ha a `FOR UPDATE` zárolást kivesszük, ezek a tesztek elbuknak.
- **Kimutatások (`ReportService`):** bevétel = teljesített rendelések végösszege a teljesítés
  napja szerint, budapesti naptári napokra bontva, hiányzó napok nullával. Az időszakot, az előző
  azonos hosszú időszakot, a százalékos változást és az átlagos rendelésértéket a Perl réteg
  számolja (az átlagos rendelésértéket az SQL, `NUMERIC` típusban); 92 napnál hosszabb
  időszak havi bontást kap. Készletérték = fizikai készlet ×
  beszerzési ár. Alacsony készlet = aktív termék, amelynek összes szabad készlete legfeljebb a
  rendelési szint. A pénzösszegeket mindenhol az adatbázis `NUMERIC` típusa vagy
  `Math::BigFloat` összegzi, lebegőpontos aritmetika nincs a pénzügyi számításokban.
- **CSV-export (`StockFlow::CSV`):** pontosvesszővel tagolt, BOM-os UTF-8 (magyar Excelben is
  jól nyílik), sorszám-korlát nélkül. Képletinjekció ellen: típusos oszlopok (a szám oszlop csak
  tiszta decimális számot fogad), minden szöveges cella idézőjelben, és aposztróf kerül azok elé,
  amelyek első nem üres karaktere `=`, `+`, `-`, `@` (vagy ezek teljes szélességű változata),
  illetve vezérlőkarakterrel (tab, CR, LF) kezdődnek.
- **Felhasználók (`UserService`):** mindig marad legalább egy aktív admin (zárolt
  ellenőrzéssel), saját magát senki nem fokozhatja le és nem tilthatja le, a jelszó legalább
  10 karakter és nem egyezhet az e-mail-címmel. A session aláírt cookie-ban él, ezért a
  `users.session_version` teszi visszavonhatóvá: jelszócsere, letiltás vagy szerepkör-váltás
  után a felhasználó többi sessionje a következő kérésnél megszűnik.
- **Lapozás:** tartományon kívüli oldalnál a lista üres, de a `meta.total` a valódi találatszám.
- A service-ek minden írása tranzakcióban fut, a meglévő sorokat módosítás előtt
  `SELECT … FOR UPDATE` zárolja, és auditnaplóba kerül (módosításnál a régi és az új
  értékkel). A kategória-felvétel egyszerű kivétel: a controller közvetlenül a repository-t
  hívja, és utána naplóz.

## Tesztek

A backendtesztek valódi PostgreSQL-adatbázison futnak (Test2 + Test::Mojo).
A tesztadatbázist minden tesztfájl nulláról újraépíti, tehát **dedikált,
eldobható adatbázist** adj meg:

```bash
cd backend
export STOCKFLOW_TEST_DATABASE_URL=postgresql://stockflow:stockflow@localhost:5432/stockflow_test
prove -l -r t
```

### End-to-end tesztek (Playwright)

A teljes láncot tesztelik böngészőből (Next.js → Perl API → PostgreSQL): belépés és
jogosultságok, termék létrehozása és archiválása, rendelés teljes életútja (elutasított
visszaigazolás, javítás, foglalás, teljesítés), raktárközi áthelyezés, kimutatások és
CSV-letöltés, felhasználókezelés és jelszócsere. Futás előtt újraseedelik az adatbázist,
ezért eldobható adatbázist adj meg:

```bash
cd frontend
npm run build
npx playwright install chromium
STOCKFLOW_DATABASE_URL=postgresql://stockflow:stockflow@localhost:5432/stockflow_e2e \
E2E_START_SERVERS=1 npm run test:e2e
```

### CI

A GitHub Actions a `main` ágra történő pushnál és minden pull requestnél négy jobot futtat: backendtesztek PostgreSQL service
konténerrel; frontend lint és build; Playwright end-to-end tesztek a teljes stacken;
valamint a Docker Compose stack felépítése és füsttesztje (health, belépés, dashboard).

## Projektstruktúra

```
stockflow/
├── backend/
│   ├── bin/stockflow              # Mojolicious belépési pont (daemon, prefork, migrate, seed)
│   ├── lib/StockFlow/
│   │   ├── App.pm                 # konfiguráció, útvonalak és jogosultságok, hibakezelés
│   │   ├── Database.pm            # DBI-wrapper, tranzakciókezelés
│   │   ├── Migrator.pm            # SQL-migrációk futtatása advisory lockkal
│   │   ├── Validator.pm           # bemenetvalidálás (pénzösszeg, e-mail, enum …)
│   │   ├── CSV.pm                 # CSV-export, formula injection elleni védelemmel
│   │   ├── Password.pm            # Argon2id jelszó-hash
│   │   ├── Seed.pm                # determinisztikus demóadatok
│   │   ├── Error.pm               # HTTP-státusszal és hibakóddal ellátott üzleti hibák
│   │   ├── Command/               # migrate, seed parancsok
│   │   ├── Controller/            # HTTP-réteg, CSRF és szerepkör-ellenőrzés (Security.pm)
│   │   ├── Service/               # üzleti szabályok, tranzakciók, zárolás
│   │   └── Repository/            # SQL
│   ├── migrations/                # 001_users.sql … 006_user_sessions.sql
│   ├── t/                         # Test2 + Test::Mojo tesztek (t/lib: közös segédfüggvények)
│   ├── Dockerfile, docker-entrypoint.sh
│   └── cpanfile                   # Perl-függőségek
├── frontend/
│   ├── src/
│   │   ├── app/                   # Next.js App Router oldalak ((app)/ = bejelentkezés után)
│   │   ├── components/            # shadcn/ui (ui/), alkalmazáskeret (layout/) és modulonkénti komponensek
│   │   ├── hooks/                 # adatlekérő hook (use-api.ts)
│   │   ├── lib/                   # API-kliens CSRF-kezeléssel, auth context, formázás
│   │   └── types/                 # az API válaszainak TypeScript-típusai
│   ├── e2e/                       # Playwright end-to-end tesztek
│   └── Dockerfile
├── docker-compose.yml             # teljes stack egy paranccsal
├── docs/screenshots/              # képernyőképek a README-hez
└── .github/workflows/ci.yml
```

## Ütemterv

**V1 – Portfolio MVP**

- [x] Projektalapok: monorepo, Perl API-váz, SQL-séma, seed, Next.js shell, CI
- [x] Termékek: CRUD, archiválás, kereshető és rendezhető táblázat, modális űrlap, részletek panel
- [x] Partnerek: vevők és beszállítók CRUD, keresés, rendelési statisztika, archiválás
- [x] Raktárkezelés: bevételezés, raktárközi áthelyezés, mozgásnapló, korrekció
- [x] Rendeléskezelés: állapotgép, készletfoglalás `SELECT … FOR UPDATE` zárolással, párhuzamossági tesztek
- [x] Dashboard és kimutatások: KPI-k, értékesítési grafikon, toplisták, alacsony készlet, CSV-export
- [x] Beállítások: saját profil és jelszó, felhasználókezelés visszavonható sessionökkel
- [x] Playwright end-to-end tesztek, Docker Compose, MIT licenc

**V2 – Tervezett, még nem elkészült funkciók:** szerepkörök finomítása, audit napló
felülete, CSV-import, beszállítói rendelések, összetettebb SQL-kimutatások.

## Licenc

[MIT](LICENSE)
