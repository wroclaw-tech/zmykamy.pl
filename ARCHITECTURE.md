# Architektura

zmykamy.pl składa się z trzech części: aplikacji na iPhone'a, backendu z API i prostej strony internetowej. Aplikacja jest tym, z czego korzystają ludzie. Backend przechowuje dane wyjazdów i pilnuje, kto ma do czego dostęp. Strona służy głównie do tego, żeby link z zaproszeniem otwierał aplikację albo, jeśli ktoś jej nie ma, pokazywał zaproszenie w przeglądarce.

```mermaid
flowchart LR
    App[Aplikacja iOS] --> API[Backend]
    Web[Strona zmykamy.pl] --> API
    API --> DB[(Postgres)]
    API --> Files[(Pliki S3)]
```

## Aplikacja iOS

Aplikacja jest napisana w SwiftUI i zbudowana według wzorca MVVM. Kod dzielimy na funkcje: plan, wydatki, galeria, zadania i tak dalej. Każda funkcja ma swój katalog i własne trzy warstwy. Obok funkcji jest wspólny rdzeń (komunikacja z API, logowanie, pamięć offline) i design system z kolorami, typografią i podstawowymi komponentami.

### Model

Model opisuje dane i reguły, które nie zależą od tego, jak coś wygląda na ekranie. To na przykład wyjazd, wydatek albo zadanie, ale też logika: jak podzielić rachunek między uczestników, czy wyjazd już trwa, ile dni zostało do startu. Modele są zwykłymi wartościami i nie wiedzą nic o sieci ani o interfejsie, więc najłatwiej je testować.

### ViewModel

Rolę ViewModelu pełnią u nas *store'y*. Każdy store odpowiada jednej dziedzinie (wyjazdy, plan, wydatki, …). Pobiera dane z API, trzyma je w pamięci i udostępnia widokom. Widok może ten stan tylko czytać, a zmienia go wyłącznie przez akcje store'a, np. „dodaj zadanie” albo „usuń wydatek”.

Dwie rzeczy odróżniają to od podręcznikowego MVVM:

- Store nie należy do jednego ekranu, tylko do całej funkcji. Lista zadań i formularz zadania korzystają z tego samego store'a, więc po zapisaniu zmiany od razu widać ją na liście, bez ręcznego odświeżania.
- Store'y nie są przekazywane z ekranu do ekranu. Powstają raz, po zalogowaniu, i trafiają do środowiska SwiftUI, skąd każdy widok bierze to, czego potrzebuje. Po wylogowaniu znikają razem z danymi.

Store zmienia swój stan dopiero wtedy, gdy serwer potwierdzi operację. Jeśli coś się nie uda, nic na ekranie się nie zmienia, a użytkownik dostaje komunikat. Część store'ów zapamiętuje ostatnie dane na urządzeniu, więc plan wyjazdu da się przejrzeć także bez internetu.

### View

Widoki tylko pokazują dane i przekazują akcje użytkownika do store'a. Własny stan mają tylko wtedy, gdy dotyczy wyłącznie danego ekranu, np. pola formularza, otwarty arkusz albo informacja, że trwa zapisywanie. Wszystko, co powinno przetrwać zamknięcie ekranu albo być widoczne gdzie indziej, trafia do store'a.

### Przepływ danych

```mermaid
flowchart LR
    View -- akcja --> Store
    Store -- zapytanie --> API
    API -- odpowiedź --> Store
    Store -- nowy stan --> View
```

Dane płyną w jedną stronę: widok wywołuje akcję, store rozmawia z API, aktualizuje swój stan, a SwiftUI sam przerysowuje widoki, które z tego stanu korzystają. Logowanie i token sesji obsługuje wspólny rdzeń, więc store'y funkcji nie muszą się nimi zajmować. Gdy sesja wygaśnie, aplikacja wylogowuje użytkownika w jednym miejscu.

### Dlaczego tak

Ten podział dobrze sprawdza się w testach. Model testujemy jak zwykły kod. Store testujemy bez interfejsu: podmieniamy tylko sieć na udawany backend i sprawdzamy, co store pokazuje po danej akcji. Testy interfejsu zostawiamy dla kilku najważniejszych ścieżek, bo są wolne. Dzięki temu można zmieniać wygląd ekranów, nie ruszając logiki, i odwrotnie.

## Backend

Backend to REST API napisane w TypeScripcie (Bun i Hono). Każde żądanie przechodzi przez te same etapy: sprawdzenie, kto pyta, walidację danych, sprawdzenie, czy ta osoba jest uczestnikiem wyjazdu, i dopiero wtedy operację na bazie. Bardziej złożona logika, jak rozliczenie długów, kursy walut czy prognoza pogody, siedzi w osobnych modułach, niezależnych od HTTP, żeby dało się ją łatwo testować.

Zdjęcia, filmy i dokumenty trafiają do magazynu plików, który nie jest publiczny. Aplikacja dostaje od API krótkotrwałe, podpisane linki do wysyłania i pobierania plików.

## Strona

Strona to kontener z nginx. Serwuje landing page i plik, dzięki któremu iOS rozpoznaje linki zaproszeń jako linki do aplikacji. Same strony zaproszeń przekazuje do backendu.

---

Szczegóły uruchamiania i konwencje kodu są w README poszczególnych części: [`backend/`](backend/README.md), [`ios/`](ios/AGENTS.md), [`web/`](web/README.md).
