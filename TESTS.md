# Testy

Testujemy to, co zauważyłby użytkownik albo druga strona API, a nie to, jak kod jest poukładany w środku. Dobry test przetrwa refaktor, który nie zmienia działania aplikacji, i wywali się, kiedy coś faktycznie się zepsuje. Kiedy naprawiamy błąd, najpierw piszemy test, który go odtwarza.

Mamy kilka rodzajów testów. Każdy łapie inną klasę problemów, więc się nie dublują.

## 1. Testy jednostkowe logiki

Najmniejsze i najszybsze testy. Sprawdzają czystą logikę bez sieci, bazy i interfejsu: dzielenie rachunku, rozliczenie, kto komu ile jest winien, przeliczanie walut i jednostek, daty wyjazdu (strefy czasowe, zmiana czasu, przełom miesiąca), uprawnienia i polską odmianę („1 dzień”, „5 dni”).

Piszemy je po obu stronach: w aplikacji (Swift Testing) i w backendzie (`bun test`, pliki `*.test.ts` obok modułów w `lib/`). To tu warto testować dużo przypadków brzegowych, bo kosztuje to niewiele. Często jeden test sprawdza całą tabelkę wejść i oczekiwanych wyników.

## 2. Testy kontraktu z API

Aplikacja i backend muszą rozumieć ten sam JSON. Te testy biorą prawdziwą odpowiedź serwera, wklejoną tak, jak backend ją wysyła, i sprawdzają, czy aplikacja ją poprawnie odczyta. W drugą stronę sprawdzają, co aplikacja wysyła. Szczególnie uważamy na różnicę między polem pominiętym („nie zmieniaj”) a polem ustawionym na `null` („wyczyść”), bo tu najłatwiej o cichy błąd.

## 3. Testy store'ów (aplikacja)

Store'y to ViewModele aplikacji (zob. [ARCHITECTURE.md](ARCHITECTURE.md)). Testujemy je z prawdziwym kodem aplikacji, podmieniając tylko sieć na udawany backend (`FakeBackend`). Test ustawia, co „serwer” odpowie, wykonuje akcję i sprawdza, co store pokazuje i co poszło do serwera.

Typowe pytania, na które odpowiadają te testy: czy po dodaniu zadania lista jest dobrze posortowana, czy po nieudanym usunięciu nic nie znika z ekranu, czy bez internetu widać ostatnio zapisane dane i czy odpowiedź `401` wylogowuje użytkownika. Nie piszemy mocków dla własnych klas. Udajemy tylko sieć, a cała reszta działa naprawdę.

## 4. Testy integracyjne API (backend)

Każdy router backendu ma swój plik testów, który wysyła prawdziwe żądania HTTP do aplikacji Hono podpiętej do osobnej, testowej bazy Postgres. Test zakłada użytkowników, tworzy wyjazd i sprawdza całą ścieżkę: logowanie, walidację, uprawnienia i zapis w bazie. Najważniejsze są tu przypadki „nie wolno”: ktoś spoza wyjazdu nie może zobaczyć jego danych, a niepoprawne dane dostają czytelny błąd. Zewnętrzne serwisy (kursy NBP, pogoda, skanowanie paragonów) są w tych testach podmienione.

Testy wymagają testowej bazy: `bun run test:setup`, a potem `bun test` w `backend/`.

## 5. Testy UI

Klikają po prawdziwej aplikacji na symulatorze. Są wolne, więc mamy ich mało i obejmują tylko najważniejsze ścieżki, które działają bez backendu: onboarding, walidację formularzy i narzędzia. Każdy test startuje jak na świeżo zainstalowanej aplikacji. Elementy szukamy po tym, co widzi użytkownik (napisy, etykiety dostępności), a nie po wewnętrznych identyfikatorach.

## 6. Testy dostępności

Automatyczny audyt dostępności od Apple, uruchamiany na każdym ekranie dostępnym bez backendu, w trybie jasnym i ciemnym, a także z powiększonym tekstem. Łapie brakujące etykiety dla VoiceOver, za małe pola do kliknięcia i ucięty tekst. Kontrast świadomie pomijamy, bo wynika z palet kolorów, które są decyzją projektową.

## 7. Testy wydajności

Dwa poziomy. Testy logiki puszczają obliczenia, które działają przy każdym odświeżeniu ekranu (podział wyjazdów na sekcje, oś czasu dnia), na danych wielokrotnie większych niż prawdziwy wyjazd. Mają hojny limit czasu, więc nie zależą od szybkości maszyny, ale wyłapią, jeśli ktoś przypadkiem wprowadzi dużo wolniejszy algorytm. Osobny test UI mierzy czas zimnego startu aplikacji.

## 8. Ręczne testowanie API

W `backend/bruno/` jest kolekcja zapytań do [Bruno](https://www.usebruno.com/), pogrupowana po zasobach (auth, trips, plan, expenses, …). Nie jest to test automatyczny, tylko wygodne narzędzie do ręcznego sprawdzania endpointów w trakcie pracy.

## Czego nie testujemy

Wyglądu: układu, kolorów, fontów i stałych tekstów. Od tego są podglądy w Xcode i nasze oczy. Nie testujemy też prywatnych funkcji pomocniczych osobno (sprawdzamy je przez zachowanie, które z nich korzysta) ani trywialnego kodu, który tylko przekazuje dane dalej.

## Kiedy co się uruchamia

- **Lokalnie:** `ios/scripts/xcode.sh unit | ui | test | release` dla aplikacji, `bun test` dla backendu. Przed pushem warto przepuścić co najmniej testy jednostkowe i build Release aplikacji.
- **W CI:** przy każdym PR zmieniającym `ios/` GitHub Actions uruchamia testy jednostkowe, testy UI i build Release. Wszystkie muszą przejść. Dla backendu CI sprawdza lint, formatowanie, typy i build. Testy backendu na razie uruchamiamy tylko lokalnie.

Szczegóły pisania testów w aplikacji, z przykładami i pomocnikami, są w [`ios/AGENTS.md`](ios/AGENTS.md).
