# StreamWelder 1.2.0

A StreamWelder egy Windows 10/11 rendszerre készült, natív .NET 10 WinForms videóletöltés-kezelő, Tampermonkey Link Grabber integrációval.

## Funkciók

- M3U8/HLS letöltések az N_m3u8DL-RE motorral
- Közvetlen MP4- és WEBM-letöltések
- Link Grabber: M3U8, MP4, WEBM és Videa média-URL-ek felismerése
- Több letöltés kezelése, sorba rendezése és párhuzamos futtatása
- Letöltési százalék, letöltött/teljes méret és sebesség kijelzése, ha a szerver biztosítja a szükséges adatokat
- Magyar és angol kezelőfelület
- Letöltési beállítások és a kimeneti mappa megőrzése
- Megszakított letöltések ideiglenes fájljainak takarítása

## Követelmények

- Windows 10 vagy Windows 11, 64 bites rendszer
- Tampermonkey a támogatott böngészőben a Link Grabber használatához

Az N_m3u8DL-RE Windows x64 motor a StreamWelder csomag részeként érkezik, így külön letöltésre nincs szükség.

## Telepítés

1. Csomagold ki a StreamWelder 1.2.0 Windows x64 ZIP-et egy írható mappába.
2. Indítsd el a `StreamWelder.exe` fájlt.
3. Telepítsd a csomagban található `StreamWelder_Watcher.user.js` fájlt a Tampermonkeybe.

A közvetlen MP4 és WEBM letöltéshez és az M3U8/HLS motorhoz sem szükséges külön telepítés. A beállítások a program mappájában tárolódnak, ezért olyan helyre csomagold ki, ahová a felhasználód írhat.

## Külső komponensek és licencek

A StreamWelder az alábbi, külön fejlesztésű komponenst tartalmazza:

- **N_m3u8DL-RE v0.6.0-beta** – készítő: nilaoda. Eredeti projekt: [GitHub](https://github.com/nilaoda/N_m3u8DL-RE). MIT licenc; a teljes licencszöveg a csomagban található `N_m3u8DL-RE-LICENSE.txt` fájlban.

Az N_m3u8DL-RE a saját szerzője által biztosított, változatlan külső komponens. A StreamWelder projekt nem állítja, hogy annak szerzője vagy karbantartója lenne.

## Ismert korlátozások

- A fájlméret és a százalékos előrehaladás csak akkor jelenik meg, ha a szerver elérhetővé teszi a teljes méretet.
- Egyes weboldalak nem teszik felismerhetővé a média-URL-t a Link Grabber számára.
- A letöltési előzmények teljes átültetése a korábbi PowerShell-verzióból még nem része ennek a kiadásnak.
- DRM-védelemmel vagy más hozzáférés-korlátozással védett tartalmak letöltése nem támogatott.
- Csak olyan tartalmat tölts le, amelyhez jogosult vagy hozzáférni és amelynek letöltését a vonatkozó szabályok megengedik.

## Hiba vagy javaslat

Nyiss hibajegyet a [GitHub Issues](https://github.com/zotoldi/StreamWelder/issues) oldalon, és lehetőleg csatold a program naplóját is.
