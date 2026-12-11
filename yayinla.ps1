# Hedef AVM paneli - tek komutla yayın
#   .\yayinla.ps1 -Mesaj "Ne değişti"              GitHub + Apps Script
#   .\yayinla.ps1 -Mesaj "..." -SadeceGithub        Yalnızca Streamlit (GitHub)
#   .\yayinla.ps1 -Mesaj "..." -SadeceAppsScript    Yalnızca Apps Script
#   .\yayinla.ps1 -AppsScriptBagla -ScriptId <ID>   Apps Script projesini ilk kez bağlar (clasp pull)
param(
  [string]$Mesaj = "",
  [switch]$SadeceGithub,
  [switch]$SadeceAppsScript,
  [switch]$AppsScriptBagla,
  [string]$ScriptId = ""
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$Root = $PSScriptRoot
$GasDir = Join-Path $Root 'apps-script'
# Panelin kullandığı canlı dağıtım. Aynı kimlik güncellenir, böylece /exec adresi değişmez.
$DeploymentId = 'AKfycbyii3UgQxR3Y3DUdPO6RO3S8Y8GS3DwIlx267txMHHnWNKE_WO6XOOG_D3mS5vtn91G'

function Write-Step($text) { Write-Host "`n== $text" -ForegroundColor Magenta }
function Invoke-Native {
  param([string]$File, [string[]]$Arguments)
  & $File @Arguments
  if ($LASTEXITCODE -ne 0) { throw "$File $($Arguments -join ' ') başarısız oldu (çıkış kodu $LASTEXITCODE)." }
}

Push-Location $Root
try {
  if ($AppsScriptBagla) {
    if (-not $ScriptId) { throw 'Komut dosyası kimliğini -ScriptId ile verin (Apps Script > Proje ayarları > Kimlikler).' }
    New-Item -ItemType Directory -Force $GasDir | Out-Null
    $json = '{"scriptId":"' + $ScriptId + '","rootDir":"."}'
    [IO.File]::WriteAllText((Join-Path $GasDir '.clasp.json'), $json, (New-Object Text.UTF8Encoding $false))
    Push-Location $GasDir
    try {
      Write-Step 'Dağıtımlar kontrol ediliyor'
      $deployments = (& clasp list-deployments) -join "`n"
      if ($LASTEXITCODE -ne 0) { throw 'clasp bu projeye erişemedi. Doğru Google hesabıyla "clasp login" yapın.' }
      if ($deployments -notmatch [regex]::Escape($DeploymentId)) { throw "Bu proje panelin dağıtımını ($DeploymentId) içermiyor. Kimliği kontrol edin." }
      Write-Step 'Canlı Apps Script kodu indiriliyor'
      Invoke-Native clasp @('pull')
    } finally { Pop-Location }
    Write-Host "`nBağlandı: apps-script klasörü canlı kodla eşitlendi." -ForegroundColor Green
    return
  }

  $doGithub = -not $SadeceAppsScript
  $doGas = -not $SadeceGithub
  if (-not $Mesaj) { $Mesaj = 'Panel güncellemesi ' + (Get-Date -Format 'yyyy-MM-dd HH:mm') }

  Write-Step 'Dosyalar kontrol ediliyor'
  $html = [IO.File]::ReadAllText((Join-Path $Root 'index.html'))
  if (-not $html.Contains('window.streamlitPanel = request')) { throw 'index.html Streamlit bağlantısını içermiyor.' }
  if ($html -match '[\x00-\x08\x0B\x0C\x0E-\x1F]') { throw 'index.html ham kontrol karakteri içeriyor; GitHub web yüklemesinde bozulur. \xNN kaçışı kullanın.' }
  foreach ($py in @('app.py', 'app (3) (2).py', 'panel_component.py')) {
    if (Test-Path (Join-Path $Root $py)) { Invoke-Native python @('-m', 'py_compile', (Join-Path $Root $py)) }
  }
  Get-ChildItem -Path $Root -Recurse -Directory -Filter '__pycache__' | Remove-Item -Recurse -Force

  if ($doGas) {
    if (-not (Test-Path (Join-Path $GasDir '.clasp.json'))) {
      Write-Host 'Apps Script bağlı değil; atlandı. Bağlamak için: .\yayinla.ps1 -AppsScriptBagla -ScriptId <ID>' -ForegroundColor Yellow
    } else {
      Push-Location $GasDir
      try {
        Write-Step 'Apps Script koduna gönderiliyor (clasp push)'
        Invoke-Native clasp @('push', '--force')
        Write-Step 'Yeni sürüm oluşturuluyor'
        $out = (& clasp create-version $Mesaj) -join "`n"
        if ($LASTEXITCODE -ne 0) { throw "clasp create-version başarısız: $out" }
        Write-Host $out
        $match = [regex]::Match($out, '(\d+)\s*\.?\s*$')
        if (-not $match.Success) { throw "Sürüm numarası okunamadı: $out" }
        $version = $match.Groups[1].Value
        Write-Step "Canlı dağıtım $version. sürüme taşınıyor"
        Invoke-Native clasp @('update-deployment', $DeploymentId, '--versionNumber', $version, '--description', $Mesaj)
      } finally { Pop-Location }
    }
  }

  if ($doGithub) {
    Write-Step 'GitHub''a gönderiliyor'
    Invoke-Native git @('add', '-A')
    & git diff --cached --quiet
    if ($LASTEXITCODE -eq 0) {
      Write-Host 'Yeni değişiklik yok; commit atlanıyor.'
    } else {
      Invoke-Native git @('commit', '-m', $Mesaj)
    }
    Invoke-Native git @('push', 'origin', 'main')
    Write-Host 'Streamlit Cloud, GitHub değişikliğini birkaç dakika içinde otomatik yükler.'
  }
  Write-Host "`nYayın tamamlandı." -ForegroundColor Green
} finally {
  Pop-Location
}
