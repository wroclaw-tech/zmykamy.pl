# Architektura zmykamy.pl

zmykamy.pl to aplikacja mobilna do planowania wspólnych wyjazdów. W jednym miejscu jest plan dnia po dniu, zadania i pakowanie, dokumenty i notatki, wydatki z rozliczeniem, głosowania, galeria i ekipa wyjazdu. Opis produktu jest w [`docs/CONCEPT.md`](docs/CONCEPT.md).

Repozytorium to monorepo z trzema aplikacjami:

| Katalog    | Co to jest              | Technologie                                                |
| ---------- | ----------------------- | ---------------------------------------------------------- |
| `ios/`     | aplikacja na iPhone'a   | SwiftUI, Swift 6, iOS 26.6+, Observation, Swift Testing    |
| `backend/` | REST API                | Bun, Hono, Better Auth, Drizzle ORM, Postgres, S3 (Garage) |
| `web/`     | strona zmykamy.pl       | nginx: landing page, universal links, strona zaproszenia   |
| `docs/`    | dokumentacja produktowa | Markdown                                                   |

```mermaid
flowchart LR
    App["iOS app<br/>(SwiftUI)"] -- "REST + Bearer token" --> API["backend<br/>api.zmykamy.pl"]
    App -- "upload/download<br/>podpisane URL /files/*" --> API
    Web["web<br/>zmykamy.pl (nginx)"] -- "/j/* proxy" --> API
    App -. "universal link /j/&lt;slug&gt;" .-> Web
    API --> PG[(Postgres)]
    API --> S3[(Garage S3)]
    API --> Ext["Open-Meteo, NBP,<br/>OpenRouter (Gemini), e-mail"]
```

---

## Aplikacja iOS (MVVM)

Kod jest w `ios/zmykamy.pl/` i dzieli się na cztery warstwy:

```
zmykamy.pl/
├── App/            punkt wejścia (ZmykamyApp) i RootView
├── Core/           infrastruktura wspólna dla wszystkich funkcji
│   ├── API/        APIClient, AuthorizedAPI, APIError, APIConfiguration
│   ├── Auth/       AuthStore, AuthClient, SessionStore (Keychain), modele sesji
│   └── Offline/    OfflineCache (JSON + pliki w Application Support)
├── Features/       jeden katalog na funkcję
│   └── <Feature>/  *Models.swift, *Store.swift, *View.swift, *FormView.swift, …
├── DesignSystem/   Theme, Palette, Typography, Dimensions, wspólne komponenty
└── Resources/      Assets.xcassets (ikony, kolory)
```

Funkcje w `Features/`: `Onboarding` (powitanie, wybór klimatu, uprawnienia, logowanie, reset hasła), `Home` (lista wyjazdów), `Trips` (szczegóły, formularz, ekipa, zaproszenia QR i e-mail), `Plan` (plan dnia, pogoda, nawigacja), `Tasks`, `Packing`, `Documents` (dokumenty i notatki), `Expenses` (wydatki, rozliczenie, skanowanie paragonów), `Gallery` (zdjęcia, filmy, import z Google Photos), `Polls`, `Tools` (kalkulator walut, przelicznik jednostek), `Inspiration` (globus), `Climate`, `Profile`.

### Jak MVVM mapuje się na kod

Aplikacja stosuje MVVM w wariancie typowym dla SwiftUI z frameworkiem Observation: ViewModelem jest **store**, czyli klasa `@Observable` przypisana do domeny, a nie do pojedynczego ekranu.

```mermaid
flowchart TB
    subgraph View["View (SwiftUI)"]
        V1[TasksView]
        V2[TaskFormView]
    end
    subgraph VM["ViewModel (@Observable store)"]
        S[TasksStore]
    end
    subgraph Model["Model"]
        M["TripTask, TripTaskRequest,<br/>TripTaskUpdate (Codable, Sendable)"]
    end
    subgraph Core["Core"]
        A[AuthorizedAPI] --> C[APIClient]
        A --> Auth[AuthStore]
        Cache[OfflineCache]
    end
    V1 -- "@Environment(TasksStore.self)<br/>czyta stan" --> S
    V2 -- "try await tasks.add(...)" --> S
    S -- "private(set) var tasks" --> V1
    S --> M
    S --> A
    S -.-> Cache
```

#### Model: `Features/<Feature>/*Models.swift`

- Typy wartościowe (`struct`, `enum`) oznaczone `nonisolated`, zwykle `Codable`, `Identifiable`, `Sendable`. Odpowiadają 1:1 kontraktowi JSON backendu (np. `TripTask`, `Trip`, `Expense`).
- Osobne typy na żądania: `*Request` do tworzenia, `*Update` do edycji. Pola `String??` / `LocalDate??` rozróżniają „nie zmieniaj” (`nil`) od „wyczyść” (`.some(nil)`).
- Tu żyje logika domenowa niezależna od UI, łatwa do testowania jednostkowego: `ExpenseSplit` (podział kwot), `MoneyFormat` (kwoty w jednostkach groszowych, parsowanie, formatowanie), `TripPhase` (przed/w trakcie/po wyjeździe), `PolishPlural`, `TripDateFormat`, `AuthValidation`, `UnitConversion`.
- Modele nie wiedzą o sieci ani o widokach.

#### ViewModel: `Features/<Feature>/*Store.swift`

Store'y: `AuthStore` (w `Core/Auth`), `TripsStore`, `PlanStore`, `TasksStore`, `PackingStore`, `DocumentsStore`, `ExpensesStore`, `GalleryStore`, `PollsStore`, `ExchangeRatesStore`. Do tej warstwy należą też mniejsze modele stanu: `PermissionsModel`, `GooglePhotosImporter`, `InviteLinkRouter`.

Zasady:

- `@Observable final class`, izolowana do `@MainActor` (domyślna izolacja targetu aplikacji).
- Stan wystawiony jako `private(set) var`. Widok go czyta, ale zmienia wyłącznie przez metody store'a.
- Metody to akcje użytkownika: `load`, `add`, `update`, `delete`, `setCover`, … Są `async throws(APIError)`, więc błąd ma znany typ i widok może pokazać sensowny komunikat.
- Store aktualizuje swój stan dopiero **po** odpowiedzi serwera. Gdy żądanie się nie powiedzie, stan zostaje nietknięty.
- Store trzyma porządek danych (zadania po terminie, punkty planu po godzinie, przypięte notatki na górze), żeby widoki nie musiały sortować.
- Dane są indeksowane po wyjeździe (`[Trip.ID: [TripTask]]`), więc jeden store obsługuje wszystkie otwarte wyjazdy.
- Tryb offline: `TripsStore`, `PlanStore` i `ExchangeRatesStore` zapisują ostatnią odpowiedź w `OfflineCache`. Przy `APIError.network` pokazują dane z cache i ustawiają flagę (np. `isOffline`).
- Zależności są wstrzykiwane przez inicjalizator z domyślnymi wartościami produkcyjnymi (`TasksStore(api:)`, `AuthStore(client:store:)`). Dzięki temu w testach podmieniamy tylko sieć (`FakeBackend`), bez protokołów i mocków dla własnych typów.

Przykład (`Features/Tasks/TasksStore.swift`):

```swift
@Observable
final class TasksStore {
    private(set) var tasks: [Trip.ID: [TripTask]] = [:]
    private let api: AuthorizedAPI

    func add(_ request: TripTaskRequest, to trip: Trip) async throws(APIError) {
        let created: TripTask = try await api.call { client, token in
            try await client.send("POST", "trips/\(trip.id)/tasks", body: request, token: token)
        }
        change(trip) { $0.append(created) }   // aktualizacja stanu + sortowanie
    }
}
```

#### View: `Features/<Feature>/*View.swift`

- Struktury SwiftUI. Store'y pobierają przez `@Environment(XStore.self)`.
- Lokalny, ulotny stan UI trzymają w `@State`: pola formularza, `isSaving`, otwarte arkusze, komunikat błędu. Ten stan nie wychodzi poza ekran, więc nie trafia do store'a.
- Akcję wykonują przez `Task { try await store.metoda(...) }` i obsługują `APIError` (alert, przycisk zablokowany w trakcie zapisu).
- Prezentacja (kolory, typografia, odstępy) pochodzi z `DesignSystem` i `@Environment(\.theme)`.
- Większe ekrany dzielą się na prywatne podwidoki w tym samym pliku (`TaskRow`, `TasksSummary`) albo na osobne pliki (`PlanTimelineRow`, `ExpenseSummaryCard`).

Przykład (`Features/Tasks/TaskFormView.swift`):

```swift
struct TaskFormView: View {
    @Environment(TasksStore.self) private var tasks   // ViewModel
    @State private var title: String                  // stan formularza
    @State private var isSaving = false

    private func save() {
        run { try await tasks.add(request, to: trip) }
    }
}
```

### Kompozycja i cykl życia store'ów

```mermaid
flowchart TB
    Z["ZmykamyApp<br/>@State AuthStore, InviteLinkRouter"] --> R[RootView]
    R -- ".restoring" --> Splash[tło]
    R -- ".signedOut" --> O[OnboardingFlow]
    R -- ".signedIn(user)" --> H["HomeView<br/>tworzy store'y funkcji"]
    H --> T["TripView (TabView)<br/>Przegląd · Plan · Wydatki · Galeria · Ekipa"]
    H --> P[ProfileView]
    H --> I[InspirationView]
```

1. `ZmykamyApp` tworzy `AuthStore` i `InviteLinkRouter` i wstrzykuje je do środowiska. `onOpenURL` przekazuje linki zaproszeń (`/j/<slug>`) do routera.
2. `RootView` przełącza ekran na podstawie `auth.state` (`restoring` → `signedOut` / `signedIn`) i wylicza motyw (`Theme`) z klimatu wybranego przez użytkownika.
3. `HomeView` powstaje po zalogowaniu i tworzy wszystkie store'y funkcji jako `@State`. Wszystkie dzielą jedną instancję `AuthorizedAPI`. Store'y trafiają do środowiska przez `.environment(...)`, więc każdy ekran wyjazdu ma do nich dostęp bez przekazywania parametrów.
4. Wylogowanie zmienia `auth.state` na `.signedOut`. `HomeView` znika razem ze wszystkimi store'ami, a `OfflineCache` jest czyszczony, więc dane poprzedniego konta nie zostają w pamięci.

### Warstwa Core

- **`APIClient`**: bezstanowy (`Sendable`) klient REST. Buduje `URLRequest`, koduje i dekoduje JSON, mapuje odpowiedzi na `APIError` (`network`, `unauthorized`, `server(status:code:)`, …). Obsługuje też upload plików przez podpisane URL.
- **`AuthorizedAPI`**: opakowuje każde wywołanie. Dokleja token sesji z `AuthStore`, a na `401` wylogowuje użytkownika. Store'y funkcji nie znają tokenu.
- **`AuthStore` / `AuthClient` / `SessionStore`**: logowanie, rejestracja, zmiana e-maila i hasła, reset hasła. Sesja jest w Keychain. Przy starcie aplikacja otwiera się od razu z zapisaną sesją, a potem potwierdza ją z serwerem, więc działa też offline.
- **`OfflineCache`**: prosty cache JSON i plików (dokumenty do pobrania) w `Application Support/offline`, z ochroną danych `completeUntilFirstUserAuthentication`.
- **`APIConfiguration`**: Debug używa `http://localhost:3000` (z nadpisaniem przez `ZMYKAMY_API_URL`), Release używa `https://api.zmykamy.pl`.

### Współbieżność

- Swift 6 ze ścisłym sprawdzaniem współbieżności. Target ma domyślną izolację `@MainActor`, więc widoki i store'y działają na głównym wątku.
- Modele i klienci sieciowi są jawnie `nonisolated` i `Sendable`, więc mogą przechodzić między wątkami (dekodowanie, upload).
- Błędy są typowane (`throws(APIError)`, `throws(AuthError)`), dzięki czemu widok obsługuje konkretne przypadki zamiast ogólnego `Error`.

### Design system

`DesignSystem/` zawiera tokeny (`Palette`, `Typography`, `Dimensions`: `Spacing`, `Radius`), motyw zależny od wybranego „klimatu” (`Theme`, `VacationClimate`), tryb jasny/ciemny (`Appearance`) i wspólne komponenty (`PrimaryButton`, `FormCard`, `LabeledField`, `ListCard`, `IconBadge`, `MinimumTapTarget`). Widoki nie używają kolorów ani fontów spoza tych tokenów.

### Testy

- `zmykamy.plTests/`: Swift Testing. Testują dekodowanie prawdziwego JSON-a z backendu, zachowanie store'ów przez `FakeBackend` (podmieniona sieć, prawdziwe store'y), logikę domenową (rozliczenia, daty, strefy czasowe, odmiana) i obsługę sesji.
- `zmykamy.plUITests/`: XCTest dla krytycznych ścieżek bez backendu (onboarding, narzędzia), dostępności i czasu uruchomienia.
- Uruchamianie: `ios/scripts/xcode.sh unit|ui|test|release`. Szczegóły w [`ios/AGENTS.md`](ios/AGENTS.md).

MVVM ułatwia tu testy: ViewModel (store) testujemy bez widoków, sprawdzając jego publiczny stan po akcji, a Model testujemy bez store'a.

---

## Backend

Kod jest w `backend/src/`. Warstwy idą od żądania HTTP do bazy:

```
src/
├── index.ts        aplikacja Hono: logowanie, rate limiting, montowanie routerów
├── middleware/     requireAuth (sesja Better Auth → c.get("user")), rateLimit
├── routes/         jeden router na zasób: trips, plan, tasks, packing, documents,
│                   expenses, media, polls, scans, weather, invites, email-invites,
│                   files, universal-links (+ *.test.ts obok)
├── schemas/        schematy Zod walidujące parametry i body żądań
├── lib/            logika domenowa i integracje: settlement, balances, exchange-rates (NBP),
│                   weather (Open-Meteo), receipt-scan (OpenRouter), storage (S3),
│                   email, auth (Better Auth), errors, rate-limit, …
└── db/             Drizzle: schema/ (tabele), migrate, połączenie
drizzle/            wygenerowane migracje SQL
bruno/              kolekcja zapytań do ręcznego testowania API
```

- **Uwierzytelnianie**: Better Auth pod `/auth/*`. Aplikacja mobilna wysyła token w nagłówku `Authorization: Bearer`.
- **Autoryzacja**: każda trasa `/trips/:id/...` zaczyna od `getMemberTrip(id, userId)`, które sprawdza członkostwo w wyjeździe.
- **Walidacja**: `validate("json" | "param", schema)` na bazie Zod. Błędy mają jednolity format `{ error: { code, message } }`, który aplikacja mapuje na `APIError.server(code:)`.
- **Pliki**: bucket S3 nie jest publiczny. API wydaje krótkotrwałe, podpisane URL-e do proxy `/files/*`, a proxy strumieniuje dane do i z Garage.
- **Logika domenowa** (rozliczenie długów jako graf należności, kursy NBP, prognoza pogody) jest w `lib/`, z testami jednostkowymi obok.
- Uruchamianie i lista endpointów: [`backend/README.md`](backend/README.md).

## Web

`web/` to kontener nginx dla `zmykamy.pl`:

- `/.well-known/apple-app-site-association` generowany przy starcie z `APPLE_TEAM_ID`, żeby linki `/j/<slug>` otwierały aplikację (universal links),
- `/j/*` przekazywany do backendu, który renderuje stronę zaproszenia dla osób bez aplikacji,
- reszta to statyczny landing page z `public/`.

## Przepływ przykładowej akcji

Dodanie zadania przed wyjazdem:

1. `TaskFormView` (View) zbiera dane w `@State` i wywołuje `tasks.add(request, to: trip)`.
2. `TasksStore` (ViewModel) wywołuje `AuthorizedAPI.call`, które dokleja token i używa `APIClient.send("POST", "trips/:id/tasks")`.
3. Backend: `requireAuth` → `validate(createTaskSchema)` → `getMemberTrip` → insert w Drizzle → JSON zadania.
4. `APIClient` dekoduje odpowiedź do `TripTask` (Model). `TasksStore` dopisuje zadanie i sortuje listę.
5. `TasksView` obserwuje `tasks.tasks(for: trip)` i przerysowuje się automatycznie dzięki Observation.

## CI

GitHub Actions (`.github/workflows/`) uruchamia osobny workflow dla każdego pakietu, tylko gdy zmienią się jego pliki:

- `backend.yml`: lint, format, typecheck, build (testy `bun test` uruchamia się lokalnie na bazie testowej: `bun run test:setup`),
- `ios.yml`: testy jednostkowe, testy UI, build Release,
- `web.yml`: build kontenera i sprawdzenie, czy serwuje AASA z `APPLE_TEAM_ID` i bez niego.
