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
- M3U8-letöltésekhez külön az N_m3u8DL-RE Windows x64 motor

## Telepítés

1. Csomagold ki a StreamWelder 1.2.0 Windows x64 ZIP-et egy írható mappába.
2. Indítsd el a `StreamWelder.exe` fájlt.
3. M3U8-letöltésekhez töltsd le az N_m3u8DL-RE Windows x64 kiadását az [hivatalos Releases oldalról](https://github.com/nilaoda/N_m3u8DL-RE/releases), majd másold az `N_m3u8DL-RE.exe` fájlt a `StreamWelder.exe` mellé.
4. Telepítsd a csomagban található `StreamWelder_Watcher.user.js` fájlt a Tampermonkeybe.

A közvetlen MP4 és WEBM letöltéshez nem szükséges az N_m3u8DL-RE motor. A beállítások a program mappájában tárolódnak, ezért első indításkor olyan helyre csomagold ki, ahová a felhasználód írhat.

## Ismert korlátozások

- A fájlméret és a százalékos előrehaladás csak akkor jelenik meg, ha a szerver elérhetővé teszi a teljes méretet.
- Egyes weboldalak nem teszik felismerhetővé a média-URL-t a Link Grabber számára.
- A letöltési előzmények teljes átültetése a korábbi PowerShell-verzióból még nem része ennek a kiadásnak.
- DRM-védelemmel vagy más hozzáférés-korlátozással védett tartalmak letöltése nem támogatott.
- Csak olyan tartalmat tölts le, amelyhez jogosult vagy hozzáférni és amelynek letöltését a vonatkozó szabályok megengedik.

## Hiba vagy javaslat

Nyiss hibajegyet a [GitHub Issues](https://github.com/zotoldi/StreamWelder/issues) oldalon, és lehetőleg csatold a program naplóját is.
