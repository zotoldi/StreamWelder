$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
# A GUI executable built with PS2EXE may not have a console handle.
# Keep UTF-8 console settings when a console exists, but do not abort GUI startup without one.
try {
    $OutputEncoding = $utf8NoBom
    [Console]::OutputEncoding = $utf8NoBom
    [Console]::InputEncoding = $utf8NoBom
} catch { }
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# Resolve the application folder for both a normal .ps1 run and a PS2EXE build.
# In a no-console EXE, MyInvocation.MyCommand.Path can be null.
$AppPath = $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace([string]$AppPath)) {
    $AppPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
}
if ([string]::IsNullOrWhiteSpace([string]$AppPath)) {
    throw "Unable to determine the StreamWelder application path."
}
$AppDir = Split-Path -Parent $AppPath
$Downloader = Join-Path $AppDir "N_m3u8DL-RE.exe"
$DefaultVideoDir = Join-Path $env:USERPROFILE "Videos"
$SettingsFile = Join-Path $AppDir "StreamForge.settings.json"
$script:VideoDir = $DefaultVideoDir
$SavedThreads = '20'
$SavedParallel = 2
$SavedTopMost = $false
$SavedAutoStart = $false
$SavedLanguage = 'en'
try {
 if (Test-Path -LiteralPath $SettingsFile) {
  $loadedSettings = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
  if ($loadedSettings.SaveDir -and [string]$loadedSettings.SaveDir -ne '') { $script:VideoDir = [string]$loadedSettings.SaveDir }
  if ($loadedSettings.Threads -in @('10','16','20','24')) { $SavedThreads = [string]$loadedSettings.Threads }
  if ($loadedSettings.Parallel -ge 1 -and $loadedSettings.Parallel -le 8) { $SavedParallel = [int]$loadedSettings.Parallel }
  if ($null -ne $loadedSettings.TopMost) { $SavedTopMost = [bool]$loadedSettings.TopMost }
   if ($null -ne $loadedSettings.AutoStart) { $SavedAutoStart = [bool]$loadedSettings.AutoStart }
  if ($loadedSettings.Language -in @('hu','en')) { $SavedLanguage = [string]$loadedSettings.Language }
 }
} catch { $script:VideoDir = $DefaultVideoDir }
try {
 if (-not (Test-Path -LiteralPath $script:VideoDir -PathType Container)) {
  New-Item -ItemType Directory -Path $script:VideoDir -Force -ErrorAction Stop | Out-Null
 }
} catch { $script:VideoDir = $DefaultVideoDir; try { New-Item -ItemType Directory -Path $script:VideoDir -Force -ErrorAction Stop | Out-Null } catch {} }
$HistoryFile = Join-Path $AppDir "letoltesi_előzmények.csv"
$InterruptedFile = Join-Path $AppDir "StreamForge.interrupted.json"
$script:Queue = New-Object System.Collections.ArrayList
$script:Active = New-Object System.Collections.ArrayList
$script:ListJobs = New-Object System.Collections.ArrayList
$script:CompletedJobs = New-Object System.Collections.ArrayList
$script:Completed = 0; $script:Failed = 0; $script:RunStarted = $false
$script:Language = $SavedLanguage

Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;
using System.Collections.Concurrent;
public static class StreamWelderLocalBridge {
    public static readonly ConcurrentQueue<string> Items = new ConcurrentQueue<string>();
    private static HttpListener listener;
    private static Thread worker;
    private const string Secret = "56e27ddf197a950fc86787bc38b663ac76d6864f941a38cf";
    public static bool Start() {
        try {
            listener = new HttpListener();
            listener.Prefixes.Add("http://127.0.0.1:18473/");
            listener.Start();
            worker = new Thread(Listen);
            worker.IsBackground = true;
            worker.Start();
            return true;
        } catch { try { if(listener!=null) listener.Close(); } catch { } return false; }
    }
    private static void Listen() {
        while(listener != null && listener.IsListening) {
            try {
                var ctx = listener.GetContext();
                if(ctx.Request.HttpMethod == "POST" && (ctx.Request.Url.AbsolutePath == "/m3u8" || ctx.Request.Url.AbsolutePath == "/video") &&
                   ctx.Request.Headers["X-StreamWelder-Key"] == Secret) {
                    using(var reader = new StreamReader(ctx.Request.InputStream, Encoding.UTF8, true)) {
                        Items.Enqueue(reader.ReadToEnd());
                    }
                    ctx.Response.StatusCode = 200;
                    byte[] ok = Encoding.UTF8.GetBytes("OK");
                    ctx.Response.OutputStream.Write(ok,0,ok.Length);
                } else { ctx.Response.StatusCode = 403; }
                ctx.Response.Close();
            } catch { if(listener == null || !listener.IsListening) break; }
        }
    }
    public static void Stop() { try { if(listener!=null) listener.Stop(); listener.Close(); } catch { } listener=null; }
}
"@ -ErrorAction Stop
$script:BridgeSecret = "56e27ddf197a950fc86787bc38b663ac76d6864f941a38cf"
$script:Translations = @{
 'Sikeres' = 'Completed'
 'Sikertelen' = 'Failed'
 'Sikeres letöltés' = 'Download completed'
 'Sikertelen letöltés' = 'Download failed'
 'mp' = 's'
 'A letöltőmotor nem indult el' = 'The downloader could not be started'
 'Az előzmények nem olvashatók:' = 'History could not be read:'
 'Dátum' = 'Date'
 'Eredmény' = 'Result'
 'Fájlnév' = 'File name'
 'Idő' = 'Duration'
 'Szálak' = 'Threads'
 ' | Sebesség: ' = ' | Speed: '
 ' | Hátra: ' = ' | ETA: '
 ' | Átlag: ' = ' | Avg: '
 'N/A' = 'N/A'
 'VÁRAKOZIK' = 'QUEUED'
 'LETÖLTÉS' = 'DOWNLOADING'
 'KÉSZ' = 'COMPLETED'
 'HIBA' = 'FAILED'
 'Befejeződött' = 'Completed'
 'Hibatípus: ' = 'Error type: '
 'Javasolt teendő:' = 'Suggested action:'
 'StreamWelder 1.0.0 – M3U8-letöltő' = 'StreamWelder 1.0.0 – M3U8 Downloader'
 'Közvetlen M3U8-linkek letöltése' = 'Download direct M3U8 links'
 'M3U8-hivatkozás' = 'M3U8 URL'
 'Beillesztés' = 'Paste'
 'Szálak videónként' = 'Threads per video'
 'Párhuzamos db' = 'Parallel'
 'M3U8 hozzáadása' = 'Add M3U8'
 'Fel' = 'Up'
 'Le' = 'Down'
 'Feladat törlése' = 'Remove task'
 'Sor ürítése' = 'Clear queue'
 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK' = 'DOWNLOAD QUEUE  /  ACTIVE TASKS'
 'Automatikus indítás, ha feladat érkezik' = 'Start automatically when a task arrives'
 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.' = 'When enabled, newly queued downloads start automatically. When disabled, use START QUEUE.'
 'SOR INDÍTÁSA' = 'START QUEUE'
 'Mappa megnyitása' = 'Open folder'
 'Mentési hely…' = 'Output folder…'
 'Ablak rögzítése: KI' = 'Always on top: OFF'
 'Ablak rögzítése: BE' = 'Always on top: ON'
 'Előzmények' = 'History'
 'StreamWelder – letöltési előzmények' = 'StreamWelder – Download History'
 'Megnyitja az aktuális mentési mappát.' = 'Opens the current output folder.'
 'Másik mentési mappa kiválasztása.' = 'Choose a different output folder.'
 'Bekapcsolva a StreamWelder más ablakok előtt marad.' = 'When enabled, StreamWelder stays above other windows.'
 'Mentési hely:' = 'Output folder:'
 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.' = 'Add M3U8 links to the download queue.'
 'Üzenetek / napló' = 'Messages / log'
 'Letöltés megszakítása' = 'Cancel download'
 'Előzmények hiba' = 'History error'
 'Keresés:' = 'Search:'
 'Mentési mappa megnyitása' = 'Open output folder'
 'Újrapróbálás friss linkkel…' = 'Retry with a fresh link…'
 'Frissítés' = 'Refresh'
 'Bezárás' = 'Close'
 'A mentési mappa már nem található.' = 'The output folder can no longer be found.'
 'Mappa nem található' = 'Folder not found'
 'Friss M3U8-link' = 'Fresh M3U8 link'
 'Nyisd meg újra a videót a böngészőben, másold be a friss M3U8-linket:' = 'Open the video again in your browser and paste the fresh M3U8 link:'
 'Feladat hozzáadása' = 'Add task'
 'Mégse' = 'Cancel'
 'Érvényes HTTP(S) M3U8-linket illessz be.' = 'Please enter a valid HTTP(S) M3U8 link.'
 'Hibás link' = 'Invalid link'
 'Ez a link már szerepel a sorban vagy fut.' = 'This link is already queued or running.'
 'Előzményből új feladat hozzáadva friss linkkel: ' = 'New task added from history using a fresh link: '
 'Hiba részletei' = 'Error details'
 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.' = 'No error information is stored for this entry.'
 'StreamWelder – hiba részletei' = 'StreamWelder – Error details'
 'StreamWelder – beállításmentési hiba' = 'StreamWelder – Settings save error'
 'A beállításokat nem sikerült elmenteni:' = 'Could not save settings:'
 'Mentési mappa hiba' = 'Output folder error'
 'A mappa nem használható:' = 'The folder cannot be used:'
 'Letöltőmotor-hiba' = 'Downloader error'
 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.' = 'The downloader stopped with an error. Check the detailed log, then try a fresh M3U8 link.'
 'Lejárt vagy elutasított link' = 'Expired or rejected link'
 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.' = 'The server rejected the URL. Reopen the video in your browser and obtain a fresh M3U8 link.'
 'Link nem érhető el (HTTP 404/410)' = 'Link unavailable (HTTP 404/410)'
 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.' = 'The server could not find the URL. Possible causes include an expired token, a changed stream path, or a video that is no longer available. Reopen the video in your browser and obtain a fresh M3U8 link. A 404 alone does not prove that the token has expired.'
 'Hálózati hiba' = 'Network error'
 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.' = 'The connection was interrupted or could not be established. Check your internet connection and try again with a fresh link.'
 'Nincs elég tárhely' = 'Insufficient disk space'
 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.' = 'There is not enough free disk space. Free up space or choose another output folder.'
 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.' = 'The application cannot write to the output folder. Check folder permissions and available disk space.'
 'Titkosítási vagy kulcshiba' = 'Encryption or key error'
 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.' = 'The stream key is unavailable or unusable. Obtain a fresh link. Downloads of DRM-protected streams are not supported.'
 'Ismeretlen hiba' = 'Unknown error'
 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.' = 'No detailed log was created. Check that the downloader exists and that the application folder is accessible.'
 'indul...' = 'starting...'
 'sorban' = 'queued'
 'A letöltőmotor nem indult el.' = 'The downloader could not be started.'
 'New M3U8 received: ' = 'Fresh M3U8 received: '
 'Download started. Active downloads: ' = 'Download started. Active downloads: '
 'STARTUP ERROR: ' = 'STARTUP ERROR: '
 'A letöltőmotor nem tudott elindulni.' = 'The downloader could not be started.'
 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.' = 'Please enter a valid .m3u8 link starting with http:// or https://.'
 'Hibás M3U8-link' = 'Invalid M3U8 link'
 'A megadott M3U8-link nem érvényes URL.' = 'The supplied M3U8 link is not a valid URL.'
 'Duplikált letöltés' = 'Duplicate download'
 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.' = 'This M3U8 link is already queued or running.'
 'M3U8 hozzáadva: ' = 'M3U8 added: '
 'Megszakítod a futó letöltést?' = 'Cancel the running download?'
 'Megszakítva' = 'Cancelled'
 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!' = 'Copy N_m3u8DL-RE.exe into the application folder!'
 'A közvetlen M3U8-letöltési sor fut.' = 'The direct M3U8 download queue is running.'
 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe' = 'Auto-start: N_m3u8DL-RE.exe is missing'
 'Automatikus letöltésindítás aktív.' = 'Automatic download start is active.'
 'A böngészőből érkező link már szerepel a sorban vagy fut.' = 'The link received from the browser is already queued or running.'
 'Automatikusan átvett M3U8-linkek: ' = 'M3U8 links received automatically: '
 'Duplicate M3U8 skipped: ' = 'Duplicate M3U8 skipped: '
 'Automatically received from browser: ' = 'Received automatically from browser: '
 'Automatic handoff error: ' = 'Automatic capture error: '
 'A teljes sor feldolgozása befejeződött.' = 'The entire queue has finished.'
 'Programhiba: ' = 'Application error: '
 'Még fut letöltés. Biztosan bezárod?' = 'A download is still running. Are you sure you want to exit?'
 'Kilépés' = 'Exit'
 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?' = 'Some downloads are not finished. Running and queued tasks will be interrupted if you exit. Do you want to close anyway?'
 'A legutóbbi munkamenetben félbeszakadtak letöltések:' = 'Downloads were interrupted during the previous session:'
 'A félbeszakadt feladatok listáját a StreamWelder felismerte. A lejáró M3U8-linkek miatt ezeket újra hozzáadás előtt frissíteni kell.' = 'StreamWelder detected interrupted tasks. Since M3U8 links can expire, refresh the links before adding these tasks again.'
 'Félbeszakadt letöltések' = 'Interrupted downloads'
 'A korábbi munkamenet félbeszakadt feladatainak listája nem olvasható.' = 'The previous session interruption list could not be read.'
 'Letöltőmotor rendben. Böngészőkapcsolat: ' = 'Downloader ready. Browser connection: '
 'aktív' = 'active'
 'nem indult el' = 'not started'
 '. M3U8-linkeket automatikusan is átvehetsz.' = '. M3U8 links can also be captured automatically.'
 'VÁRAKOZIK | M3U8 | ' = 'QUEUED | M3U8 | '
 ' | ' = ' | '
 ' szál' = ' threads'
 'LETÖLTÉS | ' = 'DOWNLOADING | '
 'Fut: ' = 'Active: '
 'Sor: ' = 'Queue: '
 'Completed: ' = 'Done: '
 'Hiba: ' = 'Errors: '
 'Mentési hely és beállítások elmentve.' = 'Output folder and settings saved.'
 'A mappa beállítva erre az alkalomra; mentése sikertelen.' = 'Folder set for this session; saving the setting failed.'
}
function T([string]$Text) { if ($script:Language -eq 'en' -and $script:Translations.ContainsKey($Text)) { return [string]$script:Translations[$Text] }; return $Text }
function Save-InterruptedTasks {
 $items=New-Object System.Collections.ArrayList
 foreach($j in $script:Queue){[void]$items.Add([pscustomobject]@{Name=[string]$j.Name;State='Queued'})}
 foreach($j in $script:Active){[void]$items.Add([pscustomobject]@{Name=[string]$j.Name;State='Interrupted'})}
 if($items.Count -gt 0){
  $payload=[ordered]@{SavedAt=(Get-Date).ToString('o');Tasks=@($items)}
  [IO.File]::WriteAllText($InterruptedFile,($payload | ConvertTo-Json -Depth 4),(New-Object System.Text.UTF8Encoding($false)))
 }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
}
function Show-InterruptedTasksNotice {
 if(-not (Test-Path -LiteralPath $InterruptedFile)){return}
 try{
  $saved=Get-Content -LiteralPath $InterruptedFile -Raw -Encoding UTF8 | ConvertFrom-Json
  $tasks=@($saved.Tasks)
  if($tasks.Count -gt 0){
   $names=($tasks | ForEach-Object { '- '+[string]$_.Name+' ('+[string]$_.State+')' }) -join "`r`n"
   $message=(T 'A legutóbbi munkamenetben félbeszakadtak letöltések:')+"`r`n`r`n"+$names+"`r`n`r`n"+(T 'A félbeszakadt feladatok listáját a StreamWelder felismerte. A lejáró M3U8-linkek miatt ezeket újra hozzáadás előtt frissíteni kell.')
   [Windows.Forms.MessageBox]::Show($message,(T 'Félbeszakadt letöltések'),'OK','Warning') | Out-Null
  }
 }catch{
  [Windows.Forms.MessageBox]::Show((T 'A korábbi munkamenet félbeszakadt feladatainak listája nem olvasható.'),(T 'Félbeszakadt letöltések'),'OK','Warning') | Out-Null
 }
 Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue
}
function Save-Settings {
 try {
  $settings = [ordered]@{
   SaveDir = $script:VideoDir
   Threads = [string]$threads.SelectedItem
   Parallel = [int]$parallel.Value
   TopMost = [bool]$form.TopMost
    AutoStart = [bool]$autoStartCheck.Checked
   Language = $script:Language
  }
  $json = $settings | ConvertTo-Json
  [IO.File]::WriteAllText($SettingsFile, $json, (New-Object System.Text.UTF8Encoding($false)))
  return $true
 } catch {
  [Windows.Forms.MessageBox]::Show("A beállításokat nem sikerült elmenteni:`r`n$($_.Exception.Message)", (T 'StreamWelder – beállításmentési hiba'), 'OK', 'Warning') | Out-Null
  return $false
 }
}

function Show-HistoryWindow {
 $historyForm=New-Object Windows.Forms.Form
 $historyForm.Text=(T 'StreamWelder – letöltési előzmények')
 $historyForm.Size=[Drawing.Size]::new(900,560)
 $historyForm.StartPosition='CenterParent'
 $historyForm.BackColor=[Drawing.Color]::FromArgb(18,15,29)
 $historyForm.ForeColor=[Drawing.Color]::White
 $historyForm.Font=[Drawing.Font]::new('Segoe UI',9)
 $searchLabel=New-Object Windows.Forms.Label;$searchLabel.Text=(T 'Keresés:');$searchLabel.Location=[Drawing.Point]::new(18,18);$searchLabel.Size=[Drawing.Size]::new(70,24);$searchLabel.ForeColor=[Drawing.Color]::White;$historyForm.Controls.Add($searchLabel)
 $searchBox=New-Object Windows.Forms.TextBox;$searchBox.Location=[Drawing.Point]::new(88,15);$searchBox.Size=[Drawing.Size]::new(770,26);$searchBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$searchBox.ForeColor=[Drawing.Color]::White;$historyForm.Controls.Add($searchBox)
 $grid=New-Object Windows.Forms.ListView;$grid.Location=[Drawing.Point]::new(18,52);$grid.Size=[Drawing.Size]::new(840,390);$grid.View='Details';$grid.FullRowSelect=$true;$grid.GridLines=$true;$grid.HideSelection=$false;$grid.BorderStyle='FixedSingle';$grid.Font=[Drawing.Font]::new('Segoe UI',9)
 $grid.BackColor=[Drawing.Color]::FromArgb(13,11,22);$grid.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
 [void]$grid.Columns.Add((T 'Dátum'),130);[void]$grid.Columns.Add((T 'Eredmény'),105);[void]$grid.Columns.Add((T 'Fájlnév'),360);[void]$grid.Columns.Add((T 'Idő'),75);[void]$grid.Columns.Add((T 'Szálak'),65)
 $historyForm.Controls.Add($grid)
 $script:HistoryRows=@()
 try {
  if(Test-Path -LiteralPath $HistoryFile){$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}
 } catch {[Windows.Forms.MessageBox]::Show("Az előzmények nem olvashatók:`r`n$($_.Exception.Message)",(T 'Előzmények hiba'),'OK','Warning')|Out-Null}
 $refreshHistory={
  $grid.BeginUpdate();$grid.Items.Clear()
  $term=$searchBox.Text.Trim()
  foreach($row in $script:HistoryRows){
   $hay=([string]$row.Fajlnev+' '+[string]$row.Eredmeny+' '+[string]$row.Datum+' '+[string]$row.Link)
   if($term -and $hay.IndexOf($term,[StringComparison]::CurrentCultureIgnoreCase) -lt 0){continue}
   $item=New-Object Windows.Forms.ListViewItem([string]$row.Datum)
   $resultText=T ([string]$row.Eredmeny);[void]$item.SubItems.Add($resultText)
   [void]$item.SubItems.Add([string]$row.Fajlnev)
   [void]$item.SubItems.Add([string]$row.Masodperc+' '+(T 'mp'))
   [void]$item.SubItems.Add([string]$row.Szalak)
   $item.Tag=$row
   [void]$grid.Items.Add($item)  }
  $grid.EndUpdate()
 }
 $searchBox.Add_TextChanged($refreshHistory)
 $openFolder=New-Object Windows.Forms.Button;$openFolder.Text=(T 'Mentési mappa megnyitása');$openFolder.Location=[Drawing.Point]::new(18,458);$openFolder.Size=[Drawing.Size]::new(190,36);$historyForm.Controls.Add($openFolder)
 $retry=New-Object Windows.Forms.Button;$retry.Text=(T 'Újrapróbálás friss linkkel…');$retry.Location=[Drawing.Point]::new(220,458);$retry.Size=[Drawing.Size]::new(190,36);$historyForm.Controls.Add($retry)
 $reload=New-Object Windows.Forms.Button;$reload.Text=(T 'Frissítés');$reload.Location=[Drawing.Point]::new(610,458);$reload.Size=[Drawing.Size]::new(90,36);$historyForm.Controls.Add($reload)
  $close=New-Object Windows.Forms.Button;$close.Text=(T 'Bezárás');$close.Location=[Drawing.Point]::new(768,458);$close.Size=[Drawing.Size]::new(90,36);$historyForm.Controls.Add($close)
 $openFolder.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  $folder=[string]$row.MentesiMappa
  if([string]::IsNullOrWhiteSpace($folder)){$folder=$script:VideoDir}
  if(Test-Path -LiteralPath $folder){Start-Process explorer.exe -ArgumentList "`"$folder`""}else{[Windows.Forms.MessageBox]::Show((T 'A mentési mappa már nem található.'),(T 'Mappa nem található'))|Out-Null}
 })
 $retry.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $script:SelectedHistoryRow=$grid.SelectedItems[0].Tag
  $script:ActiveHistoryLinkForm=New-Object Windows.Forms.Form;$linkForm=$script:ActiveHistoryLinkForm;$linkForm.Text=(T 'Friss M3U8-link');$linkForm.Size=[Drawing.Size]::new(680,170);$linkForm.StartPosition='CenterParent';$linkForm.BackColor=[Drawing.Color]::FromArgb(18,15,29);$linkForm.ForeColor=[Drawing.Color]::White
  $hint=New-Object Windows.Forms.Label;$hint.Text=(T 'Nyisd meg újra a videót a böngészőben, másold be a friss M3U8-linket:');$hint.Location=[Drawing.Point]::new(14,12);$hint.Size=[Drawing.Size]::new(630,24);$hint.ForeColor=[Drawing.Color]::White;$linkForm.Controls.Add($hint)
  $script:historyLinkInput=New-Object Windows.Forms.TextBox;$script:historyLinkInput.Location=[Drawing.Point]::new(14,42);$script:historyLinkInput.Size=[Drawing.Size]::new(635,26);$script:historyLinkInput.BackColor=[Drawing.Color]::FromArgb(30,25,44);$script:historyLinkInput.ForeColor=[Drawing.Color]::White;$linkForm.Controls.Add($script:historyLinkInput)
  $ok=New-Object Windows.Forms.Button;$ok.Text=(T 'Feladat hozzáadása');$ok.Location=[Drawing.Point]::new(14,82);$ok.Size=[Drawing.Size]::new(160,34);$linkForm.Controls.Add($ok)
  $cancel=New-Object Windows.Forms.Button;$cancel.Text=(T 'Mégse');$cancel.Location=[Drawing.Point]::new(184,82);$cancel.Size=[Drawing.Size]::new(90,34);$linkForm.Controls.Add($cancel)
  $ok.Add_Click({
   $fresh=$script:historyLinkInput.Text.Trim()
   if($fresh -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $retryType=if($fresh -match '(?i)\.mp4(?:[?#].*)?
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  if($job.Type -eq "MP4" -and $job.OutputFile -and (Test-Path -LiteralPath $job.OutputFile)){Remove-Item -LiteralPath $job.OutputFile -Force -ErrorAction SilentlyContinue}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $type=if($u -match '(?i)\.mp4(?:[?#].*)?
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser ($type): $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Type -eq "MP4" -and $j.OutputFile -and (Test-Path -LiteralPath $j.OutputFile)){try{$size=(Get-Item -LiteralPath $j.OutputFile).Length;if($size -le 0){Remove-Item -LiteralPath $j.OutputFile -Force -ErrorAction SilentlyContinue}}catch{}};if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;if($j.Type -eq 'MP4' -and $j.OutputFile -and (Test-Path -LiteralPath $j.OutputFile)){Remove-Item -LiteralPath $j.OutputFile -Force -ErrorAction SilentlyContinue};$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){[Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás link'))|Out-Null;return}
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $job=[pscustomobject]@{Type='M3U8';Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
   $job=[pscustomobject]@{Type=$retryType;Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){[Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás link'))|Out-Null;return}
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $job=[pscustomobject]@{Type='M3U8';Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){[Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás link'))|Out-Null;return}
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $job=[pscustomobject]@{Type='M3U8';Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
   $job=[pscustomobject]@{Type=$retryType;Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){[Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás link'))|Out-Null;return}
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $job=[pscustomobject]@{Type='M3U8';Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
     $job=[pscustomobject]@{Type=$type;Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Referer=[string]$item.referer;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){[Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás link'))|Out-Null;return}
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $job=[pscustomobject]@{Type='M3U8';Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
   $job=[pscustomobject]@{Type=$retryType;Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){[Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás link'))|Out-Null;return}
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $job=[pscustomobject]@{Type='M3U8';Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){[Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás link'))|Out-Null;return}
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $job=[pscustomobject]@{Type='M3U8';Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
   $job=[pscustomobject]@{Type=$retryType;Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){[Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás link'))|Out-Null;return}
   if(Test-UrlAlreadyQueued $fresh){[Windows.Forms.MessageBox]::Show((T 'Ez a link már szerepel a sorban vagy fut.'),'Duplikált link')|Out-Null;return}
   $jobName=[string]$script:SelectedHistoryRow.Fajlnev
   $job=[pscustomobject]@{Type='M3U8';Name=$jobName;Threads=[int]$threads.SelectedItem;Url=$fresh;Title=$jobName;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
   [void]$script:Queue.Add($job);Refresh-View
   $status.Text=(T 'Előzményből új feladat hozzáadva friss linkkel: ')+$jobName
   Start-QueueIfAuto
   $script:ActiveHistoryLinkForm.DialogResult=[Windows.Forms.DialogResult]::OK;$script:ActiveHistoryLinkForm.Close()
  })
  $cancel.Add_Click({$script:ActiveHistoryLinkForm.Close()})
  [void]$linkForm.ShowDialog($historyForm)
 })
 $errorDetails=New-Object Windows.Forms.Button;$errorDetails.Text=(T 'Hiba részletei');$errorDetails.Location=[Drawing.Point]::new(420,458);$errorDetails.Size=[Drawing.Size]::new(170,36);$historyForm.Controls.Add($errorDetails)
 $errorDetails.Add_Click({
  if($grid.SelectedItems.Count -eq 0){return}
  $row=$grid.SelectedItems[0].Tag
  if(-not $row.HibaTipus -and -not $row.HibaUzenet){[Windows.Forms.MessageBox]::Show((T 'Ehhez a bejegyzéshez nincs eltárolt hibainformáció.'),(T 'Hiba részletei'))|Out-Null;return}
  $message=(T "Hibatípus: ")+(T ([string]$row.HibaTipus))+"`r`n`r`n"+(T "Javasolt teendő:")+"`r`n"+(T ([string]$row.HibaUzenet))
  [Windows.Forms.MessageBox]::Show($message,(T 'StreamWelder – hiba részletei'),'OK','Information')|Out-Null
 })
 $reload.Add_Click({
  try{$script:HistoryRows=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)}catch{$script:HistoryRows=@()}
  & $refreshHistory
 })
 $close.Add_Click({$historyForm.Close()})
 & $refreshHistory
 [void]$historyForm.ShowDialog($form)
}

$script:BridgeRunning = [StreamWelderLocalBridge]::Start()

$form = New-Object System.Windows.Forms.Form
$form.Text = if($script:Language -eq 'en'){'StreamWelder 1.0.0 – M3U8 Downloader'}else{'StreamWelder 1.0.0 – M3U8-letöltő'}
$form.Size = [System.Drawing.Size]::new(930,830); $form.MinimumSize=[System.Drawing.Size]::new(930,830)
$form.StartPosition="CenterScreen"; $form.BackColor=[Drawing.Color]::FromArgb(18,15,29)
$form.ForeColor=[Drawing.Color]::White; $form.Font=[Drawing.Font]::new("Segoe UI",9)
$IconPath = Join-Path $AppDir "StreamWelder.ico"
if (Test-Path $IconPath) { try { $form.Icon = [Drawing.Icon]::new($IconPath) } catch {} }
function Add-Label([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=24){$c=New-Object Windows.Forms.Label;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255);$form.Controls.Add($c);return $c}
function Add-Button([string]$Text,[int]$X,[int]$Y,[int]$W,[int]$H=34){
 $c=New-Object Windows.Forms.Button;$c.Text=$Text;$c.Location=[Drawing.Point]::new($X,$Y);$c.Size=[Drawing.Size]::new($W,$H)
 $c.FlatStyle='Flat';$c.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132);$c.FlatAppearance.BorderSize=1
 $c.BackColor=[Drawing.Color]::FromArgb(43,39,57);$c.ForeColor=[Drawing.Color]::FromArgb(245,239,255)
 $c.Add_MouseEnter({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(178,105,235)}})
 $c.Add_MouseLeave({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(43,39,57);$sender.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(105,91,132)}})
 $c.Add_MouseDown({param($sender,$e) if($sender.Enabled -and $e.Button -eq [Windows.Forms.MouseButtons]::Left){$sender.BackColor=[Drawing.Color]::FromArgb(105,48,157)}})
 $c.Add_MouseUp({param($sender,$e) if($sender.Enabled){$sender.BackColor=[Drawing.Color]::FromArgb(76,48,105)}})
 $form.Controls.Add($c);return $c
}
$logoPath = Join-Path $AppDir "StreamWelder_logo.png"
if (Test-Path $logoPath) {
 $logoBox = New-Object Windows.Forms.PictureBox
 $logoBox.Location = [Drawing.Point]::new(22,5)
 $logoBox.Size = [Drawing.Size]::new(70,50)
 $logoBox.SizeMode = [Windows.Forms.PictureBoxSizeMode]::Zoom
 try {
  $logoImage = [Drawing.Image]::FromFile($logoPath)
  $logoBox.Image = New-Object Drawing.Bitmap($logoImage)
  $logoImage.Dispose()
  $form.Controls.Add($logoBox)
 } catch {}
}
$h=Add-Label "STREAMFORGE 1.0.0" 102 14 560 38
$h.Font=[Drawing.Font]::new("Segoe UI Semibold",19)
$languageLabel=New-Object Windows.Forms.Label;$languageLabel.Text='Language / Nyelv:';$languageLabel.Location=[Drawing.Point]::new(700,20);$languageLabel.Size=[Drawing.Size]::new(105,24);$languageLabel.ForeColor=[Drawing.Color]::White;$form.Controls.Add($languageLabel)
$languageSelect=New-Object Windows.Forms.ComboBox;$languageSelect.Location=[Drawing.Point]::new(805,16);$languageSelect.Size=[Drawing.Size]::new(95,26);$languageSelect.DropDownStyle='DropDownList';$languageSelect.BackColor=[Drawing.Color]::FromArgb(30,25,44);$languageSelect.ForeColor=[Drawing.Color]::White
[void]$languageSelect.Items.Add('🇭🇺 Magyar');[void]$languageSelect.Items.Add('🇬🇧 English');$languageSelect.SelectedIndex=if($script:Language -eq 'en'){1}else{0};$form.Controls.Add($languageSelect)
$languageSelect.Add_SelectedIndexChanged({
 $newLanguage=if($languageSelect.SelectedIndex -eq 1){'en'}else{'hu'}
 if($newLanguage -ne $script:Language){
  $script:Language=$newLanguage
  Save-Settings
  if($script:Language -eq 'en'){
   $languageMessage='Language change will take effect the next time you start the application.'
   $languageCaption='Language saved'  }else{
   $languageMessage='A nyelvváltás a következő programindításkor lép életbe.'
   $languageCaption='Nyelv mentve'
  }
  [Windows.Forms.MessageBox]::Show($languageMessage,$languageCaption,'OK','Information') | Out-Null
 }
})
$s=Add-Label (T 'Közvetlen M3U8-linkek letöltése') 24 52 790 25;$s.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
[void](Add-Label (T 'M3U8-hivatkozás') 24 88 500)
$urlBox=New-Object Windows.Forms.TextBox;$urlBox.Location=[Drawing.Point]::new(24,114);$urlBox.Size=[Drawing.Size]::new(620,28);$urlBox.BackColor=[Drawing.Color]::FromArgb(30,25,44);$urlBox.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$urlBox.BorderStyle='FixedSingle';$form.Controls.Add($urlBox)
$paste=Add-Button (T 'Beillesztés') 655 111 165;$paste.Add_Click({try{$urlBox.Text=[Windows.Forms.Clipboard]::GetText()}catch{}})
$threadsLabel=Add-Label (T 'Szálak videónként') 24 153 150
$threads=New-Object Windows.Forms.ComboBox;$threads.Location=[Drawing.Point]::new(24,178);$threads.Size=[Drawing.Size]::new(130,28);$threads.DropDownStyle='DropDownList';$threads.BackColor=[Drawing.Color]::FromArgb(30,25,44);$threads.ForeColor=[Drawing.Color]::FromArgb(250,244,255);[void]$threads.Items.AddRange(@('10','16','20','24'));$threads.SelectedItem=$SavedThreads;$form.Controls.Add($threads)
$parallelLabel=Add-Label (T 'Párhuzamos db') 180 153 112
$parallel=New-Object Windows.Forms.NumericUpDown;$parallel.Location=[Drawing.Point]::new(180,178);$parallel.Size=[Drawing.Size]::new(90,28);$parallel.Minimum=1;$parallel.Maximum=8;$parallel.Value=$SavedParallel;$parallel.BackColor=[Drawing.Color]::FromArgb(30,25,44);$parallel.ForeColor=[Drawing.Color]::FromArgb(250,244,255);$form.Controls.Add($parallel)
$addDirect=Add-Button (T 'M3U8 hozzáadása') 300 172 155 38
$moveUp=Add-Button (T 'Fel') 470 172 70 38
$moveDown=Add-Button (T 'Le') 548 172 70 38
$remove=Add-Button (T 'Feladat törlése') 635 172 145 38
$clear=Add-Button (T 'Sor ürítése') 785 172 105 38
[void](Add-Label (T 'LETÖLTÉSI SOR  /  FUTÓ FELADATOK') 24 226 420)
$list=New-Object Windows.Forms.ListBox;$list.Location=[Drawing.Point]::new(24,252);$list.Size=[Drawing.Size]::new(876,170)
$list.BackColor=[Drawing.Color]::FromArgb(13,11,22);$list.ForeColor=[Drawing.Color]::FromArgb(235,226,250)
$list.Font=[Drawing.Font]::new('Segoe UI',9);$list.DrawMode=[Windows.Forms.DrawMode]::OwnerDrawFixed;$list.ItemHeight=27
$list.BorderStyle='FixedSingle';$form.Controls.Add($list)
$list.Add_DrawItem({
 param($sender,$e)
 if($e.Index -lt 0){return}
 $g=$e.Graphics;$bounds=$e.Bounds;$selected=(($e.State -band [Windows.Forms.DrawItemState]::Selected) -eq [Windows.Forms.DrawItemState]::Selected)
 $text=[string]$sender.Items[$e.Index]
 $bg=if($selected){[Drawing.Color]::FromArgb(66,39,91)}elseif($e.Index % 2 -eq 0){[Drawing.Color]::FromArgb(17,14,28)}else{[Drawing.Color]::FromArgb(23,19,36)}
 $fg=[Drawing.Color]::FromArgb(224,216,239)
 if($text.StartsWith('LETÖLTÉS') -or $text.StartsWith('DOWNLOADING')){$fg=[Drawing.Color]::FromArgb(111,211,164)}
 elseif($text.StartsWith('VÁRAKOZIK') -or $text.StartsWith('QUEUED')){$fg=[Drawing.Color]::FromArgb(205,184,239)}
 elseif($text.StartsWith('KÉSZ') -or $text.StartsWith('COMPLETED')){$fg=[Drawing.Color]::FromArgb(132,190,255)}
 elseif($text.StartsWith('HIBA') -or $text.StartsWith('FAILED')){$fg=[Drawing.Color]::FromArgb(255,132,132)}
 $brush=New-Object Drawing.SolidBrush($bg);$g.FillRectangle($brush,$bounds);$brush.Dispose()
 $textBrush=New-Object Drawing.SolidBrush($fg)
 $g.DrawString($text,$sender.Font,$textBrush,[single]($bounds.X+9),[single]($bounds.Y+5));$textBrush.Dispose()
 if($selected){$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(157,91,207),1);$g.DrawRectangle($pen,$bounds.X,$bounds.Y,$bounds.Width-1,$bounds.Height-1);$pen.Dispose()}
 $e.DrawFocusRectangle()
})
$autoStartCheck=New-Object Windows.Forms.CheckBox
$autoStartCheck.Text=(T 'Automatikus indítás, ha feladat érkezik')
$autoStartCheck.Location=[Drawing.Point]::new(24,430);$autoStartCheck.Size=[Drawing.Size]::new(330,26)
$autoStartCheck.Checked=$SavedAutoStart;$autoStartCheck.ForeColor=[Drawing.Color]::FromArgb(220,205,240)
$autoStartCheck.BackColor=[Drawing.Color]::FromArgb(18,15,29);$autoStartCheck.FlatStyle='Flat'
$form.Controls.Add($autoStartCheck)
$toolTips=New-Object Windows.Forms.ToolTip
$toolTips.SetToolTip($autoStartCheck,(T 'Bekapcsolva az újonnan sorba kerülő videók letöltése automatikusan elindul. Kikapcsolva a SOR INDÍTÁSA gombbal indíthatod a sort.'))
$start=Add-Button (T 'SOR INDÍTÁSA') 24 470 190 42;$start.BackColor=[Drawing.Color]::FromArgb(119,42,190);$start.FlatAppearance.BorderColor=[Drawing.Color]::FromArgb(207,104,255)
$open=Add-Button (T 'Mappa megnyitása') 225 470 150 42;$open.Add_Click({if(Test-Path -LiteralPath $script:VideoDir){Start-Process explorer.exe -ArgumentList "`"$script:VideoDir`""}})
$browse=Add-Button (T 'Mentési hely…') 385 470 150 42
$topmost=Add-Button (T 'Ablak rögzítése: KI') 545 470 170 42
$historyButton=Add-Button (T 'Előzmények') 730 470 170 42;$historyButton.Add_Click({Show-HistoryWindow})
if($SavedTopMost){$form.TopMost=$true;$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}
$toolTips.SetToolTip($open,(T 'Megnyitja az aktuális mentési mappát.'));$toolTips.SetToolTip($browse,(T 'Másik mentési mappa kiválasztása.'));$toolTips.SetToolTip($topmost,(T 'Bekapcsolva a StreamWelder más ablakok előtt marad.'))
$topmost.Add_Click({$form.TopMost = -not $form.TopMost;if($form.TopMost){$topmost.Text=(T 'Ablak rögzítése: BE');$topmost.BackColor=[Drawing.Color]::FromArgb(116,48,180)}else{$topmost.Text=(T 'Ablak rögzítése: KI');$topmost.BackColor=[Drawing.Color]::FromArgb(48,35,69)};Save-Settings})
$pathLabel=Add-Label (T 'Mentési hely:') 24 518 95 24
$pathValue=Add-Label $script:VideoDir 120 518 780 24
$pathValue.ForeColor=[Drawing.Color]::FromArgb(190,169,220)
$browse.Add_Click({
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select the folder where videos will be saved.'
 $dialog.SelectedPath=$script:VideoDir
 $dialog.ShowNewFolderButton=$true
 if($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($dialog.SelectedPath)){
  try {
   if(-not (Test-Path -LiteralPath $dialog.SelectedPath -PathType Container)){New-Item -ItemType Directory -Path $dialog.SelectedPath -Force -ErrorAction Stop | Out-Null}
   $script:VideoDir=$dialog.SelectedPath
   $pathValue.Text=$script:VideoDir
   if(Save-Settings){$status.Text=(T 'Mentési hely és beállítások elmentve.')}else{$status.Text=(T 'A mappa beállítva erre az alkalomra; mentése sikertelen.')}
  } catch {[Windows.Forms.MessageBox]::Show("A mappa nem használható:`r`n$($_.Exception.Message)",(T 'Mentési mappa hiba'),'OK','Error')|Out-Null}
 }
 $dialog.Dispose()
})
$status=Add-Label (T 'M3U8-hivatkozásokat adhatsz a letöltési sorhoz.') 24 548 876 22;$status.ForeColor=[Drawing.Color]::FromArgb(202,184,226)
$overall=New-Object Windows.Forms.ProgressBar;$overall.Location=[Drawing.Point]::new(24,575);$overall.Size=[Drawing.Size]::new(876,18);$overall.Minimum=0;$overall.Maximum=100;$form.Controls.Add($overall)
$stats=Add-Label "Sor: 0    Fut: 0    Completed: 0    Hiba: 0" 24 600 876 24;$stats.Font=[Drawing.Font]::new('Consolas',9);$stats.ForeColor=[Drawing.Color]::FromArgb(221,190,255)
[void](Add-Label (T 'Üzenetek / napló') 24 630 200)
$logBox=New-Object Windows.Forms.TextBox;$logBox.Location=[Drawing.Point]::new(24,654);$logBox.Size=[Drawing.Size]::new(876,130);$logBox.Multiline=$true;$logBox.ReadOnly=$true;$logBox.ScrollBars='Vertical';$logBox.BackColor=[Drawing.Color]::FromArgb(13,11,22);$logBox.ForeColor=[Drawing.Color]::FromArgb(225,214,245);$form.Controls.Add($logBox)
$threads.Add_SelectedIndexChanged({if($null -ne $threads.SelectedItem){Save-Settings}})
$parallel.Add_ValueChanged({Save-Settings})

function Refresh-View {
 $selectedJob=$null
 if($list.SelectedIndex -ge 0 -and $list.SelectedIndex -lt $script:ListJobs.Count){
  $selectedJob=$script:ListJobs[$list.SelectedIndex]
 }
 $list.BeginUpdate();$list.Items.Clear();$script:ListJobs.Clear()
 foreach($j in $script:Queue){
  [void]$list.Items.Add((T "VÁRAKOZIK") + " | $($j.Type) | $($j.Name)" + $(if($j.Type -eq "M3U8"){" | $($j.Threads) "+(T "szál")}else{""}))
  [void]$script:ListJobs.Add($j)
 }
 foreach($j in $script:Active){
  [void]$list.Items.Add((T "LETÖLTÉS") + " | $($j.Name) | $($j.ProgressText)")
  [void]$script:ListJobs.Add($j)
 }
 for($ci=$script:CompletedJobs.Count-1;$ci -ge 0;$ci--){
  $doneJob=$script:CompletedJobs[$ci]
  if($doneJob.State -eq 'Completed'){$stateLabel='KÉSZ'}else{$stateLabel='HIBA'}
  [void]$list.Items.Add((T $stateLabel) + " | $($doneJob.Name) | $($doneJob.ProgressText)")
  [void]$script:ListJobs.Add($doneJob)
 }
 if($null -ne $selectedJob){
  for($k=0;$k -lt $script:ListJobs.Count;$k++){
   if([object]::ReferenceEquals($script:ListJobs[$k],$selectedJob)){$list.SelectedIndex=$k;break}
  }
 }
 $stats.Text=(T "Sor: ") + "$($script:Queue.Count) | " + (T "Fut: ") + "$($script:Active.Count) | " + (T "Completed: ") + "$($script:Completed) | " + (T "Hiba: ") + "$($script:Failed)"
 $list.EndUpdate()
}
function Test-UrlAlreadyQueued([string]$Url) {
 foreach($existing in $script:Queue){if([string]$existing.Url -ceq $Url){return $true}}
 foreach($existing in $script:Active){if([string]$existing.Url -ceq $Url){return $true}}
 return $false
}
function Get-FailureInfo([string]$LogPath,[int]$ExitCode) {
 $tail=''
 if($LogPath -and (Test-Path -LiteralPath $LogPath)){
  try{$tail=(Get-Content -LiteralPath $LogPath -Tail 80 -ErrorAction Stop) -join "`n"}catch{}
 }
 $category=(T 'Letöltőmotor-hiba')
 $hint=(T 'A letöltőmotor hibával állt le. Ellenőrizd a részletes naplót, majd próbálkozz friss M3U8-linkkel.')
 if($tail -match '(?i)403|forbidden|401|unauthorized|token.*(expired|invalid)|signature.*expired|access denied'){
  $category=(T 'Lejárt vagy elutasított link')
  $hint=(T 'A szerver elutasította a hivatkozást. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket.')
 } elseif($tail -match '(?i)404|not found|410|gone'){
  $category=(T 'Link nem érhető el (HTTP 404/410)')
  $hint=(T 'A szerver nem találta a hivatkozást. Ennek oka lehet lejárt token, megváltozott stream-útvonal vagy már nem elérhető videó. Nyisd meg újra a videót a böngészőben, és kérj friss M3U8-linket. A 404 önmagában nem bizonyítja a token lejáratát.')
 } elseif($tail -match '(?i)timed?\s*out|timeout|connection.*(reset|refused|failed)|network|socket|dns|name resolution|unable to connect'){
  $category=(T 'Hálózati hiba')
  $hint=(T 'Megszakadt vagy nem jött létre a kapcsolat. Ellenőrizd az internetkapcsolatot, majd próbáld újra friss linkkel.')
 } elseif($tail -match '(?i)no space left|not enough space|disk full|there is not enough space'){
  $category=(T 'Nincs elég tárhely')
  $hint=(T 'A meghajtón kevés a szabad hely. Szabadíts fel tárhelyet, vagy válassz másik mentési mappát.')
 } elseif($tail -match '(?i)access.*denied|permission|unauthorizedaccess|cannot access.*path|could not find.*path'){
  $category=(T 'Mentési mappa hiba')
  $hint=(T 'A program nem tud írni a mentési helyre. Ellenőrizd a mappa jogosultságait és a szabad helyet.')
 } elseif($tail -match '(?i)decrypt|aes|key.*(error|failed)|invalid.*key'){
  $category=(T 'Titkosítási vagy kulcshiba')
  $hint=(T 'A stream kulcsa nem érhető el vagy nem használható. Kérj friss linket; DRM-védelem esetén a letöltés nem támogatott.')
 } elseif([string]::IsNullOrWhiteSpace($tail)){
  $category=(T 'Ismeretlen hiba')
  $hint=(T 'Nem készült részletes napló. Ellenőrizd a letöltőmotor meglétét és a program mappájának jogosultságait.')
 }
 return [pscustomobject]@{Category=$category;Hint=$hint;Details=$tail;ExitCode=$ExitCode}
}
function Add-History($Job,[string]$Result,[double]$Seconds){
 $row=[pscustomobject]@{
  Datum=(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
  Link=$Job.Url
  Szalak=$Job.Threads
  Fajlnev=$Job.Name
  Masodperc=$Seconds
  Eredmeny=$Result
  MentesiMappa=$(if($null -ne $Job.PSObject.Properties['SaveDir']){[string]$Job.SaveDir}else{$script:VideoDir})
  HibaTipus=$(if($null -ne $Job.PSObject.Properties['FailureCategory']){[string]$Job.FailureCategory}else{''})
  HibaUzenet=$(if($null -ne $Job.PSObject.Properties['FailureHint']){[string]$Job.FailureHint}else{''})
  Tipus=$(if($null -ne $Job.PSObject.Properties['Type']){[string]$Job.Type}else{'M3U8'})
 }
 try {
  if(Test-Path -LiteralPath $HistoryFile){
   $existing=@(Import-Csv -LiteralPath $HistoryFile -Encoding UTF8)
   $all=New-Object System.Collections.ArrayList
   foreach($oldRow in $existing){
    [void]$all.Add([pscustomobject]@{
     Datum=$oldRow.Datum;Link=$oldRow.Link;Szalak=$oldRow.Szalak;Fajlnev=$oldRow.Fajlnev
     Masodperc=$oldRow.Masodperc;Eredmeny=$oldRow.Eredmeny;MentesiMappa=$oldRow.MentesiMappa
     HibaTipus=$oldRow.HibaTipus;HibaUzenet=$oldRow.HibaUzenet;Tipus=$(if($null -ne $oldRow.PSObject.Properties['Tipus']){$oldRow.Tipus}else{'M3U8'})
    })
   }
   [void]$all.Add($row)
   $all | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  } else {
   $row | Export-Csv -LiteralPath $HistoryFile -NoTypeInformation -Encoding UTF8
  }
 } catch {
  $logBox.AppendText("Saving history failed: $($_.Exception.Message)`r`n")
 }
}
function Remove-WebsiteTitleSuffix([string]$Title){
 if([string]::IsNullOrWhiteSpace($Title)){return ''}
 $clean=$Title.Trim()
 # Common page-title suffixes meaning "play online" / "watch online".
 $clean=[regex]::Replace($clean,'(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$','')
 # The downloader adds the actual container extension, so avoid names such as video.mp4.mp4.
 $clean=[regex]::Replace($clean,'(?i)\.mp4\s*$','')
 return $clean.Trim().TrimEnd('.')
}
function Get-SafeVideoName($Source,$Job){
 $candidate=Remove-WebsiteTitleSuffix ([string]$Source.title)
 if([string]::IsNullOrWhiteSpace($candidate)){ $candidate=Remove-WebsiteTitleSuffix ([string]$Job.Title) }
 if([string]::IsNullOrWhiteSpace($candidate)){
  $m=[regex]::Match([string]$Source.url,'/videos/([^/?#]+)/')
  if($m.Success){$candidate=$m.Groups[1].Value}
 }
 if([string]::IsNullOrWhiteSpace($candidate) -or $candidate -match '^(video|hls|index|master|playlist|manifest|media|chunklist)$'){
  $candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')
 }
 $candidate=[regex]::Replace($candidate,'[<>:"/\\|?*\x00-\x1F]','_')
$candidate=$candidate.Trim().TrimEnd('.')
 if($candidate.Length -gt 140){$candidate=$candidate.Substring(0,140).Trim()}
 if([string]::IsNullOrWhiteSpace($candidate)){$candidate='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 return $candidate
}
function Start-Download($Job,$Source){
 # Biztonsagi kiegeszites: a hianyzo mezoket meg az ertekadas elott letrehozzuk.
 $requiredJobFields = @{
  Url=''; Title=''; Started=$null; ProgressText=(T 'indul...'); Log=''; LastLength=0; SaveDir=$script:VideoDir; FailureCategory=''; FailureHint='';
  SpeedSampleBytes=[int64]0; SpeedSampleTime=$null; TotalObservedBytes=[int64]0; CurrentSpeed='N/A'; AverageSpeed='N/A'; LogMaxBytes=[double]0
 }
 foreach($fieldName in $requiredJobFields.Keys){
  if($null -eq $Job.PSObject.Properties[$fieldName]){
   $Job | Add-Member -MemberType NoteProperty -Name $fieldName -Value $requiredJobFields[$fieldName]
  }
 }
 $Job.Url=[string]$Source.url;$Job.Title=[string]$Source.title;$Job.Started=Get-Date;$Job.State='Downloading';$Job.ProgressText=(T 'indul...');$Job.Log=Join-Path $AppDir ('naplo_'+[guid]::NewGuid().ToString('N')+'.log');$Job.LastLength=0
 $Job.SpeedSampleBytes=[int64]0;$Job.SpeedSampleTime=Get-Date;$Job.TotalObservedBytes=[int64]0;$Job.CurrentSpeed='N/A';$Job.AverageSpeed='N/A';$Job.LogMaxBytes=[double]0
 $Job.Name=Get-SafeVideoName $Source $Job
 $Job.SaveDir=$script:VideoDir
 if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){New-Item -ItemType Directory -Path $Job.SaveDir -Force -ErrorAction Stop | Out-Null}
 if($Job.Type -eq 'MP4'){
  $curl=Join-Path $env:SystemRoot 'System32\\curl.exe'
  if(-not (Test-Path -LiteralPath $curl)){throw 'Windows curl.exe was not found.'}
  $target=Join-Path $Job.SaveDir ($Job.Name+'.mp4')
  $suffix=1
  while(Test-Path -LiteralPath $target){$target=Join-Path $Job.SaveDir ($Job.Name+' ('+$suffix+').mp4');$suffix++}
  $Job.OutputFile=$target
  $argsList=New-Object 'System.Collections.Generic.List[string]'
  foreach($arg in @('--location','--fail','--silent','--show-error','--retry','2','--output',$target,'--stderr',$Job.Log,'--user-agent','Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36')){[void]$argsList.Add($arg)}
  if(-not [string]::IsNullOrWhiteSpace([string]$Source.referer)){[void]$argsList.Add('--referer');[void]$argsList.Add([string]$Source.referer)}
  [void]$argsList.Add($Job.Url)
  $quoted=@($argsList | ForEach-Object {'"'+([string]$_).Replace('"','\\"')+'"'}) -join ' '
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$curl;$psi.Arguments=$quoted;$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 } else {
  $saveName=$Job.Name
  $cmd='"'+$Downloader+'" "'+$Job.Url.Replace('"','""')+'" --thread-count '+$Job.Threads+' --auto-select --save-dir "'+$Job.SaveDir+'" --save-name "'+$saveName+'" > "'+$Job.Log+'" 2>&1'
  $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$env:ComSpec;$psi.Arguments='/d /s /c "'+$cmd+'"';$psi.WorkingDirectory=$AppDir;$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
 }
 try {
  $proc=New-Object Diagnostics.Process;$proc.StartInfo=$psi
  if(-not $proc.Start()){throw (T 'A letöltőmotor nem indult el.')}
  $Job.Process=$proc;[void]$script:Active.Add($Job)
  $logBox.AppendText("New $($Job.Type) received: $($Job.Name)`r`nDownload started. Active downloads: $($script:Active.Count)`r`n")
 } catch {
  if($null -eq $Job.PSObject.Properties['FailureCategory']){$Job | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''}
  if($null -eq $Job.PSObject.Properties['FailureHint']){$Job | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''}
  $script:Failed++;$Job.State="Failed";$Job.ProgressText=(T "Sikertelen");$Job.FailureCategory="A letöltőmotor nem indult el";$Job.FailureHint=$_.Exception.Message
  Add-History $Job 'Indítási hiba' 0
  $logBox.AppendText("STARTUP ERROR: $($Job.Name)`r`n$($_.Exception.Message)`r`n")
  [Windows.Forms.MessageBox]::Show("A letöltőmotor nem tudott elindulni.`r`n$($_.Exception.Message)",'StreamWelder – indítási hiba','OK','Error')|Out-Null
 }
}
function Get-JobOutputBytes($Job){
 $total=[int64]0
 try{
  if(-not (Test-Path -LiteralPath $Job.SaveDir -PathType Container)){return [int64]0}
  $prefix=[string]$Job.Name
  if([string]::IsNullOrWhiteSpace($prefix)){return [int64]0}
  Get-ChildItem -LiteralPath $Job.SaveDir -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
   $_.Name.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and $_.LastWriteTime -ge $Job.Started.AddSeconds(-3)
  } | ForEach-Object { $total += [int64]$_.Length }
 }catch{}
 return $total
}
function Update-JobSpeed($Job){
 $now=Get-Date
 $bytes=Get-JobOutputBytes $Job
 $elapsed=($now-$Job.Started).TotalSeconds
 if($elapsed -gt 0 -and $bytes -gt 0){
  $Job.AverageSpeed=('{0:0.00} MB/s' -f (($bytes/1MB)/$elapsed))
 }
 if($null -ne $Job.SpeedSampleTime){
  $sampleSeconds=($now-$Job.SpeedSampleTime).TotalSeconds
  if($sampleSeconds -ge 0.4){
   $delta=$bytes-[int64]$Job.SpeedSampleBytes
   if($delta -gt 0){$Job.CurrentSpeed=('{0:0.00} MB/s' -f (($delta/1MB)/$sampleSeconds))}
   elseif($Job.AverageSpeed -ne 'N/A'){$Job.CurrentSpeed='0.00 MB/s'}
   $Job.SpeedSampleBytes=$bytes
   $Job.SpeedSampleTime=$now
  }
 }
 $Job.TotalObservedBytes=$bytes
}
function Update-Download($Job){
 Update-JobSpeed $Job
 if($Job.Type -eq 'MP4'){
  $size=[int64]$Job.TotalObservedBytes
  if($size -gt 0){$Job.ProgressText=(T 'Letöltés')+' | '+('{0:0.00} MB' -f ($size/1MB))+' | '+$Job.CurrentSpeed+' | '+(T 'Átlag: ') + $Job.AverageSpeed}
  else{$Job.ProgressText=(T 'Letöltés')+' | '+$Job.CurrentSpeed}
  return
 }
 if(-not(Test-Path $Job.Log)){return};$fs=$null;$reader=$null
 try{
  $fs=[IO.File]::Open($Job.Log,'Open','Read',[IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
  $reader=New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true)
  $c=$reader.ReadToEnd()
  if($c.Length -gt $Job.LastLength){
   $tail=$c.Substring($Job.LastLength);$Job.LastLength=$c.Length
    $logSpeedMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)\s*(MiB|MB|KiB|KB)ps')
    if($logSpeedMatches.Count){
     $ls=$logSpeedMatches[$logSpeedMatches.Count-1]
     $lv=[double]::Parse($ls.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     if($ls.Groups[2].Value -match '^(?i:MiB|MB)$'){$Job.CurrentSpeed=('{0:0.00} MB/s' -f $lv)}
     else{$Job.CurrentSpeed=('{0:0.00} MB/s' -f ($lv/1024))}
    }
    $logBytesMatches=[regex]::Matches($tail,'(?i)([\d]+(?:[.,][\d]+)?)MB(?:/|\s+-)')
    if($logBytesMatches.Count){
     foreach($lb in $logBytesMatches){
      $bv=[double]::Parse($lb.Groups[1].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
      if($bv -gt $Job.LogMaxBytes){$Job.LogMaxBytes=$bv}
     }
     $elapsedLog=((Get-Date)-$Job.Started).TotalSeconds
     if($elapsedLog -gt 0 -and $Job.LogMaxBytes -gt 0){$Job.AverageSpeed=('{0:0.00} MB/s' -f ($Job.LogMaxBytes/$elapsedLog))}
    }
   $m=[regex]::Matches($tail,'(\d+)/(\d+)\s+([\d.,]+)%')
   if($m.Count){
     $pct=[double]::Parse($m[$m.Count-1].Groups[3].Value.Replace(',','.'),[Globalization.CultureInfo]::InvariantCulture)
     $pctText=('{0:0.0}%' -f $pct)
     $etaText=(T 'N/A')
     if($pct -gt 0 -and $pct -lt 100 -and $Job.Started){      $elapsed=((Get-Date)-$Job.Started).TotalSeconds
      $remaining=$elapsed*(100-$pct)/$pct
      if($remaining -ge 0 -and $remaining -lt 604800){
       $ts=[TimeSpan]::FromSeconds([math]::Ceiling($remaining))
       if($ts.TotalHours -ge 1){$etaText=('{0:0}h {1:00}m' -f [math]::Floor($ts.TotalHours),$ts.Minutes)}else{$etaText=('{0:0}m {1:00}s' -f $ts.Minutes,$ts.Seconds)}
      }
     }
      $speedText=$Job.CurrentSpeed
      $Job.ProgressText=$pctText+(T ' | Sebesség: ')+$speedText+(T ' | Átlag: ')+$Job.AverageSpeed+(T ' | Hátra: ')+$etaText
    }
  }

 }catch{}finally{if($reader){$reader.Dispose()}elseif($fs){$fs.Dispose()}}
}

$addDirect.Add_Click({
 $u=$urlBox.Text.Trim()
 if($u -notmatch '^https?://.+\.(?:m3u8|mp4)(?:[?#].*)?
  [Windows.Forms.MessageBox]::Show((T 'Érvényes HTTP(S) M3U8 vagy MP4 linket illessz be.'),(T 'Hibás videólink'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $type=if($u -match '(?i)\.mp4(?:[?#].*)?
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){'MP4'}else{'M3U8'}
 $job=[pscustomobject]@{Type=$type;Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Referer='';Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()){
  [Windows.Forms.MessageBox]::Show((T 'Érvényes http:// vagy https:// címmel kezdődő .m3u8 linket illessz be.'),(T 'Hibás M3U8-link'))|Out-Null;return
 }
 try{$uri=[uri]$u;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')){throw 'invalid'}}catch{
  [Windows.Forms.MessageBox]::Show((T 'A megadott M3U8-link nem érvényes URL.'),(T 'Hibás link'))|Out-Null;return
 }
 if(Test-UrlAlreadyQueued $u){
  [Windows.Forms.MessageBox]::Show((T 'Ez az M3U8-link már szerepel a várakozó vagy futó feladatok között.'),(T 'Duplikált letöltés'))|Out-Null
  return
 }
 $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName($uri.AbsolutePath))
 $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
 if([string]::IsNullOrWhiteSpace($base) -or $base -match '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$base='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
 $job=[pscustomobject]@{Type='M3U8';Name=$base;Threads=[int]$threads.SelectedItem;Url=$u;Title=$base;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
 [void]$script:Queue.Add($job);$urlBox.Clear();Refresh-View;$status.Text=(T 'M3U8 hozzáadva: ')+$base;Start-QueueIfAuto
})
$moveUp.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -le 0){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i-1,$job)
 Refresh-View
 $list.SelectedIndex=$i-1
})
$moveDown.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:Queue.Count){return}
 if($i -ge ($script:Queue.Count-1)){return}
 $job=$script:Queue[$i]
 $script:Queue.RemoveAt($i)
 $script:Queue.Insert($i+1,$job)
 Refresh-View
 $list.SelectedIndex=$i+1
})
$remove.Add_Click({
 $i=$list.SelectedIndex
 if($i -lt 0 -or $i -ge $script:ListJobs.Count){return}
 $job=$script:ListJobs[$i]
 if($script:Queue.Contains($job)){
  [void]$script:Queue.Remove($job)
  $logBox.AppendText("Queued task removed: $($job.Name)`r`n")
 }elseif($script:Active.Contains($job)){
  $confirm=[Windows.Forms.MessageBox]::Show("Megszakítod a futó letöltést?`r`n$($job.Name)",(T 'Letöltés megszakítása'),'YesNo','Warning')
  if($confirm -ne [Windows.Forms.DialogResult]::Yes){return}
  try{if($job.Process -and -not $job.Process.HasExited){$job.Process.Kill();$job.Process.WaitForExit()}}catch{}
  try{if($job.Process){$job.Process.Dispose()}}catch{}
  $script:Active.Remove($job)
  $script:Failed++
  $job.State='Failed';$job.ProgressText=(T 'Megszakítva')
  Add-History $job (T 'Megszakítva') 0
  [void]$script:CompletedJobs.Add($job);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}
  $logBox.AppendText("Download cancelled: $($job.Name)`r`n")
 }
 Refresh-View
})
$clear.Add_Click({$script:Queue.Clear();Refresh-View})
$start.Add_Click({
 if(-not(Test-Path $Downloader)){[Windows.Forms.MessageBox]::Show((T 'Másold az N_m3u8DL-RE.exe fájlt a program mappájába!'))|Out-Null;return}
 if($script:Queue.Count -eq 0){return}
 $script:RunStarted=$true;$start.Enabled=$false
 $status.Text=(T 'A közvetlen M3U8-letöltési sor fut.')
 $timer.Start()
})

function Start-QueueIfAuto {
 if($autoStartCheck.Checked -and $script:Queue.Count -gt 0 -and -not $script:RunStarted){
  if(-not (Test-Path $Downloader)){$status.Text=(T 'Automatikus indítás: hiányzik az N_m3u8DL-RE.exe');return}
  $script:RunStarted=$true;$start.Enabled=$false
  $status.Text=(T 'Automatikus letöltésindítás aktív.')
  $timer.Start()
 }
}
$autoStartCheck.Add_CheckedChanged({
 Save-Settings
 if($autoStartCheck.Checked){Start-QueueIfAuto}
})
$bridgeTimer=New-Object Windows.Forms.Timer;$bridgeTimer.Interval=300
$bridgeTimer.Add_Tick({
 try {
  $payload=$null
  while([StreamWelderLocalBridge]::Items.TryDequeue([ref]$payload)){   try {
    $item=$payload | ConvertFrom-Json
    $u=[string]$item.url
    $title=[string]$item.title
    if($u -match '^https?://.+\.m3u8(?:[?#].*)?$'){
     if(Test-UrlAlreadyQueued $u){
      $logBox.AppendText("Duplicate M3U8 skipped: $title`r`n")
      $status.Text=(T 'A böngészőből érkező link már szerepel a sorban vagy fut.')
     } else {
     $safeTitle=Remove-WebsiteTitleSuffix $title
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle=''}
     $safeTitle=[regex]::Replace($safeTitle,'[<>:"/\\|?*\x00-\x1F]','_').Trim().TrimEnd('.')
     if($safeTitle.Length -gt 140){$safeTitle=$safeTitle.Substring(0,140).Trim()}
     $leaf=[uri]::UnescapeDataString([IO.Path]::GetFileName(([uri]$u).AbsolutePath))
     $base=[IO.Path]::GetFileNameWithoutExtension($leaf)
     if([string]::IsNullOrWhiteSpace($safeTitle) -and $base -notmatch '^(index|master|playlist|manifest|media|chunklist|video|hls)$'){$safeTitle=$base}
     if([string]::IsNullOrWhiteSpace($safeTitle)){$safeTitle='m3u8_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff')}
     $job=[pscustomobject]@{Type='M3U8';Name=$safeTitle;Threads=[int]$threads.SelectedItem;Url=$u;Title=$safeTitle;Process=$null;Log=$null;LastLength=0;Started=$null;ProgressText=(T 'sorban');FailureCategory='';FailureHint='';State='Queued'}
     [void]$script:Queue.Add($job)
     $logBox.AppendText("Automatically received from browser: $safeTitle`r`n")
     $status.Text=(T 'Automatikusan átvett M3U8-linkek: ')+$script:Queue.Count
     Refresh-View
      Start-QueueIfAuto
     }
    }
   } catch { $logBox.AppendText("Automatic handoff error: $($_.Exception.Message)`r`n") }
   $payload=$null
  }
 } catch {}
})
$bridgeTimer.Start()
$timer=New-Object Windows.Forms.Timer;$timer.Interval=500
$timer.Add_Tick({try{
 # Minden futó letöltés frissítése és lezárása
 for($i=$script:Active.Count-1;$i -ge 0;$i--){$j=$script:Active[$i];Update-Download $j;if($j.Process.HasExited){$code=$j.Process.ExitCode;$j.Process.Dispose();$sec=[math]::Round(((Get-Date)-$j.Started).TotalSeconds,1);if($code -eq 0){$script:Completed++;$j.State='Completed';$j.ProgressText=(T 'Befejeződött');Add-History $j 'Sikeres' $sec;$logBox.AppendText("Completed: $($j.Name)`r`n");if($j.Log -and (Test-Path $j.Log)){Remove-Item $j.Log -Force -ErrorAction SilentlyContinue} }else{$script:Failed++;$failure=Get-FailureInfo $j.Log $code;if($null -eq $j.PSObject.Properties['FailureCategory']){$j | Add-Member -MemberType NoteProperty -Name FailureCategory -Value ''};if($null -eq $j.PSObject.Properties['FailureHint']){$j | Add-Member -MemberType NoteProperty -Name FailureHint -Value ''};$j.State='Failed';$j.ProgressText=(T 'Sikertelen');$j.FailureCategory=$failure.Category;$j.FailureHint=$failure.Hint;Add-History $j ("Hiba – "+$failure.Category+" ("+$code+")") $sec;$logBox.AppendText("ERROR: $($j.Name)`r`nCategory: $($failure.Category)`r`nSuggested action: $($failure.Hint)`r`nExit code: $code`r`nDetailed log: $($j.Log)`r`n");if($failure.Details){$logBox.AppendText(($failure.Details -split "`n" | Select-Object -Last 12) -join "`r`n");$logBox.AppendText("`r`n")}};$script:Active.RemoveAt($i);[void]$script:CompletedJobs.Add($j);while($script:CompletedJobs.Count -gt 10){$script:CompletedJobs.RemoveAt(0)}}}
 $limit=[int]$parallel.Value
 while($script:Active.Count -lt $limit -and $script:Queue.Count -gt 0){
   $next=$script:Queue[0];$script:Queue.RemoveAt(0)
   $directSource=[pscustomobject]@{url=$next.Url;title=$next.Title}
   Start-Download $next $directSource
   $logBox.AppendText("M3U8 download started: $($next.Name)`r`n")
  }
 Refresh-View;$total=$script:Completed+$script:Failed+$script:Queue.Count+$script:Active.Count;$done=$script:Completed+$script:Failed;if($total -gt 0){$overall.Value=[math]::Min(100,[int](100*$done/$total))}
 if($script:RunStarted -and $script:Queue.Count -eq 0 -and $script:Active.Count -eq 0 ){$timer.Stop();$start.Enabled=$true;$script:RunStarted=$false;$status.Text=(T 'A teljes sor feldolgozása befejeződött.');$overall.Value=100}
 }catch{$timer.Stop();$start.Enabled=$true;$status.Text=(T 'Programhiba: ')+$_.Exception.Message;$logBox.AppendText($_.Exception.ToString())}})
$form.Add_FormClosing({
  if($script:Active.Count -gt 0 -or $script:Queue.Count -gt 0){
   $r=[Windows.Forms.MessageBox]::Show((T 'A letöltések még nem fejeződtek be. Bezáráskor a futó és várakozó feladatok félbeszakadnak. Biztosan kilépsz?'),(T 'Kilépés'),'YesNo','Warning')
   if($r -ne [Windows.Forms.DialogResult]::Yes){$_.Cancel=$true;return}
   try{Save-InterruptedTasks}catch{$logBox.AppendText("Saving interrupted tasks failed: $($_.Exception.Message)`r`n")}
   foreach($j in $script:Active){try{if($null -ne $j.Process -and -not $j.Process.HasExited){$j.Process.Kill()}}catch{}}
  }elseif(Test-Path -LiteralPath $InterruptedFile){Remove-Item -LiteralPath $InterruptedFile -Force -ErrorAction SilentlyContinue}
  Save-Settings
  [StreamWelderLocalBridge]::Stop()
  $bridgeTimer.Stop()
  $timer.Stop()
})
$status.Text=if(Test-Path $Downloader){(T 'Letöltőmotor rendben. Böngészőkapcsolat: ')+$(if($script:BridgeRunning){(T 'aktív')}else{(T 'nem indult el')})+(T '. M3U8-linkeket automatikusan is átvehetsz.')}else{'Másold az N_m3u8DL-RE.exe fájlt ebbe a mappába!'}
$form.Add_Shown({Show-InterruptedTasksNotice})
[void]$form.ShowDialog()