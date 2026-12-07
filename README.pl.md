# Score Video Sync — instrukcja

Komponowanie muzyki do obrazu w **MuseScore Studio 4**: wideo przypisane do
partytury odtwarza się w oknie [mpv](https://mpv.io) i podąża za
odtwarzaniem w MuseScore — start, stop i każde kliknięcie w takt.

[English → README.md](README.md)

- Windows, macOS i Linux
- Bez kompilowania i bez programów pomocniczych: jeden folder wtyczki + mpv
- Nigdy nie zmienia partytury
- Wideo i ustawienia czasu są zapamiętywane osobno dla każdej partytury

> Score Video Sync to niezależny projekt, niezwiązany z MuseScore ani Muse Group.

## Wymagania

- MuseScore Studio 4.4 lub nowszy (tworzone na 4.7.8)
- mpv (tworzone z 0.42) — instalator może go zainstalować

## Instalacja

Pobierz `score-video-sync-<wersja>.zip` z [Releases](../../releases/latest),
rozpakuj i uruchom:

| System  | Co uruchomić |
|---------|--------------|
| Windows | dwuklik na `install.cmd` |
| macOS / Linux | `sh install.sh` w terminalu |

Instalator kopiuje folder `ScoreVideoSync` do folderu wtyczek MuseScore
(uwzględnia własny folder ustawiony w *Preferencje → Foldery*), szuka mpv i
proponuje jego instalację (winget, Homebrew, apt, dnf, pacman lub zypper).

Ręcznie: skopiuj `plugin/ScoreVideoSync` do folderu wtyczek MuseScore 4
(domyślnie `Dokumenty/MuseScore4/Plugins`) i zainstaluj mpv samodzielnie.

Potem:
1. Uruchom MuseScore ponownie.
2. **Strona główna → Wtyczki**: włącz **Score Video Sync** i
   **Score Video Sync: Settings**.
3. Opcjonalnie skrót: **Edycja → Preferencje → Skróty**, wyszukaj
   „Score Video Sync”, **Zdefiniuj…**, naciśnij klawisze, **OK**.

### mpv

| System | Polecenie |
|--------|-----------|
| Windows | `winget install shinchiro.mpv` |
| macOS | `brew install mpv` |
| Debian/Ubuntu | `sudo apt install mpv` |
| Fedora | `sudo dnf install mpv` |
| Arch | `sudo pacman -S mpv` |

Na Linuksie użyj pakietu z dystrybucji, nie Flatpaka (mpv w piaskownicy nie
widzi folderu wtyczki).

## Praca z wtyczką

1. **Zapisz partyturę.** Ustawienia są przypisane do pliku partytury.
2. **Wtyczki → Score Video Sync: Settings**
   - **Browse…** — wybierz plik wideo.
   - **Score time** / **matches video time** — jeden moment, który ma się
     pokrywać. Muzyka zaczyna się w 0:00 partytury, a w filmie ma wejść w
     1:04,2? Wpisz `0` i `1:04.2`. Przycisk **Use playback position** wpisuje
     bieżącą pozycję kursora odtwarzania.
   - **Fine offset (ms)** — drobne korekty; wartość dodatnia przesuwa obraz
     przed muzykę.
   - **Save and close**.
3. **Wtyczki → Score Video Sync** — otwiera okno z wideo (zawsze na
   wierzchu; można to wyłączyć w ustawieniach).
4. Pracuj normalnie: Play/Stop i kliknięcia w takty przesuwają wideo razem
   z partyturą. Steruj z MuseScore, nie z okna mpv.
5. **Koniec**: zamknij okno wideo. Zamknięcie partytury też kończy
   synchronizację. Ponowne uruchomienie wtyczki otwiera okno od nowa.

Czas można wpisać w sekundach (`75.5`) albo minutach:sekundach (`1:15.5`).

### Przykład

Wybuch jest w 1:04 filmu i ma wypaść na pierwszą miarę taktu 17:
1. Kliknij takt 17 w partyturze.
2. W ustawieniach kliknij **Use playback position** (wpisze np. `0:38.000`).
3. W **matches video time** wpisz `1:04`.
4. **Save and close**, uruchom **Score Video Sync**, kliknij takt 17 —
   w oknie powinien być kadr z wybuchem. Drobne różnice popraw w
   **Fine offset**.

## Gdy coś nie działa

| Objaw | Rozwiązanie |
|-------|-------------|
| Po uruchomieniu wtyczki nic się nie dzieje | Otwórz *Score Video Sync: Settings* — linia *Last run* podaje przyczynę (niezapisana partytura, brak wideo, brak mpv). |
| „mpv did not start” | Kliknij **Test** w ustawieniach; w razie potrzeby wpisz pełną ścieżkę do mpv. |
| Obraz stale się spieszy lub spóźnia | Ustaw **Fine offset** — opóźnienie wyjścia audio różni się między komputerami. |
| Ustawienia zniknęły | Są przypisane do ścieżki pliku partytury — po przeniesieniu lub zmianie nazwy przypisz wideo ponownie. |

## Odinstalowanie

`install.ps1 -Uninstall` / `sh install.sh --uninstall` (z `-Purge` /
`--purge` usuwa też zapisane ustawienia) albo usuń folder `ScoreVideoSync`.

## Licencja

[MIT](LICENSE)
