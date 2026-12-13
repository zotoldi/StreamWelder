# StreamWelder Native Messaging telepítése

A böngészőbővítmény és a Windows alkalmazás közötti kapcsolatot a Native Messaging biztosítja. A Tampermonkey nem szükséges.

## Fejlesztői telepítés

1. Telepítsd és indítsd el a StreamWelder Windows alkalmazást legalább egyszer.
2. Nyisd meg a Chrome címsorában a `chrome://extensions` oldalt.
3. Kapcsold be a Fejlesztői módot, majd töltsd be kicsomagolva a `browser-extension` mappát.
4. Másold ki a bővítmény azonosítóját a bővítmény adatlapjáról.
5. Nyiss PowerShellt a StreamWelder telepítési mappájában, majd futtasd:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-native-host.ps1 -ChromeExtensionId "A_BŐVÍTMÉNY_32_KARAKTERES_AZONOSÍTÓJA"
```

6. Indítsd újra a böngészőt.

## Működés

Amikor a bővítmény linket küld, a böngésző elindítja a Native Messaging hostot. Ha a StreamWelder még nem fut, a host elindítja. A két folyamat egy, csak az aktuális Windows-felhasználó számára elérhető named pipe-on keresztül kommunikál.

## Áruházi kiadás

A Chrome Web Store-ban publikált bővítmény végleges azonosítóját kell megadni az installernek. Edge-hez és Operához a megfelelő áruházi azonosító külön paraméterként adható meg:

```powershell
.\install-native-host.ps1 -ChromeExtensionId "CHROME_ID" -EdgeExtensionId "EDGE_ID" -OperaExtensionId "OPERA_ID"
```

A telepítő a Native Messaging host manifestjét az alkalmazás mappájában hozza létre, majd regisztrálja a támogatott böngészők aktuális felhasználói registry-kulcsai alatt.
