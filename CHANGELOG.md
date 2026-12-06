# Changelog

## 1.2.0 – első .NET-kiadás

- A korábbi PowerShell kezelőfelület helyett natív .NET 10 / Windows Forms alkalmazás.
- M3U8/HLS letöltőmotor-integráció az N_m3u8DL-RE programmal.
- Az N_m3u8DL-RE v0.6.0-beta hivatalos Windows x64 kiadása a csomag része, a saját MIT licencével együtt.
- Közvetlen MP4- és WEBM-letöltés.
- MP4/WEBM teljes fájlméret és százalékos előrehaladás lekérése, ha a szerver támogatja.
- Letöltési sebesség kijelzése.
- Magyar és angol kezelőfelület.
- Tampermonkey Link Grabber 1.9.1: MP4, WEBM, M3U8 és Videa média-URL-ek felismerése.
- Letöltési sor, párhuzamos feladatok, megszakítás és ideiglenes fájlok takarítása.
- Beállítások és kimeneti mappa megőrzése.

### Ismert korlátozások

- A korábbi PowerShell-verzió letöltési előzményeinek teljes átültetése még nem készült el.
- A szerver által elrejtett fájlméret esetén a százalékos kijelzés nem érhető el.

## 1.1.0 – fejlesztői előzetes

- Közvetlen MP4- és Videa WebM-letöltések a korábban tesztelt HLS/M3U8 támogatás mellett.
- A Link Grabber húzással áthelyezhető, és az adott webhelyen megjegyzi a pozícióját.
- A letöltési feladatok törlése a befejezett, sikertelen és megszakított elemekre is kiterjed.
- GitHub főoldal gomb és „FORGED TOGETHER.” arculati elem.

## 1.0.0

- Első nyilvános kiadás.
- Alapja a felhasználó által tesztelt StreamWelder 2.2.1.2.
- A letöltőmotor külön telepítendő az N_m3u8DL-RE hivatalos Releases oldaláról.
